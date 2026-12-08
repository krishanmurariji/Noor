// Negative, fuzz and destructive tests for the singer, album and queue
// features: corrupted real answers, random text, broken saved data, a
// server that misbehaves in every way, and random storms of changes.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/queue_rules.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/services/song_details.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> fx(String name) =>
    jsonDecode(File('test/fixtures/ytmusic/$name.json').readAsStringSync())
        as Map<String, dynamic>;

/// A copy of [v] with random damage: keys gone, wrong types, nulls, huge
/// text, lists shuffled or emptied.
Object? mutate(Object? v, Random r, int depth) {
  final roll = r.nextInt(100);
  if (roll < 3) return null;
  if (roll < 5) return 'x' * (r.nextInt(3) == 0 ? 100000 : 7);
  if (roll < 7) return r.nextInt(1 << 30);
  if (roll < 8) return <String, dynamic>{};
  if (roll < 9) return <dynamic>[];
  if (roll < 10) return true;
  if (v is Map) {
    final out = <String, dynamic>{};
    v.forEach((k, x) {
      if (r.nextInt(30) == 0) return; // dropped
      out['$k'] = depth > 60 ? x : mutate(x, r, depth + 1);
    });
    return out;
  }
  if (v is List) {
    final l = [for (final x in v) depth > 60 ? x : mutate(x, r, depth + 1)];
    if (r.nextInt(10) == 0) l.shuffle(r);
    if (r.nextInt(20) == 0) l.clear();
    return l;
  }
  if (v is String && r.nextInt(15) == 0) {
    return const [
      '',
      'UC',
      'MPRE',
      'javascript:alert(1)',
      'http://evil.example/x.jpg',
      '\u202Eevil',
      'https://i.ytimg.com.evil.com/x.jpg',
    ][r.nextInt(7)];
  }
  return v;
}

/// Runs [parse] on [runs] damaged copies of [fixture]: it may give up
/// with a YtMusicException, but never crashes, and whatever it returns is
/// clean.
void fuzz(String fixture, Object? Function(Map<String, dynamic>) parse,
    void Function(Object?) check,
    {int runs = 250}) {
  final base = fx(fixture);
  for (var seed = 0; seed < runs; seed++) {
    final r = Random(seed);
    final d = mutate(base, r, 0);
    if (d is! Map<String, dynamic>) continue;
    try {
      check(parse(d));
    } on YtMusicException {
      // a friendly "not found" is fine
    } catch (e, st) {
      fail('$fixture, seed $seed: ${e.runtimeType}: $e\n$st');
    }
  }
}

void checkArtist(ArtistRef a) {
  expect(isArtistId(a.id), isTrue);
  expect(a.photoUrl, anyOf('', equals(safeImage(a.photoUrl))));
  expect(a.photoUrl.isEmpty || safeImage(a.photoUrl).isNotEmpty, isTrue);
}

void checkAlbum(AlbumRef a) {
  expect(AlbumRef.isAlbumId(a.id), isTrue);
  expect(a.coverUrl.isEmpty || safeImage(a.coverUrl).isNotEmpty, isTrue);
}

void checkSong(Song s) {
  expect(s.isPlayable, isTrue, reason: s.videoId);
  expect(s.title.runes.length, lessThanOrEqualTo(200));
  expect(s.thumbnailUrl.isEmpty || safeImage(s.thumbnailUrl).isNotEmpty, isTrue,
      reason: s.thumbnailUrl);
}

