// Performance with a big library: thousands of favourites, hundreds of
// playlists, long search results. Limits are generous (CI machines are
// slow); they catch something going quadratic, not small slowdowns.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/screens/home_screen.dart';
import 'package:noor/services/search_ranking.dart';
import 'package:noor/theme/noor_song_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

String id(int i) => 'v${i.toString().padLeft(10, '0')}';
Song song(int i) => Song(
    videoId: id(i),
    title: 'Song number $i with a fairly long title',
    artist: 'Artist ${i % 97}',
    thumbnailUrl: 'https://i.ytimg.com/vi/${id(i)}/hqdefault.jpg');
String encoded(int n) =>
    jsonEncode([for (var i = 0; i < n; i++) song(i).toMap()]);

int ms(void Function() f) {
  final w = Stopwatch()..start();
  f();
  return w.elapsedMilliseconds;
}

class _Player extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  _Player() : super(const NebulaPlayerState());
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

void main() {
  test('reading 10,000 saved favourites', () {
    final raw = encoded(10000);
    late List<Song> out;
    final took = ms(() => out = decodeList<Song>(raw, (m) => Song.fromMap(m)));
    expect(out, hasLength(10000));
    expect(took, lessThan(1500), reason: 'took ${took}ms');
  });

  test('liking and unliking with 5,000 favourites stays quick', () async {
    SharedPreferences.setMockInitialValues({'nebula_liked': encoded(5000)});
    final liked = LikedNotifier();
    await liked.loaded;
    expect(liked.state, hasLength(5000));
    final w = Stopwatch()..start();
    for (var i = 0; i < 50; i++) {
      await liked.toggle(song(100000 + i)); // like
      await liked.toggle(song(100000 + i)); // and unlike
    }
    expect(liked.state, hasLength(5000));
    expect(w.elapsedMilliseconds, lessThan(8000),
        reason: '100 changes took ${w.elapsedMilliseconds}ms');
    liked.dispose();
  });

  test('moving a song in a 5,000 song list', () {
    final list = [for (var i = 0; i < 5000; i++) song(i)];
    late List<Song> out;
    final took = ms(() {
      for (var i = 0; i < 200; i++) {
        out = moveSongInList(list, id(4999 - i), i);
      }
    });
    expect(out[199].videoId, id(4800));
    expect(took, lessThan(2000), reason: 'took ${took}ms');
  });

  test('200 playlists of 100 songs load', () async {
    SharedPreferences.setMockInitialValues({
      'nebula_playlists': jsonEncode([
        for (var p = 0; p < 200; p++)
          {
            'id': 'p$p',
            'name': 'Playlist $p',
            'songs': [for (var i = 0; i < 100; i++) song(p * 100 + i).toMap()]
          }
      ])
    });
    final w = Stopwatch()..start();
    final c = ProviderContainer();
    c.read(playlistProvider);
    await c.read(libraryReadyProvider.future);
    expect(c.read(playlistProvider), hasLength(200));
    expect(c.read(playlistProvider).last.songs, hasLength(100));
    expect(w.elapsedMilliseconds, lessThan(4000));
    c.dispose();
  });

  test('ranking 1,000 search results', () {
    final items = [
      for (var i = 0; i < 1000; i++)
        SearchCandidate(
            videoId: id(i),
            title: 'Artist ${i % 50} - Song $i (Official Video) lyrics',
            author: i % 3 == 0 ? 'Artist ${i % 50} - Topic' : 'Channel $i',
            views: i * 1000,
            duration: Duration(seconds: 120 + i % 300))
    ];
    late List<RankedCandidate> out;
    final took = ms(() => out = rankCandidates('artist 7 song 7', items));
    expect(out, hasLength(1000));
    expect(took, lessThan(2000), reason: 'took ${took}ms');
  });

  test('a huge title or a huge query does not hang', () {
    final s = Song.fromMap(
        {'videoId': id(1), 'title': 'x' * 1000000, 'artist': 'y' * 1000000});
    expect(s.title.runes.length, lessThanOrEqualTo(200));
    final took = ms(() => rankCandidates('a' * 100000, [
          SearchCandidate(videoId: id(1), title: 'b' * 100000, author: 'c')
        ]));
    expect(took, lessThan(2000));
  });

  testWidgets('Home with 5,000 favourites builds only what is on screen',
      (t) async {
    SharedPreferences.setMockInitialValues({'nebula_liked': encoded(5000)});
    t.view.physicalSize = const Size(411, 915);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [playerProvider.overrideWith((ref) => _Player())],
      child: const MaterialApp(home: HomeScreen()),
    ));
    for (var i = 0; i < 15; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final built = find.byType(NoorSongCard).evaluate().length;
    expect(built, greaterThan(0), reason: 'favourites should be showing');
    expect(built, lessThan(40), reason: 'built $built of 5000 cards');

    // Fling to the bottom: still smooth (only visible cards ever exist).
    for (var i = 0; i < 10; i++) {
      await t.fling(find.byType(Scrollable).last, const Offset(0, -3000), 8000);
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(NoorSongCard).evaluate().length, lessThan(40));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
