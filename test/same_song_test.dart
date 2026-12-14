// A song goes into a playlist, or My Favorites, once — also when it comes
// from another YouTube upload of the same song (official video, lyric
// video, a film version).
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Song s(String id, String title, String artist) =>
    Song(videoId: id, title: title, artist: artist, thumbnailUrl: '');

final official = s(
    'BddP6PYo2gs',
    'Kesariya - Brahmāstra | Ranbir Kapoor, Alia Bhatt | Pritam | 4K',
    'Arijit Singh');
final lyric =
    s('aaaaaaaaaa1', 'Kesariya (Lyric Video)', 'Arijit Singh, Pritam');
final plain = s('aaaaaaaaaa2', 'KESARIYA', 'Arijit Singh - Topic');
final otherSinger = s('aaaaaaaaaa3', 'Kesariya', 'Some Cover Artist');
final otherSong = s('aaaaaaaaaa4', 'Tum Hi Ho', 'Arijit Singh');

void main() {
  group('the same song', () {
    test('other uploads of one song are the same song', () {
      expect(official.isSameSongAs(lyric), isTrue);
      expect(official.isSameSongAs(plain), isTrue);
      expect(lyric.isSameSongAs(plain), isTrue);
    });

    test('another singer, or another title, is another song', () {
      expect(official.isSameSongAs(otherSinger), isFalse);
      expect(official.isSameSongAs(otherSong), isFalse);
    });

    test('with no title or singer to go on, only the same video counts', () {
      final a = s('bbbbbbbbbb1', '', 'Arijit Singh');
      final b = s('bbbbbbbbbb2', '', 'Arijit Singh');
      expect(a.isSameSongAs(b), isFalse);
      expect(a.isSameSongAs(a), isTrue);
    });

    test('titles in Hindi script are compared too', () {
      expect(
          s('c1', 'केसरिया | Official', 'अरिजीत सिंह')
              .isSameSongAs(s('c2', 'केसरिया (Lyrics)', 'अरिजीत सिंह')),
          isTrue);
    });
  });

  group('a playlist holds a song once', () {
    late ProviderContainer c;
    late PlaylistNotifier n;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      c = ProviderContainer();
      n = c.read(playlistProvider.notifier);
      await n.loaded;
    });
    tearDown(() => c.dispose());

    test('the same video twice', () async {
      final pl = await n.create('Road Trip');
      expect(await n.addSong(pl.id, official), isTrue);
      expect(await n.addSong(pl.id, official), isFalse);
      expect(c.read(playlistProvider).single.songs, hasLength(1));
    });

    test('another upload of a song already there', () async {
      final pl = await n.create('Road Trip');
      await n.addSong(pl.id, official);
      expect(await n.addSong(pl.id, lyric), isFalse);
      expect(await n.addSong(pl.id, plain), isFalse);
      expect(await n.addSong(pl.id, otherSong), isTrue);
      expect(c.read(playlistProvider).single.songs.map((x) => x.videoId),
          [official.videoId, otherSong.videoId]);
      expect(n.hasSong(pl.id, lyric), isTrue);
    });

    test('moving to another playlist takes every upload of it along', () async {
      final a = await n.create('A'), b = await n.create('B');
      await n.addSong(a.id, official);
      await n.addSong(b.id, lyric);
      final lists = c.read(playlistProvider);
      expect(lists.firstWhere((p) => p.id == a.id).songs, isEmpty);
      expect(lists.firstWhere((p) => p.id == b.id).songs.single.videoId,
          lyric.videoId);
    });
  });

  test('copies saved by earlier versions are cleared on loading', () async {
    SharedPreferences.setMockInitialValues({
      'nebula_playlists': jsonEncode([
        {
          'id': 'p1',
          'name': 'Old',
          'songs': [
            official.toMap(),
            official.toMap(),
            lyric.toMap(),
            otherSong.toMap()
          ],
        }
      ]),
      'nebula_liked':
          jsonEncode([official.toMap(), plain.toMap(), otherSong.toMap()]),
    });
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(playlistProvider.notifier).loaded;
    await c.read(likedProvider.notifier).loaded;
    expect(c.read(playlistProvider).single.songs.map((x) => x.videoId),
        [official.videoId, otherSong.videoId]);
    expect(c.read(likedProvider).map((x) => x.videoId),
        [official.videoId, otherSong.videoId]);
  });

  group('My Favorites holds a song once', () {
    late ProviderContainer c;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      c = ProviderContainer();
      await c.read(likedProvider.notifier).loaded;
    });
    tearDown(() => c.dispose());

    test('another upload of a liked song shows as liked', () async {
      await c.read(likedProvider.notifier).toggle(official);
      expect(c.read(isSongLikedProvider(lyric)), isTrue);
      expect(c.read(isSongLikedProvider(otherSong)), isFalse);
    });

    test('liking it from another upload unlikes it, never a second copy',
        () async {
      final liked = c.read(likedProvider.notifier);
      await liked.toggle(official);
      await liked.toggle(lyric);
      expect(c.read(likedProvider), isEmpty);
      await liked.toggle(lyric);
      await liked.toggle(otherSong);
      expect(c.read(likedProvider), hasLength(2));
    });

    test('Undo does not bring back a second copy', () async {
      final liked = c.read(likedProvider.notifier);
      await liked.toggle(official);
      await liked.restore(lyric, 0);
      expect(c.read(likedProvider), hasLength(1));
    });
  });
}
