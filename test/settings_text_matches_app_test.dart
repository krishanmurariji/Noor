// What Settings says a gesture does must match what the app really does.
// The swipe-left text once still said "Like" after Like had been replaced
// by Add to queue; these tests read the real buttons and compare.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/gesture_settings_provider.dart';
import 'package:noor/widgets/song_row.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The names of the buttons a swiped song card shows (as TalkBack reads
/// them).
Future<List<String>> swipeActions(WidgetTester t) async {
  SharedPreferences.setMockInitialValues({});
  t.view.physicalSize = const Size(411, 891);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  const song =
      Song(videoId: 'XPDec1vxj6s', title: 'One', artist: 'A', thumbnailUrl: '');
  await t.pumpWidget(ProviderScope(
      child: MaterialApp(
          home: Scaffold(
              body: Center(child: NoorSongRow(song: song, onTap: () {}))))));
  await t.pump();
  await t.fling(find.text('One'), const Offset(-300, 0), 1200);
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  final actions = find.byKey(const ValueKey('actions'));
  expect(actions, findsOneWidget);
  final labels = <String>[];
  for (final e in find
      .descendant(of: actions, matching: find.byType(Semantics))
      .evaluate()) {
    final l = (e.widget as Semantics).properties.label;
    if (l != null && l.isNotEmpty && !labels.contains(l)) labels.add(l);
  }
  return labels;
}

/// "Shows A, B and C" → ["A", "B", "C"].
List<String> named(String subtitle) => subtitle
    .replaceFirst(RegExp(r'^(Shows|Reveals)\s+'), '')
    .split(RegExp(r',\s*|\s+and\s+'))
    .map((x) => x.trim())
    .where((x) => x.isNotEmpty)
    .toList();

void main() {
  testWidgets('swipe a song left: Settings names exactly the buttons shown',
      (t) async {
    final shown = await swipeActions(t);
    expect(shown, containsAll(['Add to queue', 'Add to playlist']));
    final said = named(NoorGesture.songCardSwipe.subtitle);
    // Every button is mentioned…
    for (final b in shown) {
      expect(said.any((w) => b.toLowerCase().contains(w.toLowerCase())), isTrue,
          reason: 'Settings does not mention "$b" (it says: $said)');
    }
    // …and nothing is mentioned that is not there.
    for (final w in said) {
      expect(
          shown.any((b) => b.toLowerCase().contains(w.toLowerCase())), isTrue,
          reason: 'Settings mentions "$w", but the buttons are $shown');
    }
  });
}
