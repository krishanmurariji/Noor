// On iPhone, Noor leaves out what only Android can do, and never waits for
// Android's native side at start-up.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/main.dart' show isSupportedPlatform;
import 'package:noor/platform.dart' as noor;
import 'package:noor/providers/player_provider.dart';
import 'package:noor/screens/home_screen.dart';
import 'package:noor/screens/settings_screen.dart';
import 'package:noor/services/native_ready.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  _Player() : super(const NebulaPlayerState());
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

List<String> _cards() => [
      for (final c in homeCategories(
          liked: const [],
          history: const [],
          onDevice: const [],
          playlists: const []))
        c.id
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('iOS is supported and counts as a phone, not Android', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(isSupportedPlatform, isTrue);
    expect(
        (noor.isAndroid, noor.isMobile, noor.isWindows), (false, true, false));
  });

  test('on iOS, start-up does not wait for Android\'s channels', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    var asked = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('noor/network'),
            (c) async {
      asked++;
      return null;
    });
    final sw = Stopwatch()..start();
    expect(await nativeReady(patience: const Duration(seconds: 30)), isFalse);
    expect(sw.elapsedMilliseconds, lessThan(200));
    expect(asked, 0, reason: 'iOS has no such channel; do not probe it');
  });

  test('My Music (songs saved on the phone) is an Android card only', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(_cards(), contains('music'));
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(_cards(), isNot(contains('music')));
    expect(_cards(), containsAll(['hist', 'fav']));
  });

  testWidgets('iOS Settings leaves out the equalizer, updates and voice',
      (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(393, 3000);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [playerProvider.overrideWith((ref) => _Player())],
      child: const MaterialApp(home: SettingsScreen()),
    ));
    await t.pump(const Duration(seconds: 2));
    for (final gone in [
      'Equalizer',
      'Automatic updates',
      'Software update',
      'Voice control'
    ]) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    expect(find.text('Resume on launch'), findsOneWidget);
    expect(find.byKey(const ValueKey('quality-auto')), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });
}
