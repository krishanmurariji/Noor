import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';
import '../services/audio_handler.dart';
import 'last_played_provider.dart';
import 'library_provider.dart';
import 'player_provider.dart';
import 'queue_rules.dart';
import 'room_provider.dart';

/// The song the frame shows (song card, player, black button) and how it is
/// doing. After a restart it is the last song played, paused.
@immutable
class NowPlaying {
  const NowPlaying({
    this.song,
    this.live = false,
    this.playing = false,
    this.loading = false,
    this.failed = false,
    this.wait = 0,
  });

  final Song? song;

  /// False for the remembered song after a restart: it has not been started.
  final bool live;
  final bool playing, loading, failed;

  /// Seconds until YouTube answers again (0: not waiting).
  final int wait;

  /// The line under the name: the singer, or what is going on instead.
  String get line => loading
      ? (wait > 0 ? 'The music server is busy, plays in $wait s' : 'Loading…')
      : failed
          ? 'Could not play. Tap play to try again.'
          : song?.artist ?? '';

  @override
  bool operator ==(Object other) =>
      other is NowPlaying &&
      other.song == song &&
      other.live == live &&
      other.playing == playing &&
      other.loading == loading &&
      other.failed == failed &&
      other.wait == wait;

  @override
  int get hashCode => Object.hash(song, live, playing, loading, failed, wait);
}

final nowPlayingProvider = Provider<NowPlaying>((ref) {
  final p = ref.watch(playerProvider);
  final song = p.displaySong;
  if (song == null) return NowPlaying(song: ref.watch(lastPlayedProvider));
  final playing = p.status == NebulaPlayerStatus.playing;
  return NowPlaying(
    song: song,
    live: true,
    playing: playing,
    loading: p.status == NebulaPlayerStatus.loading ||
        (p.pendingSong != null &&
            !playing &&
            p.status != NebulaPlayerStatus.paused &&
            p.status != NebulaPlayerStatus.error),
    failed: p.status == NebulaPlayerStatus.error,
    wait: p.cooldownSeconds,
  );
});

/// How far the song is, in steps of half a second: the ring and the time are
/// drawn twice a second at most. Only watch it where it can be seen.
final songPlaceProvider = Provider.autoDispose<PlaybackProgress>((ref) {
  final now = ref.watch(nowPlayingProvider);
  // A song on its way in starts at 0, not where the one before it was.
  final coming = ref.watch(playerProvider.select((p) => p.pendingSong != null));
  if (!now.live || now.failed || coming) return PlaybackProgress.zero;
  final (halves, length) = ref.watch(playbackProgressProvider.select((value) {
    final p = value.valueOrNull ?? PlaybackProgress.zero;
    return (p.position.inMilliseconds ~/ 500, p.duration.inMilliseconds);
  }));
  return PlaybackProgress(
      Duration(milliseconds: halves * 500), Duration(milliseconds: length));
});

/// Where a finger holds the dot of the ring, from 0 to 1. Null: nobody does,
/// the song's own place counts.
final draggedPlaceProvider = StateProvider.autoDispose<double?>((ref) => null);

/// "02:46", or "1:02:46" for the very long ones.
String noorTime(Duration d) {
  String two(int n) => '$n'.padLeft(2, '0');
  final rest = '${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  return d.inHours > 0 ? '${d.inHours}:$rest' : rest;
}

/// The three ways to go on after a song, as the black button offers them.
enum NoorPlayMode {
  inOrder('In order', 'Plays in order'),
  shuffle('Shuffle', 'Queue shuffled'),
  repeatSong('Repeat song', 'This song repeats');

  const NoorPlayMode(this.title, this.said);
  final String title;

  /// What the message says once it is chosen.
  final String said;

  NoorPlayMode get next => values[(index + 1) % values.length];
}

/// The play mode. The audio handler owns it: a voice request ("shuffle my
/// Road Trip") changes it there, so it is read again when the player changes.
final playModeProvider =
    StateNotifierProvider<PlayModeNotifier, NoorPlayMode>((ref) {
  final n = PlayModeNotifier(ref);
  ref.listen(playerProvider, (_, __) => n.readAgain());
  return n;
});

class PlayModeNotifier extends StateNotifier<NoorPlayMode> {
  PlayModeNotifier(this._ref) : super(NoorPlayMode.inOrder) {
    readAgain();
    unawaited(_load());
  }
  final Ref _ref;
  static const _kMode = 'noor_play_mode';

