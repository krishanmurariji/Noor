import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';
import '../services/song_details.dart';
import '../services/ytmusic_service.dart';
import 'library_provider.dart' show decodeList;
import 'search_provider.dart' show sanitizeQuery;

final ytMusicProvider = Provider<YtMusicService>((ref) {
  final s = YtMusicService();
  ref.onDispose(s.close);
  return s;
});

/// A singer's page. Kept for a while after leaving it, so going back and
/// forth between the singer and an album does not ask again.
final singerPageProvider =
    FutureProvider.autoDispose.family<ArtistPage, String>((ref, id) async {
  final page = await ref.read(ytMusicProvider).artist(id);
  ref.keepAlive();
  return page;
});

final albumPageProvider =
    FutureProvider.autoDispose.family<AlbumPage, AlbumRef>((ref, album) async {
  final page = await ref.read(ytMusicProvider).album(album);
  ref.keepAlive();
  return page;
});

/// The singer a search clearly names ("arijit" → Arijit Singh), or null.
/// YouTube Music lists the official artist first; fan channels with the
/// same name come after it and are never picked.
final singerForQueryProvider =
    FutureProvider.autoDispose.family<ArtistRef?, String>((ref, raw) async {
  final q = sanitizeQuery(raw);
  if (q.length < 3) return null;
  try {
    final list = await ref.read(ytMusicProvider).searchArtists(q);
    // Remembered either way (a clear "no singer" too), so searching it
    // again shows the results at once. Errors are not remembered.
    ref.keepAlive();
    if (list.isEmpty || !clearlyNames(q, list.first.name)) return null;
    return list.first;
  } catch (_) {
    return null; // no card is fine: the songs still show
  }
});

/// Finds a singer by name (the player's artist line), or null.
Future<ArtistRef?> findSinger(YtMusicService s, String name) async {
  final clean = sanitizeQuery(name
      .replaceAll(RegExp(r'\s*-\s*topic$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*vevo$', caseSensitive: false), ''));
  // "A, B & C": the first singer.
  final first = clean
      .split(RegExp(r',| & | x | feat\.? ', caseSensitive: false))
      .first
      .trim();
  if (first.isEmpty) return null;
  final list = await s.searchArtists(first);
  String norm(String v) =>
      v.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
  for (final a in list.take(3)) {
    if (norm(a.name) == norm(first)) return a;
  }
  if (list.isEmpty) return null;
  final best = list.first;
  if (clearlyNames(first, best.name)) return best;
  // Some go by a shorter name there: Diljit Dosanjh is "Diljit". Only what
  // their page says of them tells them from somebody else.
  final words = norm(first).split(' ');
  if (!norm(best.name)
      .split(' ')
      .any((w) => w.length > 2 && words.contains(w))) {
    return null;
  }
  return norm((await s.artist(best.id)).bio).contains(norm(first))
      ? best
      : null;
}

/// A singer's page by name; null when YouTube Music has none of that name.
final singerByNameProvider =
    FutureProvider.autoDispose.family<ArtistRef?, String>((ref, name) async {
  final a = await findSinger(ref.read(ytMusicProvider), name);
  ref.keepAlive();
  return a;
});

/// "A, B & C feat. D" → ["A", "B", "C", "D"] (trimmed, no repeats, names
/// of a sensible length), at most [max].
List<String> splitNames(Iterable<String> lines, {int max = 4}) {
  final seen = <String>{};
  final out = <String>[];
  for (final line in lines) {
    for (var n in line.split(RegExp(
        r',|&|\band\b|\s[xX]\s|\bfeat\.?|\bft\.?|/|\|',
        caseSensitive: false))) {
      n = n
          .replaceAll(
              RegExp(r'[\u0000-\u001F\u007F\u200B-\u200F\u202A-\u202E'
                  r'\u2066-\u2069\uFEFF]'),
              '')
          .replaceAll(RegExp(r'[()\[\]"<>]'), '')
          .trim();
      if (n.length < 2 || n.length > 40) continue;
      if (seen.add(n.toLowerCase())) out.add(n);
      if (out.length == max) return out;
    }
  }
  return out;
}

