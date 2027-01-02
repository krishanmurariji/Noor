import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';
import '../services/app_log.dart';
import '../services/suggestions.dart';
import '../services/ytmusic_service.dart';
import 'connection_provider.dart';
import 'library_provider.dart';
import 'library_shows_provider.dart' show filledPlaylistsProvider;
import 'listening_provider.dart';
import 'queue_rules.dart';
import 'singer_provider.dart';

/// What Noor can suggest. Each has its own switch in Settings.
enum Suggest {
  songs('Similar songs', 'In Liked songs and your playlists', true),
  artists('Similar artists', 'On the Artists page, after your own', true),
  playlists(
      'Playlist check', 'Says when a song fits another playlist better', false);

  const Suggest(this.title, this.line, this.first);
  final String title, line;

  /// Until somebody changes it.
  final bool first;
}

/// The switches. Kept on the phone.
class SuggestSwitches extends StateNotifier<Set<Suggest>> {
  SuggestSwitches() : super(const {}) {
    loaded = _load();
  }

  static const key = 'noor_suggestions';

  /// All of them off, for tests that are about something else.
  static const allOff = '{"songs":false,"artists":false,"playlists":false}';
  late final Future<void> loaded;

  /// Changed before what was saved had been read.
  final _changed = <Suggest, bool>{};

  /// Nothing is on before the choice is read: a switched off suggestion must
  /// not show for a moment.
  Future<void> _load() async {
    Object? said;
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.get(key);
      if (raw is String) said = jsonDecode(raw);
    } catch (_) {/* unreadable: as on a new phone */}
    if (!mounted) return;
    final saved = said is Map ? said : const {};
    state = {
      for (final s in Suggest.values)
        if (_changed[s] ??
            (saved[s.name] is bool ? saved[s.name] as bool : s.first))
          s
    };
  }

  Future<void> set(Suggest what, bool on) async {
    _changed[what] = on;
    state = on ? {...state, what} : ({...state}..remove(what));
    await loaded;
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    await p.setString(
        key,
        jsonEncode(
            {for (final s in Suggest.values) s.name: state.contains(s)}));
  }
}

final suggestSwitchesProvider =
    StateNotifierProvider<SuggestSwitches, Set<Suggest>>(
        (ref) => SuggestSwitches());

/// What was found, and what the listener does not want.
@immutable
class Suggested {
  const Suggested(
      {this.songs = const {},
      this.artists = const [],
      this.refused = const {}});

  /// More than are shown, so that one that is added makes room for the next.
  /// By the id of the list: [PlayingList.liked] or a playlist's.
  final Map<String, List<Song>> songs;
  final List<ArtistRef> artists;
  final Set<String> refused;

  Suggested copyWith(
          {Map<String, List<Song>>? songs,
          List<ArtistRef>? artists,
          Set<String>? refused}) =>
      Suggested(
          songs: songs ?? this.songs,
          artists: artists ?? this.artists,
          refused: refused ?? this.refused);
}

final suggestedProvider =
    StateNotifierProvider<SuggestedNotifier, Suggested>(SuggestedNotifier.new);

/// Asks the music server for similar songs and artists, once a day for each
/// list and only when it is looked at. The answers are kept for the day.
class SuggestedNotifier extends StateNotifier<Suggested> {
  SuggestedNotifier(this._ref) : super(const Suggested()) {
    loaded = _load();
  }
  final Ref _ref;

  static const key = 'noor_suggested', noKey = 'noor_suggestions_no';

  /// Requests a day, however many playlists there are. An answer is about
  /// 40 kB.
  static const most = 48;

  /// Goes up when songs are picked in another way: what is kept from today is
  /// then not good enough any more.
  static const _way = 2;

  late final Future<void> loaded;

  /// The day each answer is from, by list; [_artists] for the artists.
  final _days = <String, String>{};
  static const _artists = 'artists';
  String _day = '';

  /// The songs that were shown in each list on the days before, the last ones
  /// at the end: every day brings others.
  final _shown = <String, List<String>>{};
  int _asked = 0;

  /// Counts the times everything was cleared: an answer to what was heard
  /// before must not come after it.
  int _cleared = 0;
  final _busy = <String>{};

