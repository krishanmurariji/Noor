// Loopholes in the library's rules: limits that Undo could get round, a
// song ending up in two playlists, the same song twice in My History,
// playlist names that end up the same, and "Delete" missing other uploads
// of the song.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/room_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Song s(String id, String title, String artist) =>
    Song(videoId: id, title: title, artist: artist, thumbnailUrl: '');

final official = s('BddP6PYo2gs', 'Kesariya - Brahmāstra | 4K', 'Arijit Singh');
final lyric = s('aaaaaaaaaa1', 'Kesariya (Lyric Video)', 'Arijit Singh');
final other = s('aaaaaaaaaa4', 'Tum Hi Ho', 'Arijit Singh');

void main() {
  late ProviderContainer c;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    c = ProviderContainer();
    await Future.wait([
      c.read(playlistProvider.notifier).loaded,
      c.read(likedProvider.notifier).loaded,
      c.read(historyProvider.notifier).loaded,
    ]);
  });
  tearDown(() => c.dispose());

  test('Undo of a deleted playlist cannot go past the limit', () async {
    final n = c.read(playlistProvider.notifier);
    for (var i = 0; i < kMaxPlaylists; i++) {
      await n.create('P$i');
    }
    final gone = c.read(playlistProvider).first;
    await n.delete(gone.id);
    await n.create('New one'); // back at the limit
    await n.restore(gone, 0);
    expect(c.read(playlistProvider).length, lessThanOrEqualTo(kMaxPlaylists));
  });

  test('Undo of a deleted playlist does not bring back a taken name', () async {
    final n = c.read(playlistProvider.notifier);
    final a = await n.create('Road Trip');
    await n.delete(a.id);
    await n.create('road trip');
    await n.restore(a, 0);
    final names = c.read(playlistProvider).map((p) => p.name.toLowerCase());
    expect(names.toSet().length, names.length);
  });

  test('Undo of a deleted song never leaves it in two playlists', () async {
    final n = c.read(playlistProvider.notifier);
    final a = await n.create('A'), b = await n.create('B');
    await n.addSong(a.id, official);
    final was = await n.removeEverywhere(official.videoId);
    await n.addSong(b.id, official); // added somewhere else meanwhile
    await n.restoreSong(official, was);
    final holding =
        c.read(playlistProvider).where((p) => p.songs.contains(official));
    expect(holding, hasLength(1));
  });

  test('Undo of a deleted playlist never leaves a song in two playlists',
      () async {
    final n = c.read(playlistProvider.notifier);
    final a = await n.create('A'), b = await n.create('B');
    await n.addSong(a.id, official);
    final gone = c.read(playlistProvider).firstWhere((p) => p.id == a.id);
    await n.delete(a.id);
    await n.addSong(b.id, lyric); // the same song, into B
    await n.restore(gone, 0);
    final holding = c
        .read(playlistProvider)
        .where((p) => p.songs.any((x) => x.isSameSongAs(official)));
    expect(holding, hasLength(1));
  });

  test('My History lists a song once, whichever upload played', () async {
    final h = c.read(historyProvider.notifier);
    await h.add(official);
    await h.add(other);
    await h.add(lyric);
    expect(c.read(historyProvider).map((x) => x.videoId),
        [lyric.videoId, other.videoId]);
  });

  test('two long names that start the same are not both allowed', () async {
    final n = c.read(playlistProvider.notifier);
    final long = 'x' * 60;
    await n.create('${long}1');
    expect(n.nameTaken('${long}2'), isTrue,
        reason: 'both are kept as the same 60 characters');
  });

  test('a long name of emoji is cut between characters, not inside one',
      () async {
    final n = c.read(playlistProvider.notifier);
    final pl = await n.create('🎵' * 40); // 80 UTF-16 units
    expect(_whole(pl.name), isTrue, reason: pl.name);
    await c.read(roomNameProvider.notifier).set('a${'😀' * 40}');
    expect(_whole(c.read(roomNameProvider)), isTrue);
  });

  test('invisible direction tricks are taken out of names', () async {
    await c.read(roomNameProvider.notifier).set('Ali\u202Ece\u200B');
    expect(c.read(roomNameProvider), 'Alice');
    final pl =
        await c.read(playlistProvider.notifier).create('Mix\u202E\u200B');
    expect(pl.name, 'Mix');
  });

  test('a playlist past the limit is refused by the store itself', () async {
    final n = c.read(playlistProvider.notifier);
    for (var i = 0; i < kMaxPlaylists; i++) {
      await n.create('P$i');
    }
    await expectLater(
        n.create('one more'), throwsA(isA<PlaylistLimitException>()));
    expect(c.read(playlistProvider), hasLength(kMaxPlaylists));
  });
}

/// No half of an emoji left at the end (a lone surrogate shows as "�").
bool _whole(String s) => !s.runes.any((r) => r >= 0xD800 && r <= 0xDFFF);
