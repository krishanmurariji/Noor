import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';
import '../services/app_log.dart';
import '../services/audio_handler.dart' show audioHandlerProvider;
import '../services/daily_message.dart';
import '../services/listening_log.dart';
import '../services/ytmusic_service.dart';
import 'connection_provider.dart';
import 'library_provider.dart';
import 'listening_provider.dart';
import 'singer_provider.dart';
import 'welcome_provider.dart';

const _kDaily = 'noor_daily';
const _kSuggest = 'noor_suggest';

/// "Suggest from what I play": on, until Settings turns it off.
final suggestProvider =
    StateNotifierProvider<SuggestNotifier, bool>((ref) => SuggestNotifier());

class SuggestNotifier extends StateNotifier<bool> {
  SuggestNotifier() : super(true) {
    loaded = _load();
  }
  late final Future<void> loaded;

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    if (mounted && p.get(_kSuggest) == false) state = false;
  }

  Future<void> set(bool on) async {
    state = on;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kSuggest, on);
  }
}

/// How far the message of today is.
@immutable
class DailyState {
  const DailyState({this.message, this.ready = false});

  /// Null when [ready]: there is nothing to say yet.
  final DailyMessage? message;
  final bool ready;
}

final dailyProvider = StateNotifierProvider<DailyNotifier, DailyState>((ref) {
  final n = DailyNotifier(ref);
  // It may have had nothing to go on, or no internet.
  void again() => unawaited(n.work());
  ref.listen(connectionProvider, (_, now) {
    if (now == Connection.online) again();
  });
  ref.listen(suggestProvider, (_, __) => again());
  ref.listen(historyProvider.select((l) => l.isNotEmpty), (_, any) {
    if (any) again();
  });
  ref.listen(savedSingersProvider.select((l) => l.isNotEmpty), (_, any) {
    if (any) again();
  });
  // Left open overnight: the new day starts when Noor is looked at again.
  final life = AppLifecycleListener(onResume: again);
  ref.onDispose(life.dispose);
  again();
  return n;
});

/// Works out the message once a day and keeps it, so it stays the same until
/// tomorrow. For some of the messages it asks YouTube Music for singers'
/// pages: at most [mostRequests] times a day, and never again and again.
class DailyNotifier extends StateNotifier<DailyState> {
  DailyNotifier(this._ref) : super(const DailyState());
  final Ref _ref;

  static const mostRequests = 6;

  /// Home does not wait longer than this for the internet.
  static const patience = Duration(seconds: 10);

  _Saved? _saved;
  bool _busy = false, _again = false;

  /// Counts the times everything was cleared: what was being worked out from
  /// the old listens must not come after it.
  int _cleared = 0;

  static String _dayOf(DateTime t) => '${t.year}-${t.month}-${t.day}';

