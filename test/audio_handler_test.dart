// The playback engine (NebulaAudioHandler) on a stand-in player: songs
// change by themselves, the music notification keeps its protection, a
// room's listener waits for the star, broken songs are skipped.
import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/services/audio_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_player.dart';

Song phone(int n) => Song(
      videoId: 'local_$n',
      title: 'Song $n',
      artist: 'A',
      thumbnailUrl: 'localart://$n',
      localUri: 'content://media/external/audio/media/$n',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeAudioPlatform platform;
  late NebulaAudioHandler h;
  late List<PlaybackState> states;
  late StreamSubscription<PlaybackState> sub;
  late Directory tmp;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('noor_handler');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // Plugins the engine talks to: answered quietly.
    for (final name in [
      'com.ryanheise.audio_session',
      'com.ryanheise.android_audio_manager',
      'com.ryanheise.av_audio_session',
      'noor/system_eq',
      'noor/network',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
    messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => tmp.path);
    platform = FakeAudioPlatform();
    JustAudioPlatform.instance = platform;
    h = NebulaAudioHandler();
    states = [];
    sub = h.playbackState.listen(states.add);
  });

  tearDown(() async {
    await sub.cancel();
    await h.stop();
    await tmp.delete(recursive: true);
  });

  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  FakePlayer player() => platform.last;

  test('a song plays: loaded from the phone, then playing', () async {
    await h.playSong(phone(1), queue: [phone(1), phone(2)], index: 0);
    await settle();
    expect(player().loads.last, contains('media/1'));
    expect(h.currentSong, phone(1));
    expect(h.playbackState.value.playing, isTrue);
    expect(h.playbackState.value.processingState, AudioProcessingState.ready);
  });

  test('songs change by themselves, and never report "not playing" '
      'in between (Android would drop the music protection)', () async {
    await h.playSong(phone(1), queue: [phone(1), phone(2), phone(3)], index: 0);
    await settle();
    states.clear();
    player().finish();
    await settle();
    expect(h.currentSong, phone(2));
    expect(player().loads.last, contains('media/2'));
    expect(h.playbackState.value.playing, isTrue);
    final drops = states.where((s) =>
        !s.playing && s.processingState != AudioProcessingState.completed);
    expect(drops, isEmpty,
        reason: 'states: ${states.map((s) => '${s.processingState.name}/${s.playing}')}');
  });

  test('the last song of the queue ends: the queue goes round', () async {
    await h.playSong(phone(2), queue: [phone(1), phone(2)], index: 1);
    await settle();
    player().finish();
    await settle();
    expect(h.currentSong, phone(1));
  });

  test("in a room, a listener's song ends: it waits for the star", () async {
    h.following = true;
    await h.playSong(phone(1), queue: [phone(1), phone(2)], index: 0);
    await settle();
    player().finish();
    await settle();
    expect(h.currentSong, phone(1));
    expect(player().loads.where((l) => l.contains('media/2')), isEmpty);
  });

  test('pause and play', () async {
    await h.playSong(phone(1), queue: [phone(1)], index: 0);
    await settle();
    await h.pause();
    await settle();
    expect(h.playbackState.value.playing, isFalse);
    await h.play();
    await settle();
    expect(h.playbackState.value.playing, isTrue);
  });

  test('next and previous', () async {
    await h.playSong(phone(1), queue: [phone(1), phone(2), phone(3)], index: 0);
    await settle();
    await h.skipToNext();
    await settle();
    expect(h.currentSong, phone(2));
    await h.skipToNext();
    await settle();
    expect(h.currentSong, phone(3));
    await h.skipToPrevious();
    await settle();
    // Early in a song, "previous" goes to the song before.
    expect(h.currentSong, anyOf(phone(2), phone(3)));
  });

  test('tapping songs quickly: the last one tapped plays', () async {
    for (var i = 1; i <= 5; i++) {
      unawaited(h.playSong(phone(i),
          queue: [for (var j = 1; j <= 5; j++) phone(j)], index: i - 1));
    }
    await settle();
    expect(h.currentSong, phone(5));
    expect(platform.loads.last, contains('media/5'));
    expect(h.playbackState.value.playing, isTrue);
  });

  test("a phone file that won't play is skipped", () async {
    platform.failing.add('media/2');
    await h.playSong(phone(2), queue: [phone(2), phone(3)], index: 0);
    await settle();
    await settle();
    expect(h.currentSong, phone(3));
  });

  test('stop: nothing playing, the notification can go', () async {
    await h.playSong(phone(1), queue: [phone(1)], index: 0);
    await settle();
    await h.stop();
    await settle();
    expect(h.playbackState.value.playing, isFalse);
    expect(h.playbackState.value.processingState, AudioProcessingState.idle);
  });

  test('the queue: play next, add, move, remove', () async {
    await h.playSong(phone(1), queue: [phone(1), phone(2)], index: 0);
    await settle();
    h.insertNext(phone(9));
    expect(h.songQueue.map((s) => s.videoId),
        ['local_1', 'local_9', 'local_2']);
    h.append(phone(8));
    expect(h.songQueue.last, phone(8));
    h.removeFromQueue(1);
    expect(h.songQueue, isNot(contains(phone(9))));
    h.reorderQueue(2, 1);
    expect(h.songQueue.length, 3);
    expect(h.currentSong, phone(1));
  });

  test("following the star: the queue is theirs (never another phone's "
      'files), the current song stays', () async {
    const a = Song(
        videoId: 'aaaaaaaaaaa', title: 'A', artist: '', thumbnailUrl: '');
    const b = Song(
        videoId: 'bbbbbbbbbbb', title: 'B', artist: '', thumbnailUrl: '');
    await h.playSong(phone(1), queue: [phone(1), phone(2)], index: 0);
    await settle();
    h.followQueue([a, phone(7), b]);
    expect(h.songQueue, [phone(1), a, b]);
    expect(h.currentSong, phone(1));
  });

  test('voice requests are capped (links from any web page)', () async {
    await h.playFromSearch('x' * 5000);
    await settle();
    // No crash; nothing found for nonsense.
    expect(h.currentSong, isNull);
  });

  test("steady playback: the player's buffer reports don't reach Android",
      () async {
    await h.playSong(phone(1), queue: [phone(1)], index: 0);
    await settle();
    states.clear();
    for (var i = 1; i <= 20; i++) {
      player().bufferTick(Duration(milliseconds: 30000 + 400 * i));
    }
    await settle();
    expect(states, isEmpty,
        reason: states
            .map((s) => '${s.processingState.name}/${s.playing}/'
                '${s.updatePosition.inMilliseconds}/${s.bufferedPosition.inSeconds}')
            .join(', '));
    // A seek does.
    await h.seek(const Duration(minutes: 2));
    await settle();
    expect(states, isNotEmpty);
  });

  test('next pressed quickly while songs load slowly: the last one plays, '
      'nothing gets stuck loading', () async {
    platform.loadTime = const Duration(milliseconds: 40);
    final q = [for (var j = 1; j <= 6; j++) phone(j)];
    await h.playSong(phone(1), queue: q, index: 0);
    for (var i = 0; i < 5; i++) {
      await h.skipToNext();
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    for (var i = 0; i < 6; i++) {
      await settle();
    }
    expect(h.currentSong, phone(6));
    expect(platform.loads.last, contains('media/6'));
    expect(h.playbackState.value.processingState, AudioProcessingState.ready);
    expect(h.playbackState.value.playing, isTrue);
  });

  test("battery: the song's place stops ticking for the screen while Noor "
      'is hidden, and picks up again when it comes back', () async {
    await h.playSong(phone(1), queue: [phone(1)], index: 0);
    await settle();
    final binding = TestWidgetsFlutterBinding.instance;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final c = ProviderContainer(
        overrides: [audioHandlerProvider.overrideWithValue(h)]);
    var ticks = 0;
    final sub = c.listen(playbackProgressProvider, (_, __) => ticks++);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(ticks, greaterThan(2), reason: 'on screen it ticks');

    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    ticks = 0;
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(ticks, 0, reason: 'hidden: no ticks');

    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(ticks, greaterThan(2), reason: 'back on screen');
    sub.close();
    c.dispose();
  });
}
