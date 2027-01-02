// The real app on an Android emulator in airplane mode (the workflow turns
// it on before this runs, and grants the music permission).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:noor/main.dart' as app;
import 'package:noor/screens/noor_singers.dart';
import 'package:noor/widgets/noor3/song_row.dart';

import 'helpers.dart';

void main() {
  final b = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('airplane mode: offline pill, offline search, Local songs',
      (t) async {
    app.main();
    await skipWelcome(t);
    expect(
        await waitFor(t, find.byType(NoorSingers),
            timeout: const Duration(seconds: 90)),
        isTrue,
        reason: 'Artists did not appear');

    expect(
        await waitFor(t, find.text('Offline · saved songs only'),
            timeout: const Duration(seconds: 40)),
        isTrue,
        reason: 'The offline message did not appear in airplane mode');
    await shot(b, t, '05_offline_home');
    report('offline: message shown');

    // Local songs with the permission granted: no permission button.
    await t.tap(find.text('Library').first);
    await idle(t, const Duration(seconds: 1));
    await openLocalMusic(t);
    // The workflow grants the permission right after install; the app
    // checks again when the list opens. Give it a few seconds.
    final asks = find.text('Allow access');
    final end = DateTime.now().add(const Duration(seconds: 15));
    while (DateTime.now().isBefore(end) && asks.evaluate().isNotEmpty) {
      await idle(t, const Duration(seconds: 1));
      if (asks.evaluate().isEmpty) break;
      // Opening the Library again makes the app check the permission again.
      await t.tap(find.text('Artists').last);
      await idle(t, const Duration(milliseconds: 600));
      await t.tap(find.text('Library').first);
      await openLocalMusic(t);
    }
    await shot(b, t, '06_local_songs');
    expect(asks, findsNothing,
        reason: 'Permission was granted but Local songs still asks for it');
    // An empty screen, or another list, must not pass for this one.
    expect(
        find.text('Local music').evaluate().isNotEmpty ||
            find.text('Nothing here yet').evaluate().isNotEmpty,
        isTrue,
        reason: 'The Library did not show Local songs');
    report('local songs: permission respected');
    // A short tone is placed in the phone's Music folder by the workflow.
    final tone = find.text('Noor Test Tone');
    if (await waitFor(t, tone, timeout: const Duration(seconds: 10))) {
      report('local songs: phone song listed');
      await t.tap(playOf(
          find.ancestor(of: tone.first, matching: find.byType(NoorSongRow))));
      await idle(t, const Duration(seconds: 3));
      await shot(b, t, '06b_phone_song_playing');
      report('local songs: phone song tapped offline');
      // On a real Android: the music protection can be asked for again while
      // a song plays. MusicGuard depends on it.
      final refused = await const MethodChannel('noor/exits')
          .invokeMethod<String>('protect');
      expect(refused, isNull, reason: 'Android refused the music protection');
      report('music protection: asked for again');
    } else {
      report('local songs: phone song NOT listed');
    }

    await tapBlackButton(t);
    await idle(t, const Duration(seconds: 1));
    await t.enterText(find.byType(TextField).first, 'rain');
    await t.testTextInput.receiveAction(TextInputAction.search);
    expect(
        await waitFor(t, find.text('No match for “rain” on this phone'),
            timeout: const Duration(seconds: 15)),
        isTrue,
        reason: 'Offline search did not say so');
    await shot(b, t, '07_offline_search');
    report('offline: search explains and searches the phone');
    expect(t.takeException(), isNull);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