/// The singers a song names, at most [max], in the order given: the
/// "Singer:" line of its description, YouTube's music tag, and an
/// artist's own "… - Topic" channel. "A, B & C" is three singers.
List<String> singerNamesFor(Song song, SongDetails? d, {int max = 4}) =>
    splitNames([
      if (d != null) ...[
        if (SongDetails.parseCredits(d.description)['Singer'] case final v?) v,
        if ((d.artistName ?? '').trim().isNotEmpty) d.artistName!,
      ],
      for (final c in [d?.channel ?? '', song.artist])
        if (RegExp(r'\s-\s*topic$', caseSensitive: false).hasMatch(c))
          c.replaceAll(RegExp(r'\s*-\s*topic$', caseSensitive: false), ''),
    ], max: max);

/// Who wrote the words, from the "Lyrics:" line (at most two).
List<String> lyricistNamesFor(SongDetails? d) => splitNames([
      if (d != null)
        if (SongDetails.parseCredits(d.description)['Lyrics'] case final v?) v,
    ], max: 2);

/// The singers' pages for [names] (joined with "\n"), as far as YouTube
/// Music clearly has them; the rest are left out. Never fails: no singers
/// is fine, the song's details still show.
final singersNamedProvider = FutureProvider.autoDispose
    .family<List<ArtistRef>, String>((ref, names) async {
  final s = ref.read(ytMusicProvider);
  final found = await Future.wait([
    for (final n in names.split('\n'))
      if (n.trim().isNotEmpty)
        findSinger(s, n).then<ArtistRef?>((a) => a, onError: (_) => null),
  ]);
  final seen = <String>{};
  final out = [
    for (final a in found)
      if (a != null && seen.add(a.id)) a
  ];
  ref.keepAlive();
  return out;
});

/// The album a song names ("Album:" line or YouTube's music tag), or null.
String? albumNameFor(SongDetails? d) {
  if (d == null) return null;
  final v = SongDetails.parseCredits(d.description)['Album'] ??
      (d.albumName ?? '').trim();
  return v.isEmpty || v.length > 80 ? null : v;
}

String _plain(String v) =>
    v.toLowerCase().replaceAll(RegExp(r'[^a-z0-9ऀ-ॿ]+'), '');

/// The album called [key]'s first line, by one of the singers on the next
/// line ("A|B"), as YouTube Music has it; null unless the title matches
/// exactly (a near match is usually a cover or another song).
final albumNamedProvider =
    FutureProvider.autoDispose.family<AlbumRef?, String>((ref, key) async {
  final lines = key.split('\n');
  final name = lines.first.trim();
  final by = lines.length > 1
      ? lines[1].split('|').map(_plain).where((n) => n.isNotEmpty).toList()
      : const <String>[];
  if (name.isEmpty) return null;
  try {
    final list = await ref.read(ytMusicProvider).searchAlbums(sanitizeQuery(
        [name, if (lines.length > 1) lines[1].split('|').first].join(' ')));
    final want = _plain(name);
    for (final a in list.take(8)) {
      if (_plain(a.title) != want) continue;
      final artist = _plain(a.artist);
      if (by.isNotEmpty && !by.any(artist.contains)) continue;
      ref.keepAlive();
      return a;
    }
    ref.keepAlive();
    return null;
  } catch (_) {
    return null; // no album pill is fine
  }
});

const _kSavedAlbums = 'noor_saved_albums';

/// Albums the user saved, newest first, kept on the phone.
class SavedAlbumsNotifier extends StateNotifier<List<AlbumRef>> {
  SavedAlbumsNotifier() : super(const []) {
    loaded = _load();
  }

  late final Future<void> loaded;

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kSavedAlbums);
    final list = decodeList<AlbumRef>(raw, AlbumRef.fromMap, onCorrupt: (_) {
      unreadable = true;
      p.setString('${_kSavedAlbums}_corrupt_backup', raw!);
    });
    if (!mounted) return;
    final seen = <String>{for (final a in state) a.id};
    state = [...state, ...list.where((a) => seen.add(a.id))];
  }

  bool isSaved(String id) => state.any((a) => a.id == id);

  Future<void> toggle(AlbumRef album) async {
    state = isSaved(album.id)
        ? state.where((a) => a.id != album.id).toList()
        : [album, ...state];
    await _save();
  }

  /// The saved list was there but could not be read: what is missing here was
  /// not removed by anybody.
  bool unreadable = false;

  /// What phone and account have together (signed in with Google).
  Future<void> replace(List<AlbumRef> albums) async {
    state = albums;
    await _save();
    unreadable = false;
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _kSavedAlbums, jsonEncode(state.map((a) => a.toMap()).toList()));
  }
}

