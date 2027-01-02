import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noor/theme/noor_look.dart';
import 'package:noor/widgets/noor3/noor_mark.dart';

void main() {
  const res = 'android/app/src/main/res';

  testWidgets('the logo is in the middle while the app opens', (t) async {
    // As in main.dart: nothing around it, not even a text direction.
    await t.pumpWidget(const NoorOpening());
    final box = t.getRect(find.byType(NoorMark));
    expect(box.width, 120);
    expect(box.center, t.getCenter(find.byType(NoorOpening)));
    expect(t.takeException(), isNull);
  });

  test("Android's launch screen and icon have the colour of the page", () {
    final page =
        NoorLook.page.toARGB32().toRadixString(16).substring(2).toUpperCase();
    final colours = File('$res/values/colors.xml').readAsStringSync();
    expect(colours, contains('"launch_background">#$page<'));
    expect(colours, contains('"ic_launcher_background">#$page<'));
  });

  test('every launch screen shows the logo', () {
    for (final f in [
      'drawable/launch_background.xml',
      'drawable-v21/launch_background.xml',
      'values-v31/styles.xml',
      'values-night-v31/styles.xml',
    ]) {
      expect(
          File('$res/$f').readAsStringSync(), contains('@drawable/splash_logo'),
          reason: f);
    }
  });
}
