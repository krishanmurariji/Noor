// Performance of the newer features with a big library. Limits are
// generous (CI machines are slow): they catch something going quadratic or
// rebuilding far too much, not small slowdowns.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/queue_rules.dart';
import 'package:noor/providers/room_provider.dart';
import 'package:noor/screens/upnext_screen.dart';
import 'package:noor/services/rooms/room.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:noor/widgets/room_capsule.dart';
import 'package:noor/widgets/song_row.dart';
import 'package:shared_preferences/shared_preferences.dart';

String id(int i) => 'v${i.toString().padLeft(10, '0')}';
Song song(int i) => Song(
    videoId: id(i),
    title: 'Song number $i with a fairly long title',
    artist: 'Artist ${i % 97}',
    thumbnailUrl: '');

class _Player extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  _Player(super.s);
  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

class _Room extends RoomNotifier {
  _Room(Ref ref, RoomState s) : super(ref, null) {
    state = s;
  }
  @override
  String get uid => 'm0';
}

RoomState bigRoom(int people, {int queue = 0}) => RoomState(
      role: RoomRole.star,
      code: 'ABC123',
      room: RoomSnapshot(
        code: 'ABC123',
        name: 'Big room',
        starUid: 'm0',
        starName: 'Star',
        members: [
          for (var i = 0; i < people; i++) RoomMember('m$i', 'Person $i', i, i)
        ],
        knocks: const [],
        asks: const [],
        blocked: const {},
        play: null,
        queue: [for (var i = 0; i < queue; i++) song(90000 + i)],
        notes: const {},
      ),
    );

void main() {
  test('delete everywhere and Undo: 200 playlists of 100 songs', () async {
    SharedPreferences.setMockInitialValues({
      'nebula_playlists': jsonEncode([
        for (var p = 0; p < 200; p++)
          {
            'id': 'p$p',
            'name': 'Playlist $p',
            // Song 0..49 are in every playlist.
            'songs': [
              for (var i = 0; i < 50; i++) song(i).toMap(),
              for (var i = 0; i < 50; i++) song(1000 + p * 50 + i).toMap(),
            ]
          }
      ])
    });
    final pl = PlaylistNotifier();
    await pl.loaded;
    final w = Stopwatch()..start();
    for (var i = 0; i < 20; i++) {
      final was = await pl.removeEverywhere(id(i));
      expect(was, hasLength(200));
      await pl.restoreSong(song(i), was);
    }
    expect(pl.state.first.songs, hasLength(100));
    expect(pl.state.first.songs.first.videoId, id(0)); // back in its place
    expect(w.elapsedMilliseconds, lessThan(10000),
        reason: '20 deletes and undos took ${w.elapsedMilliseconds}ms');
  });

  test('Add to queue 1,000 times on a 5,000 song list', () {
    final base = [for (var i = 0; i < 5000; i++) song(i)];
    final w = Stopwatch()..start();
    UserQueue? q;
    for (var i = 0; i < 1000; i++) {
      q = UserQueue.add(q, song(20000 + i), current: base[0], base: base);
    }
    expect(q!.list, hasLength(6000));
    // In the order added, straight after the playing song.
    expect(q.list[1].videoId, id(20000));
    expect(q.list[1000].videoId, id(20999));
    expect(w.elapsedMilliseconds, lessThan(5000),
        reason: 'took ${w.elapsedMilliseconds}ms');
  });

  test('what plays next, asked 2,000 times with a big library', () {
    final liked = [for (var i = 0; i < 5000; i++) song(i)];
    final history = [for (var i = 0; i < 30; i++) song(i * 7)];
    final playlists = [
      for (var p = 0; p < 100; p++)
        Playlist(
            id: 'p$p',
            name: 'P$p',
            songs: [for (var i = 0; i < 100; i++) song(10000 + p * 100 + i)])
    ];
    final w = Stopwatch()..start();
    for (var i = 0; i < 2000; i++) {
      final l = contextListFor(song((i * 37) % 5000),
          playlists: playlists, liked: liked, history: history);
      expect(l, isNotEmpty);
    }
    expect(w.elapsedMilliseconds, lessThan(8000),
        reason: 'took ${w.elapsedMilliseconds}ms');
  });

  test('reading YouTube Music answers is quick', () {
    final page = jsonDecode(
            File('test/fixtures/ytmusic/artist_page.json').readAsStringSync())
        as Map<String, dynamic>;
    final search = jsonDecode(
            File('test/fixtures/ytmusic/album_search.json').readAsStringSync())
        as Map<String, dynamic>;
    final w = Stopwatch()..start();
    for (var i = 0; i < 200; i++) {
      expect(parseArtistPage('UCDxKh1gFWeYsqePvgVzmPoQ', page), isNotNull);
      expect(parseAlbumSearch(search), isNotEmpty);
    }
    expect(w.elapsedMilliseconds, lessThan(6000),
        reason: '200 of each took ${w.elapsedMilliseconds}ms');
  });

  testWidgets('a full room over a 5,000 song list builds only what shows',
      (t) async {
    final liked = [for (var i = 0; i < 5000; i++) song(i)];
    SharedPreferences.setMockInitialValues(
        {'nebula_liked': jsonEncode(liked.map((s) => s.toMap()).toList())});
    t.view.physicalSize = const Size(411, 915);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final w = Stopwatch()..start();
    await t.pumpWidget(ProviderScope(
      overrides: [
        playerProvider.overrideWith((ref) => _Player(NebulaPlayerState(
            song: liked[0],
            queue: liked,
            queueIndex: 0,
            status: NebulaPlayerStatus.playing))),
        roomProvider.overrideWith((ref) => _Room(ref, bigRoom(20))),
      ],
      child: const MaterialApp(home: UpNextScreen()),
    ));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Up next'), findsOneWidget);
    final rows = find.byType(NoorSongRow).evaluate().length;
    expect(rows, lessThan(30), reason: '$rows song rows built for 5,000');
    final circles = find.byType(RoomAvatar).evaluate().length;
    expect(circles, lessThanOrEqualTo(20));
    expect(w.elapsedMilliseconds, lessThan(15000));
  });

  testWidgets('the room zoom moves the app without rebuilding it', (t) async {
    var builds = 0;
    late _Room rooms;
    await t.pumpWidget(ProviderScope(
      overrides: [
        roomProvider.overrideWith((ref) => rooms = _Room(ref, bigRoom(1))),
      ],
      child: MaterialApp(
        builder: (context, child) => RoomZoom(child: child!),
        home: Builder(builder: (context) {
          builds++;
          return const Scaffold(body: Text('the app'));
        }),
      ),
    ));
    await t.pump();
    final before = builds;
    rooms.state = bigRoom(2); // someone joins
    await t.pump();
    for (var i = 0; i < 50; i++) {
      await t.pump(const Duration(milliseconds: 16)); // ~50 frames
    }
    expect(builds - before, 0,
        reason: 'the app rebuilt ${builds - before} times while zooming');
    final x = t
        .widget<Transform>(find.byKey(const ValueKey('room-zoom')))
        .transform
        .storage[0];
    expect(x, closeTo(1.0, 0.001)); // back to rest
  });
}