final savedAlbumsProvider =
    StateNotifierProvider<SavedAlbumsNotifier, List<AlbumRef>>(
        (ref) => SavedAlbumsNotifier());

const _kSavedSingers = 'noor_saved_singers';

/// The singers the listener saved (newest first), kept on the phone.
class SavedSingersNotifier extends StateNotifier<List<ArtistRef>> {
  SavedSingersNotifier() : super(const []) {
    loaded = _load();
  }

  late final Future<void> loaded;

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kSavedSingers);
    final list = decodeList<ArtistRef>(raw, ArtistRef.fromMap, onCorrupt: (_) {
      unreadable = true;
      p.setString('${_kSavedSingers}_corrupt_backup', raw!);
    });
    if (!mounted) return;
    final seen = <String>{for (final a in state) a.id};
    state = [...state, ...list.where((a) => seen.add(a.id))];
  }

  bool isSaved(String id) => state.any((a) => a.id == id);

  Future<void> toggle(ArtistRef singer) => _keep(isSaved(singer.id)
      ? state.where((a) => a.id != singer.id).toList()
      : [singer, ...state]);

  /// The saved list was there but could not be read: what is missing here was
  /// not removed by anybody.
  bool unreadable = false;

  /// What phone and account have together (signed in with Google).
  Future<void> replace(List<ArtistRef> singers) async {
    await _keep(singers);
    unreadable = false;
  }

  /// Puts a removed singer back where they were (Undo).
  Future<void> restore(ArtistRef singer, int index) async {
    if (isSaved(singer.id)) return;
    await _keep([...state]..insert(index.clamp(0, state.length), singer));
  }

  /// Of the singers in [among] exactly [picked] are kept. All others, saved
  /// somewhere else, stay as they are.
  Future<void> choose(List<ArtistRef> picked,
      {required List<ArtistRef> among}) async {
    await loaded;
    await _keep([
      for (final s in picked)
        if (!isSaved(s.id)) s,
      for (final s in state)
        if (picked.contains(s) || !among.contains(s)) s,
    ]);
  }

  Future<void> _keep(List<ArtistRef> singers) async {
    state = singers;
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _kSavedSingers, jsonEncode(state.map((a) => a.toMap()).toList()));
  }
}

final savedSingersProvider =
    StateNotifierProvider<SavedSingersNotifier, List<ArtistRef>>(
        (ref) => SavedSingersNotifier());

/// The singer of a song: one you keep, else as YouTube Music has them. Null
/// while that is not known.
final songSingerProvider =
    Provider.autoDispose.family<ArtistRef?, String>((ref, name) {
  final kept = ref.watch(savedSingersProvider);
  for (final a in kept) {
    if (a.name.toLowerCase() == name.toLowerCase()) return a;
  }
  return ref.watch(singerByNameProvider(name)).valueOrNull;
});

/// Of [names] (joined with "\n") those who have a page, each person once.
/// Somebody who was looked for and is not there has nothing to show: a label,
/// or a name that was read wrongly. While that is not known, also offline,
/// the name stays.
final singersWithPageProvider =
    Provider.autoDispose.family<List<String>, String>((ref, names) {
  final seen = <String>{};
  return [
    for (final n in names.split('\n'))
      if (n.isNotEmpty)
        if (ref.watch(songSingerProvider(n)) case final a?) ...[
          if (seen.add(a.id)) n
        ] else if (!ref.watch(singerByNameProvider(n)).hasValue)
          n
  ];
});

/// The first singer of [song], or null when nobody is named.
String? firstSingerOf(Song song) {
  final all = song.artist
      .replaceAll(RegExp(r'\s*-\s*topic$', caseSensitive: false), '')
      .trim();
  if (all.isEmpty) return null;
  // Too long to be split: better all of it than nobody.
  return splitNames([all], max: 1).firstOrNull ?? all;
}

/// Everyone who sings [song], for the player: first as the song itself names
/// them, then, once its details [d] are known, as those do.
List<String> allSingersOf(Song song, SongDetails? d) {
  const most = 12;
  final told =
      d == null ? const <String>[] : singerNamesFor(song, d, max: most);
  final first = firstSingerOf(song);
  if (first == null) return told;
  final named = splitNames([
    song.artist.replaceAll(RegExp(r'\s*-\s*topic$', caseSensitive: false), '')
  ], max: most);
  // Some details name only the first of them.
  if (told.isNotEmpty && told.length >= named.length) return told;
  return named.isEmpty ? [first] : named;
}