  /// The mode chosen last time, unless one was chosen (or asked for by voice)
  /// while it was read.
  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.get(_kMode);
    if (!mounted || state != NoorPlayMode.inOrder) return;
    final mode = NoorPlayMode.values.where((m) => m.name == saved).firstOrNull;
    if (mode != null && mode != state) _tell(mode);
  }

  void readAgain() {
    try {
      state = switch (_ref.read(audioHandlerProvider).playMode) {
        PlayMode.shuffle => NoorPlayMode.shuffle,
        PlayMode.repeatOne => NoorPlayMode.repeatSong,
        _ => NoorPlayMode.inOrder,
      };
    } catch (_) {/* no handler in tests */}
  }

  void set(NoorPlayMode mode) {
    _tell(mode);
    unawaited(SharedPreferences.getInstance()
        .then<void>((p) => p.setString(_kMode, mode.name)));
  }

  void _tell(NoorPlayMode mode) {
    state = mode;
    try {
      _ref.read(audioHandlerProvider).setPlayMode(switch (mode) {
            NoorPlayMode.inOrder => PlayMode.repeatAll,
            NoorPlayMode.shuffle => PlayMode.shuffle,
            NoorPlayMode.repeatSong => PlayMode.repeatOne,
          });
    } catch (_) {/* no handler in tests */}
  }
}

/// What plays after the song, nearest first and without the song itself:
/// after the end of its list come the list's first songs. In a room someone
/// else leads it is their queue.
final upcomingProvider = Provider<List<Song>>((ref) {
  final room = ref.watch(roomProvider);
  if (room.isListener) {
    final now = room.room?.play?.song?.videoId;
    return [
      for (final s in room.room?.queue ?? const <Song>[])
        if (s.videoId != now) s
    ];
  }
  final (song, live) =
      ref.watch(nowPlayingProvider.select((n) => (n.song, n.live)));
  if (song == null) return const [];
  // The player knows best: shuffled, it has decided what comes next.
  final playing = ref.watch(playerProvider.select((p) => p.queue));
  final list = live && playing.any((s) => s.videoId == song.videoId)
      ? playing
      : ref.watch(playQueueProvider)(song);
  final at = list.indexWhere((s) => s.videoId == song.videoId);
  return [...list.skip(at + 1), ...list.take(max(at, 0))];
});

/// Play, pause, next and previous, the same from every place that offers
/// them.
final playingActionsProvider = Provider((ref) => PlayingActions(ref));

class PlayingActions {
  const PlayingActions(this._ref);
  final Ref _ref;

  PlayerNotifier get _player => _ref.read(playerProvider.notifier);

  void _start(Song song) =>
      _player.playSong(song, queue: _ref.read(playQueueProvider)(song));

  void playPause() {
    final now = _ref.read(nowPlayingProvider);
    final song = now.song;
    if (song == null || now.loading) return;
    if (!now.live) {
      _start(song);
    } else if (now.failed) {
      _player.retryCurrentSong();
    } else {
      _player.togglePlay();
    }
  }

  /// The next (1) or previous (-1) song of the list, going round at its ends.
  void step(int by) {
    final song = _ref.read(nowPlayingProvider).song;
    if (song == null) return;
    if (_ref.read(roomProvider).isListener) {
      _player.skipNext(); // says who picks the songs
      return;
    }
    final state = _ref.read(playerProvider);
    final list = state.queue;
    final at = list.indexWhere((s) => s.videoId == song.videoId);
    if (_ref.read(nowPlayingProvider).live && at >= 0 && list.length > 1) {
      // Shuffled, the player remembers what came before.
      if (by < 0 && _ref.read(playModeProvider) == NoorPlayMode.shuffle) {
        _player.skipPrevious();
      } else {
        _player.playSong(list[(at + by) % list.length], queue: list);
      }
      return;
    }
    _start(neighbourOf(song, by,
        playlists: _ref.read(playlistProvider),
        liked: _ref.read(likedSongsProvider),
        history: _ref.read(historyProvider),
        onDevice: _ref.read(myMusicProvider),
        album: _ref.read(playingListProvider),
        queued: _ref.read(userQueueProvider)));
  }

  /// A song tapped in the queue: it plays, and the queue goes on from there.
  /// In someone else's room it becomes a wish.
  void playFromQueue(Song song) {
    final list = _ref.read(playerProvider).queue;
    list.any((s) => s.videoId == song.videoId)
        ? _player.playSong(song, queue: list)
        : _start(song);
  }
}