  Future<void> work() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        await _work();
      } while (_again && mounted);
    } catch (e) {
      nlog('[N] message of the day: $e');
      if (mounted && !state.ready) state = const DailyState(ready: true);
    } finally {
      _busy = false;
    }
  }

  Future<void> _work() async {
    await _ref.read(libraryReadyProvider.future);
    await Future.wait([
      _ref.read(listeningProvider.notifier).loaded,
      _ref.read(savedSingersProvider.notifier).loaded,
      _ref.read(suggestProvider.notifier).loaded,
      _ref.read(languagesProvider.notifier).loaded,
    ]);
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    var saved = _saved ??= _Saved.read(p.getString(_kDaily));
    final now = _ref.read(clockProvider)();
    if (saved.day != _dayOf(now)) {
      saved = _saved = _Saved(
          day: _dayOf(now),
          before: saved.message ?? saved.before,
          singers: saved.singers);
      if (state.message != null) state = const DailyState();
    }
    if (saved.message != null) {
      state = DailyState(message: saved.message, ready: true);
      return;
    }
    if (!_ref.read(suggestProvider)) {
      state = const DailyState(ready: true);
      return;
    }

    final cleared = _cleared;
    final online = _ref.read(connectionProvider) == Connection.online;
    final asking = _Asking(_ref.read(ytMusicProvider), saved, online: online);
    final message = await _find(now, asking, saved.before);
    if (!mounted || cleared != _cleared) return;
    // Without the internet it may be a lesser one: another try once it is
    // back, unless it is one of the real seven.
    final keep = message != null &&
        (message.kind < DailyMessage.liked || !asking.failed);
    if (keep) saved.message = message;
    if (keep || asking.asked > 0) {
      await p.setString(_kDaily, saved.encode());
      if (!mounted || cleared != _cleared) return;
    }
    state = DailyState(message: message, ready: true);
  }

  Future<DailyMessage?> _find(
      DateTime now, _Asking asking, DailyMessage? before) async {
    final listens = _ref.read(listeningProvider).listens;
    final savedSingers = _ref.read(savedSingersProvider);
    final picker = DailyPicker(
      now: now,
      listens: listens,
      playlists: _ref.read(playlistProvider),
      savedSingers: savedSingers,
      before: before,
    );
    for (final s in savedSingers) {
      asking.saved.singers[s.name.toLowerCase()] = s.id;
    }

    for (final kind in picker.order) {
      DailyMessage? build() =>
          picker.build(kind, pages: asking.pages, tracks: asking.tracks);
      var m = build();
      if (m != null) return m;
      final names = picker.singersFor(kind);
      if (names.isEmpty) continue;
      // New arrivals need the albums too, not only the pages.
      await asking.singers(names, leave: kind == 1 ? 2 : 0);
      if (kind == 1) {
        await asking.albums(picker.releasesFor([
          for (final n in names)
            if (asking.pages[n.toLowerCase()] case final page?) page
        ]));
      } else if (build() == null) {
        // A page has five songs; the singer's list has more.
        await asking.moreSongs(names);
      }
      m = build();
      if (m != null) return m;
    }

    final liked = picker.longestNotHeard(_ref.read(likedSongsProvider));
    if (liked.length >= kDailySongs) {
      return DailyMessage(
          kind: DailyMessage.liked,
          message: '**Liked songs** to play again',
          why: 'The ones you have not played for the longest',
          songs: liked.take(kDailySongs).toList());
    }

    final played = dedupeSongs([
      for (final l in listens.reversed) l.song,
      ..._ref.read(historyProvider),
    ]);
    const closer = 'Play a few songs and this gets closer to you';
    if (played.isEmpty) {
      // Whom they picked, then singers of the languages they chose.
      final more = singersOf(_ref.read(languagesProvider));
      if (savedSingers.isEmpty && more.isEmpty) return null;
      for (final s in more) {
        asking.saved.singers[s.name.toLowerCase()] = s.id;
      }
      final names = {
        for (final s in savedSingers.take(more.isEmpty ? 4 : 3)) s.name,
        for (final s in more) s.name,
      }.toList();
      await asking.singers(names);
      final songs = DailyPicker.topSongs(asking.pagesOf(names));
      return songs.isEmpty
          ? null
          : DailyMessage(
              kind: DailyMessage.picked,
              message: savedSingers.isEmpty
                  ? 'Songs to **start** with'
                  : '**Start** with artists you picked',
              why: closer,
              songs: songs);
    }
    // Something was played, but too little to say anything about it: songs of
    // the same singers, and what was played.
    final names = {
      for (final s in played)
        if (picker.singerOf(s) case final n?) n
    }.toList();
    await asking.singers(names);
    return DailyMessage(
        kind: DailyMessage.started,
        message: 'Songs that match **your taste**',
        why: closer,
        songs: dedupeSongs([
          ...DailyPicker.topSongs(asking.pagesOf(names)),
          ...played,
          ...liked,
        ]).take(kDailySongs).toList());
  }

  /// Forgets it, with everything it came from.
  Future<void> clear() async {
    _cleared++;
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    final asked = _saved?.asked ?? 0;
    _saved = _Saved(day: _dayOf(_ref.read(clockProvider)()), asked: asked);
    await p.setString(_kDaily, _saved!.encode());
    if (!mounted) return;
    state = const DailyState();
    await work();
  }
}

