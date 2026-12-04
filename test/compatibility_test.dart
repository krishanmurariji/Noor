// Compatibility: every main screen on small and big phones and a tablet,
// with the phone's text size from normal to the largest, in light and
// dark. Nothing may overflow or throw.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/screens/home_screen.dart';
import 'package:noor/screens/player_screen.dart';
import 'package:noor/screens/search_screen.dart';
import 'package:noor/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Song s(String id, String t, String a) =>
    Song(videoId: id.padRight(11, 'x'), title: t, artist: a, thumbnailUrl: '');
final songs = [
  s('a', 'Tum Hi Ho', 'Arijit Singh'),
  s('b', 'A very long song title that goes on and on (Official Video) 4K',
      'Several Artists, Featuring Someone Else'),
  s('c', 'أغنية 🎵', '歌手'),
];

class _Player extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  _Player(super.s);
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

const phones = {
  'small 320x568': Size(320, 568),
  'Galaxy S24 411x915': Size(411, 915),
  'big 430x932': Size(430, 932),
  'tablet 800x1280': Size(800, 1280),
};
const textSizes = [1.0, 1.3, 1.6, 2.0];

final screens = <String, Widget Function()>{
  'Home': () => const HomeScreen(),
  'Player': () => const PlayerScreen(),
  'Search': () => const SearchPage(),
  'Settings': () => const SettingsScreen(),
};

void main() {
  final playing = NebulaPlayerState(
      song: songs[1], status: NebulaPlayerStatus.playing, queue: songs);

  for (final screen in screens.entries) {
    for (final phone in phones.entries) {
      for (final text in textSizes) {
        for (final dark in [false, true]) {
          testWidgets(
              '${screen.key} · ${phone.key} · text ${text}x · '
              '${dark ? 'dark' : 'light'}', (t) async {
            SharedPreferences.setMockInitialValues({
              'nebula_history':
                  jsonEncode(songs.map((x) => x.toMap()).toList()),
            });
            t.view.physicalSize = phone.value;
            t.view.devicePixelRatio = 1.0;
            addTearDown(t.view.reset);
            await t.pumpWidget(ProviderScope(
              overrides: [playerProvider.overrideWith((ref) => _Player(playing))],
              child: MaterialApp(
                theme: ThemeData(
                    brightness: dark ? Brightness.dark : Brightness.light),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(text)),
                  child: child!,
                ),
                home: screen.value(),
              ),
            ));
            for (var i = 0; i < 12; i++) {
              await t.pump(const Duration(milliseconds: 100));
            }
            expect(t.takeException(), isNull);
          });
        }
      }
    }
  }
}