  DateTime get _now => _ref.read(clockProvider)();
  String get _today => '${_now.year}-${_now.month}-${_now.day}';

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    var refused = <String>{};
    final songs = <String, List<Song>>{};
    var artists = <ArtistRef>[];
    try {
      final no = p.get(noKey);
      if (no is String) {
        refused = {...(jsonDecode(no) as List).whereType<String>()};
      }
    } catch (_) {/* unreadable: nothing was refused */}
    try {
      final raw = p.get(key);
      final d = raw is String ? jsonDecode(raw) : null;
      if (d is Map) {
        if (d['day'] is String) _day = d['day'] as String;
        if (d['asked'] is int) _asked = d['asked'] as int;
        final days = d['days'];
        if (days is Map) {
          for (final e in days.entries) {
            if (e.key is String &&
                e.value is String &&
                (e.key == _artists || d['way'] == _way)) {
              _days[e.key as String] = e.value as String;
            }
          }
        }
        final shown = d['shown'];
        if (shown is Map) {
          for (final e in shown.entries) {
            if (e.key is String && e.value is List) {
              _shown[e.key as String] = [
                ...(e.value as List).whereType<String>()
              ];
            }
          }
        }
        final lists = d['songs'];
        if (lists is Map) {
          for (final e in lists.entries) {
            if (e.key is! String || e.value is! List) continue;
            songs[e.key as String] = [
              for (final m in e.value as List)
                if (m is Map)
                  if (Song.fromMap(m) case final s when s.isPlayable) s
            ];
          }
        }
        if (d['artists'] is List) {
          artists = [
            for (final m in d['artists'] as List)
              if (m is Map)
                if (ArtistRef.fromMap(m) case final a?) a
          ];
        }
      }
    } catch (_) {/* unreadable: found again */}
    if (!mounted) return;
    state = Suggested(
        songs: songs,
        artists: artists,
        refused: {...refused, ...state.refused});
  }

  Future<void> _save() async {
    if (!mounted) return;
    final lists = {
      PlayingList.liked,
      for (final p in _ref.read(playlistProvider)) p.id
    };
    final text = jsonEncode({
      'day': _day,
      'asked': _asked,
      'way': _way,
      'days': {
        for (final e in _days.entries)
          if (e.key == _artists || lists.contains(e.key)) e.key: e.value
      },
      'songs': {
        for (final e in state.songs.entries)
          if (lists.contains(e.key)) e.key: [for (final s in e.value) s.toMap()]
      },
      'shown': {
        for (final e in _shown.entries)
          if (lists.contains(e.key)) e.key: e.value
      },
      'artists': [for (final a in state.artists) a.toMap()],
    });
    final p = await SharedPreferences.getInstance();
    await p.setString(key, text);
  }

  /// One request, if today has one left. Null when it failed.
  Future<T?> _ask<T>(Future<T> Function(YtMusicService) request) async {
    if (_day != _today) {
      _day = _today;
      _asked = 0;
    }
    if (_asked >= most) return null;
    _asked++;
    try {
      return await request(_ref.read(ytMusicProvider));
    } catch (e) {
      nlog('[N] suggestions: a request failed: $e');
      return null;
    }
  }

  /// Runs [find] when the answer for [what] is not from today. Without one it
  /// is tried again the next time the page is opened, or the internet is back.
  Future<void> _once(
      String what, Suggest which, Future<Suggested?> Function() find) async {
    if (!_busy.add(what)) return;
    try {
      await Future.wait([
        loaded,
        _ref.read(libraryReadyProvider.future),
        _ref.read(suggestSwitchesProvider.notifier).loaded,
        _ref.read(listeningProvider.notifier).loaded,
        _ref.read(savedSingersProvider.notifier).loaded,
      ]);
      if (!mounted ||
          _days[what] == _today ||
          !_ref.read(suggestSwitchesProvider).contains(which) ||
          _ref.read(connectionProvider) == Connection.offline) {
        return;
      }
      final cleared = _cleared, asked = _asked;
      final found = await find();
      if (!mounted || cleared != _cleared) return;
      if (found != null) {
        _days[what] = _today;
        state = found;
      }
      if (found != null || asked != _asked) await _save();
    } catch (e) {
      nlog('[N] suggestions: $e');
    } finally {
      _busy.remove(what);
    }
  }

  List<Song> _songsOf(String list) => list == PlayingList.liked
      ? _ref.read(likedSongsProvider)
      : _ref
              .read(playlistProvider)
              .where((p) => p.id == list)
              .firstOrNull
              ?.songs ??
          const [];

  Future<void> findSongs(String list) => _once(list, Suggest.songs, () async {
        final own = _songsOf(list);
        final listens = _ref.read(listeningProvider).listens;
        final seeds = Suggestions.seeds(own, listens, _now);
        if (seeds.isEmpty) return null;
        final answers = (await Future.wait([
          for (final s in seeds) _ask((yt) => yt.similarSongs(s.videoId))
        ]))
            .nonNulls
            .toList();
        if (answers.isEmpty || !mounted) return null;
        final refused = state.refused;
        final shown = [
          ...?_shown[list],
          for (final s in state.songs[list]?.take(kSimilarSongs) ?? <Song>[])
            Suggestions.keyOf(s)
        ];
        _shown[list] =
            shown.length > 60 ? shown.sublist(shown.length - 60) : shown;
        final found = Suggestions.similar(
            [
              for (final a in answers)
                [
                  for (final s in a)
                    if (!refused.contains(songRefusal(s))) s
                ]
            ],
            own: own,
            known: [
              ..._ref.read(likedSongsProvider),
              for (final p in _ref.read(playlistProvider)) ...p.songs,
              ..._ref.read(historyProvider),
              for (final l in listens) l.song,
            ],
            before: {...shown},
            refused: [
              for (final no in refused)
                if (no.startsWith(_song)) no.substring(_song.length)
            ]);
        return state.copyWith(songs: {...state.songs, list: found});
      });

  /// Who is like the artists [kept], the one played most first.
  Future<void> findArtists(List<ArtistRef> kept) =>
      _once(_artists, Suggest.artists, () async {
        if (kept.isEmpty) return null;
        final pages = (await Future.wait(
                [for (final a in kept.take(3)) _ask((yt) => yt.artist(a.id))]))
            .nonNulls;
        if (pages.isEmpty || !mounted) return null;
        return state.copyWith(
            artists: Suggestions.artists([for (final p in pages) p.similar]));
      });

  /// The song in all its uploads, in every list.
  static String songRefusal(Song s) => '$_song${Suggestions.keyOf(s)}';
  static const _song = 'song/';
  static String artistRefusal(String id) => 'artist/$id';

  /// Not to be suggested again; [no] false takes that back.
  Future<void> refuse(String what, {bool no = true}) async {
    if (state.refused.contains(what) == no) return;
    state = state.copyWith(
        refused:
            no ? {...state.refused, what} : ({...state.refused}..remove(what)));
    await loaded;
    if (!mounted) return;
    final all = state.refused.toList();
    final p = await SharedPreferences.getInstance();
    await p.setString(noKey,
        jsonEncode(all.length > 1000 ? all.sublist(all.length - 1000) : all));
  }

  /// Forgets what came from the listening history. What was refused stays.
  Future<void> clear() async {
    _cleared++;
    await loaded;
    if (!mounted) return;
    _days.clear();
    _shown.clear();
    state = Suggested(refused: state.refused);
    await _save();
  }
}

