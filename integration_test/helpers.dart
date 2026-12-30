import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:noor/providers/library_shows_provider.dart';
import 'package:noor/screens/noor_cover.dart';
import 'package:noor/screens/noor_dock.dart';
import 'package:noor/theme/noor_icons.dart';
import 'package:noor/widgets/noor3/noor_buttons.dart';

/// Pumps real frames until [finder] finds something or [timeout] passes.
/// Returns whether it was found. Never uses pumpAndSettle: the app has
/// endless animations (spinning records, the timeline).
Future<bool> waitFor(WidgetTester t, Finder finder,
    {Duration timeout = const Duration(seconds: 30)}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return true;
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  return false;
}

/// Lets the app run for [d] of real time.
Future<void> idle(WidgetTester t, Duration d) async {
  final end = DateTime.now().add(d);
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 100));
    await Future<void>.delayed(const Duration(milliseconds: 150));
  }
}

bool _surfaceReady = false;

/// Saves a screenshot through the driver (build/emulator_shots/<name>.png).
Future<void> shot(
    IntegrationTestWidgetsFlutterBinding b, WidgetTester t, String name) async {
  if (!_surfaceReady) {
    await b.convertFlutterSurfaceToImage();
    _surfaceReady = true;
  }
  await t.pump();
  await b.takeScreenshot(name);
}

/// Prints a line the workflow log shows clearly.
void report(String line) => debugPrint('NOOR-E2E: $line');

/// The black button in the middle of the bar: on a page it opens search.
Future<void> tapBlackButton(WidgetTester t) async {
  final dock = t.getRect(find.byType(NoorDock));
  await t.tapAt(Offset(dock.center.dx, dock.top + 85));
}

/// The arrows that put a suggestion in the search box, one for each.
final suggestionArrows =
    find.byWidgetPredicate((w) => w is NoorIcon && w.glyph == NoorGlyph.insert);

/// Opens the songs on this phone in the Library. They only show there once
/// they are switched on, as in Settings, Library.
Future<void> openLocalMusic(WidgetTester t) async {
  await ProviderScope.containerOf(t.element(find.byType(NoorDock)))
      .read(libraryShowsProvider.notifier)
      .set(LibraryPart.phone, true);
  await idle(t, const Duration(seconds: 1));
  final card = find.bySemanticsLabel('Local music');
  // The next card is mostly off the screen: its left side can be tapped.
  if (card.evaluate().isNotEmpty) {
    await t.tapAt(t.getTopLeft(card.last) + const Offset(20, 40));
  }
  await idle(t, const Duration(seconds: 1));
}

/// Opens the player with a tap on the song card above the bar.
Future<void> openPlayer(WidgetTester t) async {
  final dock = t.getRect(find.byType(NoorDock));
  await t.tapAt(Offset(dock.center.dx, dock.top + 25));
  await idle(t, const Duration(seconds: 1));
}

/// Holds the cover in the player: the details of the song open.
Future<void> holdCover(WidgetTester t) async {
  final finger = await t.startGesture(t.getCenter(find.byType(NoorCover)));
  await idle(t, const Duration(seconds: 1));
  await finger.up();
}

/// A phone without songs starts with the Welcome: on to Singers.
Future<void> skipWelcome(WidgetTester t) async {
  if (await waitFor(t, find.text('Skip'),
      timeout: const Duration(seconds: 20))) {
    await t.tap(find.text('Skip'));
    report('welcome: skipped');
  }
}

/// The button that plays the song in [row].
Finder playOf(Finder row) => find.descendant(
    of: row,
    matching: find.byWidgetPredicate(
        (w) => w is NoorCircleButton && w.label.startsWith('Play ')));
