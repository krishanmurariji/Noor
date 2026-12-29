import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'mixed_queue.dart';
import 'youtube_search_service.dart';
import 'voice_requests.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/song.dart';
import 'app_log.dart';
import 'audio_cache.dart';
import 'audio_quality.dart';
import 'backup_settings.dart';
import 'download_audio_source.dart';
import 'connectivity_probe.dart';
import 'fallback_sources.dart';
import 'latest_wins_runner.dart';
import 'playback_failure.dart';
import 'resolved_stream.dart';
import 'self_test.dart';
import 'song_acquirer.dart';
import 'stream_resolver.dart';
import 'youtube_clients.dart';
import 'webview_js_solver.dart';
import '../platform.dart';

final audioHandlerProvider =
    Provider<NebulaAudioHandler>((ref) => throw UnimplementedError());

// ── Play mode ─────────────────────────────────────────────────────────────────
// repeatAll  — wraps around when queue ends (default)
// repeatOne  — replays the same song forever
// shuffle    — picks a random song on every advance
// sequential — plays to end of queue then stops
enum PlayMode { repeatAll, repeatOne, shuffle, sequential }

/// How many different clients/sources a single song may try before giving up.
const int _kMaxStreamAttempts = 4;

class _LoadRequest {
  final Song song;
  final int tok;
  final Duration? resumeAt;
  final int attempt;
  const _LoadRequest(this.song, this.tok, this.resumeAt, this.attempt);
}

/// The version of the song playing now, for the player's quality label.
class SongVersion {
  const SongVersion(this.kbps, {required this.opus});
  final int kbps;
  final bool opus;

  /// "High · 160 kbps"; a song saved by an older Noor (bitrate unknown,
  /// always the lowest version) is just "Low".
  String get label => kbps <= 0 ? 'Low' : '${qualityName(kbps)} · $kbps kbps';
}

/// Settings key for the song quality (Auto / High / Low).
const kSoundQualityKey = 'noor_sound_quality';

class NebulaAudioHandler extends BaseAudioHandler with SeekHandler {
  /// Android's equalizer, applied to everything Noor plays.
  final AndroidEqualizer equalizer = AndroidEqualizer();
  late final AudioPlayer _player = AudioPlayer(
      audioPipeline:
          AudioPipeline(androidAudioEffects: [if (isAndroid) equalizer]));

  // ── Song quality ──────────────────────────────────────────────────────────
  SoundQuality _quality = SoundQuality.auto;
  SoundQuality get soundQuality => _quality;

  /// The version of the song playing now (null: a phone file, or unknown).
  final ValueNotifier<SongVersion?> version = ValueNotifier(null);

  static const _network = MethodChannel('noor/network');

  Future<NetworkState> _networkState() async {
    final speed = _acquirer.speed.bitsPerSecond;
    try {
      final m = await _network.invokeMapMethod<String, Object?>('info');
      return NetworkState(
        wifi: m?['wifi'] == true,
        dataSaver: m?['saver'] == true,
        speedBps: speed,
      );
    } catch (_) {
      return NetworkState(speedBps: speed); // not on Android: by speed only
    }
  }

