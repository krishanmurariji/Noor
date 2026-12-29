import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';
import '../services/app_log.dart';
import '../services/audio_handler.dart';
import '../services/listening_log.dart';
import 'library_provider.dart';
import 'player_provider.dart';

const _kListening = 'noor_listening';

/// The time of day, so tests can set it.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final listeningProvider =
    StateNotifierProvider<ListeningNotifier, ListeningLog>(
        (ref) => ListeningNotifier(ref));

/// The listening log, kept on the phone.
class ListeningNotifier extends StateNotifier<ListeningLog> {
  ListeningNotifier(this._ref) : super(const ListeningLog()) {
    loaded = _load();
  }
  final Ref _ref;
  late final Future<void> loaded;

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kListening);
    if (raw == null) return _fromHistory();
    try {
      final saved = ListeningLog.decode(raw);
      if (mounted) state = _with(saved);
    } catch (e) {
      nlog('[N] listening log could not be read: $e');
      await p.setString('${_kListening}_corrupt_backup', raw);
    }
  }

  /// The first time: every song in History counts as one listen, yesterday,
  /// so someone who has used Noor for long does not start with nothing.
  Future<void> _fromHistory() async {
    await _ref.read(historyProvider.notifier).loaded;
    if (!mounted) return;
    final songs = _ref.read(historyProvider);
    if (songs.isEmpty) return;
    final yesterday =
        _ref.read(clockProvider)().subtract(const Duration(days: 1));
    var log = const ListeningLog();
    // In their order, around noon: at night they would look like songs of the
    // night.
    final noon = DateTime(yesterday.year, yesterday.month, yesterday.day, 12);
    for (final (i, s) in songs.reversed.indexed) {
      log = log.add(s, noon.add(Duration(minutes: i)));
    }
    state = _with(log);
    await _save();
  }

  /// [saved], and what was listened to while it was being read.
  ListeningLog _with(ListeningLog saved) => state.isEmpty
      ? saved
      : ListeningLog([...saved.listens, ...state.listens]);

  Future<void> add(Song song) async {
    state = state.add(song, _ref.read(clockProvider)());
    await loaded; // or the saved ones would be written over
    await _save();
  }

  Future<void> clear() async {
    await loaded;
    if (!mounted) return;
    state = const ListeningLog();
    await _save(); // kept as empty: History does not fill it again
  }

  Future<void> _save() async {
    if (!mounted) return;
    final text = state.encode();
    final p = await SharedPreferences.getInstance();
    await p.setString(_kListening, text);
  }
}

/// Counts listens while songs play. Read once, by the app.
final listenCounterProvider = Provider<void>((ref) {
  final c = _ListenCounter(ref);
  ref.listen<(Song?, NebulaPlayerStatus)>(
      playerProvider
          .select((p) => (p.pendingSong == null ? p.song : null, p.status)),
      (_, now) => c.changed(now.$1, now.$2),
      fireImmediately: true);
  ref.onDispose(c.dispose);
});

/// A listen counts after 30 s of sound, or half of a song shorter than a
/// minute, once per play. One timer while a song plays, nothing else.
class _ListenCounter {
  _ListenCounter(this._ref);
  final Ref _ref;

  static const _enough = Duration(seconds: 30);

  Song? _song;
  Duration _heard = Duration.zero;
  bool _counted = false;
  bool _stopped = true; // the sound went for another reason than a pause
  DateTime? _since;
  Timer? _timer;

  DateTime _now() => _ref.read(clockProvider)();

  /// Where the song is and how long it is, if the player knows.
  (Duration?, Duration?) _place() {
    try {
      final p = _ref.read(audioHandlerProvider).player;
      return (p.position, p.duration);
    } catch (_) {
      return (null, null); // no player in tests
    }
  }

  void changed(Song? song, NebulaPlayerStatus status) {
    stop();
    if (status != NebulaPlayerStatus.playing || song == null) {
      if (status != NebulaPlayerStatus.paused) _stopped = true;
      return;
    }
    final (position, length) = _place();
    // The same song from its start again (it repeats): a play of its own.
    final again = _stopped &&
        position != null &&
        position < const Duration(seconds: 3) &&
        _counted;
    if (song != _song || again) {
      _song = song;
      _heard = Duration.zero;
      _counted = false;
    }
    _stopped = false;
    if (_counted) return;
    final need = length != null &&
            length > Duration.zero &&
            length < const Duration(minutes: 1)
        ? length ~/ 2
        : _enough;
    _since = _now();
    final left = need - _heard;
    _timer = Timer(left.isNegative ? Duration.zero : left, () {
      _since = null;
      _counted = true;
      _ref.read(listeningProvider.notifier).add(song);
    });
  }

  void dispose() => _timer?.cancel();

  void stop() {
    _timer?.cancel();
    _timer = null;
    final since = _since;
    _since = null;
    if (since == null) return;
    final more = _now().difference(since);
    if (!more.isNegative) _heard += more;
  }
}
