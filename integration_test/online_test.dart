// The real app on an Android emulator, online: first run, search, tap a
// song, see feedback at once, and see how playback ends up.
//
// YouTube often refuses data-centre networks (like GitHub's), so the test
// does not fail when YouTube says no; it fails when the app itself does:
// a crash, a frozen screen, or no feedback after a tap.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:noor/main.dart' as app;
import 'package:noor/screens/noor_singers.dart';
import 'package:noor/widgets/noor3/song_details.dart';
import 'package:noor/widgets/noor3/song_row.dart';

import 'helpers.dart';

void main() {
  final b = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('first run → search → play', (t) async {
    app.main();
    await skipWelcome(t);
    expect(
        await waitFor(t, find.byType(NoorSingers),
            timeout: const Duration(seconds: 90)),
        isTrue,
        reason: 'Singers did not appear');
    await idle(t, const Duration(seconds: 2));
    await shot(b, t, '01_home_first_run');

    await tapBlackButton(t);
    await idle(t, const Duration(seconds: 1));
    // YouTube's suggestions while typing.
    await t.enterText(find.byType(TextField).first, 'Kesar');
    final suggested = await waitFor(t, suggestionArrows,
        timeout: const Duration(seconds: 15));
    await shot(b, t, '01b_suggestions');
    report(suggested
        ? 'suggestions: ${suggestionArrows.evaluate().length} shown'
        : 'suggestions: none came back');

    await t.enterText(find.byType(TextField).first, 'Kesariya');
    await t.testTextInput.receiveAction(TextInputAction.search);

    final outcome = find.byWidgetPredicate((w) =>
        w is NoorSongRow ||
        (w is Text &&
            (w.data ?? '').contains(RegExp(
                r"offline|limiting|failed|timed out|No match",
                caseSensitive: false))));
    expect(
        await waitFor(t, outcome, timeout: const Duration(seconds: 60)), isTrue,
        reason: 'Search gave no answer at all');
    await idle(t, const Duration(seconds: 1));
    await shot(b, t, '02_search');

    final rows = find.byType(NoorSongRow);
    if (rows.evaluate().isEmpty) {
      report('search: YouTube gave no results here (blocked or offline)');
      return;
    }
    report('search: ${rows.evaluate().length} results');

    // Play on a song plays it.
    await t.tap(playOf(rows.first));
    // Feedback must be quick: the song card comes up and "Loading…" appears.
    expect(
        await waitFor(t, find.text('Loading…'),
            timeout: const Duration(seconds: 3)),
        isTrue,
        reason: 'No loading feedback after tapping a song');
    await shot(b, t, '03_loading');

    final settled = await waitFor(
        t,
        find.byWidgetPredicate((w) =>
            w is Text &&
            (w.data ?? '').contains(RegExp(
                r'Retry in|server is busy|Could not|refused|limiting|Skipped',
                caseSensitive: false))),
        timeout: const Duration(seconds: 60));
    final stillLoading = find.text('Loading…').evaluate().isNotEmpty;
    report(settled
        ? 'playback: YouTube refused here (see screenshot)'
        : stillLoading
            ? 'playback: still loading after 60 s'
            : 'playback: started');
    await shot(b, t, '04_after_play');

    // A second song from the same list must show the loading feedback too.
    if (find.byType(NoorSongRow).evaluate().length > 1) {
      await t.tap(playOf(rows.at(1)));
      // Feedback either way: "Loading…", or, when YouTube is limiting this
      // network, the immediate "Retry in …" (the app does not hammer it).
      final answered = find.byWidgetPredicate((w) =>
          w is Text &&
          (w.data ?? '').contains(RegExp(
              r'Loading…|server is busy|Retry in|limiting|Could not|refused',
              caseSensitive: false)));
      expect(await waitFor(t, answered, timeout: const Duration(seconds: 3)),
          isTrue,
          reason: 'No feedback for the second song');
      report(find.text('Loading…').evaluate().isNotEmpty
          ? 'second song: loading shown'
          : 'second song: answered at once (YouTube limiting this network)');
      await idle(t, const Duration(seconds: 2));
    }

    // The player opens from the song card; holding its cover opens the
    // details of the song.
    await openPlayer(t);
    await shot(b, t, '05_player');
    await holdCover(t);
    expect(
        await waitFor(t, find.byType(NoorSongDetails),
            timeout: const Duration(seconds: 3)),
        isTrue,
        reason: 'Holding the cover did not open the details');
    final gotDetails = await waitFor(
        t, find.textContaining('views', findRichText: true),
        timeout: const Duration(seconds: 20));
    await shot(b, t, '06_details');
    report(gotDetails
        ? 'details: opened with the views'
        : 'details: opened, YouTube gave no numbers here');
    expect(t.takeException(), isNull);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
