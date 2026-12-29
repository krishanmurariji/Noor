import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/providers/daily_provider.dart';
import 'package:noor/providers/gesture_settings_provider.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/listening_provider.dart';
import 'package:noor/screens/noor_equalizer.dart';
import 'package:noor/screens/noor_log.dart';
import 'package:noor/screens/noor_settings.dart';
import 'package:noor/screens/noor_stage_scope.dart';
import 'package:noor/services/app_log.dart';
import 'package:noor/services/backup_settings.dart';
import 'package:noor/services/equalizer_settings.dart';
import 'package:noor/services/listening_log.dart';
import 'package:noor/services/updater.dart';
import 'package:noor/widgets/noor3/song_row.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/noor_frame.dart';

/// Settings in the new look: every row of the old one, and its pages.

class _Updater extends Updater {
  _Updater() : super(null, currentBuild: 240);
  final did = <String>[];
  void put(UpdateState s) => state = s;
  @override
  Future<UpdateInfo?> check({bool quiet = false}) async {
    did.add('check');
    return null;
  }

  @override
  Future<bool> download(UpdateInfo info) async {
    did.add('download');
    return true;
  }

  @override
  Future<void> install() async => did.add('install');
  @override
  Future<void> allowInstalls() async => did.add('allow');
}

late _Updater updater;

Future<void> start(WidgetTester t,
    {Map<String, Object> prefs = const {},
    Size size = const Size(393, 852),
    double text = 1,
    bool open = true}) async {
  updater = _Updater();
  await startApp(t,
      realPages: true,
      still: true,
      prefs: prefs,
      size: size,
      text: text,
      overrides: [
        updaterProvider.overrideWith((ref) => updater),
        systemEqualizerProvider.overrideWith((ref) async => false),
      ]);
  if (open) await openPage(t, NoorPage.settings);
}

Future<Object?> kept(String key) async =>
    (await SharedPreferences.getInstance()).get(key);

/// Scrolls to [what] on the open page and taps it.
Future<void> tap(WidgetTester t, String what) async {
  final it = find.text(what);
  await t.scrollUntilVisible(it, 200, scrollable: find.byType(Scrollable).last);
  await t.ensureVisible(it);
  await rest(t, 3);
  await t.tap(it);
  await rest(t);
}

