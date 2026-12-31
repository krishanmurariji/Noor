// Android takes the music notification's protection away at times while the
// music goes on, and closes Noor later. Noor has to ask for it again.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/services/app_log.dart';
import 'package:noor/services/music_guard.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  const exits = MethodChannel('noor/exits'),
      net = MethodChannel('noor/network');
  final guard = MusicGuard.instance;
  late int asked;
  String? answer;
  var plays = true;

  setUp(() async {
    asked = 0;
    answer = null;
    plays = true;
    messenger.setMockMethodCallHandler(net, (_) async => null);
    messenger.setMockMethodCallHandler(exits, (call) async {
      expect(call.method, 'protect');
      asked++;
      return answer;
    });
    guard.playing = () => plays;
    await guard.start();
  });
  tearDown(() {
    guard.stop();
    guard.playing = null;
    messenger.setMockMethodCallHandler(net, null);
    messenger.setMockMethodCallHandler(exits, null);
  });

  Future<void> go(AppLifecycleState s) async {
    binding.handleAppLifecycleStateChanged(s);
    await Future<void>.delayed(Duration.zero);
  }

  test('asked for when Noor leaves the front and comes back', () async {
    await go(AppLifecycleState.resumed);
    asked = 0;
    await go(AppLifecycleState.inactive);
    expect(asked, 1);
    await go(AppLifecycleState.hidden);
    await go(AppLifecycleState.paused);
    final away = asked;
    await go(AppLifecycleState.hidden);
    await go(AppLifecycleState.inactive);
    await go(AppLifecycleState.resumed);
    expect(asked, greaterThan(away));
  });

  test('never while nothing plays', () async {
    plays = false;
    await go(AppLifecycleState.resumed);
    await go(AppLifecycleState.inactive);
    await guard.renew();
    expect(asked, 0);
  });

  test('a refusal is written down once', () async {
    answer = 'ForegroundServiceStartNotAllowedException';
    await guard.renew();
    await guard.renew();
    expect(asked, 2);
    expect(
        AppLog.instance.lines.where((l) => l.contains('refused: Foreground')),
        hasLength(1));
  });

  test('the audio service still has the step that is called by name', () {
    final packages =
        jsonDecode(File('.dart_tool/package_config.json').readAsStringSync())
            as Map;
    final root = (packages['packages'] as List)
        .cast<Map>()
        .firstWhere((p) => p['name'] == 'audio_service')['rootUri'] as String;
    final java = File.fromUri(Uri.parse('$root/android/src/main/java/com/'
            'ryanheise/audioservice/AudioService.java'))
        .readAsStringSync();
    expect(java, contains('static AudioService instance;'));
    expect(java, contains('private void enterPlayingState() {'));
    expect(java, contains('internalStartForeground();'));
  });
}
