import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'library_provider.dart';

/// What the Library can show. Switched off, a list only does not show there:
/// nothing in it is lost.
enum LibraryPart {
  liked('Liked songs', 'The songs you tapped the heart of', true),
  playlists('Playlists', 'The ones with a song in them', true),
  albums('Albums', 'The ones you keep', true),
  history('History', 'What you played last', false),
  phone('Local music', 'Songs saved on the phone itself', false);

  const LibraryPart(this.title, this.line, this.first);
  final String title, line;

  /// Until somebody changes it.
  final bool first;
}

/// The parts the Library shows. Kept on the phone.
class LibraryShowsNotifier extends StateNotifier<Set<LibraryPart>> {
  LibraryShowsNotifier()
      : super({
          for (final p in LibraryPart.values)
            if (p.first) p
        }) {
    loaded = _load();
  }

  static const key = 'noor_library_shows';
  late final Future<void> loaded;

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.get(key);
      if (raw is! String) return;
      final said = jsonDecode(raw);
      if (said is! Map || !mounted) return;
      state = {
        for (final part in LibraryPart.values)
          if (said[part.name] is bool ? said[part.name] as bool : part.first)
            part
      };
    } catch (_) {/* unreadable: as on a new phone */}
  }

  Future<void> set(LibraryPart part, bool on) async {
    state = on ? {...state, part} : ({...state}..remove(part));
    final p = await SharedPreferences.getInstance();
    await p.setString(
        key,
        jsonEncode({
          for (final x in LibraryPart.values) x.name: state.contains(x),
        }));
  }
}

final libraryShowsProvider =
    StateNotifierProvider<LibraryShowsNotifier, Set<LibraryPart>>(
        (ref) => LibraryShowsNotifier());

/// True once the choice above has been read.
final libraryShowsReadyProvider = FutureProvider<bool>((ref) async {
  await ref.read(libraryShowsProvider.notifier).loaded;
  return true;
});

/// The playlists with something in them. One without songs shows nowhere; it
/// is kept behind the scenes, so that Undo finds its place again.
final filledPlaylistsProvider = Provider<List<Playlist>>((ref) => [
      for (final p in ref.watch(playlistProvider))
        if (p.songs.isNotEmpty) p
    ]);