/// What `noor_daily` holds.
class _Saved {
  _Saved({
    this.day = '',
    this.message,
    this.before,
    this.asked = 0,
    Map<String, String>? singers,
  }) : singers = singers ?? {};

  /// Broken data is no message: today's is worked out again.
  static _Saved read(String? raw) {
    if (raw == null) return _Saved();
    try {
      final d = jsonDecode(raw);
      if (d is! Map) return _Saved();
      final day = d['day'], asked = d['asked'], singers = d['singers'];
      return _Saved(
        day: day is String ? day : '',
        message: DailyMessage.fromMap(d['message']),
        before: DailyMessage.fromMap(d['before']),
        asked: asked is int && asked >= 0 ? asked : 0,
        singers: {
          if (singers is Map)
            for (final e in singers.entries)
              if (e.key is String &&
                  e.value is String &&
                  isArtistId(e.value as String))
                e.key as String: e.value as String
        },
      );
    } catch (_) {
      return _Saved();
    }
  }

  final String day;
  DailyMessage? message;

  /// The one of the last day before.
  final DailyMessage? before;

  /// Requests made this day.
  int asked;

  /// The ids of singers by their name in small letters, so nobody is searched
  /// for twice.
  final Map<String, String> singers;

  String encode() {
    // The ones found last are the ones needed next.
    final names = singers.entries.toList();
    return jsonEncode({
      'day': day,
      'message': message?.toMap(),
      'before': before?.toMap(),
      'asked': asked,
      'singers': Map.fromEntries(
          names.skip(names.length > 50 ? names.length - 50 : 0)),
    });
  }
}

/// Asks YouTube Music, as often as is left for today. The first request that
/// fails is the last one.
class _Asking {
  _Asking(this._music, this.saved, {required bool online}) : failed = !online;
  final YtMusicService _music;
  final _Saved saved;

  bool failed;
  int asked = 0;
  final _since = Stopwatch()..start();

  final pages = <String, ArtistPage>{};
  final tracks = <String, List<Song>>{};
  final _long = <String>{}; // whose whole list was asked for

  int get _left => failed ? 0 : DailyNotifier.mostRequests - saved.asked;

  List<ArtistPage> pagesOf(List<String> names) => [
        for (final n in names)
          if (pages[n.toLowerCase()] case final page?) page
      ];

  Future<T?> _ask<T>(Future<T> Function() request) async {
    if (_left < 1) return null;
    saved.asked++;
    asked++;
    try {
      final wait = DailyNotifier.patience - _since.elapsed;
      return await request().timeout(wait.isNegative ? Duration.zero : wait);
    } catch (e) {
      failed = true;
      nlog('[N] message of the day: a request failed: $e');
      return null;
    }
  }

  /// The pages of as many of [names] as today's requests allow, with [leave]
  /// of them left over.
  Future<void> singers(List<String> names, {int leave = 0}) async {
    var room = _left - leave;
    final get = <String>[];
    for (final n in names) {
      final id = n.toLowerCase();
      if (pages.containsKey(id)) continue;
      final needs = saved.singers.containsKey(id) ? 1 : 2;
      if (needs > room || get.length == 4) break;
      room -= needs;
      get.add(n);
    }
    await Future.wait([for (final n in get) _singer(n)]);
  }

  Future<void> _singer(String name) async {
    final key = name.toLowerCase();
    var id = saved.singers[key];
    if (id == null) {
      id = (await _ask(() => findSinger(_music, name)))?.id;
      if (id == null) return;
      saved.singers[key] = id;
    }
    final page = await _ask(() => _music.artist(id!));
    if (page != null) pages[key] = page;
  }

