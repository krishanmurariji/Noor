// Fuzz tests: random, broken and hostile data into everything that reads
// data from outside (the room database, other phones, saved files,
// GitHub's release list). Nothing may throw; limits must hold.
import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/services/rooms/room.dart';
import 'package:noor/services/rooms/room_store.dart';
import 'package:noor/services/updater.dart';
import 'package:noor/services/webview_js_solver.dart';

/// Random JSON-like values, biased towards the shapes the app expects.
class Junk {
  Junk(int seed) : r = Random(seed);
  final Random r;

  static const keys = [
    'info', 'members', 'knocks', 'asks', 'play', 'queue', 'notes', 'blocked',
    'name', 'star', 'starName', 'at', 'seen', 'song', 'pos', 'playing',
    'videoId', 'title', 'artist', 'thumbnailUrl', 'localUri', 'uid', 'kind',
    'answer', 'sync', 'phone', 'text', '0', '1', '', '__proto__', '../x',
  ];

  String str() {
    switch (r.nextInt(8)) {
      case 0:
        return '';
      case 1:
        return 'x' * r.nextInt(5000); // very long
      case 2:
        return String.fromCharCodes(
            List.generate(r.nextInt(40), (_) => r.nextInt(0x10FFFF)));
      case 3:
        return '\u202e\u0000\n\t<script>"\'\\';
      case 4:
        return 'dQw4w9WgXcQ';
      case 5:
        return 'content://media/external/audio/media/${r.nextInt(99)}';
      case 6:
        return keys[r.nextInt(keys.length)];
      default:
        return 'ok${r.nextInt(1000)}';
    }
  }

  num number() {
    switch (r.nextInt(6)) {
      case 0:
        return -r.nextInt(1 << 31);
      case 1:
        return 9007199254740993; // beyond double precision
      case 2:
        return 1e308;
      case 3:
        return r.nextDouble();
      case 4:
        return 0;
      default:
        return r.nextInt(1 << 32);
    }
  }

  Object? value([int depth = 0]) {
    final k = r.nextInt(depth > 4 ? 5 : 8);
    switch (k) {
      case 0:
        return null;
      case 1:
        return r.nextBool();
      case 2:
        return number();
      case 3:
      case 4:
        return str();
      case 5:
        return List.generate(r.nextInt(6), (_) => value(depth + 1));
      default:
        return {
          for (var i = 0; i < r.nextInt(7); i++)
            (r.nextInt(3) == 0 ? str() : keys[r.nextInt(keys.length)]):
                value(depth + 1),
        };
    }
  }

  /// A room tree: mostly right, with random parts wrong.
  Map room() => {
        'info': r.nextInt(5) == 0
            ? value()
            : {'star': str(), 'name': value(), 'starName': value()},
        'members': {for (var i = 0; i < r.nextInt(25); i++) str(): value(1)},
        'knocks': value(),
        'asks': {for (var i = 0; i < r.nextInt(5); i++) str(): value(1)},
        'play': r.nextBool() ? {'song': value(1), 'pos': value()} : value(),
        'queue': value(),
        'notes': value(),
        'blocked': value(),
      };
}

