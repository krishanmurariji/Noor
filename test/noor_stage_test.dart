import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/now_playing_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/queue_rules.dart';
import 'package:noor/screens/noor_dock.dart';
import 'package:noor/screens/noor_player_sheet.dart';
import 'package:noor/screens/noor_queue_sheet.dart';
import 'package:noor/screens/noor_stage.dart';
import 'package:noor/screens/noor_stage_scope.dart';
import 'package:noor/theme/noor_look.dart';
import 'package:noor/theme/noor_page_route.dart';
import 'package:noor/theme/noor_page_turn.dart';
import 'package:noor/widgets/noor3/noor_small_sheet.dart';
import 'package:noor/widgets/noor3/noor_spinner.dart';
import 'package:noor/widgets/noor_toast.dart';
import 'package:noor/widgets/noor3/noor_tap.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The new frame: the bar, the black button, the cards and the sheets.

Song song(String title) => Song(
    videoId: title.replaceAll(' ', '').padRight(11, 'x').substring(0, 11),
    title: title,
    artist: 'Singer of $title',
    thumbnailUrl: '');
final songs = [song('Kesariya'), song('Raataan'), song('Tum Hi Ho')];

/// A player that does what it is told and remembers it.
class FakePlayer extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  FakePlayer(super.state);
  final did = <String>[];

  void show(NebulaPlayerState s) => state = s;

  @override
  Future<void> playSong(Song song, {List<Song>? queue}) async {
    did.add('play ${song.title}');
    state = NebulaPlayerState(
        song: song, status: NebulaPlayerStatus.playing, queue: queue ?? [song]);
  }

  @override
  Future<void> togglePlay() async {
    did.add('toggle');
    state = state.copyWith(
        status: state.status == NebulaPlayerStatus.playing
            ? NebulaPlayerStatus.paused
            : NebulaPlayerStatus.playing);
  }

  @override
  Future<void> retryCurrentSong() async => did.add('retry');

  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

late FakePlayer player;

/// The frame with plain pages that only say their name.
Future<void> start(
  WidgetTester t, {
  NebulaPlayerState? playing,
  Size size = const Size(393, 852),
  double text = 1,
  bool realPages = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  t.view.viewPadding =
      t.view.padding = const FakeViewPadding(top: 54, bottom: 20);
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  player = FakePlayer(playing ?? const NebulaPlayerState());
  await t.pumpWidget(ProviderScope(
    overrides: [playerProvider.overrideWith((ref) => player)],
    child: MaterialApp(
      theme: ThemeData(
          pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android:
            NoorPageTurn(PredictiveBackPageTransitionsBuilder()),
      })),
      home: NoorStage(
          pageFor: realPages
              ? null
              : (page) => ColoredBox(
                  color: NoorLook.page,
                  child: Center(child: Text('page ${page.name}')))),
    ),
  ));
  await rest(t);
  final c = ProviderScope.containerOf(t.element(find.byType(NoorStage)));
  c.read(playingListProvider.notifier).state =
      PlayingList(id: 'l', title: 'L', songs: songs);
  await rest(t);
}

NebulaPlayerState on(Song s,
        [NebulaPlayerStatus status = NebulaPlayerStatus.playing]) =>
    NebulaPlayerState(song: s, status: status);

/// Lets every movement finish.
Future<void> rest(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

NoorStageControl stage(WidgetTester t) =>
    NoorStageScope.of(t.element(find.byType(NoorDock)))!;

/// Where the sheets are: the top edge of the player (852: closed).
double playerTop(WidgetTester t) =>
    find.byType(NoorPlayerSheet).evaluate().isEmpty
        ? t.view.physicalSize.height
        : t.getTopLeft(find.byType(NoorPlayerSheet)).dy;
int place(WidgetTester t) => find.byType(NoorPlayerSheet).evaluate().isEmpty
    ? 0
    : playerTop(t) > 1
        ? 1
        : 2;

Finder labelled(String text) => find.bySemanticsLabel(RegExp('^$text'));

/// The middle of the black button: on the bar's top edge.
Offset button(WidgetTester t) => Offset(
    t.view.physicalSize.width / 2, t.getTopLeft(find.byType(NoorDock)).dy + 85);

Future<void> tapButton(WidgetTester t, [int times = 1]) async {
  for (var i = 0; i < times; i++) {
    await t.tapAt(button(t));
    await t.pump(const Duration(milliseconds: 80));
  }
  await t.pump(const Duration(milliseconds: 300));
}

Future<void> back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await rest(t);
}

