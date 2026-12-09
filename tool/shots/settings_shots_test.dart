// ignore_for_file: invalid_use_of_visible_for_testing_member
// Screenshots of Settings, to look at before a change is pushed (and to
// send along with it). Not part of the test run:
//
//   flutter test tool/shots/settings_shots_test.dart --update-goldens
//
// writes build/shots/settings-*.png.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/providers/gesture_settings_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/screens/settings_screen.dart';
import 'package:noor/services/updater.dart';
import 'package:noor/theme/noor_palette.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  _Player() : super(const NebulaPlayerState());
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Updater extends Updater {
  _Updater(UpdateState s) : super(null, currentBuild: 248) {
    state = s;
  }
}

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

String _flutterRoot() =>
    Platform.environment['FLUTTER_ROOT'] ??
    File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path;

String _pub(String pkg) {
  final home = Platform.environment['PUB_CACHE'] ??
      '${Platform.environment['HOME']}/.pub-cache';
  final dir = Directory('$home/hosted/pub.dev')
      .listSync()
      .whereType<Directory>()
      .where(
          (d) => d.uri.pathSegments.reversed.skip(1).first.startsWith('$pkg-'))
      .last;
  return dir.path;
}

void main() {
  setUpAll(() async {
    final m = '${_flutterRoot()}/bin/cache/artifacts/material_fonts';
    await _font('Roboto', [
      '$m/Roboto-Regular.ttf',
      '$m/Roboto-Medium.ttf',
      '$m/Roboto-Bold.ttf'
    ]);
    await _font('MaterialIcons', ['$m/MaterialIcons-Regular.otf']);
    await _font('NoorScript', ['assets/fonts/DancingScript-Bold.ttf']);
    await _font('Cormorant', ['assets/fonts/CormorantGaramond-Bold.ttf']);
    final fa = '${_pub('font_awesome_flutter')}/lib/fonts';
    await _font('packages/font_awesome_flutter/FontAwesomeBrands',
        ['$fa/Font-Awesome-7-Brands-Regular-400.otf']);
  });

  Future<void> shot(WidgetTester t, String name,
      {required bool dark,
      required UpdateState update,
      Set<String>? off}) async {
    SharedPreferences.setMockInitialValues({
      if (off != null) GestureSettingsNotifier.key: '["${off.join('","')}"]',
    });
    t.view.physicalSize = const Size(411 * 2, 2440 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final th = NoorTheme.byMode(dark);
    await t.pumpWidget(ProviderScope(
      overrides: [
        playerProvider.overrideWith((ref) => _Player()),
        updaterProvider.overrideWith((ref) => _Updater(update)),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          brightness: dark ? Brightness.dark : Brightness.light,
          fontFamily: 'Roboto',
          scaffoldBackgroundColor: th.bg,
        ),
        home: const SettingsScreen(),
      ),
    ));
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await expectLater(find.byType(SettingsScreen),
        matchesGoldenFile('../../build/shots/settings-$name.png'));
  }

  testWidgets('light, up to date', (t) async {
    await shot(t, 'light',
        dark: false, update: const UpdateState(phase: UpdatePhase.upToDate));
  });

  testWidgets('dark, downloading, one gesture off', (t) async {
    await shot(t, 'dark',
        dark: true,
        off: {'songCardSwipe'},
        update: UpdateState(
            phase: UpdatePhase.downloading,
            progress: 0.62,
            info: UpdateInfo(
                build: 251,
                apkUrl: Uri.parse('https://github.com/x/noor.apk'),
                size: 1,
                sha256: 'a' * 64)));
  });
}