/// How many similar songs stand in a list, and artists on the Artists page.
const kSimilarSongs = 3, kSimilarArtists = 5;

/// The similar songs to show in a list. Looking at it is what asks for them.
final similarSongsProvider =
    Provider.autoDispose.family<List<Song>, String>((ref, list) {
  if (!ref.watch(
          suggestSwitchesProvider.select((s) => s.contains(Suggest.songs))) ||
      ref.watch(connectionProvider) == Connection.offline) {
    return const [];
  }
  final finder = ref.read(suggestedProvider.notifier);
  Future.microtask(() => finder.findSongs(list));
  final found = ref.watch(suggestedProvider.select((s) => s.songs[list]));
  if (found == null || found.isEmpty) return const [];
  final refused = ref.watch(suggestedProvider.select((s) => s.refused));
  // One that was added belongs to the list now.
  final own = list == PlayingList.liked
      ? ref.watch(likedSongsProvider)
      : [for (final p in ref.watch(playlistProvider)) ...p.songs];
  final have = {
    for (final s in own) ...[s.videoId, Suggestions.keyOf(s)]
  };
  return [
    for (final s in found)
      if (!have.contains(s.videoId) &&
          !have.contains(Suggestions.keyOf(s)) &&
          !refused.contains(SuggestedNotifier.songRefusal(s)))
        s
  ].take(kSimilarSongs).toList();
});

/// Where songs would fit better, by video id. Empty while it is switched off.
final playlistCheckProvider =
    Provider.autoDispose<Map<String, PlaylistHint>>((ref) {
  if (!ref.watch(
      suggestSwitchesProvider.select((s) => s.contains(Suggest.playlists)))) {
    return const {};
  }
  return Suggestions.misplaced(
      playlists: ref.watch(filledPlaylistsProvider),
      liked: ref.watch(likedSongsProvider),
      listens: ref.watch(listeningProvider).listens,
      refused: ref.watch(suggestedProvider.select((s) => s.refused)));
});
