// A stand-in for the phone's audio player (just_audio's platform side), so
// the playback engine runs in tests exactly as on a phone, minus the sound.
import 'dart:async';

import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';

class FakeAudioPlatform extends JustAudioPlatform {
  final players = <FakePlayer>[];

  /// Songs that fail to load (by part of their address), on every player.
  final failing = <String>{};

  /// How long a load takes (a slow phone, a big file).
  Duration loadTime = Duration.zero;

  /// Every address loaded, across players.
  final loads = <String>[];
  FakePlayer get last => players.last;

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async {
    final p = FakePlayer(request.id, this);
    players.add(p);
    return p;
  }

  @override
  Future<DisposePlayerResponse> disposePlayer(DisposePlayerRequest r) async =>
      DisposePlayerResponse();

  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(
          DisposeAllPlayersRequest r) async =>
      DisposeAllPlayersResponse();
}

class FakePlayer extends AudioPlayerPlatform {
  FakePlayer(super.id, this.platform);
  final FakeAudioPlatform platform;

  final _events = StreamController<PlaybackEventMessage>.broadcast();
  final loads = <String>[];
  var state = ProcessingStateMessage.idle;
  var position = Duration.zero;
  Duration? duration;
  Duration buffered = Duration.zero;
  bool playing = false;

  void _emit() => _events.add(PlaybackEventMessage(
        processingState: state,
        updateTime: DateTime.now(),
        updatePosition: position,
        bufferedPosition: buffered,
        duration: duration,
        icyMetadata: null,
        currentIndex: 0,
        androidAudioSessionId: 1,
      ));

  /// The phone's player reports its buffer growing (every half second
  /// while playing), with nothing else changed.
  void bufferTick(Duration to) {
    buffered = to;
    _events.add(PlaybackEventMessage(
      processingState: state,
      updateTime: DateTime.now(),
      updatePosition: position,
      bufferedPosition: buffered,
      duration: duration,
      icyMetadata: null,
      currentIndex: 0,
      androidAudioSessionId: 1,
    ));
  }

  /// The song plays to its end.
  void finish() {
    position = duration ?? Duration.zero;
    state = ProcessingStateMessage.completed;
    _emit();
  }

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    final m = request.audioSourceMessage.toMap();
    final uri = '${m['uri'] ?? m['children'] ?? m}';
    loads.add(uri);
    platform.loads.add(uri);
    state = ProcessingStateMessage.loading;
    _emit();
    final wait = platform.loadTime;
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    if (platform.failing.any(uri.contains)) {
      state = ProcessingStateMessage.idle;
      _emit();
      throw PlatformExceptionLike('Source error');
    }
    duration = const Duration(minutes: 3);
    buffered = const Duration(seconds: 30);
    position = request.initialPosition ?? Duration.zero;
    state = ProcessingStateMessage.ready;
    _emit();
    return LoadResponse(duration: duration);
  }

  @override
  Future<PlayResponse> play(PlayRequest request) async {
    playing = true;
    _emit();
    return PlayResponse();
  }

  @override
  Future<PauseResponse> pause(PauseRequest request) async {
    playing = false;
    _emit();
    return PauseResponse();
  }

  @override
  Future<SeekResponse> seek(SeekRequest request) async {
    position = request.position ?? Duration.zero;
    _emit();
    return SeekResponse();
  }

  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest r) async =>
      SetVolumeResponse();
  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest r) async =>
      SetSpeedResponse();
  @override
  Future<SetPitchResponse> setPitch(SetPitchRequest r) async =>
      SetPitchResponse();
  @override
  Future<SetSkipSilenceResponse> setSkipSilence(
          SetSkipSilenceRequest r) async =>
      SetSkipSilenceResponse();
  @override
  Future<SetLoopModeResponse> setLoopMode(SetLoopModeRequest r) async =>
      SetLoopModeResponse();
  @override
  Future<SetShuffleModeResponse> setShuffleMode(
          SetShuffleModeRequest r) async =>
      SetShuffleModeResponse();
  @override
  Future<SetShuffleOrderResponse> setShuffleOrder(
          SetShuffleOrderRequest r) async =>
      SetShuffleOrderResponse();
  @override
  Future<SetAndroidAudioAttributesResponse> setAndroidAudioAttributes(
          SetAndroidAudioAttributesRequest r) async =>
      SetAndroidAudioAttributesResponse();
  // The equalizer and loudness effects (five bands, like most phones).
  @override
  Future<AudioEffectSetEnabledResponse> audioEffectSetEnabled(
          AudioEffectSetEnabledRequest r) async =>
      AudioEffectSetEnabledResponse();
  @override
  Future<AndroidLoudnessEnhancerSetTargetGainResponse>
      androidLoudnessEnhancerSetTargetGain(
              AndroidLoudnessEnhancerSetTargetGainRequest r) async =>
          AndroidLoudnessEnhancerSetTargetGainResponse();
  @override
  Future<AndroidEqualizerGetParametersResponse> androidEqualizerGetParameters(
          AndroidEqualizerGetParametersRequest r) async =>
      AndroidEqualizerGetParametersResponse(
        parameters: AndroidEqualizerParametersMessage(
          minDecibels: -15,
          maxDecibels: 15,
          bands: [
            for (var i = 0; i < 5; i++)
              AndroidEqualizerBandMessage(
                index: i,
                lowerFrequency: 60.0 * (1 << (2 * i)),
                upperFrequency: 120.0 * (1 << (2 * i)),
                centerFrequency: 90.0 * (1 << (2 * i)),
                gain: 0,
              ),
          ],
        ),
      );
  @override
  Future<AndroidEqualizerBandSetGainResponse> androidEqualizerBandSetGain(
          AndroidEqualizerBandSetGainRequest r) async =>
      AndroidEqualizerBandSetGainResponse();

  @override
  Future<DisposeResponse> dispose(DisposeRequest r) async {
    playing = false;
    state = ProcessingStateMessage.idle;
    return DisposeResponse();
  }
}

class PlatformExceptionLike implements Exception {
  PlatformExceptionLike(this.message);
  final String message;
  @override
  String toString() => 'PlatformException(abort, $message)';
}