/// Drags [dy] px in [ms], then lets go. Returns where the player's edge was
/// just before.
Future<double> pull(WidgetTester t, Offset from, double dy, int ms) async {
  final g = await t.startGesture(from);
  const steps = 10;
  for (var i = 1; i <= steps; i++) {
    await g.moveTo(from + Offset(0, dy * i / steps),
        timeStamp: Duration(milliseconds: ms * i ~/ steps));
    await t.pump(Duration(milliseconds: ms ~/ steps));
  }
  final edge = playerTop(t);
  await g.up(timeStamp: Duration(milliseconds: ms + 1));
  await rest(t);
  return edge;
}

const card = Offset(150, 720);

void main() {
  group('the song card', () {
    testWidgets('is there from the first song on', (t) async {
      await start(t);
      expect(find.text('Kesariya'), findsNothing);
      stage(t).moveTo(1);
      await rest(t);
      expect(place(t), 0, reason: 'no player without a song');

      player.show(on(songs[0]));
      await rest(t);
      expect(find.text('Kesariya'), findsOneWidget);
      expect(find.text('Singer of Kesariya'), findsOneWidget);
    });

    testWidgets('a tap opens the player, its button plays and pauses',
        (t) async {
      await start(t, playing: on(songs[0]));
      await t.tap(find.bySemanticsLabel('Pause'));
      expect(player.did, ['toggle']);
      await rest(t);
      expect(place(t), 0);
      await t.tapAt(card);
      await rest(t);
      expect(place(t), 1);
      expect(playerTop(t), closeTo(852 * .3, .5));
    });

    testWidgets('slides to the next and the previous song', (t) async {
      await start(t, playing: on(songs[0]));
      await t.dragFrom(card, const Offset(-120, 0));
      await rest(t);
      expect(player.did, ['play Raataan']);
      await t.dragFrom(card, const Offset(120, 0));
      await rest(t);
      expect(player.did.last, 'play Kesariya');
      // Not far enough: it comes back.
      await t.dragFrom(card, const Offset(-50, 0));
      await rest(t);
      expect(player.did.length, 2);
    });

    testWidgets('says what is going on instead of the singer', (t) async {
      await start(t, playing: on(songs[0], NebulaPlayerStatus.loading));
      expect(find.text('Loading…'), findsOneWidget);
      expect(find.byType(NoorSpinner), findsOneWidget);
      player.show(NebulaPlayerState(
          song: songs[0],
          status: NebulaPlayerStatus.loading,
          cooldownSeconds: 12));
      await t.pump();
      expect(
          find.text('The music server is busy, plays in 12 s'), findsOneWidget);
      player.show(on(songs[0], NebulaPlayerStatus.error));
      await t.pump();
      expect(
          find.text('Could not play. Tap play to try again.'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Play'));
      expect(player.did, ['retry']);
    });
  });

  group('a drag', () {
    testWidgets('moves the player with the finger, and lets go right',
        (t) async {
      await start(t, playing: on(songs[0]));
      // Slow and short: it follows, then goes back.
      final edge = await pull(t, card, -60, 900);
      expect(edge, lessThan(852));
      expect(edge, greaterThan(780));
      expect(place(t), 0);
      // Slow and far: open.
      await pull(t, card, -200, 1200);
      expect(place(t), 1);
      // Short but quick, down again.
      await pull(t, const Offset(196, 300), 45, 120);
      expect(place(t), 0);
      // The same way but slow: stays.
      await pull(t, card, -45, 700);
      expect(place(t), 0);
    });

    testWidgets('up in the player brings the queue, its head goes back',
        (t) async {
      await start(t, playing: on(songs[0]));
      stage(t).moveTo(1);
      await rest(t);
      await pull(t, const Offset(196, 600), -300, 900);
      expect(place(t), 2);
      expect(t.getTopLeft(find.byType(NoorQueueSheet)).dy, closeTo(256, 1));
      final head = t.getCenter(find.descendant(
          of: find.byType(NoorQueueSheet), matching: find.byType(NoorHandle)));
      await pull(t, head, 200, 900);
      expect(place(t), 1);
      expect(find.byType(NoorQueueSheet), findsNothing);
    });

    testWidgets('down on the list of the queue closes it, up scrolls',
        (t) async {
      await start(t, playing: on(songs[0]));
      ProviderScope.containerOf(t.element(find.byType(NoorStage)))
          .read(playingListProvider.notifier)
          .state = PlayingList(id: 'l', title: 'L', songs: [
        songs[0],
        for (var i = 0; i < 40; i++) song('Number $i')
      ]);
      stage(t).moveTo(2);
      await rest(t);
      final list = t.state<ScrollableState>(find.descendant(
          of: find.byType(NoorQueueSheet), matching: find.byType(Scrollable)));
      // From the middle of the list it first scrolls, back to its top.
      await pull(t, const Offset(196, 600), -200, 500);
      await t.pump(const Duration(seconds: 2));
      final down = list.position.pixels;
      expect(down, greaterThan(100));
      expect(place(t), 2);
      await pull(t, const Offset(196, 420), down / 2, 1500);
      expect(place(t), 2);
      list.position.jumpTo(0);
      await rest(t);
      // Taken back: it stays.
      final g = await t.startGesture(const Offset(196, 400));
      for (final dy in [30.0, 40.0, 40.0, -50.0, -50.0]) {
        await g.moveBy(Offset(0, dy));
        await t.pump(const Duration(milliseconds: 80));
      }
      await g.up();
      await rest(t);
      expect(place(t), 2);
      // At its top it takes the queue along.
      await pull(t, const Offset(196, 400), 200, 700);
      expect(place(t), 1);
    });

    testWidgets('one drag never goes two steps', (t) async {
      await start(t, playing: on(songs[0]));
      await pull(t, card, -700, 900);
      expect(place(t), 1);
    });
  });

  group('the black button', () {
    testWidgets('on a page opens Search, once', (t) async {
      await start(t, playing: on(songs[0]));
      await tapButton(t);
      await rest(t);
      expect(find.text('page search'), findsOneWidget);
      expect(player.did, isEmpty);
    });

    testWidgets('searches from the player and the queue too', (t) async {
      await start(t, playing: on(songs[0]));
      for (final from in [1, 2]) {
        stage(t).moveTo(from);
        await rest(t);
        // The button ignores the second half of a double tap, by the real
        // clock, and a fast computer is here again before that is over.
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 360)));
        await tapButton(t);
        await rest(t);
        expect(find.text('page search'), findsOneWidget);
        expect(place(t), 0);
        expect(find.bySemanticsLabel('Search by voice'), findsOneWidget);
        await back(t);
        expect(place(t), from);
      }
      expect(player.did, isEmpty);
    });
  });

  testWidgets('the button on the queue card goes through the play modes',
      (t) async {
    await start(t, playing: on(songs[0]));
    final c = ProviderScope.containerOf(t.element(find.byType(NoorDock)));
    stage(t).moveTo(1);
    await rest(t);
    for (final (mode, said) in [
      (NoorPlayMode.shuffle, 'Queue shuffled'),
      (NoorPlayMode.repeatSong, 'This song repeats'),
      (NoorPlayMode.inOrder, null),
    ]) {
      await t.tap(labelled('Play mode'));
      await t.pump(const Duration(milliseconds: 400));
      expect(c.read(playModeProvider), mode);
      if (said != null) expect(find.text(said), findsOneWidget);
      expect(place(t), 1, reason: 'the queue stays closed');
    }
    await t.pump(const Duration(seconds: 7));
  });

  testWidgets('the player: a room on the left, play and pause on the right',
      (t) async {
    await start(t, playing: on(songs[0]));
    for (final to in [1, 2]) {
      stage(t).moveTo(to);
      await rest(t);
      expect(t.getCenter(labelled('Listen together')).dx, lessThan(60));
      expect(t.getCenter(labelled('Pause')).dx, greaterThan(333));
      await t.tap(labelled('Pause'));
      await rest(t);
      await t.tap(labelled('Play\$'));
      await rest(t);
    }
    expect(player.did, List.filled(4, 'toggle'));
    player.show(on(songs[0], NebulaPlayerStatus.loading));
    await rest(t);
    expect(find.bySemanticsLabel('Loading'), findsWidgets);
  });

  testWidgets(
      'a page grows out of its button, and the first one out of its own',
      (t) async {
    await start(t);
    NoorCircleTurn turn() =>
        t.widget<NoorCircleTurn>(find.byType(NoorCircleTurn).last);
    Offset button(String name) => t.getCenter(
        find.ancestor(of: find.text(name), matching: find.byType(NoorTap)));
    await t.tap(find.text('Library'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(turn().at, button('Library'));
    expect(turn().opens, isTrue);
    expect(find.text('page singers'), findsOneWidget, reason: 'still seen');
    await rest(t);
    expect(find.text('page library'), findsOneWidget);
    expect(find.text('page singers'), findsNothing);
    // Singers lies under it: the Library opens for it.
    await t.tap(find.text('Singers'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(turn().at, button('Singers'));
    expect(turn().opens, isFalse);
    expect(turn().animation.value, inExclusiveRange(.5, .75),
        reason: 'as slowly as it opened');
    expect(find.text('page library'), findsOneWidget);
    await rest(t);
    expect(find.text('page library'), findsNothing);
    // Back: into the button it came from.
    await t.tap(find.text('Library'));
    await rest(t);
    await back(t);
    expect(find.text('page singers'), findsOneWidget);
    expect(find.text('page library'), findsNothing);
    expect(t.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Library and Singers stay, the open one is marked', (t) async {
    final view = t.ensureSemantics();
    await start(t, playing: on(songs[0]));
    String? marked() {
      for (final n in ['Library', 'Singers']) {
        final node = t.getSemantics(
            find.descendant(of: find.byType(NoorDock), matching: find.text(n)));
        if (node.flagsCollection.isSelected == Tristate.isTrue) return n;
      }
      return null;
    }

    expect(find.text('page singers'), findsOneWidget);
    expect(marked(), 'Singers');
    for (final (page, name) in [
      (NoorPage.library, 'Library'),
      (NoorPage.list, 'Library'),
      (NoorPage.singers, 'Singers'),
      (NoorPage.singer, 'Singers'),
      (NoorPage.songs, 'Singers'),
      (NoorPage.search, null),
    ]) {
      stage(t).open(page);
      await rest(t);
      expect(marked(), name, reason: '$page');
    }
    // From the player too, and it closes.
    stage(t).moveTo(1);
    await rest(t);
    await t.tap(find.text('Library'));
    await rest(t);
    expect(find.text('page library'), findsOneWidget);
    expect(place(t), 0);
    await t.tap(find.text('Singers'));
    await rest(t);
    expect(find.text('page singers'), findsOneWidget);
    // Settings has no bar.
    stage(t).open(NoorPage.settings);
    await rest(t);
    expect(t.getTopLeft(find.byType(NoorDock)).dy, greaterThan(852));
    view.dispose();
  });

  group('Back', () {
    testWidgets('small sheet, queue, details, player, page, app', (t) async {
      await start(t, playing: on(songs[0]));
      stage(t).open(NoorPage.library);
      await rest(t);
      stage(t).moveTo(1);
      await rest(t);
      stage(t).moveTo(2);
      await rest(t);
      stage(t).showSheet('**A** sheet', (_) => const Text('inside'));
      await rest(t);
      expect(find.text('inside'), findsOneWidget);

      await back(t);
      expect(find.byType(NoorSmallSheet), findsNothing);
      expect(place(t), 2);
      await back(t);
      expect(place(t), 1);
      stage(t).showDetails(true);
      await rest(t);
      expect(labelled('Close the details'), findsOneWidget);
      await back(t);
      expect(labelled('Close the details'), findsNothing);
      expect(place(t), 1);
      await back(t);
      expect(place(t), 0);
      expect(find.text('page library'), findsOneWidget);
      await back(t);
      expect(find.text('page singers'), findsOneWidget);
      expect(find.text('page library'), findsNothing);

      // On the first page the phone may close the app.
      final scope = t.widget<PopScope<Object?>>(find
          .descendant(
              of: find.byType(NavigatorPopHandler<Object?>),
              matching: find.byType(PopScope<Object?>))
          .first);
      expect(scope.canPop, isTrue);
    });

    testWidgets('from Search opened in the player: the player again',
        (t) async {
      await start(t, playing: on(songs[0]));
      stage(t).moveTo(1);
      await rest(t);
      await tapButton(t);
      await rest(t);
      expect(place(t), 0);
      await back(t);
      expect(find.text('page search'), findsNothing);
      expect(place(t), 1);
    });

    testWidgets(
        "Android's Back swipe leaves the page alone while the player "
        'is open', (t) async {
      await start(t, playing: on(songs[0]));
      stage(t).open(NoorPage.library);
      await rest(t);
      final route = ModalRoute.of(t.element(find.text('page library')))!;
      expect(route.popGestureEnabled, isTrue);
      stage(t).moveTo(1);
      await rest(t);
      expect(route.popGestureEnabled, isFalse);
      stage(t).moveTo(0);
      await rest(t);
      expect(route.popGestureEnabled, isTrue);
      // A question over the frame has Back for itself.
      showDialog<void>(
          context: t.element(find.byType(NoorDock)),
          builder: (_) => const Text('sure'));
      await rest(t);
      expect(route.popGestureEnabled, isFalse);
      await back(t);
      expect(find.text('sure'), findsNothing);
      expect(find.text('page library'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('going to and fro does not pile up pages', (t) async {
      await start(t);
      for (var i = 0; i < 4; i++) {
        stage(t).open(NoorPage.singers);
        await rest(t);
        stage(t).open(NoorPage.library);
        await rest(t);
      }
      await back(t);
      expect(find.text('page singers'), findsOneWidget);
      expect(find.text('page library'), findsNothing);
    });
  });

  testWidgets('the song goes: the player closes', (t) async {
    await start(t, playing: on(songs[0]));
    stage(t).moveTo(2);
    await rest(t);
    player.show(const NebulaPlayerState());
    await rest(t);
    expect(place(t), 0);
  });

  testWidgets('the queue: starts with the next song, a tap plays it',
      (t) async {
    await start(t, playing: on(songs[1]));
    stage(t).moveTo(1);
    await rest(t);
    // The card shows the next one only.
    expect(find.text('Tum Hi Ho'), findsOneWidget);
    expect(find.text('Kesariya'), findsNothing);
    await t.tap(find.text('Tum Hi Ho'));
    await rest(t);
    expect(place(t), 2);
    final list = find.byType(NoorQueueSheet);
    // After the last song come the first ones.
    final rows = [
      for (final s in ['Tum Hi Ho', 'Kesariya'])
        t.getTopLeft(find.descendant(of: list, matching: find.text(s))).dy
    ];
    expect(rows[0], lessThan(rows[1]));
    expect(find.descendant(of: list, matching: find.text('Raataan')),
        findsNothing);
    expect(find.text('2 songs'), findsNothing,
        reason: 'the button for the play mode stands there');
    expect(find.descendant(of: list, matching: labelled('Play mode')),
        findsOneWidget);
    await t.tap(find.descendant(of: list, matching: labelled('Play Kesariya')));
    await rest(t);
    expect(player.did, ['play Kesariya']);
  });

  group('messages', () {
    testWidgets('stand above the dock, and above the player', (t) async {
      await start(t, playing: on(songs[0]));
      Rect pill() => t.getRect(find
          .ancestor(
              of: find.text('Hello'),
              matching: find.byWidgetPredicate(
                  (w) => w is Container && w.constraints?.maxWidth == 350))
          .first);
      NoorToast.show(t.element(find.byType(NoorDock)), 'Hello');
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(pill().bottom, closeTo(662, 1)); // y 612 and 50 high
      await t.pump(const Duration(seconds: 4));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Hello'), findsNothing);

      stage(t).moveTo(1);
      await rest(t);
      NoorToast.show(t.element(find.byType(NoorDock)), 'Hello');
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(pill().bottom, closeTo(234, 1)); // y 184
      // Another page takes it away.
      stage(t).open(NoorPage.library);
      await t.pump();
      expect(find.text('Hello'), findsNothing);
      await rest(t);
    });

    testWidgets('stay long enough to read when the phone wants less motion',
        (t) async {
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await start(t);
      NoorToast.show(t.element(find.byType(NoorDock)), 'Hello');
      await t.pump();
      await t.pump(const Duration(seconds: 2));
      expect(find.text('Hello'), findsOneWidget);
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Hello'), findsNothing);
    });
  });

  testWidgets('the small sheet closes by its ×, beside it and pulled down',
      (t) async {
    await start(t);
    Future<void> open() async {
      stage(t).showSheet(
          '**A** sheet', (_) => const SizedBox(height: 200, child: Text('in')));
      await rest(t);
      expect(find.text('in'), findsOneWidget);
    }

    await open();
    await t.tap(find.bySemanticsLabel('Close'));
    await rest(t);
    expect(find.text('in'), findsNothing);
    await open();
    await t.tapAt(const Offset(200, 200));
    await rest(t);
    expect(find.text('in'), findsNothing);
    await open();
    await t.drag(find.byType(NoorHandle), const Offset(0, 120));
    await rest(t);
    expect(find.text('in'), findsNothing);
  });

  group('screens', () {
    for (final size in const [
      Size(280, 653),
      Size(320, 568),
      Size(360, 740),
      Size(393, 852),
      Size(412, 915),
      Size(600, 960),
      Size(800, 1280),
      Size(1280, 800),
    ]) {
      for (final text in const [.85, 1.0, 1.35]) {
        testWidgets('${size.width.round()}×${size.height.round()}, text $text',
            (t) async {
          await start(t,
              size: size,
              text: text,
              playing: on(song('A song with a very long name that goes on')));
          final view = t.ensureSemantics();
          for (final to in [0, 1, 2]) {
            stage(t).moveTo(to);
            await rest(t);
            expect(t.takeException(), isNull);
            await expectLater(t, meetsGuideline(androidTapTargetGuideline));
            await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
            if (to == 1) {
              // Nothing of the player hides behind the queue card.
              final name =
                  t.getRect(labelled('Singer of A song with a very long name'));
              expect(name.bottom,
                  lessThanOrEqualTo(t.getTopLeft(find.byType(NoorDock)).dy + 1),
                  reason: 'the name is covered');
            }
            if (to == 2) {
              final cover = t.getRect(labelled('Cover of'));
              expect(cover.bottom,
                  lessThan(t.getTopLeft(find.byType(NoorQueueSheet)).dy));
            }
          }
          view.dispose();
        });
      }
    }
  });

  testWidgets('TalkBack: names, and another way for every gesture', (t) async {
    final view = t.ensureSemantics();
    await start(t, playing: on(songs[0]));
    expect(find.bySemanticsLabel('Search'), findsOneWidget);
    expect(labelled('Open the player'), findsOneWidget);
    stage(t).moveTo(1);
    await rest(t);
    // The page behind is out of the way.
    expect(find.semantics.byLabel('page singers'), findsNothing);
    expect(find.bySemanticsLabel('Cover of Kesariya'), findsOneWidget);
    expect(labelled('Open the queue'), findsOneWidget);
    expect(find.bySemanticsLabel('Pause'), findsOneWidget);
    expect(labelled('Play mode, In order'), findsOneWidget);
    expect(find.bySemanticsLabel('Search'), findsOneWidget);
    view.dispose();
  });

  testWidgets("today's pages work inside, without their own song card",
      (t) async {
    await start(t, playing: on(songs[0]), realPages: true);
    for (final page in [
      NoorPage.library,
      NoorPage.singers,
      NoorPage.search,
      NoorPage.settings
    ]) {
      stage(t).open(page);
      await rest(t);
      expect(t.takeException(), isNull, reason: '$page');
      // The song's name stands in the dock and nowhere else.
      expect(
          find.descendant(
              of: find.byType(NoorDock), matching: find.text('Kesariya')),
          findsOneWidget);
    }
    // The gear of Singers opens a page of the frame.
    stage(t).open(NoorPage.singers);
    await rest(t);
    await t.tap(find.bySemanticsLabel('Settings'));
    await rest(t);
    expect(t.getTopLeft(find.byType(NoorDock)).dy, greaterThan(852));
    await back(t);
    expect(t.getTopLeft(find.byType(NoorDock)).dy, lessThan(700));
  });

  testWidgets('a singer opened from a sheet above opens in the frame',
      (t) async {
    await start(t, playing: on(songs[0]));
    showDialog<void>(
        context: t.element(find.byType(NoorDock)),
        builder: (_) => const Text('sheet of old'));
    await rest(t);
    final pages = NoorStageScope.pages(t.element(find.text('sheet of old')));
    pages.push(MaterialPageRoute<void>(
        settings: NoorPage.singer.route,
        builder: (_) => const Text('a singer')));
    await rest(t);
    expect(find.text('sheet of old'), findsNothing);
    expect(find.text('a singer'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(NoorDock), matching: find.text('Singers')),
        findsOneWidget);
    await back(t);
    expect(find.text('page singers'), findsOneWidget);
  });

  testWidgets('the player button opens Listen together, Back the player',
      (t) async {
    await start(t, playing: on(songs[0]));
    stage(t).moveTo(1);
    await rest(t);
    await t.tap(find.bySemanticsLabel('Listen together'));
    await rest(t);
    expect(find.text('page room'), findsOneWidget);
    expect(place(t), 0);
    await back(t);
    expect(find.text('page room'), findsNothing);
    expect(place(t), 1);
  });
}