  /// The longer song lists of the singers whose pages are here.
  Future<void> moreSongs(List<String> names) async {
    final get = [
      for (final n in names)
        if (pages[n.toLowerCase()] case final page?
            when page.songsListId.isNotEmpty && _long.add(n.toLowerCase()))
          (n.toLowerCase(), page)
    ];
    await Future.wait([
      for (final (key, page) in get.take(_left))
        _ask(() => _music.songs(page.songsListId)).then((list) {
          if (list == null || list.songs.isEmpty) return;
          pages[key] = ArtistPage(
              id: page.id,
              name: page.name,
              topSongs: dedupeSongs([...page.topSongs, ...list.songs]),
              albums: page.albums,
              singles: page.singles);
        }),
    ]);
  }

  /// The songs of [albums], as many as today's requests allow.
  Future<void> albums(List<AlbumRef> albums) => Future.wait([
        for (final a in albums.take(_left))
          _ask(() => _music.album(a)).then((page) {
            if (page != null) tracks[a.id] = page.tracks;
          }),
      ]);
}

/// The songs that play without the internet: saved ones and the phone's own.
/// Looked up when the internet goes, so the covers stay where they are while
/// songs play.
final offlineSongsProvider =
    FutureProvider.autoDispose<List<Song>>((ref) async {
  final own = ref.watch(myMusicProvider);
  final saved = ref.watch(isOnDeviceProvider);
  final today = ref.read(dailyProvider).message?.songs ?? const <Song>[];
  await ref.read(libraryReadyProvider.future);
  try {
    await ref.read(audioHandlerProvider).cacheReady;
  } catch (_) {/* no player in tests */}
  return dedupeSongs([
    for (final s in [
      ...today,
      ...ref.read(historyProvider),
      ...ref.read(likedSongsProvider),
      for (final p in ref.read(playlistProvider)) ...p.songs,
    ])
      if (s.isLocal || saved(s.videoId)) s,
    ...own,
  ]).take(kDailySongs).toList();
});

/// What Home shows.
@immutable
class HomeView {
  const HomeView(
      {required this.message, required this.why, this.songs = const []});

  /// With the bold words between stars. Empty: it is still being worked out.
  final String message;

  /// The line under the covers, or, without any songs, what to do.
  final String why;

  /// The first one is the big one in the middle.
  final List<Song> songs;

  static const waiting = HomeView(message: '', why: '');
  bool get isWaiting => message.isEmpty;
}

final homeViewProvider = Provider<HomeView>((ref) {
  if (ref.watch(connectionProvider) == Connection.offline) {
    final songs = ref.watch(offlineSongsProvider).valueOrNull;
    if (songs == null) return HomeView.waiting;
    return songs.isEmpty
        ? const HomeView(
            message: '**Offline.** Nothing saved yet',
            why: 'Songs you play are saved on this phone, and play here '
                'without internet.')
        : HomeView(
            message: '**Offline.** These songs still play',
            why: 'Saved on this phone',
            songs: songs);
  }
  final today = ref.watch(dailyProvider);
  if (!today.ready) return HomeView.waiting;
  if (!ref.watch(suggestProvider)) {
    final now = ref.read(clockProvider)();
    final morning = DateTime(now.year, now.month, now.day);
    // Without today's listens, so the covers do not change places all day.
    final songs = DailyPicker(now: now, listens: [
      for (final Listen l in ref.read(listeningProvider).listens)
        if (l.at.isBefore(morning)) l
    ]).longestNotHeard(ref.watch(likedSongsProvider));
    if (songs.isNotEmpty) {
      return HomeView(
          message: '**Liked songs** to play again',
          why: 'Suggestions are off in Settings',
          songs: songs.take(kDailySongs).toList());
    }
    return const HomeView(
        message: '**Suggestions** are off',
        why: 'Songs you like will show here. Settings can switch suggestions '
            'on again.');
  }
  final m = today.message;
  return m == null
      ? const HomeView(
          message: '**Nothing** played yet',
          why: 'Search for a song you love, or pick artists and Noor will '
              'suggest songs here.')
      : HomeView(message: m.message, why: m.why, songs: m.songs);
});
