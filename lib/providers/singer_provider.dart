import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    if (list.isEmpty || !clearlyNames(q, list.first.name)) return null;
    ref.keepAlive();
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
  return list.isNotEmpty && clearlyNames(first, list.first.name)
      ? list.first
      : null;
}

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
    final list = decodeList<AlbumRef>(raw, AlbumRef.fromMap,
        onCorrupt: (_) => p.setString('${_kSavedAlbums}_corrupt_backup', raw!));
    if (!mounted) return;
    final seen = <String>{for (final a in state) a.id};
    state = [...state, ...list.where((a) => seen.add(a.id))];
  }

  bool isSaved(String id) => state.any((a) => a.id == id);

  Future<void> toggle(AlbumRef album) async {
    state = isSaved(album.id)
        ? state.where((a) => a.id != album.id).toList()
        : [album, ...state];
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
    final list = decodeList<ArtistRef>(raw, ArtistRef.fromMap,
        onCorrupt: (_) =>
            p.setString('${_kSavedSingers}_corrupt_backup', raw!));
    if (!mounted) return;
    final seen = <String>{for (final a in state) a.id};
    state = [...state, ...list.where((a) => seen.add(a.id))];
  }

  bool isSaved(String id) => state.any((a) => a.id == id);

  Future<void> toggle(ArtistRef singer) async {
    state = isSaved(singer.id)
        ? state.where((a) => a.id != singer.id).toList()
        : [singer, ...state];
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _kSavedSingers, jsonEncode(state.map((a) => a.toMap()).toList()));
  }
}

final savedSingersProvider =
    StateNotifierProvider<SavedSingersNotifier, List<ArtistRef>>(
        (ref) => SavedSingersNotifier());
