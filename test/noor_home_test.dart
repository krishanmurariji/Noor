import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/connection_provider.dart';
import 'package:noor/providers/daily_provider.dart';
import 'package:noor/providers/gesture_settings_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/queue_rules.dart';
import 'package:noor/screens/noor_dock.dart';
import 'package:noor/screens/noor_home.dart';
import 'package:noor/screens/noor_player_sheet.dart';
import 'package:noor/screens/noor_stage.dart';
import 'package:noor/screens/noor_stage_scope.dart';
import 'package:noor/theme/noor_look.dart';
import 'package:noor/widgets/noor3/noor_heading.dart';
import 'package:noor/widgets/noor3/noor_picture.dart';
import 'package:noor/widgets/noor3/noor_spinner.dart';
import 'package:noor/widgets/noor3/noor_tap.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The new Home: the message, the seven covers, every state and size.

Song song(String title, [String by = 'Arijit Singh, Pritam']) => Song(
    videoId: title.replaceAll(' ', '').padRight(11, 'x').substring(0, 11),
    title: title,
    artist: by,
    thumbnailUrl: '');
final songs = [
  for (final n in [
    'Pehle Bhi Main', 'Kesariya', 'Apna Bana Le', 'Chaleya', //
    'Tujhe Kitna Chahne Lage', 'Tum Hi Ho', 'Raataan Lambiyan'
  ])
    song(n)
];
final view = HomeView(
    message: 'Because you played **Satranga** a lot',
    why: '9 times this week',
    songs: songs);
const nothing = HomeView(
    message: '**Nothing** played yet',
    why: 'Search for a song you love, or pick singers and Noor will suggest '
        'songs here.');

class FakePlayer extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  FakePlayer(super.state);
  final did = <String>[];
  List<Song>? queue;
  void show(NebulaPlayerState s) => state = s;

  @override
  Future<void> playSong(Song song, {List<Song>? queue}) async {
    did.add('play ${song.title}');
    this.queue = queue;
    state = NebulaPlayerState(song: song, status: NebulaPlayerStatus.playing);
  }

  @override
  Future<void> togglePlay() async => did.add('toggle');
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Net extends ConnectionNotifier {
  _Net(Connection c) : super(start: false) {
    state = c;
  }
}

late FakePlayer player;