void main() {
  setUpAll(realLetters);

  group('the list', () {
    testWidgets('has every row of the old Settings, without the bar',
        (t) async {
      await start(t, size: const Size(393, 1600));
      for (final row in [
        'Auto',
        'High',
        'Low',
        'Equalizer',
        'Suggest from what I play',
        'Resume on launch',
        'Gestures',
        'Voice control',
        'Clear listening history',
        'Fallback sources',
        'Automatic updates',
        'Software update',
        'Playback log',
        'Made by Krishan Murari',
        'Development build',
      ]) {
        expect(find.text(row).hitTestable(), findsOneWidget, reason: row);
      }
      expect(find.textContaining('Log in'), findsNothing); // step 13
    });

    testWidgets('without what only Android has', (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await start(t, size: const Size(393, 1600));
      for (final row in [
        'Equalizer',
        'Automatic updates',
        'Software update',
        'Voice control'
      ]) {
        expect(find.text(row), findsNothing, reason: row);
      }
      expect(find.text('Resume on launch'), findsOneWidget);
      expect(find.text('Auto'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('sound quality: chosen, explained, kept', (t) async {
      final view = t.ensureSemantics();
      await start(t);
      expect(
          find.text('Best on Wi-Fi, lighter on mobile data.'), findsOneWidget);
      await t.tap(find.text('Low'));
      await rest(t);
      expect(find.textContaining('Uses the least data.'), findsOneWidget);
      expect(await kept('noor_sound_quality'), 'low');
      expect(
          t.getSemantics(find.bySemanticsLabel('Sound quality Low')),
          matchesSemantics(
              label: 'Sound quality Low',
              isButton: true,
              hasSelectedState: true,
              hasEnabledState: true,
              isEnabled: true,
              isSelected: true,
              hasTapAction: true,
              isFocusable: true,
              hasFocusAction: true));
      view.dispose();
    });

    testWidgets('the switches are kept on the phone', (t) async {
      await start(t);
      await tap(t, 'Suggest from what I play');
      expect(await kept('noor_suggest'), false);
      expect(box(t).read(suggestProvider), isFalse);
      await tap(t, 'Resume on launch');
      expect(await kept('noor_play_on_open'), true);
    });

    testWidgets('suggestions off with nothing liked: Home says so', (t) async {
      await start(t, prefs: {'noor_suggest': false}, open: false);
      await rest(t);
      expect(
          find.text('Suggestions are off', findRichText: true), findsWidgets);
    });

    testWidgets('clearing history asks first, and forgets what was heard',
        (t) async {
      final heard = ListeningLog([Listen(song('Kesariya'), DateTime.now())]);
      await start(t, prefs: {
        'nebula_history': saved([song('Kesariya')]),
        'noor_listening': heard.encode(),
      });
      await box(t).read(libraryReadyProvider.future);
      await tap(t, 'Clear listening history');
      await t.tap(find.text('Keep it'));
      await rest(t);
      expect(box(t).read(historyProvider), hasLength(1));
      await tap(t, 'Clear listening history');
      await t.tap(find.text('Clear history'));
      await rest(t, 3);
      expect(box(t).read(historyProvider), isEmpty);
      expect(box(t).read(listeningProvider).listens, isEmpty);
      expect(find.text('History cleared'), findsOneWidget);
      await rest(t);
    });

    testWidgets('the version is copied', (t) async {
      final copied = <String>[];
      t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await start(t);
      await tap(t, 'Development build');
      await t.longPress(find.text('Development build'));
      await rest(t);
      expect(copied, ['Development build', 'Development build']);
    });

    testWidgets('who made it', (t) async {
      await start(t);
      await tap(t, 'Made by Krishan Murari');
      expect(find.text('GitHub'), findsOneWidget);
      expect(find.text('LinkedIn'), findsOneWidget);
    });
  });

  testWidgets('software update: every stage, and its one next step', (t) async {
    await start(t, size: const Size(393, 1600));
    final info = UpdateInfo(
        build: 250,
        apkUrl: Uri.parse('https://github.com/x/noor.apk'),
        size: 1,
        sha256: 'a' * 64);
    final row = find.byKey(const ValueKey('check-updates'));
    Future<void> stage(UpdateState s, String line, List<String> does) async {
      updater.put(s);
      updater.did.clear();
      await rest(t, 3);
      expect(
          find.descendant(of: row, matching: find.text(line)), findsOneWidget,
          reason: '${s.phase}');
      await t.tap(row);
      await rest(t, 3);
      expect(updater.did, does, reason: '${s.phase}');
    }

    await stage(const UpdateState(), 'Build 240. Tap to check', ['check']);
    await stage(const UpdateState(phase: UpdatePhase.checking),
        'Build 240, checking…', []);
    await stage(const UpdateState(phase: UpdatePhase.upToDate),
        'Build 240, you have the latest', ['check']);
    await stage(UpdateState(phase: UpdatePhase.available, info: info),
        'Build 250 is here', ['download', 'install']);
    await stage(
        UpdateState(phase: UpdatePhase.downloading, info: info, progress: .4),
        'Downloading build 250, 40 %', []);
    expect(
        t
            .widget<FractionallySizedBox>(
                find.byKey(const ValueKey('update-progress')))
            .widthFactor,
        .4);
    await stage(UpdateState(phase: UpdatePhase.ready, info: info),
        'Build 250 is ready', ['install']);
    expect(find.byKey(const ValueKey('update-progress')), findsNothing);
    await stage(UpdateState(phase: UpdatePhase.installing, info: info),
        'Installing build 250…', []);
    await stage(const UpdateState(phase: UpdatePhase.needsPermission),
        'Allow Noor to install its updates, then come back', ['allow']);
    await stage(
        const UpdateState(phase: UpdatePhase.failed, message: 'No connection.'),
        'No connection.',
        ['check']);
  });

  group('gestures', () {
    testWidgets('each has a switch that is kept', (t) async {
      await start(t, size: const Size(393, 1700));
      await tap(t, 'Gestures');
      for (final g in NoorGesture.values) {
        final row = find.byKey(ValueKey('gesture-${g.name}'));
        await t.tap(row);
        await rest(t, 3);
        expect(box(t).read(gestureOnProvider(g)), isFalse, reason: g.name);
      }
      expect(jsonDecode((await kept('noor_gestures_off'))! as String),
          [for (final g in NoorGesture.values) g.name]);
    });

    testWidgets('what it says of a swipe is what a song really shows',
        (t) async {
      await start(t, open: false, prefs: {
        'nebula_history': saved([song('Kesariya')])
      });
      await openPage(t, NoorPage.library);
      await t.tap(labelled('History'));
      await rest(t);
      await t.drag(find.byType(NoorSongRow).first, const Offset(-250, 0));
      await rest(t);
      final said = NoorGestures.lineOf(NoorGesture.songCardSwipe).toLowerCase();
      for (final word in ['Queue', 'Playlist', 'Delete']) {
        expect(find.text(word), findsOneWidget);
        expect(said, contains(word.toLowerCase()));
      }
    });
  });

  testWidgets('voice control: what to say, Gemini, Bixby and shortcuts',
      (t) async {
    await start(t, size: const Size(393, 1400));
    await tap(t, 'Voice control');
    expect(find.text('“Play my liked songs on Noor”'), findsOneWidget);
    for (final part in ['With Gemini', 'quick command', 'Hold the Noor icon']) {
      expect(find.textContaining(part), findsOneWidget, reason: part);
    }
  });

  group('fallback sources', () {
    Future<void> write(WidgetTester t, String text) async {
      await t.enterText(find.byType(TextField), text);
      await t.tap(find.text('Save'));
      await rest(t, 4);
    }

    testWidgets('kept, checked, emptied, and what was saved stays', (t) async {
      await start(t, prefs: {
        'backup_instances': ['https://a.example.com', 'https://b.example.com']
      });
      await tap(t, 'Fallback sources');
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text,
          'https://a.example.com\nhttps://b.example.com');
      await write(t, 'http://not.safe.com');
      expect(find.textContaining('Only https addresses'), findsOneWidget);
      expect(await loadBackupInstances(), hasLength(2));
      await write(t,
          [for (var i = 0; i < 9; i++) 'https://s$i.example.com'].join('\n'));
      expect(find.text('Eight servers is the most.'), findsOneWidget);
      await write(t, 'https://c.example.com\nhttps://c.example.com');
      expect(await loadBackupInstances(), ['https://c.example.com']);
      expect(find.text('Saved'), findsOneWidget);
      await write(t, '');
      expect(find.text('Fallback is off'), findsOneWidget);
      expect(await kept('backup_instances'), isEmpty);
      await t.tap(find.text('Reset'));
      await rest(t);
      expect(await kept('backup_instances'), isNull);
    });
  });

  group('equalizer', () {
    Future<EqualizerNotifier> open(WidgetTester t, {bool bands = true}) async {
      await start(t);
      await tap(t, 'Equalizer');
      final n = box(t).read(equalizerProvider.notifier);
      if (bands) {
        // ignore: invalid_use_of_protected_member
        n.state = n.state.copyWith(
            bands: const [60, 230, 910, 3600, 14000], minDb: -15, maxDb: 15);
        await rest(t, 3);
      }
      return n;
    }

    testWidgets('a preset switches it on and names itself', (t) async {
      await open(t);
      await t.tap(find.text('Bass Boost'));
      await rest(t);
      final eq = box(t).read(equalizerProvider);
      expect((eq.on, eq.preset), (true, 'Bass Boost'));
      expect(find.text('Bass Boost', findRichText: true), findsNWidgets(2));
      await back(t);
      expect(find.text('Bass Boost'), findsOneWidget); // in the row
    });

    testWidgets('a dot is dragged, 9 px for each dB, and stops at 10',
        (t) async {
      await open(t);
      final dot = find.byKey(const ValueKey('eq-band-1'));
      final from = await t.startGesture(t.getCenter(dot));
      await from.moveBy(const Offset(0, -20)); // past the slop
      await from.moveBy(const Offset(0, -27));
      await from.up();
      await rest(t);
      final eq = box(t).read(equalizerProvider);
      expect(eq.preset, kEqCustom);
      expect(eq.gains[1], anyOf(3.0, 5.0));
      expect(find.text('Your own', findRichText: true), findsOneWidget);
      await t.drag(dot, const Offset(0, -400));
      await rest(t);
      expect(box(t).read(equalizerProvider).gains[1], 10);
    });

    testWidgets('before a song played it explains itself', (t) async {
      await open(t, bands: false);
      await t.drag(
          find.byKey(const ValueKey('eq-band-1')), const Offset(0, -60));
      await rest(t);
      expect(box(t).read(equalizerProvider).preset, 'Flat');
      expect(
          find.textContaining('Play a song to move the dots'), findsOneWidget);
    });

    testWidgets('TalkBack moves a band up and down', (t) async {
      final view = t.ensureSemantics();
      await open(t);
      final band = find.semantics.byLabel('60 hertz');
      t.semantics.increase(band);
      await rest(t, 2);
      expect(box(t).read(equalizerProvider).gains[0], 1);
      t.semantics.decrease(band);
      await rest(t, 2);
      expect(box(t).read(equalizerProvider).gains[0], 0);
      view.dispose();
    });
  });

  group('playback log', () {
    testWidgets('newest first, a problem stands out, copy and clear',
        (t) async {
      AppLog.instance.clear();
      await start(t);
      await tap(t, 'Playback log');
      AppLog.instance
        ..clear()
        ..add('[N] Saved for offline: Kesariya')
        ..add('[N] stream refused');
      await rest(t, 3);
      final bad = find.text('stream refused');
      expect(t.getTopLeft(bad).dy,
          lessThan(t.getTopLeft(find.text('Saved for offline: Kesariya')).dy));
      expect(t.widget<Text>(bad).style!.fontWeight, FontWeight.w700);
      expect(isTrouble('Saved for offline: Kesariya'), isFalse);
      await t.tap(labelled('Copy the log'));
      await rest(t, 2);
      expect(find.text('Log copied'), findsOneWidget);
      await t.tap(find.text('Clear'));
      await rest(t);
      expect(find.text('Nothing yet. Play a song.'), findsOneWidget);
    });

    testWidgets('the checks run once and say what they found', (t) async {
      var runs = 0;
      updater = _Updater();
      await startApp(t, realPages: true, still: true, overrides: [
        networkCheckProvider.overrideWithValue(() async {
          runs++;
          return (steps: [(false, '✗ youtube.com')], verdict: 'No internet.');
        }),
        selfTestProvider.overrideWithValue(() async => throw StateError('x')),
      ]);
      await openPage(t, NoorPage.settings);
      await tap(t, 'Playback log');
      await t.tap(find.text('Check the network'));
      await rest(t);
      expect(find.text('No internet.'), findsOneWidget);
      expect(runs, 1);
      stage(t).closeSheet();
      await rest(t);
      await t.tap(find.text('Test a song'));
      await rest(t);
      expect(find.text('The check could not run.'), findsOneWidget);
    });
  });

  for (final size in const [Size(280, 653), Size(800, 1280)]) {
    testWidgets('fits ${size.width.round()} with large text', (t) async {
      await start(t, size: size, text: 1.35);
      expect(t.takeException(), isNull);
      for (final page in [
        'Equalizer',
        'Gestures',
        'Voice control',
        'Clear listening history',
        'Fallback sources',
        'Playback log',
        'Made by Krishan Murari'
      ]) {
        await tap(t, page);
        expect(t.takeException(), isNull, reason: page);
        await back(t);
      }
    });
  }

  testWidgets('what TalkBack taps is big enough and has a name', (t) async {
    final view = t.ensureSemantics();
    await start(t);
    Future<void> check() async {
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    }

    await check();
    for (final page in [
      'Equalizer',
      'Gestures',
      'Fallback sources',
      'Playback log'
    ]) {
      await tap(t, page);
      await check();
      await back(t);
    }
    view.dispose();
  });
}
