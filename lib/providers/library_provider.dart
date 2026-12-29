import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/song.dart';
import '../services/rooms/room.dart' show cleanText;
import 'local_music_provider.dart';

/// Decodes a saved JSON list defensively: a corrupt file yields an empty list
/// (and is reported via [onCorrupt] so it can be backed up), and one bad entry
/// never costs the good ones.
List<T> decodeList<T>(
  String? raw,
  T? Function(Map<dynamic, dynamic>) parse, {
  void Function(Object error)? onCorrupt,
}) {
  if (raw == null || raw.isEmpty) return [];
  try {
    final decoded = json.decode(raw);
    if (decoded is! List) throw const FormatException('expected a list');
    final out = <T>[];
    for (final e in decoded) {
      if (e is! Map) continue;
      try {
        final v = parse(e);
        if (v != null) out.add(v);
      } catch (_) {/* skip just this entry */}
    }
    return out;
  } catch (e) {
    onCorrupt?.call(e);
    return [];
  }
}

Song? _parseSong(Map<dynamic, dynamic> m) {
  final s = Song.fromMap(m);
  return s.videoId.isEmpty ? null : s;
}

/// Keeps a copy of unreadable data instead of silently overwriting it.
Future<void> _backupCorrupt(
    SharedPreferences p, String key, String? raw) async {
  if (raw == null) return;
  await p.setString('${key}_corrupt_backup', raw);
}

const _kLiked = 'nebula_liked';
const _kPlaylists = 'nebula_playlists';
const _kHistory = 'nebula_history';

// ── Liked ──────────────────────────────────────────────────────────────────
final likedProvider =
    StateNotifierProvider<LikedNotifier, List<Song>>((ref) => LikedNotifier());

// Alias so both likedProvider and likedSongsProvider work
final likedSongsProvider = likedProvider;

final isLikedProvider = Provider.family<bool, String>(
    (ref, id) => ref.watch(likedProvider).any((s) => s.videoId == id));

/// Whether [song], or another upload of it, is in My Favorites.
final isSongLikedProvider = Provider.family<bool, Song>(
    (ref, song) => ref.watch(likedProvider).any((s) => s.isSameSongAs(song)));

/// [songs] with later copies of a song (the same video, or another upload
/// of it) left out.
List<Song> dedupeSongs(List<Song> songs) {
  final ids = <String>{}, keys = <String>{};
  final out = <Song>[];
  for (final s in songs) {
    final k = s.songKey;
    if (ids.contains(s.videoId) || (k.isNotEmpty && keys.contains(k))) continue;
    ids.add(s.videoId);
    if (k.isNotEmpty) keys.add(k);
    out.add(s);
  }
  return out;
}

Playlist _deduped(Playlist l) {
  final d = dedupeSongs(l.songs);
  return d.length == l.songs.length ? l : l.copyWith(songs: d);
}

/// [list] with the song [videoId] moved to [to] (an index in the list as it
/// is before the move, the way a dragged row reports it).
List<Song> moveSongInList(List<Song> list, String videoId, int to) {
  final from = list.indexWhere((s) => s.videoId == videoId);
  if (from < 0) return list;
  final out = [...list];
  final song = out.removeAt(from);
  out.insert(to.clamp(0, out.length), song);
  return out;
}

class LikedNotifier extends StateNotifier<List<Song>> {
  LikedNotifier() : super([]) {
    loaded = _load();
  }

  /// Completes when the saved list has been read from the device.
  late final Future<void> loaded;

  /// The saved list was there but could not be read: what is missing here was
  /// not removed by anybody.
  bool unreadable = false;

