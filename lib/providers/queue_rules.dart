import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import 'library_provider.dart';

/// The album or singer the listener last started (Play, Shuffle or a song
/// on an album or singer page, or the play ring of an album or singer
/// pill), in the order it plays. It stays the playing songs' list until a
/// song from outside it starts.
class PlayingList {
  const PlayingList(
      {required this.id, required this.title, required this.songs});
  final String id; // an album (MPREb…), a singer (UC…) or one of these

  /// The listener's own lists, started with Play or Shuffle.
  static const history = 'history', liked = 'liked', local = 'local';

  /// Never kept as the playing list: a song knows its playlist by itself.
  static const playlist = 'playlist';

  /// One of the listener's lists together with the songs suggested in it, as
  /// it stands on the screen: a suggested song was tapped.
  static const similar = 'similar';
  bool get own => id == history || id == liked || id == local;

  /// A song that is deleted leaves it.
  bool get follows => own || id == similar;
  PlayingList without(bool Function(Song) gone) => PlayingList(
      id: id, title: title, songs: songs.where((s) => !gone(s)).toList());

  final String title;
  final List<Song> songs;
  bool has(Song song) => songs.any((s) => s.videoId == song.videoId);
}

final playingListProvider = StateProvider<PlayingList?>((ref) => null);

/// Songs the listener added with "Add to queue". Taken at the first add,
/// [list] is the whole order from then on: the list that was playing, with
/// the added songs right after the song that was playing when they were
/// added (in the order added). It lasts until a song outside it plays.
/// Nothing is saved: it is only for now.
class UserQueue {
  const UserQueue({required this.list, required this.added});
  final List<Song> list;

  /// The videoIds that were added (not part of the list before).
  final Set<String> added;

  bool has(Song song) => list.any((s) => s.videoId == song.videoId);

  /// [song] added to play after [current] (and after any songs already
  /// added behind it). [base] is [current]'s list when there is no queue
  /// yet. A song already in the list moves to its new place.
  static UserQueue add(UserQueue? q, Song song,
      {required Song current, required List<Song> base}) {
    final keep = q != null && q.has(current);
    final list = [...(keep ? q.list : base)];
    final added = <String>{...?(keep ? q.added : null)};
    if (!list.any((s) => s.videoId == current.videoId)) list.insert(0, current);
    list.removeWhere((s) => s.videoId == song.videoId);
    var at = list.indexWhere((s) => s.videoId == current.videoId) + 1;
    while (at < list.length && added.contains(list[at].videoId)) {
      at++;
    }
    list.insert(at, song);
    added.add(song.videoId);
    return UserQueue(list: list, added: added);
  }

  UserQueue without(String videoId) => UserQueue(
      list: list.where((s) => s.videoId != videoId).toList(),
      added: {...added}..remove(videoId));

  UserQueue moved(String videoId, int to) =>
      UserQueue(list: moveSongInList(list, videoId, to), added: added);
}

final userQueueProvider = StateProvider<UserQueue?>((ref) => null);

/// The list a song "belongs to": what plays next, what swiping the record
/// reaches, and what Up next shows. In priority order:
///  -. the queue ([queued], songs added with "Add to queue");
///  0. the album or singer being played ([album]), when the song is in it;
///  1. the playlist that contains it (a song lives in at most one playlist);
///  2. My Favorites (liked songs);
///  3. My Music, for a file on the phone ([onDevice]);
///  4. My History (recently played). A song that is not there yet (just
///     found by search) is put first, as playing it puts it there;
///  5. otherwise just the song itself.
/// A list of one song repeats it; it never moves on to another list.
List<Song> contextListFor(
  Song song, {
  required List<Playlist> playlists,
  required List<Song> liked,
  required List<Song> history,
  List<Song> onDevice = const [],
  PlayingList? album,
  UserQueue? queued,
}) {
  bool has(List<Song> l) => l.any((s) => s.videoId == song.videoId);
  if (queued != null && queued.has(song)) return queued.list;
  if (album != null && album.has(song)) return album.songs;
  for (final p in playlists) {
    if (has(p.songs)) return p.songs;
  }
  if (has(liked)) return liked;
  if (song.isLocal && has(onDevice)) return onDevice;
  final seen = <String>{};
  final distinct = history.where((s) => seen.add(s.videoId)).toList();
  if (has(distinct)) return distinct;
  return [song, ...distinct];
}

