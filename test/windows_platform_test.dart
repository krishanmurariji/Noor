// The Windows build: Noor starts there (no "not supported" screen), and
// Settings leaves out what only a phone can do.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/main.dart' show isSupportedPlatform;
import 'package:noor/platform.dart' as noor;
import 'package:noor/providers/player_provider.dart';
import 'package:noor/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  _Player() : super(const NebulaPlayerState());
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

Future<void> _settings(WidgetTester t) async {
  SharedPreferences.setMockInitialValues({});
  t.view.physicalSize = const Size(411, 3000);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [playerProvider.overrideWith((ref) => _Player())],
    child: const MaterialApp(home: SettingsScreen()),
  ));
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('Windows is a supported platform; Linux and the web are not', () {
    for (final p in [
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    ]) {
      debugDefaultTargetPlatformOverride = p;
      expect(isSupportedPlatform, isTrue, reason: '$p');
    }
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(isSupportedPlatform, isFalse);
  });

  test('platform helpers', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(
        (noor.isWindows, noor.isAndroid, noor.isMobile), (true, false, false));
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(
        (noor.isWindows, noor.isAndroid, noor.isMobile), (false, true, true));
  });

  testWidgets('Android Settings has the equalizer, updates and voice',
      (t) async {
    await _settings(t);
    expect(find.text('Equalizer'), findsOneWidget);
    expect(find.text('Update automatically'), findsOneWidget);
    expect(find.text('Voice commands'), findsOneWidget);
  });

  testWidgets('Windows Settings leaves out the phone-only rows', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await _settings(t);
    expect(find.text('Equalizer'), findsNothing);
    expect(find.text('Update automatically'), findsNothing);
    expect(find.text('Voice commands'), findsNothing);
    // What works everywhere stays.
    expect(find.text('Play when Noor opens'), findsOneWidget);
    expect(find.byKey(const ValueKey('quality-auto')), findsOneWidget);
    expect(t.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });
}