  /// What phone and account have together (signed in with Google).
  Future<void> replace(List<Song> songs) async {
    state = songs;
    await _save();
    unreadable = false;
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kLiked);
    final loaded = decodeList<Song>(raw, _parseSong, onCorrupt: (_) {
      unreadable = true;
      _backupCorrupt(p, _kLiked, raw);
    });
    if (!mounted) return;
    // Merge: keep anything the user liked while this was still loading.
    // Merge: keep anything the user liked while this was still loading
    // (and clear out copies of one song saved by earlier versions).
    state = dedupeSongs([...state, ...loaded]);
  }

  /// Moves a song within My Favorites (Up next: hold and drag).
  Future<void> move(String videoId, int to) async {
    state = moveSongInList(state, videoId, to);
    await _save();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _kLiked, json.encode(state.map((s) => s.toMap()).toList()));
  }

  /// Likes [song], or unlikes it if it (or another upload of it) is
  /// already liked.
  Future<void> toggle(Song song) async {
    state = state.any((s) => s.isSameSongAs(song))
        ? state.where((s) => !s.isSameSongAs(song)).toList()
        : [song, ...state];
    await _save();
  }

  Future<void> remove(String videoId) async {
    if (!state.any((s) => s.videoId == videoId)) return;
    state = state.where((s) => s.videoId != videoId).toList();
    await _save();
  }

  /// Puts a removed song back where it was (Undo).
  Future<void> restore(Song song, int index) async {
    if (state.any((s) => s.isSameSongAs(song))) return;
    state = [...state]..insert(index.clamp(0, state.length), song);
    await _save();
  }

  Future<void> reorder(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= state.length) return;
    final list = [...state];
    final item = list.removeAt(oldIndex);
    list.insert(newIndex.clamp(0, list.length), item);
    state = list;
    await _save();
  }
}

// ── Playlists ──────────────────────────────────────────────────────────────
class Playlist {
  final String id, name;
  final List<Song> songs;
  const Playlist({required this.id, required this.name, this.songs = const []});

  Playlist copyWith({String? name, List<Song>? songs}) =>
      Playlist(id: id, name: name ?? this.name, songs: songs ?? this.songs);

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'songs': songs.map((s) => s.toMap()).toList(),
      };

  factory Playlist.fromMap(Map<dynamic, dynamic> m) => Playlist(
        id: m['id'] is String ? m['id'] as String : '',
        name: m['name'] is String ? m['name'] as String : 'Untitled',
        songs: m['songs'] is List
            ? (m['songs'] as List)
                .whereType<Map>()
                .map(Song.fromMap)
                .where((s) => s.videoId.isNotEmpty)
                .toList()
            : const [],
      );
}

/// At most this many playlists (the add-to-playlist radial menu holds 10).
const int kMaxPlaylists = 10;

/// Thrown by [PlaylistNotifier.create] when there are already
/// [kMaxPlaylists] playlists.
class PlaylistLimitException implements Exception {
  const PlaylistLimitException();
  @override
  String toString() => 'You can have up to $kMaxPlaylists playlists.';
}

final playlistProvider =
    StateNotifierProvider<PlaylistNotifier, List<Playlist>>(
        (ref) => PlaylistNotifier());

class PlaylistNotifier extends StateNotifier<List<Playlist>> {
  PlaylistNotifier() : super([]) {
    loaded = _load().whenComplete(() => isLoaded = true);
  }

  late final Future<void> loaded;

  /// True once the saved playlists have been read.
  bool isLoaded = false;

  /// The saved list was there but could not be read: what is missing here was
  /// not removed by anybody.
  bool unreadable = false;

