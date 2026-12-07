// Accessibility: buttons big enough to hit (48 dp, Android's guide),
// every button named for TalkBack, and text readable against its
// background. Screens as people see them.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/screens/home_screen.dart';
import 'package:noor/screens/player_screen.dart';
import 'package:noor/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Song s(String id, String t) => Song(
    videoId: id.padRight(11, 'x'), title: t, artist: 'Artist', thumbnailUrl: '');
final songs = [s('a', 'Alpha'), s('b', 'Beta'), s('c', 'Gamma')];

class _Player extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  _Player(super.s);
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

Future<void> show(WidgetTester t, Widget screen,
    {NebulaPlayerState player = const NebulaPlayerState()}) async {
  SharedPreferences.setMockInitialValues(
      {'nebula_history': jsonEncode(songs.map((x) => x.toMap()).toList())});
  t.view.physicalSize = const Size(411, 891);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [playerProvider.overrideWith((ref) => _Player(player))],
    child: MaterialApp(home: screen),
  ));
  for (var i = 0; i < 15; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> checkAll(WidgetTester t) async {
  final handle = t.ensureSemantics();
  await expectLater(t, meetsGuideline(androidTapTargetGuideline));
  await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(t, meetsGuideline(textContrastGuideline));
  handle.dispose();
}

final playingState = NebulaPlayerState(
    song: songs[0], status: NebulaPlayerStatus.playing, queue: songs);

void main() {
  final playing = playingState;

  testWidgets('Home', (t) async {
    await show(t, const HomeScreen(), player: playing);
    await checkAll(t);
  });

  testWidgets('the player', (t) async {
    await show(t, const PlayerScreen(), player: playing);
    await checkAll(t);
  });

  testWidgets('Settings', (t) async {
    await show(t, const SettingsScreen());
    await checkAll(t);
  });
}
