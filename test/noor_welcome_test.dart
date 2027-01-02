import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/screens/noor_singers.dart';
import 'package:noor/providers/daily_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/providers/welcome_provider.dart';
import 'package:noor/screens/noor_stage.dart';
import 'package:noor/screens/noor_stage_scope.dart';
import 'package:noor/screens/noor_welcome.dart';
import 'package:noor/services/audio_devices.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:noor/widgets/noor3/buds_sheet.dart';
import 'package:noor/widgets/noor3/noor_picture.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/noor_frame.dart';
import 'support/youtube_music.dart';

/// The Welcome, picking singers later, earbuds, and the question about
/// notifications.

late FakeYtMusic music;

Future<void> start(WidgetTester t,
    {Map<String, Object> prefs = const {},
    bool offline = false,
    bool realPages = false,
    Size size = const Size(393, 852),
    double text = 1}) {
  music = FakeYtMusic();
  return startApp(t,
      prefs: prefs,
      offline: offline,
      size: size,
      text: text,
      still: true,
      realPages: realPages,
      overrides: [ytMusicProvider.overrideWithValue(music.service)],
      around: (stage) => NoorWelcomeGate(child: stage));
}

ProviderContainer inside(WidgetTester t) =>
    ProviderScope.containerOf(t.element(find.byType(NoorWelcomeGate)));

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await rest(t, 2);
  await t.tap(f);
  await rest(t);
}

Future<SharedPreferences> get prefs => SharedPreferences.getInstance();

final hello = find.text('Get started');
final home = find.text('page singers');

