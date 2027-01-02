import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';
import 'last_played_provider.dart';
import 'library_provider.dart';
import 'player_provider.dart';
import 'queue_rules.dart';

const _kListSongs = 'noor_list_songs';

/// Liked songs or History, while the last song played from there. A playlist
/// needs none: a song knows its playlist by itself.
const _kPlayingList = 'noor_playing_list';

/// The song each list of the listener played last, by its videoId: the picture
/// on the list's card. Lists are named by [PlayingList.liked],
/// [PlayingList.local] or the id of a playlist. History needs none: its first
/// song is the last one.
final listSongsProvider =
    StateNotifierProvider<ListSongsNotifier, Map<String, String>>(
        (ref) => ListSongsNotifier(ref));

class ListSongsNotifier extends StateNotifier<Map<String, String>> {
  ListSongsNotifier(this._ref) : super(const {}) {
    loaded = _load();
  }
  final Ref _ref;
  late final Future<void> loaded;

  /// More than there can be lists; the ones of deleted playlists fall out.
  static const _most = 40;

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.get(_kListSongs);
      final saved = raw is String ? jsonDecode(raw) : null;
      if (saved is! Map || !mounted) return;
      state = {
        for (final e in saved.entries)
          if (e.key is String && e.value is String)
            e.key as String: e.value as String,
        ...state, // what played while it was read
      };
    } catch (_) {/* the cards show their first song */}
  }

  Future<void> _keepList() async {
    final id = _ref.read(playingListProvider)?.id;
    final p = await SharedPreferences.getInstance();
    id == PlayingList.liked || id == PlayingList.history
        ? await p.setString(_kPlayingList, id!)
        : await p.remove(_kPlayingList);
  }

  /// [song] began to play: remembered for the list it plays in, and for no
  /// other list that has it too.
  Future<void> played(Song song) async {
    unawaited(_keepList());
    final source = contextSourceFor(song,
        playlists: _ref.read(playlistProvider),
        liked: _ref.read(likedSongsProvider),
        onDevice: _ref.read(myMusicProvider),
        album: _ref.read(playingListProvider));
    final list = switch (source.kind) {
      'playlist' || 'list' => source.playlistId,
      'liked' => PlayingList.liked,
      'music' => PlayingList.local,
      _ => null,
    };
    // An album has its own cover, a singer no card.
    final own = source.kind != 'list' ||
        list == PlayingList.liked ||
        list == PlayingList.local;
    if (list == null || !own || state[list] == song.videoId) return;
    final all = {...state}..remove(list);
    all[list] = song.videoId;
    state = {
      for (final e
          in all.entries.skip(all.length > _most ? all.length - _most : 0))
        e.key: e.value
    };
    await loaded; // or the saved ones would be written over
    if (!mounted) return;
    final text = jsonEncode(state);
    final p = await SharedPreferences.getInstance();
    await p.setString(_kListSongs, text);
  }
}

/// After a restart the last song goes on in the list it was played from, not
/// in another one that has it too. Read once, by the app.
final playingListAgainProvider = FutureProvider<void>((ref) async {
  await ref.read(libraryReadyProvider.future);
  await ref.read(lastPlayedProvider.notifier).loaded;
  final p = await SharedPreferences.getInstance();
  final id = p.get(_kPlayingList);
  final song = ref.read(lastPlayedProvider);
  // Something plays already.
  if (song == null ||
      ref.read(playerProvider).song != null ||
      ref.read(playingListProvider) != null) {
    return;
  }
  final songs = switch (id) {
    PlayingList.liked => ref.read(likedSongsProvider),
    PlayingList.history => ref.read(historyProvider),
    _ => const <Song>[],
  };
  final list = PlayingList(id: '$id', title: '$id', songs: songs);
  if (list.has(song)) ref.read(playingListProvider.notifier).state = list;
});

/// The picture for a list: of the song [last] played from it, else of the one
/// in it that was played most recently, else of its first song.
String listPicture(List<Song> songs,
    {String? last, List<Song> history = const []}) {
  Song? find(String? id) => id == null
      ? null
      : songs
          .where((s) => s.videoId == id && s.thumbnailUrl.isNotEmpty)
          .firstOrNull;
  final song = find(last) ??
      history.map((s) => find(s.videoId)).nonNulls.firstOrNull ??
      songs.where((s) => s.thumbnailUrl.isNotEmpty).firstOrNull;
  return song?.thumbnailUrl ?? '';
}