void main() {
  const rounds = 3000;

  test('a room from the database: any shape, never a crash', () {
    for (var seed = 0; seed < rounds; seed++) {
      final j = Junk(seed);
      final tree = seed.isEven ? j.room() : j.value();
      final room = RoomSnapshot.parse('ABC123', tree);
      if (room == null) continue;
      // What the screens do with it.
      for (final m in room.members) {
        m.initial;
        expect(m.name.length, lessThanOrEqualTo(kRoomNameMax * 3),
            reason: 'seed $seed: member name not limited');
      }
      for (final s in [...room.queue, if (room.play?.song != null) room.play!.song!]) {
        expect(s.title.length, lessThanOrEqualTo(300), reason: 'seed $seed');
      }
      for (final a in room.asks) {
        expect(a.name.length, lessThanOrEqualTo(kRoomNameMax * 3),
            reason: 'seed $seed: ask name not limited');
      }
      expect(room.starName.length, lessThanOrEqualTo(kRoomNameMax * 3));
      room.waiting;
      room.has('x');
    }
  });

  test("a song's picture in a room only comes from YouTube's servers", () {
    Song pic(String url) => RoomSnapshot.roomSong(
        {'videoId': 'dQw4w9WgXcQ', 'title': 'T', 'thumbnailUrl': url});
    expect(pic('https://i.ytimg.com/vi/dQw4w9WgXcQ/hq720.jpg').thumbnailUrl,
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/hq720.jpg');
    expect(pic('https://lh3.googleusercontent.com/a.jpg').thumbnailUrl,
        'https://lh3.googleusercontent.com/a.jpg');
    for (final bad in [
      'https://evil.example/track.gif',
      'http://i.ytimg.com/vi/x.jpg',
      'https://i.ytimg.com.evil.example/x.jpg',
      'localart://5',
      'file:///data/x',
    ]) {
      expect(pic(bad).thumbnailUrl,
          'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
          reason: bad);
    }
  });

  test('numbers out of range in a room are read safely', () {
    final room = RoomSnapshot.parse('ABC123', {
      'info': {'star': 'a', 'name': 'A'},
      'members': {
        'a': {'name': 'A', 'at': double.infinity, 'seen': double.nan},
      },
      'play': {'pos': double.negativeInfinity, 'at': 1e300, 'playing': true},
    });
    expect(room, isNotNull);
    expect(room!.members.single.joinedAt, isA<int>());
  });

  test('songs from other phones: wrong types, odd links, never a phone file '
      'outside the media library', () {
    for (var seed = 0; seed < rounds; seed++) {
      final j = Junk(seed);
      final v = j.value();
      final m = v is Map ? v : {'videoId': v, 'localUri': j.str()};
      final s = Song.fromMap(m);
      if (s.localUri != null) {
        expect(s.localUri, startsWith('content://media/'));
      }
      s.isPlayable;
      s.toMap();
      // Round trip through JSON, as the queue is stored.
      Song.fromMap(jsonDecode(jsonEncode(s.toMap())) as Map);
    }
    expect(Song.fromMap({'localUri': 'file:///data/data/x'}).localUri, isNull);
    expect(Song.fromMap({'videoId': '../../etc'}).isPlayable, isFalse);
  });

  test('the live stream: random puts and patches keep a valid tree', () {
    for (var seed = 0; seed < 500; seed++) {
      final j = Junk(seed);
      final tree = JsonTree();
      for (var i = 0; i < 40; i++) {
        final path = List.generate(j.r.nextInt(4), (_) => j.str()).join('/');
        final v = j.value();
        if (v is Map && j.r.nextBool()) {
          tree.patch(path, v);
        } else {
          tree.put(path, v);
        }
        jsonEncode(tree.value); // always plain JSON
        tree.at(path);
        RoomSnapshot.parse('ABC123', tree.value);
      }
    }
  });

  test('room names and codes: anything typed or pasted', () {
    for (var seed = 0; seed < rounds; seed++) {
      final s = Junk(seed).str();
      final name = cleanRoomName(s);
      expect(name.runes.length, lessThanOrEqualTo(kRoomNameMax),
          reason: 'seed $seed');
      expect(name, isNot(contains('\n')));
      expect(name, isNot(contains('\u202e')), reason: 'seed $seed');
      final code = cleanRoomCode(s);
      if (code != null) {
        expect(RegExp(r'^[A-Z0-9]{6}$').hasMatch(code), isTrue,
            reason: 'seed $seed');
      }
    }
  });

  test("GitHub's release list: any shape, never an unsafe download", () {
    for (var seed = 0; seed < rounds; seed++) {
      final j = Junk(seed);
      final list = List.generate(
          j.r.nextInt(5),
          (_) => {
                'tag_name': j.r.nextBool() ? 'build-${j.r.nextInt(999)}' : j.str(),
                'body': 'Channel: stable\nSigned with the Noor release key\n'
                    '${j.r.nextBool() ? 'SHA-256: `${'a' * 64}`' : j.str()}',
                'draft': j.value(),
                'assets': [
                  {
                    'name': 'noor.apk',
                    'browser_download_url': j.r.nextBool()
                        ? 'https://github.com/x/noor.apk'
                        : j.str(),
                    'size': j.value(),
                  }
                ],
              });
      final u = newestStableUpdate(seed.isEven ? list : j.value(), 100);
      if (u != null) {
        expect(u.apkUrl.scheme, 'https');
        expect(u.apkUrl.host, anyOf('github.com', endsWith('.github.com')));
        expect(u.sha256, hasLength(64));
        expect(u.build, greaterThan(100));
      }
    }
  });

  test('results from the JavaScript solver: any shape', () {
    for (var seed = 0; seed < rounds; seed++) {
      final v = Junk(seed).value();
      try {
        unwrapJsResult(v);
      } on FormatException {
        // A clear "this isn't a result" is fine; anything else is not.
      }
    }
  });
}
