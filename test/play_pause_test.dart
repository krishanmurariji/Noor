import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/widgets/noor3/noor_spinner.dart';
import 'package:noor/widgets/noor3/play_pause.dart';

/// The button that plays and pauses, and how its icon goes over.
void main() {
  var taps = 0;
  Future<void> show(WidgetTester t,
          {bool playing = false, bool loading = false, bool still = false}) =>
      t.pumpWidget(MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: NoorPlayCircle(
                playing: playing,
                loading: loading,
                filled: playing,
                label: playing ? 'Pause' : 'Play',
                onTap: () => taps++),
          ),
        ),
      ));

  testWidgets('play swings into pause, then nothing moves', (t) async {
    await show(t);
    expect(t.hasRunningAnimations, isFalse);
    await show(t, playing: true);
    await t.pump(const Duration(milliseconds: 100));
    expect(t.hasRunningAnimations, isTrue);
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    expect(t.hasRunningAnimations, isFalse);
    expect(find.bySemanticsLabel('Pause'), findsOneWidget);
  });

  testWidgets('without movements it is just there', (t) async {
    await show(t, still: true);
    await show(t, playing: true, still: true);
    await t.pump();
    expect(t.hasRunningAnimations, isFalse);
  });

  testWidgets('while it loads the arrow stays, and a tap does nothing',
      (t) async {
    taps = 0;
    await show(t, loading: true);
    expect(find.byType(NoorPlayPause), findsOneWidget);
    expect(find.byType(NoorSpinner), findsOneWidget);
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    await t.tap(find.byType(NoorPlayCircle));
    expect(taps, 0);
    await show(t, playing: true);
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(NoorSpinner), findsNothing);
    await t.tap(find.byType(NoorPlayCircle));
    expect(taps, 1);
  });
}
