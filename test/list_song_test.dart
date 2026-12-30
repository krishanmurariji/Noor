import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/list_song_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/queue_rules.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/noor_frame.dart' show FakePlayer;

/// The picture on a list's card: the song that plays from it, or did last.

Song s(String id, {String? art}) => Song(
    videoId: id, title: id, artist: 'x', thumbnailUrl: art ?? 'https://i/$id');

Future<ProviderContainer> start([Map<String, Object> prefs = const {}]) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({
    'nebula_liked': jsonEncode([s('a').toMap(), s('b').toMap()]),
    'nebula_playlists': jsonEncode([
      {
        'id': 'road',
        'name': 'Road',
        'songs': [s('b').toMap(), s('c').toMap()]
      }
    ]),
    ...prefs,
  });
  final c = ProviderContainer(overrides: [
    playerProvider.overrideWith((ref) => FakePlayer(const NebulaPlayerState()))
  ]);
  addTearDown(c.dispose);
  await c.read(likedProvider.notifier).loaded;
  await c.read(playlistProvider.notifier).loaded;
  await c.read(listSongsProvider.notifier).loaded;
  return c;
}

void main() {
  test('a song counts for the list it plays in, not for others that have it',
      () async {
    final c = await start();
    final n = c.read(listSongsProvider.notifier);
    await n.played(s('b'));
    expect(c.read(listSongsProvider), {'road': 'b'});
    await n.played(s('a'));
    expect(c.read(listSongsProvider), {'road': 'b', 'liked': 'a'});
    // Started with Play on Liked songs: from there.
    c.read(playingListProvider.notifier).state = PlayingList(
        id: PlayingList.liked, title: 'Liked songs', songs: [s('a'), s('b')]);
    await n.played(s('b'));
    expect(c.read(listSongsProvider), {'road': 'b', 'liked': 'b'});
    // A song of no list, an album: the lists keep theirs.
    await n.played(s('z'));
    c.read(playingListProvider.notifier).state =
        PlayingList(id: 'MPREb_1', title: 'Album', songs: [s('c')]);
    await n.played(s('c'));
    expect(c.read(listSongsProvider), {'road': 'b', 'liked': 'b'});
  });

  test('it is there again after a restart', () async {
    final c = await start();
    await c.read(listSongsProvider.notifier).played(s('c'));
    final p = await SharedPreferences.getInstance();
    final again = await start({'noor_list_songs': p.get('noor_list_songs')!});
    expect(again.read(listSongsProvider), {'road': 'c'});
  });

  test('after a restart the last song goes on in the list it came from',
      () async {
    Future<PlayingList?> again(Map<String, Object> prefs) async {
      final c = await start({
        'noor_last_played': jsonEncode(s('b').toMap()),
        ...prefs,
      });
      await c.read(playingListAgainProvider.future);
      return c.read(playingListProvider);
    }

    final c = await start();
    c.read(playingListProvider.notifier).state = PlayingList(
        id: PlayingList.liked, title: 'liked', songs: [s('a'), s('b')]);
    await c.read(listSongsProvider.notifier).played(s('b'));
    await Future<void>.delayed(Duration.zero);
    final p = await SharedPreferences.getInstance();
    expect(p.get('noor_playing_list'), 'liked');
    final list = await again({'noor_playing_list': 'liked'});
    expect([for (final s in list!.songs) s.videoId], ['a', 'b']);
    // From the playlist, broken, or no longer liked: the old rule.
    expect(await again({}), isNull);
    expect(await again({'noor_playing_list': 7}), isNull);
    expect(await again({'noor_playing_list': 'liked', 'nebula_liked': '[]'}),
        isNull);
  });

  test('broken saved data is no harm', () async {
    for (final bad in <Object>['{', '[1]', 7, '{"a":1,"road":"c"}']) {
      final c = await start({'noor_list_songs': bad});
      expect(c.read(listSongsProvider),
          '$bad'.contains('road') ? {'road': 'c'} : isEmpty);
    }
  });

  test('the picture: last played, else recently played, else the first', () {
    final list = [s('a'), s('b'), s('c')];
    expect(listPicture(list, last: 'c', history: [s('b')]), 'https://i/c');
    // It left the list.
    expect(
        listPicture(list, last: 'z', history: [s('y'), s('b')]), 'https://i/b');
    expect(listPicture(list), 'https://i/a');
    expect(listPicture([s('a', art: ''), s('b')], last: 'a'), 'https://i/b');
    expect(listPicture(const []), '');
  });
}