  Future<void> setSoundQuality(SoundQuality q) async {
    _quality = q;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(kSoundQualityKey, q.name);
    } catch (_) {}
    nlog('[N] song quality: ${q.label}');
  }

  Future<void> _loadQuality() async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getString(kSoundQualityKey);
      _quality = SoundQuality.values
          .firstWhere((q) => q.name == v, orElse: () => SoundQuality.auto);
    } catch (_) {}
  }

  // ── The phone's own equalizer ─────────────────────────────────────────────
  static const _systemEq = MethodChannel('noor/system_eq');
  int? _session;

  /// Tells Android which audio session is Noor's music, so the phone's own
  /// equalizer (Samsung's, or an equalizer app) applies to it.
  void _followAudioSession() {
    _player.androidAudioSessionIdStream.listen((id) async {
      if (id == null || id == _session) return;
      final old = _session;
      _session = id;
      try {
        if (old != null) {
          await _systemEq.invokeMethod('detach', {'session': old});
        }
        await _systemEq.invokeMethod('attach', {'session': id});
        nlog('[N] audio session $id shared with the phone\'s equalizer');
      } catch (_) {/* not on Android */}
    });
  }

  /// Opens the phone's own equalizer for Noor's music. False if it could not.
  Future<bool> openSystemEqualizer() async {
    try {
      return await _systemEq.invokeMethod<bool>('open',
              {'session': _session ?? _player.androidAudioSessionId ?? 0}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// After the equalizer is switched on or off. On some phones attaching
  /// the equalizer to the sound that is already playing silences it (even
  /// at Flat), and a seek does not help. Reloading the song where it is
  /// gives Android a fresh audio path with the equalizer there from the
  /// start: done at once while playing, or on the next play when paused.
  bool _reloadBeforePlay = false;

  Future<void> refreshAudioPath() async {
    final song = _current;
    if (song == null) return;
    if (!_player.playing) {
      _reloadBeforePlay = true;
      nlog('[N] equalizer: the song reloads when it plays again');
      return;
    }
    nlog('[N] equalizer: reloading the song at ${_player.position}');
    _requestLoad(song, resumeAt: _player.position);
  }

  // ── Wi-Fi upgrades of saved songs ───────────────────────────────────────
  // Saved songs below High are replaced by their best version, quietly:
  // only on Wi-Fi, one at a time, never the song playing, never while YouTube
  // is limiting Noor, favourites first, and slowly (each one is a YouTube
  // lookup, and too many lookups is what makes YouTube limit Noor).
  Timer? _upgradeTimer;
  bool _upgrading = false;
  DateTime _upgradesPausedUntil = DateTime.fromMillisecondsSinceEpoch(0);

  void _startUpgrades() {
    _upgradeTimer ??=
        Timer.periodic(const Duration(seconds: 45), (_) => _upgradeOne());
  }

  Future<void> _upgradeOne() async {
    final cache = _cache;
    if (_upgrading || cache == null) return;
    if (_quality == SoundQuality.low) return;
    if (DateTime.now().isBefore(_upgradesPausedUntil)) return;
    if (_runner.isBusy || _acquirer.isBusy) return;
    if (_resolver.globalCooldownSeconds > 0 || _waitTok != null) return;
    // Only while Noor is on screen: a better copy is a whole download (and
    // YouTube's puzzle solved in a web view), not worth the battery while
    // the phone is in a pocket.
    final life = WidgetsBinding.instance.lifecycleState;
    if (life != null && life != AppLifecycleState.resumed) return;
    final net = await _networkState();
    if (!net.wifi) return;

    final playing = _protectedIds;
    final ids = cache
        .belowKbps(110, first: await _likedIds())
        .where((id) => !playing.contains(id))
        .toList();
    if (ids.isEmpty) return;

    _upgrading = true;
    try {
      final before = cache.kbpsOf(ids.first);
      final ok = await _acquirer.upgrade(ids.first, protect: _protectedIds);
      if (ok) {
        nlog('[N] upgraded a saved song to High ($before → '
            '${cache.kbpsOf(ids.first)} kbps), ${ids.length - 1} left');
      } else if (cache.contains(ids.first) &&
          cache.belowKbps(110).contains(ids.first)) {
        // Failed (not "nothing better"): rest a while before the next one.
        _upgradesPausedUntil = DateTime.now().add(const Duration(minutes: 10));
      }
    } finally {
      _upgrading = false;
    }
  }

  Future<Set<String>> _likedIds() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('nebula_liked');
      if (raw == null) return const {};
      return {
        for (final m in jsonDecode(raw) as List)
          if (m is Map && m['videoId'] is String) m['videoId'] as String
      };
    } catch (_) {
      return const {};
    }
  }

  // Solves YouTube's JavaScript challenges (the "n" parameter / signatures) in
  // an invisible WebView. Without it most streams are throttled to zero bytes
  // or refused with 403.
  late final WebViewEJSSolver _jsSolver =
      WebViewEJSSolver(log: (m) => nlog('[N] $m'));
  // The solver needs a WebView, which only the phones have here; without it
  // the clients that need no JavaScript challenge still play.
  late final YoutubeExplode _yt =
      YoutubeExplode(jsSolver: isMobile ? _jsSolver : null);

  Song? _current;
  List<Song> _queue = [];
  int _idx = 0;

  /// While shuffled: the mixed order. [_queue] is then its list, with the
  /// song that plays first ([_idx] 0).
  MixedQueue? _mix;

  /// Songs the listener put in the queue that have not played yet, and all
  /// that this handler was told about ([setQueued]).
  final _waiting = <String>{};
  final _toldQueued = <String>{};

  /// The ones that came in since the last [setQueueOrder].
  final _newQueued = <String>[];

  @visibleForTesting
  Random random = Random();
  int _tok = 0;

  /// The load token while a new song is being prepared (from the tap until
  /// its audio source is set). Meanwhile the player may still report the
  /// previous song as "playing"; those events must not reach the UI as the
  /// new song playing, or the loading feedback vanishes at once.
  int? _loadingTok;
  bool get _switching => _loadingTok != null && _loadingTok == _tok;

  /// While YouTube is limiting this network, the song the user chose waits
  /// (shown as loading, with a countdown) and starts by itself when the
  /// pause ends, instead of failing. Holds that load's token.
  int? _waitTok;
  int _waitRounds = 0;
  static const _maxWaitRounds = 4; // 20 + 40 + 80 + 160 s, then give up

  /// True while the current song is waiting for YouTube's pause to end.
  bool get isWaitingForYoutube => _waitTok != null && _waitTok == _tok;

  // Current play mode — changed by the UI via setPlayMode().
  PlayMode _playMode = PlayMode.repeatAll;

  // ── Stream resolution ─────────────────────────────────────────────────────
  // androidVr first — bypasses IP-level blocks that hit android/ios/mweb.
  // Order matters (and the resolver then remembers the last one that worked).
  // The first two are yt-dlp's current default clients and the only ones that
  // were not refused (HTTP 403 / "unplayable") on a real device;
  // androidSdkless and mweb are kept as fallbacks. Dead clients (androidVr,
  // ios, tv, android …) were removed: each one costs seconds and one more
  // request to YouTube, which is how rate limiting gets triggered.
  static final _clients = [
    kVisionOsClient, // worked first on the device, and needs no JS challenge
    kTvSamsungClient,
    YoutubeApiClient.androidSdkless,
    YoutubeApiClient.mweb,
  ];

  // The backup source (Piped/Invidious) comes after every YouTube client.
  static final int _kBackupClient = _clients.length;

  late final FallbackStreamFetcher _fallback =
      FallbackStreamFetcher(instances: loadBackupInstances);

  late final StreamResolver<ResolvedStream> _resolver =
      StreamResolver<ResolvedStream>(
    fetch: _fetchStream,
    log: (m) => nlog('[N] resolver: $m'),
    // Generous: the first lookup also loads and runs the JavaScript solver.
    timeouts: const [
      Duration(seconds: 25), // visionos
      Duration(seconds: 40), // tv_samsung (also runs the JS solver)
      Duration(seconds: 30), // androidSdkless
      Duration(seconds: 30), // mweb
      Duration(seconds: 20), // backup source (up to two instances)
    ],
  );

  final ConnectivityProbe _net = ConnectivityProbe();

  Future<ResolvedStream?> _fetchStream(String videoId, int client) async {
    if (client == _kBackupClient) {
      return (await _fallback.fetch(videoId))?.withClient(client);
    }

    nlog('[N] manifest client=$client for $videoId');
    final m = await _yt.videos.streamsClient
        .getManifest(videoId, ytClients: [_clients[client]]);
    if (m.audioOnly.isEmpty) return null;

    // Every plain downloadable version (no HLS/DASH fragments). The version
    // is chosen per song from these by the quality setting (SongAcquirer).
    final usable = m.audioOnly.where((s) => s.fragments.isEmpty).toList();
    if (usable.isEmpty) return null;
    final ua =
        _clients[client].payload['context']?['client']?['userAgent'] as String?;
    final versions = [
      for (final info in usable)
        ResolvedStream(
          url: info.url,
          totalBytes: info.size.totalBytes,
          mimeType: info.codec.mimeType,
          open: () => _yt.videos.streamsClient.get(info),
          clientIndex: client,
          userAgent: ua,
          bitrate: info.bitrate.bitsPerSecond,
          drc: isDrcUrl(info.url),
        )
    ];
    final best = ResolvedStream(
      url: versions.first.url,
      totalBytes: versions.first.totalBytes,
      mimeType: versions.first.mimeType,
      open: versions.first.open,
      clientIndex: client,
      userAgent: ua,
      bitrate: versions.first.bitrate,
      drc: versions.first.drc,
      alternatives: versions.skip(1).toList(),
    ).choose(AudioTier.high);
    nlog('[N] ✓ manifest ok client=$client: '
        '${versions.map((v) => '${v.kbps}k${v.mimeType.contains('webm') ? ' opus' : ' aac'}${v.drc ? ' drc' : ''}').join(', ')}');
    return best;
  }

  // ── Disk cache ────────────────────────────────────────────────────────────
  AudioCache? _cache; // null until ready, or if the disk is unusable
  final Completer<void> _cacheReady = Completer<void>();

  late final SongAcquirer _acquirer = SongAcquirer(
    resolver: _resolver,
    cache: () => _cache,
    log: (m) => nlog('[N] $m'),
  );

  // ── Load pipeline state ───────────────────────────────────────────────────
  // All loads go through this runner: one at a time, newest request wins.
  // The native player therefore never sees overlapping stop()/setAudioSource().
  late final LatestWinsRunner<_LoadRequest> _runner =
      LatestWinsRunner<_LoadRequest>(_runLoad);

  Timer? _retryTimer;
  int _consecutiveFailures =
      0; // songs in a row that failed (reset on success/user action)
  int _midPlayRetries = 0; // mid-song recoveries for the current song
  int _mediaRefusals = 0; // distinct clients whose download got HTTP 403
  int _completedTok = -1; // guards against double "completed" events

  final StreamController<String> _notices = StreamController.broadcast();

  /// Short human-readable messages ("Skipped unavailable song") for the UI.
  Stream<String> get notices => _notices.stream;

  /// Fired whenever the queue or its index is changed by the handler itself.
  final StreamController<void> _queueChanged = StreamController.broadcast();

  /// true when playback found the network gone, false when a song came
  /// over the network again. Feeds the app's offline indicator.
  final StreamController<bool> _offline = StreamController.broadcast();
  Stream<bool> get offlineChanges => _offline.stream;
  Stream<void> get queueChanges => _queueChanged.stream;

  NebulaAudioHandler() {
    _followAudioSession();
    unawaited(_loadQuality());
    _startUpgrades();
    _player.playbackEventStream.listen(
      _broadcast,
      onError: (Object e, StackTrace st) => _onPlayerError(e),
    );
    _player.processingStateStream.listen((s) {
      // Song finished by itself. Ignore while a load is running, and make sure
      // one finished song can only advance the queue once.
      if (s == ProcessingState.completed &&
          !_runner.isBusy &&
          _completedTok != _tok) {
        _completedTok = _tok;
        if (following) {
          // In a room the star decides what comes next.
          nlog('[N] song ended: waiting for the star');
          return;
        }
        skipToNext();
      }
    });

    unawaited(_initCache());
    if (isMobile) {
      unawaited(_jsSolver.warmUp().catchError((Object e) {
        nlog('[N] JS solver could not start: $e');
      }));
    }
  }

  // ── Error from the native player while a song is (or should be) playing ──
  // Typically an expired/throttled stream URL. Re-resolve and resume from the
  // same position a couple of times, then give up on the song and skip it.
  void _onPlayerError(Object e) {
    final kind = classifyPlaybackError(e);
    nlog('[N] player error ($kind): $e');
    if (kind == FailureKind.cancelled) return;
    // A load in progress reports its own failures through exceptions.
    if (_runner.isBusy) return;

    final song = _current;
    if (song == null) return;

    if (kind != FailureKind.permanent && _midPlayRetries < 2) {
      _midPlayRetries++;
      _resolver.invalidate(song.videoId);
      _requestLoad(song, resumeAt: _player.position, attempt: 1);
    } else {
      unawaited(_giveUpOnCurrent(song, kind));
    }
  }

  // ── Cache init ────────────────────────────────────────────────────────────

  Future<void> _initCache() async {
    try {
      final base = await getApplicationSupportDirectory();
      final cache = AudioCache(Directory('${base.path}/nebula_cache'));
      await cache.init();
      _cache = cache;
      nlog('[N] cache ready: ${cache.count} songs, ${cache.totalBytes} bytes');
    } catch (e) {
      // No usable disk → just stream without caching.
      nlog('[N] cache disabled: $e');
    } finally {
      if (!_cacheReady.isCompleted) _cacheReady.complete();
    }
  }

  Future<void> _ensureCache() =>
      _cacheReady.future.timeout(const Duration(seconds: 5), onTimeout: () {});

  Set<String> get _protectedIds => {if (_current != null) _current!.videoId};

  // ── Public getters ────────────────────────────────────────────────────────

  Song? get currentSong => _current;
  List<Song> get songQueue => List.unmodifiable(_queue);
  int get queueIndex => _idx;
  int get songQueueIndex => _idx;
  AudioPlayer get player => _player;
  int get cachedSongCount => _cache?.count ?? 0;

  /// Done once Noor knows which songs are saved; before that [isCached] says
  /// no to all of them.
  Future<void> get cacheReady => _ensureCache();

  /// True when [videoId] is fully downloaded on this device.
  bool isCached(String videoId) => _cache?.contains(videoId) ?? false;
  int get cacheSizeBytes => _cache?.totalBytes ?? 0;
  PlayMode get playMode => _playMode;
  int get globalCooldownSeconds => _resolver.globalCooldownSeconds;

  // ── Voice requests ────────────────────────────────────────────────────────

  late final VoiceRequestResolver _voice = VoiceRequestResolver(
    searchYoutube: (q) => YoutubeSearchService().searchSongs(q),
    phoneSongs: _phoneSongs,
  );

  /// The phone's own music (only readable while the Noor screen is open).
  Future<List<Song>> _phoneSongs() async {
    const channel = MethodChannel('noor/local_music');
    final raw = await channel.invokeListMethod<Map>('list') ?? const [];
    return [
      for (final m in raw)
        if (m['id'] is num && m['uri'] is String)
          Song(
            videoId: 'local_${m['id']}',
            title: (m['title'] as String?) ?? 'Unknown',
            artist: (m['artist'] as String?) ?? '',
            thumbnailUrl: 'localart://${m['id']}',
            localUri: m['uri'] as String,
          ),
    ];
  }

  /// "Play Kesariya on Noor", "play my favorites", "shuffle my Road Trip
  /// playlist", or nothing at all (carry on): from Google Assistant /
  /// Gemini, a home-screen shortcut, or "play when Noor opens".
  @override
  Future<void> playFromSearch(String query,
      [Map<String, dynamic>? extras]) async {
    // From other apps and links: a search, never more.
    if (query.length > 200) query = query.substring(0, 200);
    nlog('[N] voice: "$query"');
    final r = await _voice.resolve(query);
    if (r == null) {
      _notices.add(query.trim().isEmpty
          ? 'Nothing to play yet. Search for a song first.'
          : 'Could not find "${query.trim()}".');
      return;
    }
    if (r.shuffle) setPlayMode(PlayMode.shuffle);
    final start = r.shuffle && r.queue.length > 1
        ? math.Random().nextInt(r.queue.length)
        : r.start;
    nlog(
        '[N] voice → ${r.label} (${r.queue.length} songs${r.shuffle ? ', shuffled' : ''})');
    _notices.add('Playing ${r.label}');
    await playSong(r.queue[start], queue: r.queue, index: start);
  }

  @override
  Future<void> prepareFromSearch(String query,
          [Map<String, dynamic>? extras]) =>
      playFromSearch(query, extras);

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    setPlayMode(shuffleMode == AudioServiceShuffleMode.none
        ? PlayMode.repeatAll
        : PlayMode.shuffle);
    playbackState.add(playbackState.value.copyWith(shuffleMode: shuffleMode));
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    setPlayMode(repeatMode == AudioServiceRepeatMode.one
        ? PlayMode.repeatOne
        : PlayMode.repeatAll);
    playbackState.add(playbackState.value.copyWith(repeatMode: repeatMode));
  }

  @override
  Future<void> fastForward() =>
      seek(_player.position + const Duration(seconds: 30));

  @override
  Future<void> rewind() => seek(_player.position - const Duration(seconds: 10));

  void setPlayMode(PlayMode mode) {
    _playMode = mode;
    nlog('[N] playMode → $mode');
    final current = _current;
    if (following || current == null || _queue.isEmpty) return;
    if (mode == PlayMode.shuffle) {
      if (_mix != null) return;
      _mixUp(_queue, current);
    } else {
      if (_mix == null) return;
      _unmix(current);
    }
    _publishQueue();
    _scheduleNextPrefetch(_tok);
  }

  // ── Shuffle ───────────────────────────────────────────────────────────────

  void _mixUp(List<Song> list, Song current) {
    final mix =
        _mix = MixedQueue(list, current, front: {..._waiting}, random: random);
    _queue = mix.songs;
    _idx = 0;
  }

  /// The list's own order again, around the song that plays. What the
  /// listener queued and has not heard still comes next.
  void _unmix(Song current) {
    final waiting = _queue
        .where((s) => s != current && _waiting.contains(s.videoId))
        .toList();
    _queue = [..._mix!.ordered]..removeWhere(waiting.contains);
    _mix = null;
    _idx = max(0, _queue.indexOf(current));
    _queue.insertAll(_idx + 1, waiting);
  }

  /// [index] of the queue plays now.
  void _goTo(int index) {
    final mix = _mix;
    if (mix == null) {
      _idx = index;
    } else {
      mix.go(index);
      _idx = 0;
    }
  }

  void _forgetQueued() {
    _waiting.clear();
    _toldQueued.clear();
    _newQueued.clear();
  }

  /// The songs the listener has put in the queue ("Add to queue"), told
  /// before [setQueueOrder] brings the list with them in it. Shuffle keeps
  /// them in front until they have played.
  void setQueued(Iterable<String> ids) {
    final all = ids.toSet();
    final fresh = all.difference(_toldQueued)..remove(_current?.videoId);
    _toldQueued
      ..clear()
      ..addAll(all);
    _waiting
      ..retainAll(all)
      ..addAll(fresh);
    _newQueued
      ..removeWhere((id) => !all.contains(id))
      ..addAll(fresh);
  }

  // ── Play / Load ───────────────────────────────────────────────────────────

  Future<void> playSong(Song song, {List<Song>? queue, int index = 0}) {
    final mix = _mix;
    final same = queue != null && MixedQueue.same(_queue, queue);
    if (mix != null && same && _queue.contains(song)) {
      // Another song of the shuffled queue: it goes on from there.
      mix.go(_queue.indexOf(song));
      _idx = 0;
    } else if (queue != null && queue.isNotEmpty) {
      _mix = null;
      if (!same) _forgetQueued();
      _queue = List.from(queue);
      // Trust the song itself, not the caller's index: if it is not in the
      // list (stale UI, deleted entry) it is put in front so the queue and
      // what plays can never disagree.
      final at = _queue.indexOf(song);
      if (at < 0) {
        _queue.insert(0, song);
        _idx = 0;
      } else {
        _idx = at;
      }
      if (_playMode == PlayMode.shuffle && !following) _mixUp(_queue, song);
    } else if (mix != null) {
      if (!_queue.contains(song)) {
        _queue.add(song);
        mix.ordered.add(song);
      }
      _goTo(_queue.indexOf(song));
    } else if (!_queue.contains(song)) {
      _queue.add(song);
      _idx = _queue.length - 1;
    } else {
      _idx = _queue.indexOf(song);
    }
    _resetFailureCounters();
    _requestLoad(song);
    _queueChanged.add(null);
    return _runner.idle;
  }

  void _resetFailureCounters() {
    _waitRounds = 0;
    _consecutiveFailures = 0;
    _midPlayRetries = 0;
    _mediaRefusals = 0;
  }

  /// Entry point for every load. Synchronous and cheap: it only records the
  /// request and publishes the new song to the UI immediately.
  void _requestLoad(Song song, {Duration? resumeAt, int attempt = 0}) {
    _reloadBeforePlay = false; // a new load builds a fresh audio path anyway
    final tok = ++_tok;
    _loadingTok = tok;
    _retryTimer?.cancel();
    // Stop moving bytes for whatever the user just left behind.
    _acquirer.cancelAll();
    _current = song;
    _waiting.remove(song.videoId);

    // Still "playing" while the next song loads: telling Android "not
    // playing" takes away the music notification's protection, and in the
    // background it can't come back, so Android treats Noor like any other
    // background app and closes it (EXCESSIVE CPU).
    playbackState.add(playbackState.value.copyWith(
        processingState: AudioProcessingState.loading,
        playing: true,
        queueIndex: _idx));
    mediaItem.add(MediaItem(
      id: song.videoId,
      title: song.title,
      artist: song.artist,
      artUri: song.thumbnailUrl.startsWith('http')
          ? Uri.tryParse(song.thumbnailUrl)
          : null,
    ));

    _runner.submit(_LoadRequest(song, tok, resumeAt, attempt));
  }

  /// Runs on the single worker. Never overlaps with another load.
  Future<void> _runLoad(_LoadRequest req, RunContext ctx) async {
    final song = req.song;
    bool live() => ctx.isCurrent && _tok == req.tok;
    var usedDiskCache = false;

    try {
      nlog('[N] ▶ ${song.title} (attempt ${req.attempt})');
      if (!song.isPlayable) {
        // Corrupt or tampered entry: skip it, never hand it to the network or disk.
        throw const ResolveFailure(FailureKind.permanent);
      }
      try {
        await _player.stop();
      } catch (e) {
        nlog('[N] stop() before load ignored: $e');
      }
      if (!live()) return;

      // A music file on the phone: play it straight from Android's media
      // library. It never touches YouTube, the resolver or the disk cache.
      if (song.isLocal) {
        await _player.setAudioSource(AudioSource.uri(Uri.parse(song.localUri!)),
            initialPosition: req.resumeAt);
        if (!live()) return;
        _loadingTok = null;
        unawaited(_player.play().catchError((Object e) {
          if (live()) _onPlayerError(e);
        }));
        _consecutiveFailures = 0;
        version.value = null;
        nlog('[N] ✓ started (phone file): ${song.title}');
        _scheduleNextPrefetch(req.tok);
        return;
      }

      await _ensureCache();
      if (!live()) return;

      final net = await _networkState();
      final tier = tierFor(_quality, net);
      if (!live()) return;
      final got = await _acquirer.acquire(
        song.videoId,
        superseded: ctx.superseded,
        protect: _protectedIds,
        tier: tier,
        whileDownloading: true,
      );
      if (!live()) return;
      usedDiskCache = got.fromCache;
      final download = got.download;
      final AudioSource source = got.file != null
          ? AudioSource.file(got.file!.path)
          : download != null
              ? DownloadAudioSource(download, mimeType: got.mimeType)
              : AudioSource.uri(got.url!,
                  headers: got.headers.isEmpty ? null : got.headers);
      nlog('[N] quality: ${_quality.label} → ${tier.name}'
          '${net.wifi ? ' (Wi-Fi)' : ''}'
          '${net.speedBps == null ? '' : ' ~${(net.speedBps! / 1e6).toStringAsFixed(1)} Mbit/s'}; '
          '${got.fromCache ? 'saved copy' : 'download'} ${got.kbps} kbps');

      await _player.setAudioSource(source, initialPosition: req.resumeAt);
      if (!live()) return;
      _loadingTok = null;

      // IMPORTANT: play() only completes when playback pauses or ends, so it
      // must NOT be awaited here or the worker would be blocked for the whole
      // song and skipping would stall.
      unawaited(_player.play().catchError((Object e) {
        if (live()) _onPlayerError(e);
      }));

      _consecutiveFailures = 0;
      version.value = got.kbps > 0
          ? SongVersion(got.kbps,
              opus: (got.file?.path.endsWith('.webm') ?? false) ||
                  got.mimeType.contains('webm'))
          : (got.fromCache ? const SongVersion(0, opus: false) : null);
      if (!usedDiskCache) _offline.add(false); // it came over the network
      nlog('[N] ✓ started: ${song.title}');
      _scheduleNextPrefetch(req.tok);
    } on AcquireSuperseded {
      return; // the user moved on; nothing to report
    } catch (e, st) {
      _acquirer.cancelActive();
      if (!live()) return; // superseded: whatever happened is irrelevant now
      _loadingTok = null; // failure handling below reports its own state
      if (e is DownloadFailure) {
        nlog('[N] download failed: $e');
        unawaited(_handleDownloadFailure(req, e));
        return;
      }
      var kind = e is ResolveFailure ? e.kind : classifyPlaybackError(e);
      nlog('[N] load failed ($kind): $e\n$st');
      if (kind == FailureKind.cancelled) kind = FailureKind.transient;
      // A phone file that will not play (deleted, unreadable) will not fix
      // itself, and the network has nothing to do with it: skip it.
      if (song.isLocal) kind = FailureKind.permanent;
      if (usedDiskCache)
        unawaited(_cache?.remove(song.videoId)); // maybe corrupt
      unawaited(_handleLoadFailure(req, kind));
    }
  }

  /// The stream a client handed out could not be downloaded. Penalize that
  /// client for a while and immediately try the next one, so a client that
  /// returns addresses YouTube refuses to serve cannot wedge playback.
  Future<void> _handleDownloadFailure(
      _LoadRequest req, DownloadFailure f) async {
    final song = req.song;

    // A server that answered "403" proves we are online, so skip the offline
    // probe. Two different clients refused by the media server means YouTube is
    // refusing audio for this device/network: more attempts cannot help and
    // each one asks YouTube again (which is how rate limiting gets triggered).
    final status = httpStatusInCause(f.cause);
    if (status == 403) {
      _mediaRefusals++;
      if (_mediaRefusals >= 2) {
        if (_tok != req.tok) return;
        _notices.add(
            'The music server refused the audio download (HTTP 403) for this '
            'device or network. Nothing is wrong with your connection.');
        _setError();
        return;
      }
    }
    if (status == null && !await _net.isOnline()) {
      if (_tok != req.tok) return;
      _handleOffline(song, req.tok, resumeAt: req.resumeAt);
      return;
    }
    if (_tok != req.tok) return;

    // DNS / connection errors are the network's fault, not this client's:
    // do not burn through the other clients (each one costs seconds).
    if (classifyPlaybackError(f.cause) == FailureKind.network) {
      await _handleLoadFailure(req, FailureKind.network);
      return;
    }

    _resolver.invalidate(song.videoId);
    _resolver.penalize(f.client, const Duration(minutes: 5));
    if (req.attempt + 1 < _kMaxStreamAttempts) {
      _requestLoad(song, resumeAt: req.resumeAt, attempt: req.attempt + 1);
    } else {
      await _giveUpOnCurrent(song, FailureKind.transient);
    }
  }

  // ── Failure policy ────────────────────────────────────────────────────────
  // offline      → never burn retries or skip: play downloaded songs, or wait
  //                and resume automatically when the network returns
  // permanent    → skip the song right away
  // rateLimited  → stop and surface the countdown (retrying now makes it worse)
  // transient    → retry with backoff (max 2 retries), then skip
  Future<void> _handleLoadFailure(_LoadRequest req, FailureKind kind) async {
    final song = req.song;
    _resolver.invalidate(song.videoId);

    if (kind != FailureKind.permanent &&
        kind != FailureKind.rateLimited &&
        !await _net.isOnline()) {
      if (_tok != req.tok) return;
      _handleOffline(song, req.tok, resumeAt: req.resumeAt);
      return;
    }
    if (_tok != req.tok) return;

    if (kind == FailureKind.network) {
      // We can reach the internet in general (checked above) but not YouTube:
      // typically broken DNS on this Wi-Fi. Skipping songs would not help.
      _notices
          .add("Can't reach the music server from this network (DNS/connection "
              'failed). Try mobile data or a different DNS.');
      _setError();
      return;
    }
    if (kind == FailureKind.rateLimited) {
      // YouTube answered (so we ARE online) but is limiting this network.
      final wait = _resolver.globalCooldownSeconds;
      if (wait > 0 && _waitRounds < _maxWaitRounds) {
        _waitFor(req, wait);
        return;
      }
      _notices.add('The music server is limiting requests from your network'
          '${wait > 0 ? ' — retrying in ${wait}s' : ''}');
      _setError();
      return;
    }
    if (kind == FailureKind.transient && req.attempt < 2) {
      final delay = retryDelay(req.attempt);
      nlog('[N] retry in ${delay.inMilliseconds}ms');
      final tok = req.tok;
      _retryTimer?.cancel();
      _retryTimer = Timer(delay, () {
        // Only retry if nothing newer has happened in the meantime.
        if (_tok == tok && _current == song) {
          _requestLoad(song, resumeAt: req.resumeAt, attempt: req.attempt + 1);
        }
      });
      return;
    }
    await _giveUpOnCurrent(song, kind);
  }

  /// The current song cannot be played: move on instead of showing a dead end.
  Future<void> _giveUpOnCurrent(Song song, FailureKind kind) async {
    final tok = _tok;
    if (kind != FailureKind.permanent && !await _net.isOnline()) {
      if (_tok != tok) return;
      _handleOffline(song, tok, resumeAt: _player.position);
      return;
    }
    if (_tok != tok) return;

    _consecutiveFailures++;
    final canSkip =
        _queue.length > 1 && _consecutiveFailures < min(_queue.length, 5);
    if (canSkip && !following && _advance(forced: true)) {
      _notices.add('Skipped "${song.title}" — unavailable');
      _midPlayRetries = 0;
      _requestLoad(_queue[_idx]);
      _queueChanged.add(null);
    } else {
      _notices.add('Could not play "${song.title}"');
      _setError();
    }
  }

  /// No network. Keep the music going from downloaded songs if any exist in
  /// the queue; otherwise wait quietly and resume this song when we are back.
  void _handleOffline(Song song, int tok, {Duration? resumeAt}) {
    _offline.add(true);
    final cache = _cache;
    if (cache != null && _queue.length > 1) {
      for (var step = 1; step < _queue.length; step++) {
        final i = (_idx + step) % _queue.length;
        if (cache.contains(_queue[i].videoId)) {
          nlog('[N] offline → playing downloaded "${_queue[i].title}"');
          _notices.add('Offline — playing downloaded songs');
          _goTo(i);
          _resetFailureCounters();
          _requestLoad(_queue[_idx]);
          _queueChanged.add(null);
          return;
        }
      }
    }

    nlog('[N] offline → waiting for connection');
    _notices.add('No connection — will resume when back online');
    _setError();
    unawaited(() async {
      final back = await _net.waitUntilOnline(isCancelled: () => _tok != tok);
      if (!back || _tok != tok) return;
      nlog('[N] back online → resuming "${song.title}"');
      _offline.add(false);
      _resetFailureCounters();
      _requestLoad(song, resumeAt: resumeAt);
    }());
  }

  /// Keeps [req]'s song as the one that is loading and starts it by itself
  /// once YouTube's pause has ended. Tapping another song, stop or pause
  /// cancels the wait (they all change the token or clear the timer).
  void _waitFor(_LoadRequest req, int seconds) {
    _waitRounds++;
    final tok = req.tok;
    _waitTok = tok;
    _loadingTok = tok; // keep reporting "loading" while the player is idle
    nlog('[N] The music server busy → "${req.song.title}" waits ${seconds}s, '
        'then starts by itself (round $_waitRounds)');
    _notices
        .add('The music server is busy for your network. This song starts by '
            'itself in ${seconds}s.');
    playbackState.add(playbackState.value.copyWith(
        processingState: AudioProcessingState.loading, playing: false));
    _retryTimer?.cancel();
    _retryTimer = Timer(Duration(seconds: seconds, milliseconds: 300), () {
      if (_tok != tok || _current != req.song) return;
      _waitTok = null;
      nlog('[N] The music server pause over → starting "${req.song.title}"');
      _requestLoad(req.song, resumeAt: req.resumeAt);
    });
  }

  /// Pause while waiting: stop waiting; the song stays, play retries it.
  void _cancelWait() {
    _retryTimer?.cancel();
    _waitTok = null;
    _loadingTok = null;
    nlog('[N] waiting for the music server cancelled (paused)');
    _setError();
  }

  void _setError() {
    playbackState.add(playbackState.value
        .copyWith(processingState: AudioProcessingState.error, playing: false));
  }

  // ── Next-song prefetch ────────────────────────────────────────────────────
  // Runs only when the user is not actively changing songs, and never competes
  // with the current song's download for bandwidth: it waits for that to finish.
  //   1. resolve the next song's stream (shared/de-duplicated with any play)
  //   2. download it fully into the disk cache
  void _scheduleNextPrefetch(int ptok) {
    if (_queue.length < 2) return;
    final next = _queue[(_idx + 1) % _queue.length];
    if (next.isLocal) return; // already on the phone
    final cache = _cache;
    if (cache == null || cache.contains(next.videoId)) return;
    if (_resolver.globalCooldownSeconds > 0) return; // do not add load

    unawaited(() async {
      // Let the current song finish downloading first, then wait a moment.
      await _acquirer.activeSettled();
      await Future<void>.delayed(const Duration(seconds: 2));
      if (_tok != ptok || _runner.isBusy) return;
      if (cache.contains(next.videoId)) return;

      nlog('[N] prefetch: ${next.title}');
      final tier = tierFor(_quality, await _networkState());
      final ok = await _acquirer.prefetch(next.videoId,
          protect: _protectedIds, tier: tier);
      if (ok && _tok == ptok) nlog('[N] prefetch done: ${next.title}');
    }());
  }

  // ── Self-test ─────────────────────────────────────────────────────────────

  /// Runs the real song pipeline once for a known video and reports each stage.
  Future<List<SelfTestStep>> selfTest() => runSelfTest(
        acquirer: _acquirer,
        cache: () => _cache,
        ensureCache: _ensureCache,
      );

  // ── Cache management ──────────────────────────────────────────────────────

  Future<void> clearCache() async {
    _resolver.clear();
    await _cache?.clear(protect: _protectedIds);
  }

  // ── AudioHandler overrides ────────────────────────────────────────────────

  @override
  Future<void> play() async {
    // Waiting for YouTube: the song starts by itself when the pause ends.
    if (isWaitingForYoutube) return;
    final song = _current;
    if (_reloadBeforePlay && song != null) {
      _reloadBeforePlay = false;
      _requestLoad(song, resumeAt: _player.position); // plays when ready
      return;
    }
    // just_audio's play() completes only when playback pauses/ends; don't await.
    unawaited(_player.play());
  }

  @override
  Future<void> pause() async {
    if (isWaitingForYoutube) return _cancelWait();
    return _player.pause();
  }

  @override
  Future<void> seek(Duration position) {
    final total = _player.duration;
    var target = position < Duration.zero ? Duration.zero : position;
    if (total != null && target > total) target = total;
    return _player.seek(target);
  }

  @override
  Future<void> stop() async {
    _tok++;
    _runner.cancel();
    _retryTimer?.cancel();
    _acquirer.cancelAll();
    try {
      await _player.stop();
    } catch (_) {}
    playbackState.add(playbackState.value
        .copyWith(processingState: AudioProcessingState.idle, playing: false));
  }

  /// Stops and forgets the current song (the user deleted it): afterwards
  /// nothing is playing, queued or shown in the notification.
  Future<void> stopAndForget() async {
    await stop();
    _current = null;
    _queue = [];
    _idx = 0;
    _mix = null;
    _forgetQueued();
    mediaItem.add(null);
    queue.add(const []);
    _queueChanged.add(null);
    nlog('[N] current song removed: stopped and cleared');
  }

  /// Moves [_idx] to the next song according to [_playMode].
  /// Returns false when there is nothing to advance to (end of a sequential queue).
  /// [forced] is used after a failure: repeat-one must not retry a dead song forever.
  bool _advance({bool forced = false}) {
    if (_queue.isEmpty) return false;
    var mode = _playMode;
    if (forced && mode == PlayMode.repeatOne) mode = PlayMode.repeatAll;
    switch (mode) {
      case PlayMode.repeatOne:
        return true;
      case PlayMode.shuffle:
        // The order was decided before: the next one is the one shown.
        if (_queue.length > 1) _goTo((_idx + 1) % _queue.length);
        return true;
      case PlayMode.sequential:
        if (_idx < _queue.length - 1) {
          _idx++;
          return true;
        }
        return false;
      case PlayMode.repeatAll:
        _idx = (_idx + 1) % _queue.length;
        return true;
    }
  }

  // Skips only move the index and queue a load. Ten rapid taps move the index
  // ten times but cause a single load of the final song.
  @override
  Future<void> skipToNext() async {
    if (_queue.isEmpty) return;
    _resetFailureCounters();
    if (_advance()) {
      _requestLoad(_queue[_idx]);
      _queueChanged.add(null);
    } else {
      nlog('[N] sequential: end of queue, stopping');
      await stop();
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (_queue.isEmpty) return;
    _resetFailureCounters();
    if (_mix case final mix?) {
      mix.back();
    } else {
      _idx = (_idx - 1 + _queue.length) % _queue.length;
    }
    _requestLoad(_queue[_idx]);
    _queueChanged.add(null);
  }

  // ── Queue editing (keeps the real playback queue in sync with the UI) ─────

  /// [newIndex] is the position after the item has been removed (as the UI
  /// already adjusts it for ReorderableListView).
  /// Takes [songs] as the new play order (Up next was rearranged), keeping
  /// the current song playing where it now stands.
  void setQueueOrder(List<Song> songs) {
    final current = _current;
    if (current == null || !songs.contains(current)) return;
    if (_mix case final mix?) {
      mix.follow(songs, queued: [..._newQueued], waiting: _waiting);
    } else {
      _queue = List.of(songs);
      _idx = _queue.indexOf(current);
    }
    _newQueued.clear();
    _publishQueue();
  }

  /// Only what comes after the current song, in the order of [songs]. The
  /// list's own order (what "in order" brings back) stays.
  void setUpcoming(List<Song> songs) {
    final current = _current;
    if (current == null || following) return;
    final after = songs.where((s) => s != current).toList();
    if (_mix case final mix?) {
      mix.arrange(after);
    } else {
      // As many as before stay in front of it: they come after the last one.
      final behind = max(0, after.length - _idx);
      _queue = [...after.skip(behind), current, ...after.take(behind)];
      _idx = after.length - behind;
    }
    _publishQueue();
    _scheduleNextPrefetch(_tok);
  }

  /// Listening in a room: the star picks every song, so this phone never
  /// moves on by itself (a song ending, or failing, just waits).
  bool following = false;

  /// While following: what plays after this song in the room, so the next
  /// one downloads ahead like any queue.
  void followQueue(List<Song> upcoming) {
    final cur = _current;
    if (cur == null) return;
    final next = [cur, ...upcoming.where((s) => s != cur && !s.isLocal)];
    if (next.length == _queue.length &&
        Iterable.generate(next.length).every((i) => next[i] == _queue[i])) {
      return;
    }
    _mix = null;
    _queue = next;
    _idx = 0;
    _publishQueue();
    _scheduleNextPrefetch(_tok);
  }

  /// Plays [song] after the current one (a room request accepted).
  void insertNext(Song song) {
    _queue.remove(song);
    final current = _current;
    if (current != null) _idx = max(0, _queue.indexOf(current));
    _queue.insert(_queue.isEmpty ? 0 : _idx + 1, song);
    if (_mix case final mix? when !mix.ordered.contains(song)) {
      mix.ordered.insert(mix.ordered.indexOf(mix.current) + 1, song);
    }
    _publishQueue();
  }

  /// Adds [song] at the end of what plays.
  void append(Song song) {
    if (_queue.contains(song)) return;
    _queue.add(song);
    _mix?.ordered.add(song);
    _publishQueue();
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    final current = _current;
    final item = _queue.removeAt(oldIndex);
    _queue.insert(newIndex.clamp(0, _queue.length), item);
    if (current != null) {
      final i = _queue.indexOf(current);
      if (i >= 0) _idx = i;
    }
    _publishQueue();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length) return;
    final removingCurrent = index == _idx;
    final removed = _queue.removeAt(index);
    _mix?.ordered.remove(removed);

    if (_queue.isEmpty) {
      _idx = 0;
      _publishQueue();
      unawaited(stop());
      return;
    }
    if (index < _idx) {
      _idx--;
    } else if (removingCurrent) {
      _idx =
          _idx.clamp(0, _queue.length - 1); // next song slides into this slot
    }
    _publishQueue();
    if (removingCurrent) {
      _resetFailureCounters();
      _requestLoad(_queue[_idx]);
    }
  }

  void _publishQueue() {
    queue.add(_queue
        .map((s) => MediaItem(
              id: s.videoId,
              title: s.title,
              artist: s.artist,
              artUri: s.thumbnailUrl.startsWith('http')
                  ? Uri.tryParse(s.thumbnailUrl)
                  : null,
            ))
        .toList());
    _queueChanged.add(null);
  }

  void _broadcast(PlaybackEvent e) {
    final switching = _switching;
    // Loading the next song counts as playing (see _requestLoad); waiting
    // for YouTube doesn't.
    final playing = switching ? !isWaitingForYoutube : _player.playing;
    final next = playbackState.value.copyWith(
      controls: [
        MediaControl.skipToPrevious,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
      ],
      // What voice assistants (Google Assistant, Gemini) and car / watch
      // controls may ask of Noor.
      systemActions: const {
        MediaAction.seek,
        MediaAction.skipToNext,
        MediaAction.skipToPrevious,
        MediaAction.playFromSearch,
        MediaAction.prepareFromSearch,
        MediaAction.setShuffleMode,
        MediaAction.setRepeatMode,
        MediaAction.fastForward,
        MediaAction.rewind,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: switching
          ? AudioProcessingState.loading
          : const {
              ProcessingState.idle: AudioProcessingState.idle,
              ProcessingState.loading: AudioProcessingState.loading,
              ProcessingState.buffering: AudioProcessingState.buffering,
              ProcessingState.ready: AudioProcessingState.ready,
              ProcessingState.completed: AudioProcessingState.completed,
            }[_player.processingState]!,
      playing: playing,
      updatePosition: switching ? Duration.zero : _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: _idx,
    );
    if (sameForControls(playbackState.value, next)) return;
    playbackState.add(next);
  }

  /// The player reports every half second while playing (its buffer grew).
  /// Android's media controls work out the position by themselves, so
  /// only real changes go to them: fewer wake-ups for the whole app.
  @visibleForTesting
  static bool sameForControls(PlaybackState was, PlaybackState now) {
    if (was.playing != now.playing ||
        was.processingState != now.processingState ||
        was.queueIndex != now.queueIndex ||
        was.speed != now.speed ||
        was.controls.length != now.controls.length) {
      return false;
    }
    for (var i = 0; i < was.controls.length; i++) {
      if (was.controls[i].action != now.controls[i].action) return false;
    }
    // Where the controls think the song is vs where it is (a seek, a stall).
    final drift = (was.position - now.updatePosition).inMilliseconds.abs();
    if (drift > 1000) return false;
    final buffered =
        (was.bufferedPosition - now.bufferedPosition).inMilliseconds.abs();
    return buffered < 10000;
  }

  @override
  Future<void> onTaskRemoved() async {
    // The user swiped the app away. Stop cleanly but do NOT dispose the player
    // or the YouTube client: Android may keep this process (and handler) alive
    // and the next launch would then reuse a dead one.
    _runner.cancel();
    _retryTimer?.cancel();
    _acquirer.cancelAll();
    await _cache?.flush();
    await stop();
  }
}