  /// What phone and account have together (signed in with Google).
  Future<void> replace(List<Playlist> playlists) async {
    state = playlists;
    await _save();
    unreadable = false;
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kPlaylists);
    final loaded = decodeList<Playlist>(
        raw, (m) => Playlist.fromMap(m).id.isEmpty ? null : Playlist.fromMap(m),
        onCorrupt: (_) {
      unreadable = true;
      _backupCorrupt(p, _kPlaylists, raw);
    });
    if (!mounted) return;
    state = [
      for (final l in [
        ...state,
        ...loaded.where((l) => !state.any((s) => s.id == l.id))
      ])
        // Copies of one song saved by earlier versions: keep the first.
        _deduped(l)
    ];
  }

  /// Moves a song within a playlist (Up next: hold and drag).
  Future<void> moveSong(String playlistId, String videoId, int to) async {
    state = [
      for (final p in state)
        p.id == playlistId
            ? p.copyWith(songs: moveSongInList(p.songs, videoId, to))
            : p
    ];
    await _save();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _kPlaylists, json.encode(state.map((pl) => pl.toMap()).toList()));
  }

  bool get isFull => state.length >= kMaxPlaylists;

  /// A name as it is kept: trimmed, at most 60 characters.
  /// Invisible control and direction characters are taken out, and a long
  /// name is cut between letters (never inside an emoji).
  static String keptName(String name) {
    final t = cleanText(name, 60);
    return t.isEmpty ? 'New Playlist' : t;
  }

  /// True when a playlist already has this name, as it would be kept
  /// (ignoring case and spaces at the ends).
  bool nameTaken(String name) {
    final n = keptName(name).toLowerCase();
    return state.any((p) => p.name.trim().toLowerCase() == n);
  }

  Future<Playlist> create(String name) async {
    if (isFull) throw const PlaylistLimitException();
    // Some clocks tick slowly: two playlists made in the same tick would share
    // an id, and a song put into one would show up in both.
    var id = DateTime.now().microsecondsSinceEpoch;
    while (state.any((p) => p.id == '$id')) {
      id++;
    }
    final pl = Playlist(id: '$id', name: keptName(name));
    state = [...state, pl];
    await _save();
    return pl;
  }

  /// A new playlist with [song] in it. Playlists without songs show nowhere,
  /// so one of them must not keep its name or its place from a new one.
  Future<Playlist> createWith(String name, Song song) async {
    final kept = keptName(name).toLowerCase();
    final filled = state.where((p) => p.songs.isNotEmpty).toList();
    if (isFull) {
      if (filled.length < state.length) state = filled;
    } else {
      state = [
        for (final p in state)
          if (p.songs.isNotEmpty || p.name.trim().toLowerCase() != kept) p
      ];
    }
    final made = await create(name);
    await addSong(made.id, song);
    return state.firstWhere((p) => p.id == made.id, orElse: () => made);
  }

  Future<void> delete(String id) async {
    state = state.where((p) => p.id != id).toList();
    await _save();
  }

  /// Puts a deleted playlist back where it was (Undo). The library's rules
  /// hold as they are now: not past [kMaxPlaylists] (false: not put back),
  /// a name taken meanwhile gets a number, and songs that went into
  /// another playlist meanwhile stay there.
  Future<bool> restore(Playlist playlist, int index) async {
    if (state.any((p) => p.id == playlist.id)) return true;
    if (isFull) return false;
    var name = playlist.name;
    for (var n = 2; nameTaken(name); n++) {
      name = keptName('${cleanText(playlist.name, 54)} ($n)');
    }
    final songs = playlist.songs
        .where((x) => !state.any((p) => p.songs.any((y) => y.isSameSongAs(x))))
        .toList();
    final back = Playlist(id: playlist.id, name: name, songs: songs);
    state = [...state]..insert(index.clamp(0, state.length), back);
    await _save();
    return true;
  }

  /// Adds [song] to a playlist. A song lives in at most one playlist, so it
  /// is taken out of any other playlist first. A playlist holds a song once:
  /// another upload of a song already there (same title and singer) is not
  /// added again. Returns false when it was already there.
  Future<bool> addSong(String playlistId, Song song) async {
    var added = false;
    state = state.map((p) {
      if (p.id != playlistId) {
        return p.songs.any((s) => s.isSameSongAs(song))
            ? p.copyWith(
                songs: p.songs.where((s) => !s.isSameSongAs(song)).toList())
            : p;
      }
      if (p.songs.any((s) => s.isSameSongAs(song))) return p;
      added = true;
      return p.copyWith(songs: [...p.songs, song]);
    }).toList();
    await _save();
    return added;
  }

  /// Takes [videoId] out of every playlist; returns where it was (playlist
  /// id → index) so Undo can put it back.
  Future<Map<String, int>> removeEverywhere(String videoId) async {
    final was = <String, int>{};
    state = state.map((p) {
      final i = p.songs.indexWhere((s) => s.videoId == videoId);
      if (i < 0) return p;
      was[p.id] = i;
      return p.copyWith(
          songs: p.songs.where((s) => s.videoId != videoId).toList());
    }).toList();
    if (was.isNotEmpty) await _save();
    return was;
  }

  /// Puts [song] back into the playlists it was taken out of (Undo), unless
  /// it has gone into a playlist meanwhile (a song lives in one playlist).
  Future<void> restoreSong(Song song, Map<String, int> was) async {
    if (state.any((p) => p.songs.any((s) => s.isSameSongAs(song)))) return;
    state = state.map((p) {
      final i = was[p.id];
      if (i == null || p.songs.any((s) => s.isSameSongAs(song))) return p;
      return p.copyWith(
          songs: [...p.songs]..insert(i.clamp(0, p.songs.length), song));
    }).toList();
    await _save();
  }

  Future<void> removeSong(String playlistId, String videoId) async {
    state = state.map((p) {
      if (p.id != playlistId) return p;
      return p.copyWith(
          songs: p.songs.where((s) => s.videoId != videoId).toList());
    }).toList();
    await _save();
  }

  Future<void> reorderSong(
      String playlistId, int oldIndex, int newIndex) async {
    state = state.map((p) {
      if (p.id != playlistId) return p;
      if (oldIndex < 0 || oldIndex >= p.songs.length) return p;
      final newSongs = [...p.songs];
      final item = newSongs.removeAt(oldIndex);
      newSongs.insert(newIndex.clamp(0, newSongs.length), item);
      return p.copyWith(songs: newSongs);
    }).toList();
    await _save();
  }

  bool contains(String playlistId, String videoId) => state
      .where((p) => p.id == playlistId)
      .any((p) => p.songs.any((s) => s.videoId == videoId));

  /// Whether the playlist has [song] or another upload of it.
  bool hasSong(String playlistId, Song song) => state
      .where((p) => p.id == playlistId)
      .any((p) => p.songs.any((s) => s.isSameSongAs(song)));
}