/// The song before ([step] = -1) or after ([step] = 1) [song] in its context
/// list, wrapping around at the ends. With nothing else in the list the same
/// song is returned (it plays again).
Song neighbourOf(
  Song song,
  int step, {
  required List<Playlist> playlists,
  required List<Song> liked,
  required List<Song> history,
  List<Song> onDevice = const [],
  PlayingList? album,
  UserQueue? queued,
}) {
  final list = contextListFor(song,
      playlists: playlists,
      liked: liked,
      history: history,
      onDevice: onDevice,
      album: album,
      queued: queued);
  final i = list.indexWhere((s) => s.videoId == song.videoId);
  if (i < 0 || list.length < 2) return song;
  final n = list.length;
  return list[((i + step) % n + n) % n];
}

/// The name of the list [contextListFor] picks: the album's, singer's or
/// playlist's name,
/// "My Favorites", or "My History" (also when the song is alone).
String contextTitleFor(
  Song song, {
  required List<Playlist> playlists,
  required List<Song> liked,
  required List<Song> history,
  List<Song> onDevice = const [],
  PlayingList? album,
  UserQueue? queued,
}) {
  bool has(List<Song> l) => l.any((s) => s.videoId == song.videoId);
  if (queued != null && queued.has(song)) return 'Queue';
  if (album != null && album.has(song)) return album.title;
  for (final p in playlists) {
    if (has(p.songs)) return p.name;
  }
  if (has(liked)) return 'My Favorites';
  if (song.isLocal && has(onDevice)) return 'My Music';
  return 'My History';
}

/// Which list [contextListFor] picks for [song], as a kind and (for a
/// playlist or album) its id, so Up next can rearrange that very list.
({String kind, String? playlistId}) contextSourceFor(
  Song song, {
  required List<Playlist> playlists,
  required List<Song> liked,
  List<Song> onDevice = const [],
  PlayingList? album,
  UserQueue? queued,
}) {
  bool has(List<Song> l) => l.any((s) => s.videoId == song.videoId);
  if (queued != null && queued.has(song)) {
    return (kind: 'queue', playlistId: null);
  }
  if (album != null && album.has(song)) {
    return (kind: 'list', playlistId: album.id);
  }
  for (final p in playlists) {
    if (has(p.songs)) return (kind: 'playlist', playlistId: p.id);
  }
  if (has(liked)) return (kind: 'liked', playlistId: null);
  if (song.isLocal && has(onDevice)) return (kind: 'music', playlistId: null);
  return (kind: 'history', playlistId: null);
}

/// The queue to play [song] in, by the rule of [contextListFor], from the
/// library as it is now. Use it wherever a song is started, so a song
/// always plays on through its own list, whichever card or search it was
/// tapped in.
final playQueueProvider = Provider<List<Song> Function(Song)>((ref) {
  final playlists = ref.watch(playlistProvider);
  final liked = ref.watch(likedSongsProvider);
  final history = ref.watch(historyProvider);
  final onDevice = ref.watch(myMusicProvider);
  final album = ref.watch(playingListProvider);
  final queued = ref.watch(userQueueProvider);
  // Liked songs as they are now: one that is liked meanwhile plays too.
  final now = album?.id == PlayingList.liked
      ? PlayingList(id: album!.id, title: album.title, songs: liked)
      : null;
  return (song) => contextListFor(song,
      playlists: playlists,
      liked: liked,
      history: history,
      onDevice: onDevice,
      album: now != null && now.has(song) ? now : album,
      queued: queued);
});