void main() {
  setUpAll(realLetters);

  group('who sees it', () {
    testWidgets('a new phone does, once', (t) async {
      await start(t);
      expect(hello, findsOneWidget);
      expect(find.byType(NoorStage), findsNothing);
      await tap(t, find.text('Skip'));
      expect(home, findsOneWidget);
      expect((await prefs).getBool('noor_welcome_done'), isTrue);
      // The next start.
      final kept = {
        for (final k in (await prefs).getKeys()) k: (await prefs).get(k)!
      };
      await t.pumpWidget(const SizedBox());
      await start(t, prefs: kept);
      expect(home, findsOneWidget);
      expect(hello, findsNothing);
    });

    for (final (what, value) in <(String, Object)>[
      ('nebula_liked', saved([song('Kesariya')])),
      ('nebula_history', saved([song('Kesariya')])),
      ('nebula_playlists', '[{"id":"p","name":"Drive","songs":[]}]'),
      ('noor_last_played', '{"videoId":"x"}'),
      ('noor_saved_singers', '[{"id":"UCaaaaaaaaaaaa","name":"A"}]'),
      ('nebula_liked', '{broken'), // broken, but somebody's
    ]) {
      testWidgets('not with $what ${value.toString().substring(0, 7)}',
          (t) async {
        await start(t, prefs: {what: value});
        expect(home, findsOneWidget);
        expect((await prefs).get(what), value); // untouched
      });
    }

    testWidgets('an emptied library alone is still a new phone', (t) async {
      await start(t, prefs: {'nebula_liked': '[]', 'nebula_history': '[]'});
      expect(hello, findsOneWidget);
    });

    testWidgets('a song asked for by voice ends it', (t) async {
      await start(t);
      player.show(on(song('Kesariya')));
      await rest(t);
      expect(home, findsOneWidget);
    });
  });

  group('the way through', () {
    testWidgets('singers and languages are kept, and make the first songs',
        (t) async {
      await start(t);
      await tap(t, hello);
      expect(find.text('0 picked'), findsOneWidget);
      await tap(t, find.text('Continue')); // waits for a pick
      expect(find.text('Your artists'), findsOneWidget);
      await tap(t, find.text('Arijit Singh'));
      await tap(t, find.text('Shubh'));
      await tap(t, find.text('Shubh'));
      await tap(t, find.text('Shreya Ghoshal'));
      expect(find.text('2 picked'), findsOneWidget);
      await tap(t, find.text('Continue'));
      await tap(t, find.text('Punjabi'));
      await tap(t, find.text('Continue'));
      expect(find.text('All set'), findsOneWidget);
      expect(find.textContaining('Arijit Singh, Shreya Ghoshal and Punjabi'),
          findsOneWidget);
      expect(inside(t).read(savedSingersProvider).map((s) => s.name),
          ['Arijit Singh', 'Shreya Ghoshal']);
      expect((await prefs).getStringList('noor_languages'), ['punjabi']);
      final kept = jsonDecode((await prefs).getString('noor_saved_singers')!);
      expect((kept as List).first['id'], 'UCDxKh1gFWeYsqePvgVzmPoQ');
      final middle = inside(t).read(dailyProvider).message!.songs.first;
      await tap(t, find.text('Start listening'));
      // The page of whoever sings the song in the middle; nothing plays yet.
      final page = t.widget<NoorSingerPage>(find.byType(NoorSingerPage));
      expect(
          allSingersOf(middle, null), contains(page.artist?.name ?? page.name));
      expect(player.did, isEmpty);
      await back(t);
      expect(home, findsOneWidget);
    });

    testWidgets('Back goes one step, with everything still picked', (t) async {
      await start(t);
      await tap(t, hello);
      await tap(t, find.text('Arijit Singh'));
      await tap(t, find.text('Continue'));
      await t.binding.handlePopRoute();
      await rest(t);
      expect(find.text('1 picked'), findsOneWidget);
      await tap(t, labelled('Back'));
      expect(hello, findsOneWidget);
    });

    testWidgets('Skip on the languages keeps the singers', (t) async {
      await start(t);
      await tap(t, hello);
      await tap(t, find.text('Arijit Singh'));
      await tap(t, find.text('Continue'));
      await tap(t, find.text('Tamil'));
      await tap(t, labelled('Skip'));
      expect(home, findsOneWidget);
      expect(box(t).read(savedSingersProvider), hasLength(1));
      expect(box(t).read(languagesProvider), isEmpty);
    });

    testWidgets('without internet it works too and says so', (t) async {
      await start(t, offline: true);
      await tap(t, hello);
      await tap(t, find.text('Arijit Singh'));
      await tap(t, find.text('Continue'));
      await tap(t, find.text('Continue'));
      expect(find.textContaining("You're offline."), findsOneWidget);
      expect(music.calls, 0);
      await tap(t, find.text('Start listening'));
      expect(home, findsOneWidget);
    });

    testWidgets('nothing speaks of an account that does not exist yet',
        (t) async {
      await start(t);
      for (final word in ['account', 'Google', 'Sign up', 'Log in']) {
        expect(find.textContaining(word), findsNothing);
      }
    });
  });

  test('the first songs also come from the languages', () {
    expect(
        singersOf([NoorLanguage.punjabi, NoorLanguage.tamil])
            .map((s) => s.name),
        ['Diljit Dosanjh', 'Anirudh Ravichander', 'Karan Aujla', 'Sid Sriram']);
    // Every one of them can be found, has a real id and a safe photo.
    expect(singersOf(NoorLanguage.values), isNotEmpty);
    expect(kWelcomeSingers.map((s) => s.id).toSet(), hasLength(20));
    for (final s in kWelcomeSingers) {
      expect(ArtistRef.fromMap(s.toMap())?.photoUrl, s.photoUrl);
      expect(s.photoUrl, isNotEmpty);
    }
  });

  testWidgets('a pick brings a few like them, and those bring more', (t) async {
    await start(t);
    await tap(t, hello);
    int all() => find
        .byWidgetPredicate((w) =>
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('at '))
        .evaluate()
        .length;
    final first = kWelcomeSingers.firstWhere((s) => s.name == 'Arijit Singh');
    expect(all(), 20);
    await tap(t, find.text('Arijit Singh'));
    expect(all(), 23);
    expect(music.calls, 1);
    // Off and on again asks nothing new, and nobody goes away.
    await tap(t, find.text('Arijit Singh'));
    await tap(t, find.text('Arijit Singh'));
    expect(all(), 23);
    expect(music.calls, 1);
    final page = await inside(t).read(singerPageProvider(first.id).future);
    final came = page.similar
        .where((a) => !kWelcomeSingers.contains(a))
        .take(3)
        .toList();
    final near = t.getCenter(find.text('Arijit Singh'));
    expect((t.getCenter(find.text(came.first.name)) - near).distance,
        lessThan(420));
    await tap(t, find.text(came.first.name));
    expect(all(), greaterThan(23));
    await tap(t, find.text('Continue'));
    await tap(t, find.text('Continue'));
    expect(
        inside(t).read(savedSingersProvider), containsAll([first, came.first]));
    expect(t.takeException(), isNull);
    expect(t.hasRunningAnimations, isFalse);
  });

  testWidgets('skipped, it can be done later from Settings', (t) async {
    await start(t, realPages: true);
    await tap(t, find.text('Skip'));
    await openPage(t, NoorPage.settings);
    await tap(t, find.text('Set up Noor'));
    expect(find.text('Your artists'), findsOneWidget);
    await tap(t, find.text('Shreya Ghoshal'));
    await tap(t, find.text('Continue'));
    await tap(t, find.text('Tamil'));
    await tap(t, find.text('Continue'));
    await tap(t, find.text('Start listening'));
    expect(find.byType(NoorSingerPage), findsOneWidget);
    await back(t);
    expect(find.text('Set up Noor'), findsOneWidget, reason: 'back there');
    expect(inside(t).read(savedSingersProvider).map((s) => s.name),
        ['Shreya Ghoshal']);
    // The next time it knows them; the arrow leaves.
    await tap(t, find.text('Set up Noor'));
    expect(find.text('1 picked'), findsOneWidget);
    await tap(t, find.text('Continue'));
    expect((await prefs).getStringList('noor_languages'), ['tamil']);
    await t.binding.handlePopRoute();
    await rest(t);
    await t.binding.handlePopRoute();
    await rest(t);
    expect(find.text('Set up Noor'), findsOneWidget);
  });

  testWidgets('broken languages are no languages', (t) async {
    await start(t, prefs: {
      'noor_languages': 'hindi',
      'nebula_liked': saved([song('A')])
    });
    await box(t).read(languagesProvider.notifier).loaded;
    expect(box(t).read(languagesProvider), isEmpty);
  });

  testWidgets('"Pick artists" on Singers: later, and others stay', (t) async {
    const other = ArtistRef(id: 'UCaaaaaaaaaaaaaaaa', name: 'Someone');
    await start(t, realPages: true, prefs: {
      'noor_saved_singers': jsonEncode([
        other.toMap(),
        kWelcomeSingers[7].toMap(),
      ])
    });
    await box(t).read(savedSingersProvider.notifier).loaded;
    await openPage(t, NoorPage.pick);
    expect(find.text('1 picked'), findsOneWidget);
    await tap(t, find.text(kWelcomeSingers[7].name)); // off
    await tap(t, find.text('Ed Sheeran'));
    await tap(t, find.text('Done'));
    expect(find.byType(NoorPickSingers), findsNothing);
    expect(box(t).read(savedSingersProvider).map((s) => s.name),
        ['Ed Sheeran', 'Someone']);
  });

  for (final size in const [Size(280, 653), Size(800, 1280)]) {
    testWidgets('fits ${size.width.round()} with large text', (t) async {
      await start(t, size: size, text: 1.35);
      expect(t.takeException(), isNull);
      // The words lie neither on "Skip" nor on the pictures.
      final arijit = t.getBottomLeft(find.byType(NoorPicture).last).dy;
      expect(t.getTopLeft(find.textContaining('Every', findRichText: true)).dy,
          greaterThan(arijit - 1));
      expect(t.getTopLeft(find.textContaining('Every', findRichText: true)).dy,
          greaterThan(t.getBottomLeft(find.text('Skip')).dy));
      await tap(t, hello);
      // No name lies under another singer's picture.
      final pictures = find.byType(NoorPicture);
      for (final s in kWelcomeSingers) {
        final name = t.getRect(find.text(s.name));
        for (var i = 0; i < kWelcomeSingers.length; i++) {
          final other = t.getRect(pictures.at(i));
          expect((name.center - other.center).distance,
              greaterThan(other.width / 2),
              reason: '${s.name} and picture $i');
        }
      }
      await tap(t, find.text('Devi Sri Prasad'));
      await tap(t, find.text('Continue'));
      await tap(t, find.text('Urdu'));
      await tap(t, find.text('Continue'));
      expect(find.text('Start listening'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('big enough to tap, and TalkBack knows what is picked',
      (t) async {
    final view = t.ensureSemantics();
    await start(t, size: const Size(320, 653));
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await tap(t, hello);
    await tap(t, find.text('Arijit Singh'));
    expect(t.getSemantics(find.text('Arijit Singh')),
        isSemantics(label: 'Arijit Singh', isButton: true, isSelected: true));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    await tap(t, find.text('Continue'));
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    view.dispose();
  });

  group('earbuds', () {
    const buds =
        AudioDeviceEvent(connected: true, name: 'Galaxy Buds3', wired: false);
    const gone = AudioDeviceEvent(connected: false, name: '', wired: false);

    testWidgets('a small sheet that closes by itself', (t) async {
      await startApp(t, playing: on(song('Kesariya')));
      showBuds(buds);
      await rest(t);
      expect(find.text('Galaxy Buds3', findRichText: true), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
      await rest(t);
      expect(find.byType(BudsSheet), findsNothing);
      showBuds(gone);
      await rest(t);
      expect(find.text('Earbuds', findRichText: true), findsOneWidget);
      expect(find.text('Disconnected. The song is paused.'), findsOneWidget);
      await back(t);
      expect(find.byType(BudsSheet), findsNothing);
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets('never over a sheet that is in use', (t) async {
      await startApp(t);
      stage(t).showSheet('**New** playlist', (_) => const TextField());
      await rest(t);
      showBuds(buds,
          overlay: t.state<OverlayState>(find.byType(Overlay).first));
      await rest(t, 4);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Galaxy Buds3 connected'), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
      await rest(t);
      expect(find.byType(TextField), findsOneWidget);
    });
  });

  testWidgets('notifications: asked once, when the first song plays',
      (t) async {
    const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
    final asked = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      asked.add(call.method);
      return call.method == 'checkPermissionStatus' ? 0 : {17: 0};
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    await startApp(t, playing: on(song('A'), NebulaPlayerStatus.paused));
    expect(asked, isEmpty);
    player.show(on(song('A')));
    await rest(t);
    expect(asked, ['checkPermissionStatus', 'requestPermissions']);
    player.show(on(song('A'), NebulaPlayerStatus.paused));
    await rest(t, 2);
    player.show(on(song('B')));
    await rest(t);
    expect(asked, hasLength(2));
    expect((await prefs).getBool('asked_notification_permission'), isTrue);
  });
}