// ── History ────────────────────────────────────────────────────────────────
final historyProvider = StateNotifierProvider<HistoryNotifier, List<Song>>(
    (ref) => HistoryNotifier());

class HistoryNotifier extends StateNotifier<List<Song>> {
  HistoryNotifier() : super([]) {
    loaded = _load();
  }

  late final Future<void> loaded;

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kHistory);
    final loaded = decodeList<Song>(raw, _parseSong,
        onCorrupt: (_) => _backupCorrupt(p, _kHistory, raw));
    if (!mounted) return;
    state = dedupeSongs([...state, ...loaded]).take(30).toList();
  }

  /// Moves a song within My History (Up next: hold and drag).
  Future<void> move(String videoId, int to) async {
    state = moveSongInList(state, videoId, to);
    await _save();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _kHistory, json.encode(state.map((s) => s.toMap()).toList()));
  }

  /// [song] first; any earlier play of it (this upload or another) goes.
  Future<void> add(Song song) async {
    state =
        [song, ...state.where((s) => !s.isSameSongAs(song))].take(30).toList();
    await _save();
  }

  Future<void> clear() async {
    state = [];
    final p = await SharedPreferences.getInstance();
    await p.remove(_kHistory);
  }

  /// Removes one song from the history.
  Future<void> remove(String videoId) async {
    state = state.where((s) => s.videoId != videoId).toList();
    await _save();
  }

  /// Puts a removed song back where it was (Undo).
  Future<void> restore(Song song, int index) async {
    if (state.any((s) => s.isSameSongAs(song))) return;
    state = ([...state]..insert(index.clamp(0, state.length), song))
        .take(30)
        .toList();
    await _save();
  }
}

/// True once liked songs, playlists and history have been read from the
/// device. Until then Home must not claim "nothing here yet".
final libraryReadyProvider = FutureProvider<bool>((ref) async {
  await Future.wait([
    ref.read(likedProvider.notifier).loaded,
    ref.read(playlistProvider.notifier).loaded,
    ref.read(historyProvider.notifier).loaded,
  ]);
  return true;
});

/// Answers "is this song saved on the device?". Replaced in main.dart by the
/// audio handler's disk cache; the default says no (tests, start-up).
final isOnDeviceProvider =
    Provider<bool Function(String videoId)>((ref) => (_) => false);

/// My Music: the music files on the phone (read from Android's media
/// library once access is given).
final myMusicProvider = Provider<List<Song>>((ref) {
  // Only the phone's own music (files Android's media library knows).
  // Songs Noor saved while playing stay in History, Favorites and
  // playlists; they are not "phone music" and are not repeated here.
  final seen = <String>{};
  return [
    for (final s in ref.watch(localMusicProvider).songs)
      if (seen.add(s.videoId)) s,
  ];
});
