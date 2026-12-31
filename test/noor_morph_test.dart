import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/theme/noor_shapes.dart';
import 'package:noor/widgets/noor3/noor_morph.dart';

/// The melting shape draws the whole screen again and again. Once the page is
/// there it has to stand still, or the phone gets warm for nothing.
void main() {
  Future<void> show(WidgetTester tester, bool loading) => tester.pumpWidget(
      MaterialApp(home: NoorMorph(shape: NoorShape.wave, loading: loading)));

  testWidgets('it stands still once it is loaded', (tester) async {
    await show(tester, true);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await show(tester, false);
    await tester.pumpAndSettle(const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 10));
  });

  testWidgets('a second picture that is there at once does not keep it moving',
      (tester) async {
    await show(tester, false);
    await tester.pumpAndSettle();
    await show(tester, true);
    // The next frame already has the picture.
    await show(tester, false);
    await tester.pumpAndSettle(const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 10));
  });
}