void main() {
  group('fuzz: YouTube Music answers damaged at random', () {
    test('singer search', () {
      fuzz('artist_search', parseArtistSearch, (o) {
        for (final a in o as List<ArtistRef>) {
          checkArtist(a);
        }
      });
    });

    test('album search', () {
      fuzz('album_search', parseAlbumSearch, (o) {
        for (final a in o as List<AlbumRef>) {
          checkAlbum(a);
        }
      });
    });

    test('singer page', () {
      fuzz('artist_page', (d) => parseArtistPage('UCDxKh1gFWeYsqePvgVzmPoQ', d),
          (o) {
        final p = o as ArtistPage?;
        if (p == null) return;
        for (final s in p.topSongs) {
          checkSong(s);
        }
        for (final a in [...p.albums, ...p.singles]) {
          checkAlbum(a);
        }
        for (final a in p.similar) {
          checkArtist(a);
        }
        expect(p.photoUrl.isEmpty || safeImage(p.photoUrl).isNotEmpty, isTrue);
      });
    });

    test('album page', () {
      const ref = AlbumRef(id: 'MPREb_gs8HE6WyYy0', title: 'Yaadan');
      fuzz('album', (d) => parseAlbumPage(ref, d), (o) {
        final p = o as AlbumPage?;
        if (p == null) return;
        for (final s in p.tracks) {
          checkSong(s);
        }
      });
    });

    test('all of a singer\'s songs, and the page after', () {
      for (final f in ['artist_songs', 'artist_songs_more']) {
        fuzz(f, parseSongsPage, (o) {
          for (final s in (o as SongsPage).songs) {
            checkSong(s);
          }
        });
      }
    });
  });

  group('fuzz: descriptions of every kind', () {
    String junk(Random r) {
      const pieces = [
        'Singer',
        'Singers',
        'Lyrics',
        'Album',
        'Label',
        'Music',
        ':',
        '-',
        '|',
        ',',
        '&',
        ' and ',
        ' feat. ',
        ' x ',
        '\n',
        '\r\n',
        '  ',
        '•',
        '🎵',
        'http://x.y',
        'www.',
        'Arijit Singh',
        '\u0000',
        '\u202E',
        '\u200B',
        '()',
        '[',
        '"',
        '<b>',
        'é',
        '中文',
        '😀😀',
      ];
      final b = StringBuffer();
      for (var i = r.nextInt(80); i > 0; i--) {
        b.write(pieces[r.nextInt(pieces.length)]);
      }
      return b.toString();
    }

    test('credits, singers, lyricists and albums never break', () {
      const song = Song(
          videoId: 'XPDec1vxj6s',
          title: 't',
          artist: 'X - Topic',
          thumbnailUrl: '');
      for (var seed = 0; seed < 2000; seed++) {
        final r = Random(seed);
        final d = SongDetails(
            videoId: song.videoId,
            channel: junk(r),
            description: junk(r),
            artistName: r.nextBool() ? junk(r) : null,
            albumName: r.nextBool() ? junk(r) : null);
        final credits = SongDetails.parseCredits(d.description);
        for (final v in credits.values) {
          expect(v.length, lessThanOrEqualTo(70));
          expect(v, isNot(contains('http')));
          expect(v, isNot(matches(RegExp('[\u0000\u202E\u200B]'))));
        }
        final singers = singerNamesFor(song, d);
        expect(singers.length, lessThanOrEqualTo(4));
        expect(lyricistNamesFor(d).length, lessThanOrEqualTo(2));
        for (final n in [...singers, ...lyricistNamesFor(d)]) {
          expect(n.length, inInclusiveRange(2, 40));
          expect(n, isNot(matches(RegExp('[\u0000\u202E\u200B<>]'))));
        }
        albumNameFor(d); // must not throw
      }
    });
  });

  group('negative: a server that misbehaves', () {
    Future<Object?> outcome(http.Client c) async {
      final yt = YtMusicService(client: c);
      try {
        await yt.searchArtists('Arijit');
        return 'ok';
      } on YtMusicException catch (e) {
        return e;
      } catch (e) {
        return 'RAW ${e.runtimeType}: $e';
      }
    }

    final cases = <String, http.Client>{
      'HTTP 500': MockClient((_) async => http.Response('oops', 500)),
      'HTTP 429': MockClient((_) async => http.Response('slow down', 429)),
      'an HTML page': MockClient(
          (_) async => http.Response('<html><body>Sorry</body></html>', 200)),
      'empty body': MockClient((_) async => http.Response('', 200)),
      'broken JSON': MockClient((_) async => http.Response('{"a": [1, 2', 200)),
      'JSON that is a list':
          MockClient((_) async => http.Response('[1,2]', 200)),
      'not UTF-8': MockClient(
          (_) async => http.Response.bytes([0xff, 0xfe, 0x00, 0xc3], 200)),
      'no connection': MockClient(
          (_) async => throw const SocketException('Network is unreachable')),
      'a handshake failure': MockClient(
          (_) async => throw const HandshakeException('bad certificate')),
    };

    for (final c in cases.entries) {
      test('${c.key}: a friendly message, never a raw error', () async {
        final o = await outcome(c.value);
        expect(o, isA<YtMusicException>(), reason: '$o');
      });
    }

    test('lookups behind the pills fail quietly', () async {
      final c = ProviderContainer(overrides: [
        ytMusicProvider.overrideWithValue(YtMusicService(
            client: MockClient((_) async => http.Response('<html>', 200)))),
      ]);
      addTearDown(c.dispose);
      expect(await c.read(albumNamedProvider('Yaadan\nSandeep Aulakh').future),
          isNull);
      expect(await c.read(singersNamedProvider('Arijit Singh\nPritam').future),
          isEmpty);
    });
  });

  group('destructive: broken saved data', () {
    for (final raw in [
      '{not json',
      '"a string"',
      '[1, 2, 3]',
      '[{"id": 5, "name": null}]',
      '[{"id": "../../etc", "name": "x"}]',
      '[null, {}, []]',
      '{"id": "UCDxKh1gFWeYsqePvgVzmPoQ"}',
      'x' * 100000,
    ]) {
      test(
          'saved singers and albums: ${raw.length > 30 ? '${raw.substring(0, 30)}…' : raw}',
          () async {
        SharedPreferences.setMockInitialValues(
            {'noor_saved_singers': raw, 'noor_saved_albums': raw});
        final singers = SavedSingersNotifier();
        final albums = SavedAlbumsNotifier();
        await singers.loaded;
        await albums.loaded;
        for (final a in singers.state) {
          expect(isArtistId(a.id), isTrue);
        }
        for (final a in albums.state) {
          expect(AlbumRef.isAlbumId(a.id), isTrue);
        }
        // Still works afterwards.
        await singers.toggle(const ArtistRef(
            id: 'UCDxKh1gFWeYsqePvgVzmPoQ', name: 'Arijit Singh'));
        expect(singers.isSaved('UCDxKh1gFWeYsqePvgVzmPoQ'), isTrue);
      });
    }

    test('a mix keeps the good entries', () async {
      SharedPreferences.setMockInitialValues({
        'noor_saved_singers': jsonEncode([
          {'id': 'UCDxKh1gFWeYsqePvgVzmPoQ', 'name': 'Arijit Singh'},
          {'id': 'bad', 'name': 'x'},
          42,
          {'id': 'UCDxKh1gFWeYsqePvgVzmPoQ', 'name': 'again'},
        ])
      });
      final n = SavedSingersNotifier();
      await n.loaded;
      expect(n.state.map((a) => a.name), ['Arijit Singh']);
    });
  });

  group('destructive: random storms on the queue', () {
    Song s(int i) => Song(
        videoId: 'v${i.toString().padLeft(10, '0')}',
        title: 'Song $i',
        artist: 'A',
        thumbnailUrl: '');

    test('5,000 random adds, removes and moves keep the queue sound', () {
      final r = Random(7);
      final base = [for (var i = 0; i < 30; i++) s(i)];
      var current = base[0];
      UserQueue? q;
      for (var step = 0; step < 5000; step++) {
        final roll = r.nextInt(10);
        if (roll < 5) {
          final song = s(r.nextInt(60));
          if (song.videoId == current.videoId) continue;
          q = UserQueue.add(q, song, current: current, base: base);
        } else if (roll < 7 && q != null && q.list.isNotEmpty) {
          q = q.without(q.list[r.nextInt(q.list.length)].videoId);
        } else if (roll < 9 && q != null && q.list.isNotEmpty) {
          q = q.moved(q.list[r.nextInt(q.list.length)].videoId,
              r.nextInt(q.list.length));
        } else {
          current = base[r.nextInt(base.length)];
        }
        if (q == null) continue;
        final ids = q.list.map((x) => x.videoId).toList();
        expect(ids.toSet().length, ids.length,
            reason: 'a song twice, step $step');
        for (final a in q.added) {
          expect(ids.contains(a), isTrue,
              reason: 'added but missing, step $step');
        }
      }
    });
  });
}