Future<void> start(WidgetTester t,
    {HomeView? shows,
    NebulaPlayerState playing = const NebulaPlayerState(),
    Size size = const Size(393, 852),
    double top = 54,
    double text = 1,
    bool stillness = false,
    bool offline = false,
    bool hinted = true}) async {
  SharedPreferences.setMockInitialValues(
      {if (hinted) 'noor_hint_swipe_up': true});
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  t.view.viewPadding = t.view.padding = FakeViewPadding(top: top, bottom: 20);
  t.platformDispatcher.textScaleFactorTestValue = text;
  if (stillness) {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  player = FakePlayer(playing);
  await t.pumpWidget(ProviderScope(
    overrides: [
      playerProvider.overrideWith((ref) => player),
      homeViewProvider.overrideWithValue(shows ?? view),
      connectionProvider.overrideWith(
          (ref) => _Net(offline ? Connection.offline : Connection.online)),
    ],
    child: MaterialApp(
      home: NoorStage(
          pageFor: (page) => page == NoorPage.home
              ? const NoorHome()
              : Center(child: Text('page ${page.name}'))),
    ),
  ));
  await rest(t);
}

Future<void> rest(WidgetTester t) async {
  for (var i = 0; i < 20; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

ProviderContainer box(WidgetTester t) =>
    ProviderScope.containerOf(t.element(find.byType(NoorHome)));
Finder labelled(String text) => find.bySemanticsLabel(RegExp('^$text'));
Finder onHome(Finder f) =>
    find.descendant(of: find.byType(NoorHome), matching: f);
Finder covers() => onHome(find.byType(NoorPicture));
Future<void> swipe(WidgetTester t, double dy) async {
  await t.timedDragFrom(
      const Offset(196, 400), Offset(0, dy), const Duration(milliseconds: 400));
  await rest(t);
}

void main() {
  // The real letters: the test font's are twice as wide.
  setUpAll(() async {
    final l = FontLoader(NoorLook.family);
    for (final f in ['Light', 'Regular', 'Medium', 'Bold']) {
      l.addFont(Future.value(ByteData.sublistView(
          File('assets/fonts/Inter-$f.ttf').readAsBytesSync())));
    }
    await l.load();
  });

  testWidgets('says the message, why, and shows seven covers in place',
      (t) async {
    await start(t);
    expect(find.text('9 times this week'), findsOneWidget);
    expect(find.bySemanticsLabel('Because you played Satranga a lot'),
        findsOneWidget);
    expect(covers(), findsNWidgets(7));
    // Without a song card everything sits 34 lower than with it.
    Offset at(String name) => t.getCenter(find.ancestor(
        of: onHome(find.text(name)), matching: find.byType(NoorTap)));
    double mid() => t.getCenter(covers().at(0)).dy;
    expect(mid(), closeTo(391.5 + 34, 1.5));
    expect(at('Kesariya').dx, closeTo(62, .5));

    player.show(NebulaPlayerState(
        song: song('Else'), status: NebulaPlayerStatus.playing));
    await rest(t);
    expect(mid(), closeTo(391.5, 1.5));
  });

  testWidgets('a tap plays the song, the seven become the queue', (t) async {
    await start(t);
    await t.tap(labelled('Play Chaleya'));
    await rest(t);
    expect(player.did, ['play Chaleya']);
    expect(player.queue, songs);
    final list = box(t).read(playingListProvider)!;
    expect((list.id, list.title, list.songs),
        ('daily', 'Because you played Satranga a lot', songs));
    // The page stays, and the name says which one plays.
    expect(find.byType(NoorPlayerSheet), findsNothing);
    expect(t.widget<Text>(onHome(find.text('Chaleya'))).style!.fontWeight,
        FontWeight.w700);
    expect(t.widget<Text>(onHome(find.text('Kesariya'))).style!.fontWeight,
        FontWeight.w400);

    // Once more: the player.
    await t.tap(labelled('Chaleya, .*playing. Open the player'));
    await rest(t);
    expect(player.did, ['play Chaleya']);
    expect(find.byType(NoorPlayerSheet), findsOneWidget);
  });

  testWidgets('the middle one plays, pauses and shows that it loads',
      (t) async {
    await start(t);
    await t.tap(labelled('Play Pehle Bhi Main'));
    await rest(t);
    expect(player.did, ['play Pehle Bhi Main']);
    await t.tap(labelled('Pause Pehle Bhi Main'));
    expect(player.did.last, 'toggle');
    player.show(
        NebulaPlayerState(song: songs[0], status: NebulaPlayerStatus.loading));
    await rest(t);
    expect(onHome(find.byType(NoorSpinner)), findsOneWidget);
    expect(find.byType(NoorPlayerSheet), findsNothing);
  });

  testWidgets('the corner of a cover over the middle one is its own',
      (t) async {
    await start(t);
    final r = t.getRect(labelled('Play Tujhe Kitna'));
    expect(r.width, greaterThanOrEqualTo(48));
    final low = t.getRect(labelled('Play Tum Hi Ho'));
    await t.tapAt(Offset(low.right - 6, low.top + 42));
    expect(player.did, ['play Tum Hi Ho']);
  });

  group('fingers', () {
    testWidgets('up opens the player, down opens search', (t) async {
      await start(t,
          playing: NebulaPlayerState(
              song: songs[1], status: NebulaPlayerStatus.playing));
      await swipe(t, -200);
      expect(find.byType(NoorPlayerSheet), findsOneWidget);
      NoorStageScope.of(t.element(find.byType(NoorDock)))!.moveTo(0);
      await rest(t);
      await swipe(t, 200);
      expect(find.text('page search'), findsOneWidget);
    });

    testWidgets('without a song up does nothing, down still searches',
        (t) async {
      await start(t);
      await swipe(t, -200);
      expect(find.byType(NoorPlayerSheet), findsNothing);
      await swipe(t, 40); // not far enough
      expect(find.text('page search'), findsNothing);
      await swipe(t, 200);
      expect(find.text('page search'), findsOneWidget);
    });

    testWidgets('turned off in Settings: nothing moves', (t) async {
      await start(t,
          playing: NebulaPlayerState(
              song: songs[1], status: NebulaPlayerStatus.playing));
      final g = box(t).read(gestureSettingsProvider.notifier);
      await g.set(NoorGesture.bottomCardSwipeUp, false);
      await g.set(NoorGesture.homeSwipeDownSearch, false);
      await rest(t);
      await swipe(t, -200);
      await swipe(t, 200);
      expect(find.byType(NoorPlayerSheet), findsNothing);
      expect(find.text('page search'), findsNothing);
    });
  });

  testWidgets('says once how to open the player', (t) async {
    const hint = 'Swipe up to open the player';
    await start(t, hinted: false);
    expect(find.text(hint), findsNothing);
    await t.tap(labelled('Play Chaleya'));
    await rest(t);
    expect(find.text(hint), findsOneWidget);
    await t.pump(const Duration(seconds: 10));
    await rest(t);
    expect(find.text(hint), findsNothing);
    await t.tap(labelled('Play Kesariya'));
    player.show(
        NebulaPlayerState(song: songs[1], status: NebulaPlayerStatus.paused));
    await rest(t);
    player.show(
        NebulaPlayerState(song: songs[1], status: NebulaPlayerStatus.playing));
    await rest(t);
    expect(find.text(hint), findsNothing);
  });

  testWidgets('nothing played yet: the way to singers', (t) async {
    await start(t, shows: nothing);
    expect(find.text(nothing.why), findsOneWidget);
    await t.tap(find.text('Pick singers'));
    await rest(t);
    expect(find.text('page singers'), findsOneWidget);
  });

  testWidgets('offline with nothing saved: no button that needs internet',
      (t) async {
    await start(t,
        offline: true,
        shows: const HomeView(
            message: '**Offline.** Nothing saved yet', why: 'x'));
    expect(find.text('Pick singers'), findsNothing);
  });

  testWidgets('while it is worked out: blank shapes, nothing to tap or claim',
      (t) async {
    await start(t, shows: HomeView.waiting);
    expect(covers(), findsNWidgets(7));
    expect(find.byType(NoorHeading), findsNothing);
    expect(onHome(find.byType(NoorTap)), findsOneWidget); // Settings
  });

  testWidgets('fewer than seven songs', (t) async {
    await start(t,
        shows: HomeView(message: 'a', why: 'b', songs: songs.sublist(0, 2)));
    expect(covers(), findsNWidgets(2));
    expect(t.takeException(), isNull);
  });

  testWidgets('the settings button', (t) async {
    await start(t);
    await t.tap(find.bySemanticsLabel('Settings'));
    await rest(t);
    expect(find.text('page settings'), findsOneWidget);
  });

  testWidgets('comes to rest, and does not move at all with less motion',
      (t) async {
    await start(t);
    expect(t.binding.hasScheduledFrame, isFalse);
    await start(t, stillness: true);
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  for (final size in const [
    Size(280, 653),
    Size(320, 568),
    Size(360, 640),
    Size(360, 800),
    Size(393, 852),
    Size(480, 1040),
    Size(800, 1280),
    Size(1280, 800),
  ]) {
    for (final text in [.85, 1.0, 1.35]) {
      testWidgets(
          'fits ${size.width.toInt()} × ${size.height.toInt()}, '
          'text $text', (t) async {
        for (final plays in [true, false]) {
          await start(t,
              size: size,
              top: size.height < 700 ? 28 : 54,
              text: text,
              playing: plays
                  ? NebulaPlayerState(
                      song: song('Else'), status: NebulaPlayerStatus.playing)
                  : const NebulaPlayerState());
          expect(t.takeException(), isNull);
          final dock =
              t.getTopLeft(find.byType(NoorDock)).dy + (plays ? 0 : 84);
          final message = t.getRect(find.byType(NoorHeading));
          final taps = find.byWidgetPredicate(
              (w) => w is NoorTap && (w.label ?? '').startsWith('Play '));
          final onPage = onHome(taps);
          expect(onPage.evaluate().length, size.width < 320 ? 5 : isIn([5, 7]));
          // Nothing runs into the message, the bar or the sides, everything
          // is large enough for a finger.
          for (final e in onPage.evaluate()) {
            final r = t.getRect(find.byWidget(e.widget));
            expect(r.width, greaterThanOrEqualTo(48));
            expect(r.height, greaterThanOrEqualTo(48));
            expect(r.top, greaterThanOrEqualTo(message.bottom - 6));
            expect(r.bottom, lessThanOrEqualTo(dock + 1));
          }
          // No two texts on top of each other.
          final words = [
            for (final e in onHome(find.byType(Text)).evaluate())
              if ((e.widget as Text).data case final s?
                  when s.isNotEmpty && s != 'Noor')
                (s, _drawn(t, e))
          ];
          for (final (i, (a, ra)) in words.indexed) {
            expect(ra.left, greaterThanOrEqualTo(0), reason: a);
            expect(ra.right, lessThanOrEqualTo(size.width), reason: a);
            for (final (b, rb) in words.skip(i + 1)) {
              expect(ra.deflate(1).overlaps(rb.deflate(1)), isFalse,
                  reason: '"$a" $ra and "$b" $rb');
            }
          }
          await t.pumpWidget(const SizedBox());
        }
      });
    }
  }

  testWidgets('nothing yet fits the smallest phone with large text', (t) async {
    for (final size in const [Size(280, 653), Size(320, 568)]) {
      await start(t, shows: nothing, size: size, top: 28, text: 1.35);
      expect(t.takeException(), isNull);
      await t.ensureVisible(find.text('Pick singers'));
      await t.pump();
      expect(find.text('Pick singers').hitTestable(), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    }
  });
}

/// Where the letters of a text are, not its whole box.
Rect _drawn(WidgetTester t, Element e) {
  final box = t.getRect(find.byWidget(e.widget));
  final text = e.widget as Text;
  final p = TextPainter(
      text: TextSpan(text: text.data, style: text.style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(e),
      maxLines: 1)
    ..layout();
  final w = p.width < box.width ? p.width : box.width;
  p.dispose();
  return Rect.fromCenter(center: box.center, width: w, height: box.height);
}
