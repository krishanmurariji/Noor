// The safety net for the new design: a library exactly as today's Noor saves
// it has to open in every later version, with nothing missing. The texts below
// are what is on people's phones. Never change them to make a test pass: a
// failure here means an update would lose somebody's songs.
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/last_played_provider.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kesariya =
    '{"videoId":"BddP6PYo2gs","title":"Kesariya - Brahmāstra | 4K","artist":"Arijit Singh","thumbnailUrl":"https://i.ytimg.com/vi/BddP6PYo2gs/hqdefault.jpg","isOfficial":true}';
const _satranga =
    '{"videoId":"HrnrqYxYrbk","title":"Satranga","artist":"Arijit Singh, Shreyas Puranik","thumbnailUrl":"https://i.ytimg.com/vi/HrnrqYxYrbk/hqdefault.jpg","isOfficial":false}';
const _onThePhone =
    '{"videoId":"local_42","title":"घर की याद","artist":"Papa","thumbnailUrl":"","isOfficial":false,"localUri":"content://media/external/audio/media/42"}';
const _softly =
    '{"videoId":"aaaaaaaaaa1","title":"Softly","artist":"Karan Aujla","thumbnailUrl":"https://i.ytimg.com/vi/aaaaaaaaaa1/hqdefault.jpg","isOfficial":false}';

const _saved = <String, String>{
  'nebula_liked': '[$_kesariya,$_onThePhone]',
  'nebula_playlists':
      '[{"id":"1766000000000001","name":"Road Trip 🎵","songs":[$_satranga,$_softly]},'
          '{"id":"1766000000000002","name":"Empty one","songs":[]}]',
  'nebula_history': '[$_softly,$_kesariya,$_onThePhone]',
  'noor_last_played': _softly,
  'noor_saved_albums':
      '[{"id":"MPREb_abcdEFGH123","title":"Making Memories","kind":"Album","year":"2023","cover":"https://lh3.googleusercontent.com/cover=w544-h544","artist":"Karan Aujla"}]',
  'noor_saved_singers':
      '[{"id":"UCabcdefghijklmnopqrstuv","name":"Arijit Singh","photo":"https://lh3.googleusercontent.com/photo=w544-h544"}]',
};

void main() {
  late ProviderContainer c;

  setUp(() async {
    SharedPreferences.setMockInitialValues(_saved);
    c = ProviderContainer();
    await Future.wait([
      c.read(likedProvider.notifier).loaded,
      c.read(playlistProvider.notifier).loaded,
      c.read(historyProvider.notifier).loaded,
      c.read(lastPlayedProvider.notifier).loaded,
      c.read(savedAlbumsProvider.notifier).loaded,
      c.read(savedSingersProvider.notifier).loaded,
    ]);
  });
  tearDown(() => c.dispose());

  List<Object?> songs(List<Song> l) => l.map((s) => s.toMap()).toList();

  test('liked songs, playlists, history and the last song are all there', () {
    expect(songs(c.read(likedProvider)), jsonDecode(_saved['nebula_liked']!));
    expect(c.read(playlistProvider).map((p) => p.toMap()).toList(),
        jsonDecode(_saved['nebula_playlists']!));
    expect(
        songs(c.read(historyProvider)), jsonDecode(_saved['nebula_history']!));
    expect(c.read(lastPlayedProvider)?.toMap(), jsonDecode(_softly));
  });

  test('a song file on the phone is still a file on the phone', () {
    expect(c.read(likedProvider).last.isLocal, isTrue);
  });

  test('saved albums and singers are all there', () {
    expect(c.read(savedAlbumsProvider).map((a) => a.toMap()).toList(),
        jsonDecode(_saved['noor_saved_albums']!));
    expect(c.read(savedSingersProvider).map((a) => a.toMap()).toList(),
        jsonDecode(_saved['noor_saved_singers']!));
  });

  test('changes are saved under the same names in the same format', () async {
    final extra = Song.fromMap(jsonDecode(
            '{"videoId":"bbbbbbbbbb2","title":"Excuses","artist":"AP Dhillon","thumbnailUrl":"","isOfficial":false}')
        as Map);
    await c.read(likedProvider.notifier).toggle(extra);
    await c.read(playlistProvider.notifier).addSong('1766000000000002', extra);
    await c.read(historyProvider.notifier).add(extra);
    await c.read(lastPlayedProvider.notifier).set(extra);
    await c
        .read(savedAlbumsProvider.notifier)
        .toggle(const AlbumRef(id: 'MPREb_zzzzZZZZ999', title: 'Hidden Gems'));
    await c
        .read(savedSingersProvider.notifier)
        .toggle(const ArtistRef(id: 'UCzzzzzzzzzzzzzzzzzzzzzz', name: 'AP'));

    final p = await SharedPreferences.getInstance();
    expect(p.getKeys(), _saved.keys.toSet(), reason: 'no name was changed');
    Object? now(String key) => jsonDecode(p.getString(key)!);
    Object? before(String key) => jsonDecode(_saved[key]!);
    final x = extra.toMap();

    expect(now('nebula_liked'), [x, ...before('nebula_liked') as List]);
    expect(now('nebula_history'), [x, ...before('nebula_history') as List]);
    expect(now('noor_last_played'), x);
    final lists = before('nebula_playlists') as List;
    expect(now('nebula_playlists'), [
      lists[0],
      {
        ...lists[1] as Map,
        'songs': [x]
      },
    ]);
    // The new one goes first; the old one is written back unchanged.
    expect((now('noor_saved_albums') as List).skip(1),
        before('noor_saved_albums'));
    expect((now('noor_saved_singers') as List).skip(1),
        before('noor_saved_singers'));
  });

  test('one damaged entry never costs the others', () async {
    SharedPreferences.setMockInitialValues({
      ..._saved,
      'nebula_liked': '[$_kesariya,17,{"title":"no id"},$_onThePhone]',
    });
    final d = ProviderContainer();
    addTearDown(d.dispose);
    d.read(likedProvider);
    await d.read(likedProvider.notifier).loaded;
    expect(songs(d.read(likedProvider)), jsonDecode(_saved['nebula_liked']!));
  });
}
