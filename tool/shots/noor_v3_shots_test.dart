import 'dart:async';
// ignore_for_file: invalid_use_of_visible_for_testing_member
// Pictures of the new design, to lay beside design/noor-v3/screens/. Not part
// of the test run:
//
//   flutter test tool/shots/noor_v3_shots_test.dart --update-goldens
//
// writes build/shots/v3-*.png. A new screen gets one `shot` per state.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/connection_provider.dart';
import 'package:noor/providers/daily_provider.dart';
import 'package:noor/providers/now_playing_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/queue_rules.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/services/song_details.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:noor/providers/room_provider.dart';
import 'package:noor/services/rooms/room.dart';
import 'package:noor/screens/noor_dock.dart';
import 'package:noor/screens/noor_queue_sheet.dart';
import 'package:noor/screens/noor_home.dart';
import 'package:noor/screens/noor_library.dart';
import 'package:noor/providers/search_provider.dart';
import 'package:noor/providers/search_suggestions_provider.dart';
import 'package:noor/screens/noor_search.dart';
import 'package:noor/screens/noor_singers.dart';
import 'package:noor/services/app_log.dart';
import 'package:noor/services/equalizer_settings.dart';
import 'package:noor/services/updater.dart';
import 'package:noor/screens/noor_stage.dart';
import 'package:noor/screens/noor_stage_scope.dart';
import 'package:noor/screens/noor_welcome.dart';
import 'package:noor/providers/welcome_provider.dart';
import 'package:noor/services/audio_devices.dart';
import 'package:noor/services/daily_message.dart';
import 'package:noor/widgets/noor3/buds_sheet.dart';
import 'package:noor/theme/noor_artwork.dart';
import 'package:noor/theme/noor_icons.dart';
import 'package:noor/theme/noor_look.dart';
import 'package:noor/theme/noor_page_turn.dart';
import 'package:noor/theme/noor_shapes.dart';
import 'package:noor/widgets/noor3/noor_buttons.dart';
import 'package:noor/widgets/noor3/noor_empty.dart';
import 'package:noor/widgets/noor3/noor_heading.dart';
import 'package:noor/widgets/noor3/noor_picture.dart';
import 'package:noor/widgets/noor3/noor_strip.dart';
import 'package:noor/widgets/noor3/noor_switch.dart';
import 'package:noor/widgets/noor3/noor_top.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:noor/providers/suggestions_provider.dart';
import 'package:noor/widgets/noor3/song_row.dart';
import 'package:noor/widgets/noor_toast.dart';
import 'package:noor/services/suggestions.dart';
import '../../test/support/fake_account.dart';
import '../../test/support/noor_frame.dart' as frame;
import 'stand_in_art.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(
        ByteData.sublistView(File('assets/fonts/$f').readAsBytesSync())));
  }
  await l.load();
}

/// Draws [screen] as on the phone of the design: 393 by 852, with its status
/// bar of 54, at twice the size.
Future<void> shot(WidgetTester t, String name, Widget screen,
    {Size size = const Size(393, 852),
    double text = 1,
    int rest = 20,
    List<Override> overrides = const [],
    Future<void> Function()? before}) async {
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = size * 2;
  // Short phones have a thin status bar.
  t.view.padding =
      FakeViewPadding(top: size.height < 700 ? 56 : 108, bottom: 40);
  t.view.viewPadding = t.view.padding;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
          pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android:
            NoorPageTurn(PredictiveBackPageTransitionsBuilder())
      })),
      home: Material(color: NoorLook.page, child: screen),
    ),
  ));
  await t.pump();
  await before?.call();
  for (var i = 0; i < rest; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  await expectLater(find.byType(MaterialApp),
      matchesGoldenFile('../../build/shots/v3-$name.png'));
}

void main() {
  setUpAll(() async {
    await _font('Inter', [
      'Inter-Light.ttf',
      'Inter-Regular.ttf',
      'Inter-Medium.ttf',
      'Inter-Bold.ttf'
    ]);
    await _font('Fascinate', ['Fascinate-Regular.ttf']);
    NoorArtwork.debugImageFor = _art;
  });
  tearDownAll(() => NoorArtwork.debugImageFor = null);

  testWidgets('all the small parts', (t) async {
    await shot(t, 'parts', const _Parts(), size: const Size(393, 1540));
  });

  testWidgets('all the small parts, small phone and large text', (t) async {
    await shot(t, 'parts-small', const _Parts(),
        size: const Size(280, 1900), text: 1.35);
  });

  testWidgets('the frame: page', (t) => _frame(t, 'frame-page', 0));
  testWidgets('the frame: player', (t) => _frame(t, 'frame-player', 1));
  testWidgets('the frame: queue', (t) => _frame(t, 'frame-queue', 2));
  for (final (name, ms, by) in const [
    ('to-queue-1', 90, 'Arijit Singh'),
    ('to-queue-2', 150, 'Arijit Singh'),
    ('to-queue-3', 230, 'Arijit Singh'),
    ('to-queue-many-1', 90, 'Arijit Singh, Karan Aujla, Shubh, AP Dhillon'),
    ('to-queue-many-2', 150, 'Arijit Singh, Karan Aujla, Shubh, AP Dhillon'),
    ('to-queue-many-3', 230, 'Arijit Singh, Karan Aujla, Shubh, AP Dhillon'),
  ]) {
    testWidgets(
        'into the queue: $name',
        (t) => _frame(t, name, 1,
                rest: 0,
                song: _song(
                    'kesariya',
                    by.contains(',')
                        ? 'Party All Night With The Whole Family'
                        : 'Kesariya',
                    by), then: () async {
              NoorStageScope.of(t.element(find.byType(NoorDock)))!.moveTo(2);
              await t.pump();
              await t.pump(Duration(milliseconds: ms));
            }));
  }
  testWidgets(
      'into the queue: on hold',
      (t) => _frame(t, 'queue-hold', 2, then: () async {
            for (var i = 0; i < 2; i++) {
              await t.tap(find.bySemanticsLabel(RegExp('^Play mode')));
              await t.pump(const Duration(milliseconds: 300));
            }
          }));
  final party = _song('kesariya', 'Party All Night',
      'Arijit Singh, Karan Aujla, Jubin Nautiyal, Shreya Ghoshal, Shubh, Diljit Dosanjh, AP Dhillon');
  testWidgets('the player: seven singers',
      (t) => _frame(t, 'player-many', 1, song: party));
  testWidgets('the queue: seven singers',
      (t) => _frame(t, 'queue-many', 2, song: party));
  testWidgets(
      'the player: seven singers, small phone, large text',
      (t) => _frame(t, 'player-many-small', 1,
          song: party, size: const Size(280, 653), text: 1.35));
  for (final (name, song) in [
    ('details-many', party),
    (
      'details-two',
      _song('raataan', 'Raataan Lambiyan', 'Jubin Nautiyal, Asees Kaur')
    ),
    ('details-bare', _song('softly', 'Softly', 'Karan Aujla')),
  ]) {
    testWidgets(
        'song details: $name',
        (t) => _frame(t, name, 1, song: song, more: [
              if (name == 'details-bare')
                songDetailsSourceProvider.overrideWithValue(_Bare()),
            ], then: () async {
              NoorStageScope.of(t.element(find.byType(NoorDock)))!
                  .showDetails(true);
            }));
  }
  testWidgets(
      'the player: two singers',
      (t) => _frame(t, 'player-two', 1,
          song: _song(
              'raataan', 'Raataan Lambiyan', 'Jubin Nautiyal, Asees Kaur')));
  testWidgets('the frame: paused',
      (t) => _frame(t, 'frame-paused', 1, status: NebulaPlayerStatus.paused));
  testWidgets(
      'the player: loading',
      (t) =>
          _frame(t, 'player-loading', 1, status: NebulaPlayerStatus.loading));
  testWidgets(
      'the player: a room',
      (t) => _frame(t, 'player-room', 1,
          room: _room(['Aisha', 'Krishan', 'Rohan']), me: 'krishan'));
  testWidgets(
      'room: silent player',
      (t) => _frame(t, 'player-room-silent', 1,
              status: NebulaPlayerStatus.paused,
              room: _room(['Aisha', 'Krishan', 'Rohan']),
              me: 'krishan',
              more: [roomSilentProvider.overrideWith((ref) => true)],
              then: () async {
            NoorToast.show(
                t.element(find.byType(NoorDock)), "Aisha isn't answering",
                action: 'Leave');
            await t.pump(const Duration(milliseconds: 50));
            await t.pump(const Duration(milliseconds: 400));
          }));
  testWidgets(
      'the queue: a song swiped',
      (t) => _frame(t, 'queue-swiped', 2, then: () async {
            await t.timedDrag(find.text(_songs[2].title), const Offset(-170, 0),
                const Duration(milliseconds: 400));
          }));
  testWidgets(
      'song details',
      (t) => _frame(t, 'details', 1, then: () async {
            NoorStageScope.of(t.element(find.byType(NoorDock)))!
                .showDetails(true);
          }));
  testWidgets(
      'add to a playlist',
      (t) => _frame(t, 'add-to-playlist', 2, then: () async {
            await _somePlaylists(t);
            await t.timedDrag(find.text(_songs[2].title), const Offset(-170, 0),
                const Duration(milliseconds: 400));
            await t.pump(const Duration(milliseconds: 500));
            await t.tap(find.text('Playlist'));
          }));
  testWidgets(
      'new playlist',
      (t) => _frame(t, 'new-playlist', 2, then: () async {
            await _somePlaylists(t);
            await t.timedDrag(find.text(_songs[2].title), const Offset(-170, 0),
                const Duration(milliseconds: 400));
            await t.pump(const Duration(milliseconds: 500));
            await t.tap(find.text('Playlist'));
            await t.pump();
            await t.pump(const Duration(seconds: 1));
            await t.tap(find.bySemanticsLabel(RegExp('New playlist')));
            await t.pump();
            await t.pump(const Duration(seconds: 1));
            await t.enterText(find.byType(TextField), 'Rainy evening');
          }));
  testWidgets(
      'song details: small phone, large text',
      (t) => _frame(t, 'details-small', 1,
              size: const Size(280, 653), text: 1.35, then: () async {
            NoorStageScope.of(t.element(find.byType(NoorDock)))!
                .showDetails(true);
          }));
  testWidgets(
      'add to a playlist: seven',
      (t) => _frame(t, 'add-to-playlist-7', 2, then: () async {
            await _somePlaylists(t, more: 3);
            await t.timedDrag(find.text(_songs[2].title), const Offset(-170, 0),
                const Duration(milliseconds: 400));
            await t.pump(const Duration(milliseconds: 500));
            await t.tap(find.text('Playlist'));
          }));
  testWidgets(
      'add to a playlist: on its way',
      (t) => _frame(t, 'add-to-playlist-mid', 2, rest: 0, then: () async {
            await _somePlaylists(t);
            await t.timedDrag(find.text(_songs[2].title), const Offset(-170, 0),
                const Duration(milliseconds: 400));
            await t.pump(const Duration(milliseconds: 500));
            await t.tap(find.text('Playlist'));
            await t.pump();
            await t.pump(const Duration(milliseconds: 20));
            await t.pump(const Duration(milliseconds: 230));
          }));
  for (final (name, open) in [
    ('history', 'hist'),
    ('local-ask', 'music'),
    ('playlist', '2'),
    ('album', 'MPREb_0'),
  ]) {
    testWidgets('library: $name', (t) => _library(t, 'library-$name', open));
  }
  for (final (name, size, text) in const [
    ('library-opened', Size(393, 852), 1.0),
    ('library-opened-small', Size(280, 653), 1.35),
  ]) {
    testWidgets(
        'song row: $name',
        (t) =>
            _library(t, name, 'hist', size: size, text: text, then: () async {
              await t.pump(const Duration(seconds: 1));
              await t.tap(find.text('Raataan Lambiyan'));
            }));
  }
  testWidgets(
      'song row: swiped',
      (t) => _library(t, 'library-swiped', 'hist', then: () async {
            await t.pump(const Duration(seconds: 1));
            await t.timedDrag(find.text('Raataan Lambiyan'),
                const Offset(-170, 0), const Duration(milliseconds: 400));
          }));
  for (final (name, times) in [('liked', 1), ('unliked', 2)]) {
    testWidgets(
        'song row: $name',
        (t) => _library(t, 'library-$name', 'hist', then: () async {
              await t.pump(const Duration(seconds: 1));
              for (var i = 0; i < times; i++) {
                if (i > 0) await t.pump(const Duration(seconds: 1));
                await t.tap(find.text('Raataan Lambiyan'));
                await t.pump(const Duration(milliseconds: 90));
                await t.tap(find.text('Raataan Lambiyan'));
              }
              await t.pump();
              await t.pump(const Duration(milliseconds: 350));
            }, rest: 0));
  }
  // Suggestions: in a list, in the details, among the artists, in Settings.
  for (final (name, size, text) in const [
    ('', Size(393, 852), 1.0),
    ('-small', Size(280, 653), 1.0),
    ('-large', Size(393, 852), 1.6),
  ]) {
    testWidgets(
        'suggest: songs$name',
        (t) => _library(t, 'suggest-songs$name', '0',
                size: size,
                text: text,
                more: [
                  similarSongsProvider.overrideWith((ref, _) => [
                        for (final (id, n, by) in [_so, _b, _l])
                          _song(id, n, by)
                      ]),
                ]));
    testWidgets(
        'suggest: playlist$name',
        (t) => _library(t, 'suggest-playlist$name', '0',
                size: size,
                text: text,
                more: [
                  playlistCheckProvider.overrideWith((ref) => {
                        for (final (i, s)
                            in ref.watch(playlistProvider).first.songs.indexed)
                          if (i == 1 || i == 4)
                            s.videoId: PlaylistHint(
                                ref.watch(playlistProvider)[2],
                                moves: true)
                      }),
                ], then: () async {
              await t.pump(const Duration(seconds: 1));
              await t.tap(find.byType(NoorSongRow).at(1));
            }));
    testWidgets(
        'suggest: artists$name',
        (t) =>
            _singers(t, 'suggest-artists$name', size: size, text: text, more: [
              keptSingersProvider.overrideWith(
                  (ref) => (singers: _eleven.take(6).toList(), played: true)),
              similarArtistsProvider
                  .overrideWith((ref) => _eleven.skip(6).toList()),
            ]));
    testWidgets(
        'suggest: settings$name',
        (t) => _settings(t, 'suggest-settings$name',
            size: size,
            text: text,
            then: () => t.drag(find.byType(ListView), const Offset(0, -380))));
  }
  testWidgets(
      'suggest: swiped',
      (t) => _library(t, 'suggest-swiped', '0', more: [
            similarSongsProvider.overrideWith((ref, _) => [
                  for (final (id, n, by) in [_so, _b, _l]) _song(id, n, by)
                ]),
          ], then: () async {
            await t.pump(const Duration(seconds: 1));
            await t.timedDrag(find.text('Born to Shine'), const Offset(-170, 0),
                const Duration(milliseconds: 400));
          }));
  testWidgets(
      'song row: queue',
      (t) => _frame(t, 'queue-opened', 2, then: () async {
            await t.tap(find.descendant(
                of: find.byType(NoorQueueSheet),
                matching: find.text(_songs[2].title)));
          }));
  testWidgets('library: new',
      (t) => _library(t, 'library-new', null, empty: true, silent: true));
  testWidgets(
      'library: sliding',
      (t) => _library(t, 'library-sliding', '2', then: () async {
            for (var i = 0; i < 5; i++) {
              await t.pump(const Duration(milliseconds: 100));
            }
            final g = await t.startGesture(const Offset(330, 220));
            for (var i = 0; i < 13; i++) {
              await g.moveBy(const Offset(-10, 0));
              await t.pump(const Duration(milliseconds: 30));
            }
          }));
  testWidgets(
      'library: a card held',
      (t) => _library(t, 'library-held', '1', then: () async {
            for (var i = 0; i < 5; i++) {
              await t.pump(const Duration(milliseconds: 100));
            }
            final g = await t.startGesture(const Offset(150, 220));
            await t.pump(const Duration(milliseconds: 500));
            await g.moveBy(const Offset(-30, -20));
            await t.pump(const Duration(milliseconds: 300));
          }));
  testWidgets(
      'library: small',
      (t) => _library(t, 'library-small', '1',
          size: const Size(280, 653), text: 1.35));
  testWidgets(
      'singers: loading',
      (t) => _singers(t, 'singer-loading',
          loading: true, then: () => t.tap(find.text('Karan Aujla'))));
  testWidgets(
      'singers: held',
      (t) => _singers(t, 'singers-held',
          then: () => t.longPress(find.text('Karan Aujla'))));
  for (final (name, tap, ms) in const [
    ('turn-1', 'Library', 200),
    ('turn-2', 'Library', 300),
    ('turn-3', 'Artists', 260),
  ]) {
    testWidgets(
        'turn: $name',
        (t) => _library(t, name, 'fav', rest: 0, then: () async {
              for (final to in ['Artists', if (tap == 'Library') 'Library']) {
                await t.tap(find.descendant(
                    of: find.byType(NoorDock), matching: find.text(to)));
                await t.pump();
                await t.pump(Duration(milliseconds: to == tap ? ms : 700));
              }
            }));
  }
  testWidgets('singers: kept', (t) => _singers(t, 'singers'));
  testWidgets(
      'singers: small',
      (t) =>
          _singers(t, 'singers-small', size: const Size(280, 653), text: 1.35));
  testWidgets(
      'singers: one',
      (t) =>
          _singers(t, 'singer', then: () => t.tap(find.text('Karan Aujla'))));
  testWidgets(
      'singers: one, lower',
      (t) => _singers(t, 'singer-low', then: () async {
            await t.tap(find.text('Karan Aujla'));
            await t.pump();
            await t.pump(const Duration(milliseconds: 600));
            await t.drag(
                find.byType(CustomScrollView).last, const Offset(0, -760));
          }));
  testWidgets(
      'singers: all songs',
      (t) => _singers(t, 'singer-songs', then: () async {
            await t.tap(find.text('Karan Aujla'));
            await t.pump();
            await t.pump(const Duration(milliseconds: 600));
            await t.tap(find.text('See all'));
          }));
  testWidgets('search: recent', (t) => _search(t, 'search'));
  testWidgets(
      'search: typing', (t) => _search(t, 'search-typing', type: 'ari'));
  testWidgets('search: results',
      (t) => _search(t, 'search-results', type: 'arijit', ask: true));
  testWidgets(
      'search: which songs',
      (t) => _search(t, 'search-show',
          type: 'arijit',
          ask: true,
          then: () => t.tap(find.text('Best match'))));
  testWidgets(
      'search: albums',
      (t) => _search(t, 'search-albums',
          type: 'arijit',
          ask: true,
          then: () => t.tap(find.text('Albums').first)));
  testWidgets('search: no match',
      (t) => _search(t, 'search-none', type: 'xqzw', ask: true));
  testWidgets(
      'search: small',
      (t) => _search(t, 'search-small',
          type: 'arijit', ask: true, size: const Size(280, 653), text: 1.35));
  testWidgets('settings: top', (t) => _settings(t, 'settings'));
  testWidgets(
      'account: signed out',
      (t) => _settings(t, 'account-out',
          more: accountOverrides(FakeFirebase(), FakeGoogle())));
  for (final (name, taps) in const [
    ('account-in', <String>[]),
    ('account', ['Meera Shah']),
    ('account-sign-out', ['Meera Shah', 'Sign out']),
    ('account-delete', ['Meera Shah', 'Delete my account']),
  ]) {
    testWidgets(
        'account: $name',
        (t) => _settings(t, name,
                more: accountOverrides(FakeFirebase(), FakeGoogle()),
                then: () async {
              for (final row in ['Continue with Google', ...taps]) {
                await t.tap(find.text(row).last);
                for (var i = 0; i < 60; i++) {
                  await t.pump(const Duration(milliseconds: 60));
                }
              }
            }));
  }
  testWidgets(
      'account: welcome',
      (t) => _welcome(t, 'welcome-in', 0,
          more: accountOverrides(FakeFirebase(), FakeGoogle())));
  testWidgets(
      'account: welcome 2',
      (t) => _welcome(t, 'welcome-account', 0,
              more: accountOverrides(FakeFirebase(), FakeGoogle()),
              then: () async {
            await t.tap(find.text('Sign up'));
            await t.pump(const Duration(milliseconds: 400));
            await t.pump(const Duration(milliseconds: 400));
          }));
  testWidgets(
      'settings: bottom',
      (t) => _settings(t, 'settings-low',
          then: () => t.drag(find.byType(ListView), const Offset(0, -900))));
  for (final (row, name) in const [
    ('Choose what it shows', 'library-shows'),
    ('Equalizer', 'equalizer'),
    ('Gestures', 'gestures'),
    ('Voice control', 'voice'),
    ('Clear listening history', 'clear'),
    ('Fallback sources', 'servers'),
    ('Playback log', 'log'),
    ('Made by Krishan Murari', 'maker'),
  ]) {
    testWidgets(
        'settings: $row',
        (t) => _settings(t, name, then: () async {
              await t.scrollUntilVisible(find.text(row), 150,
                  scrollable: find.byType(Scrollable).last);
              await t.ensureVisible(find.text(row));
              await t.pump();
              await t.tap(find.text(row));
            }));
  }
  testWidgets(
      'settings: small',
      (t) => _settings(t, 'settings-small',
          size: const Size(280, 653), text: 1.35));
  testWidgets('room: alone', (t) => _roomPage(t, 'room', const ['You']));
  testWidgets(
      'room: requests',
      (t) => _roomPage(t, 'room-asks', const ['You'],
          knocks: const ['Aisha', 'Rohan']));
  testWidgets('room: asking',
      (t) => _roomPage(t, 'room-asking', const [], role: RoomRole.knocking));
  testWidgets(
      'room: you lead',
      (t) => _roomPage(t, 'room-lead', const ['You', 'Aisha', 'Rohan'],
          knocks: const ['Zara'], song: true));
  testWidgets(
      'room: a song request',
      (t) => _roomPage(t, 'room-song', const ['You', 'Aisha', 'Rohan'],
          knocks: const ['Zara'],
          song: true,
          then: () => t.tap(find.text('Raataan Lambiyan'))));
  testWidgets(
      'room: one person',
      (t) => _roomPage(t, 'room-person', const ['You', 'Aisha', 'Rohan'],
          then: () => t.tap(find.text('Aisha'))));
  testWidgets(
      'room: someone else leads',
      (t) => _roomPage(t, 'room-guest', const ['Aisha', 'You', 'Rohan'],
          role: RoomRole.listener));
  testWidgets(
      'room: silent',
      (t) => _roomPage(t, 'room-silent', const ['Aisha', 'You', 'Rohan'],
          role: RoomRole.listener, silent: true));
  testWidgets(
      'room: silent small',
      (t) => _roomPage(t, 'room-silent-small', const ['Aisha', 'You', 'Rohan'],
          role: RoomRole.listener,
          silent: true,
          size: const Size(280, 653),
          text: 1.6));
  testWidgets(
      'room: small',
      (t) => _roomPage(t, 'room-small', const ['You', 'Aisha', 'Rohan', 'Zara'],
          knocks: const ['Kabir'], size: const Size(280, 653), text: 1.35));
  testWidgets('welcome: 1', (t) => _welcome(t, 'welcome-1', 0));
  testWidgets('welcome: 2', (t) => _welcome(t, 'welcome-2', 1));
  testWidgets('welcome: 3', (t) => _welcome(t, 'welcome-3', 2));
  testWidgets('welcome: 4', (t) => _welcome(t, 'welcome-4', 3));
  testWidgets(
      'welcome: scrolled',
      (t) => _welcome(t, 'welcome-scrolled', 1,
          then: () =>
              t.drag(find.text('Arijit Singh'), const Offset(0, -420))));
  for (final step in [0, 1, 2, 3]) {
    testWidgets(
        'welcome: small $step',
        (t) => _welcome(t, 'welcome-small-$step', step,
            size: const Size(280, 653), text: 1.35));
  }
  testWidgets(
      'welcome: earbuds',
      (t) => _frame(t, 'buds', 1, song: _songs[0], then: () async {
            await t.runAsync(() async {
              showBuds(const AudioDeviceEvent(
                  connected: true, name: 'Galaxy Buds3', wired: false));
              for (var i = 0; i < 12; i++) {
                await t.pump(const Duration(milliseconds: 60));
                await Future<void>.delayed(const Duration(milliseconds: 60));
              }
            });
          }));
  testWidgets('Home', (t) => _home(t, 'home', _taste));
  testWidgets('Home: playing',
      (t) => _home(t, 'home-playing', _arrivals, song: _songs[0]));
  testWidgets('Home: a cover plays',
      (t) => _home(t, 'home-one-plays', _because, song: _because.songs[0]));
  testWidgets('Home: singers picked', (t) => _home(t, 'home-picked', _picked));
  testWidgets(
      'Home: nothing yet', (t) => _home(t, 'home-nothing', _nothingYet));
  testWidgets('Home: being worked out',
      (t) => _home(t, 'home-waiting', HomeView.waiting));
  testWidgets(
      'Home: small phone',
      (t) => _home(t, 'home-360', _because,
          song: _songs[0], size: const Size(360, 640)));
  testWidgets(
      'Home: small phone, large text',
      (t) => _home(t, 'home-360-large', _because,
          song: _songs[0], size: const Size(360, 640), text: 1.35));
  testWidgets(
      'Home: smallest phone, large text',
      (t) => _home(t, 'home-280-large', _because,
          song: _songs[0], size: const Size(280, 653), text: 1.35));
  testWidgets(
      'Home: smallest phone, nothing yet',
      (t) => _home(t, 'home-280-nothing', _nothingYet,
          size: const Size(280, 653), text: 1.35));
  testWidgets(
      'Home: tablet',
      (t) => _home(t, 'home-tablet', _taste,
          song: _songs[0], size: const Size(800, 1280)));
  testWidgets(
      'the frame: small phone, large text, player',
      (t) => _frame(t, 'frame-small-player', 1,
          size: const Size(280, 653), text: 1.35));
  testWidgets(
      'the frame: small phone, large text, queue',
      (t) => _frame(t, 'frame-small-queue', 2,
          size: const Size(280, 653), text: 1.35));
}

/// A player that stands still in the state it was given.
class _Player extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  _Player(super.state);
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

Song _song(String id, String title, String singer) => Song(
    videoId: id.padRight(11, 'x'),
    title: title,
    artist: singer,
    thumbnailUrl: 'im/$id.jpg');
final _songs = [
  _song('kesariya', 'Kesariya', 'Arijit Singh'),
  _song('raataan', 'Raataan Lambiyan', 'Jubin Nautiyal'),
  _song('tumhiho', 'Tum Hi Ho', 'Arijit Singh'),
  _song('softly', 'Softly', 'Karan Aujla'),
];

HomeView _view(String message, String why, List<(String, String, String)> l) =>
    HomeView(
        message: message,
        why: why,
        songs: [for (final (id, title, by) in l) _song(id, title, by)]);

const _r = ('raataan-lambiyan', 'Raataan Lambiyan', 'Jubin Nautiyal');
const _e = ('excuses', 'Excuses', 'AP Dhillon');
const _l = ('lahore', 'Lahore', 'Guru Randhawa');
const _so = ('softly', 'Softly', 'Karan Aujla');
const _p = ('pehle-bhi-main', 'Pehle Bhi Main', 'Vishal Mishra');
const _k = ('kesariya', 'Kesariya', 'Arijit Singh');
const _c = ('chaleya', 'Chaleya', 'Arijit Singh');
const _t = ('tum-hi-ho', 'Tum Hi Ho', 'Arijit Singh');
const _b = ('born-to-shine', 'Born to Shine', 'Diljit Dosanjh');

final _taste = _view('Songs that match **your taste**',
    'From your last two weeks of listening', [
  _p, _r, _e, _l, //
  ('night-changes', 'Night Changes', 'One Direction'),
  ('blinding-lights', 'Blinding Lights', 'The Weeknd'), _so,
]);
final _arrivals = _view('**New arrivals** from artists you play',
    'You play Karan Aujla and AP Dhillon most days', [
  _so, _e, _b, //
  ('brown-munde', 'Brown Munde', 'AP Dhillon'),
  ('high-rated-gabru', 'High Rated Gabru', 'Guru Randhawa'), _l,
  ('satranga', 'Satranga', 'Arijit Singh'),
]);
final _because =
    _view('Because you played **Satranga** a lot', '9 times this week', [
  _p, _k, //
  ('apna-bana-le', 'Apna Bana Le', 'Arijit Singh'), _c,
  ('tujhe-kitna-chahne-lage', 'Tujhe Kitna Chahne Lage', 'Arijit Singh'), _t,
  _r,
]);
final _picked = _view(
    '**Start** with artists you picked',
    'Play a few songs and this gets closer to you',
    [_k, _t, _r, _e, _so, _c, _b]);
const _nothingYet = HomeView(
    message: '**Nothing** played yet',
    why: 'Search for a song you love, or pick artists and Noor will suggest '
        'songs here.');

Future<void> _home(WidgetTester t, String name, HomeView view,
    {Song? song, Size size = const Size(393, 852), double text = 1}) async {
  SharedPreferences.setMockInitialValues({'noor_hint_swipe_up': true});
  await shot(t, name, NoorStage(pageFor: (_) => const NoorHome()),
      size: size,
      text: text,
      overrides: [
        homeViewProvider.overrideWithValue(view),
        playerProvider.overrideWith((ref) => _Player(song == null
            ? const NebulaPlayerState()
            : NebulaPlayerState(
                song: song, status: NebulaPlayerStatus.playing))),
        songPlaceProvider.overrideWithValue(const PlaybackProgress(
            Duration(minutes: 2, seconds: 46),
            Duration(minutes: 4, seconds: 28))),
      ]);
}

/// A room that stands still. The first of [names] leads.
class _Room extends RoomNotifier {
  _Room(Ref ref, RoomSnapshot room, this.me) : super(ref, null) {
    state = RoomState(
        role: room.starUid == me ? RoomRole.star : RoomRole.listener,
        code: room.code,
        room: room);
  }
  final String me;
  @override
  String get uid => me;
}

RoomSnapshot _room(List<String> names) => RoomSnapshot(
    code: 'K7QM2X',
    name: "${names.first}'s room",
    starUid: names.first.toLowerCase(),
    starName: names.first,
    members: [
      for (final (i, n) in names.indexed) RoomMember(n.toLowerCase(), n, i, i)
    ],
    knocks: const [],
    asks: const [],
    blocked: const {},
    play: RoomPlay(_songs[0], 0, true, 1),
    queue: _songs.sublist(1),
    notes: const {});

/// Photos of singers come from Google, in the size asked for.
const _google = 'https://yt3.googleusercontent.com/';
ImageProvider _art(String url) => standInArt(url.startsWith(_google)
    ? 'im/${url.substring(_google.length).split('=').first}'
    : url);

Finder labelled(String text) => find.bySemanticsLabel(text);

Future<void> _somePlaylists(WidgetTester t, {int more = 0}) async {
  final lists = ProviderScope.containerOf(t.element(find.byType(NoorDock)))
      .read(playlistProvider.notifier);
  await lists.loaded;
  for (final (name, song) in [
    ('Bollywood', _k),
    ('English', _e),
    ('Road Trip', _r),
    ('Late Night', ('tumhiho', 'Tum Hi Ho', 'Arijit Singh')),
    ...[('Punjabi', _so), ('Morning', _p), ('A long name for a playlist', _l)]
        .take(more)
  ]) {
    final p = await lists.create(name);
    await lists.addSong(p.id, _song(song.$1, song.$2, song.$3));
  }
}

class _Bare implements SongDetailsSource {
  @override
  Future<SongDetails?> fetch(String videoId) async => SongDetails(
      videoId: videoId,
      channel: 'x',
      views: 25400000,
      likes: 150000,
      published: DateTime(2025, 8, 17));
}

class _Details implements SongDetailsSource {
  @override
  Future<SongDetails?> fetch(String videoId) async => SongDetails(
      videoId: videoId,
      channel: 'Sony',
      views: 500000000,
      likes: 5000000,
      published: DateTime(2022, 7, 17),
      duration: const Duration(minutes: 4, seconds: 28),
      albumName: 'Kesariya, single',
      artistName: 'Arijit Singh',
      description: 'Label: Sony Music India');
}

final _albums = [
  for (final (i, (name, kind, year, cover)) in [
    ('Best of Arijit Singh', 'Album', '2016', 'al-best-of-arijit-singh'),
    ('Sad Love Songs', 'Album', '2024', 'al-arijit-singh-sad-love-songs'),
    ('Chaleya', 'Single', '2023', 'al-chaleya-single'),
    ('Gehra Hua', 'Single', '2025', 'al-gehra-hua-single'),
    ('Divide', 'Album', '2017', 's-perfect'),
  ].indexed)
    AlbumRef(
        id: 'MPREb_$i',
        title: name,
        kind: kind,
        year: year,
        coverUrl: 'im/$cover.jpg')
];

class _Albums extends SavedAlbumsNotifier {
  _Albums() {
    state = _albums;
  }
}

String _saved(List<(String, String, String)> l) =>
    jsonEncode([for (final (id, title, by) in l) _song(id, title, by).toMap()]);

const _nine = [_t, _k, _c, _r, _p, _e, _l, _so, _b];

/// The Library with something in it.
Future<void> _library(WidgetTester t, String name, String? open,
        {Future<void> Function()? then,
        bool empty = false,
        bool silent = false,
        int rest = 20,
        List<Override> more = const [],
        Size size = const Size(393, 852),
        double text = 1}) =>
    _frame(t, name, 0,
        page: NoorPage.library,
        rest: rest,
        silent: silent,
        then: then,
        size: size,
        text: text,
        prefs: empty
            ? const {}
            : {
                'nebula_history': _saved(_nine),
                'nebula_playlists': jsonEncode([
                  for (final (i, (name, first)) in [
                    ('Bollywood', _k),
                    ('English', _e),
                    ('Road Trip', _r),
                    ('Late Night', _so),
                  ].indexed)
                    {
                      'id': '$i',
                      'name': name,
                      'songs': jsonDecode(_saved([first, ..._nine.skip(i + 3)]))
                    }
                ])
              },
        more: [
          ...more,
          libraryOpenProvider.overrideWith((ref) => open),
          keptSingersProvider
              .overrideWith((ref) => (singers: _eleven, played: true)),
          if (!empty) savedAlbumsProvider.overrideWith((ref) => _Albums()),
          albumPageProvider.overrideWith((ref, a) async => AlbumPage(
              album: a,
              tracks: [for (final (id, n, by) in _nine) _song(id, n, by)])),
        ]);

final _eleven = [
  for (final (i, (name, photo)) in [
    ('Arijit Singh', 'a-arijit-singh'),
    ('Shreya Ghoshal', 'a-shreya-ghoshal'),
    ('Karan Aujla', 'a-karan-aujla'),
    ('Diljit Dosanjh', 'a-diljit-dosanjh'),
    ('AP Dhillon', 'a-ap-dhillon'),
    ('Atif Aslam', 'a-atif-aslam'),
    ('Shubh', 'a-shubh'),
    ('Ed Sheeran', 'a-ed-sheeran'),
    ('Jubin Nautiyal', 'a-jubin-nautiyal'),
    ('Guru Randhawa', 'a-guru-randhawa'),
    ('Vishal Mishra', 'a-vishal-mishra'),
  ].indexed)
    ArtistRef(id: 'UC$i', name: name, photoUrl: '$_google$photo.jpg=w226')
];

class _Online extends ConnectionNotifier {
  _Online() : super(start: false, check: () async => true) {
    state = Connection.online;
  }
}

Future<void> _singers(WidgetTester t, String name,
    {Future<void> Function()? then,
    bool loading = false,
    List<Override> more = const [],
    Size size = const Size(393, 852),
    double text = 1}) {
  final songs = [for (final (id, n, by) in _nine) _song(id, n, by)];
  return _frame(t, name, 0,
      page: NoorPage.singers,
      then: then,
      size: size,
      text: text,
      more: [
        ...more,
        if (more.isEmpty)
          keptSingersProvider
              .overrideWith((ref) => (singers: _eleven, played: true)),
        if (loading)
          singerPageProvider
              .overrideWith((ref, id) => Completer<ArtistPage>().future)
        else
          singerPageProvider.overrideWith((ref, id) async => ArtistPage(
              id: id,
              name: 'Arijit Singh',
              photoUrl: 'im/a-arijit-singh-560.jpg',
              topSongs: songs,
              albums: _albums.take(2).toList(),
              singles: _albums.skip(2).take(2).toList(),
              similar: _eleven.skip(1).toList())),
        albumPageProvider
            .overrideWith((ref, a) async => AlbumPage(album: a, tracks: songs)),
      ]);
}

class _Found extends SearchNotifier {
  _Found(super.ref);
  @override
  Future<void> search(String rawQuery) async => state = SearchState(
      query: rawQuery,
      status: SearchStatus.loaded,
      results: rawQuery == 'xqzw'
          ? const []
          : [for (final (id, n, by) in _nine) _song(id, n, by)]);
}

Future<void> _search(WidgetTester t, String name,
    {String? type,
    bool ask = false,
    Future<void> Function()? then,
    Size size = const Size(393, 852),
    double text = 1}) {
  final none = type == 'xqzw';
  return _frame(t, name, 0,
      page: NoorPage.search,
      size: size,
      text: text,
      prefs: {
        SearchHistoryNotifier.key:
            '["arijit singh", "tum hi ho", "lofi hindi", "road trip songs"]'
      },
      more: [
        keptSingersProvider
            .overrideWith((ref) => (singers: _eleven, played: true)),
        searchProvider.overrideWith(_Found.new),
        singerForQueryProvider
            .overrideWith((ref, q) async => none ? null : _eleven.first),
        singersFoundProvider.overrideWith((ref, q) async => _eleven),
        albumsFoundProvider.overrideWith(
            (ref, q) async => none ? const <AlbumRef>[] : _albums),
        suggestionFetcherProvider.overrideWithValue((q) async => [
              'arijit singh songs',
              'arijit singh new song',
              'arijit singh live',
              'ari ari',
              'ariana grande'
            ]),
      ], then: () async {
    if (type != null) await t.enterText(find.byType(TextField), type);
    if (ask) await t.testTextInput.receiveAction(TextInputAction.search);
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    await then?.call();
  });
}

class _Updates extends Updater {
  _Updates() : super(null, currentBuild: 251) {
    state = const UpdateState(phase: UpdatePhase.upToDate);
  }
}

Future<void> _settings(WidgetTester t, String name,
    {Future<void> Function()? then,
    List<Override> more = const [],
    Size size = const Size(393, 852),
    double text = 1}) {
  AppLog.instance.clear();
  final from = DateTime(2026, 9, 29, 16, 5, 20);
  for (final (after, line) in const [
    (0, '[N] Connection: online'),
    (6, '[N] Tapped: Kesariya'),
    (7, '[N] Finding the stream'),
    (8, '[N] stream refused, trying the next one'),
    (8, '[N] Stream ready, opus 160 kbps'),
    (9, '[N] Playing'),
    (10, '[N] Saved for offline: Kesariya'),
  ]) {
    AppLog.instance.add(line, now: from.add(Duration(seconds: after)));
  }
  return _frame(t, name, 0,
      page: NoorPage.settings,
      size: size,
      text: text,
      then: then,
      prefs: {
        SuggestSwitches.key: '{}',
        kEqualizerKey: '{"on":true,"preset":"Bass Boost","custom":[]}'
      },
      more: [
        updaterProvider.overrideWith((ref) => _Updates()),
        systemEqualizerProvider.overrideWith((ref) async => false),
        ...more,
      ]);
}

Future<void> _roomPage(WidgetTester t, String name, List<String> names,
    {RoomRole role = RoomRole.star,
    List<String> knocks = const [],
    bool song = false,
    bool silent = false,
    Future<void> Function()? then,
    Size size = const Size(393, 852),
    double text = 1}) {
  final asked = _nine.firstWhere((s) => s.$2 == 'Raataan Lambiyan');
  return _frame(t, name, 0,
      page: NoorPage.room,
      size: size,
      text: text,
      then: then,
      prefs: {
        'room_my_name': 'Krishan'
      },
      more: [
        if (silent) roomSilentProvider.overrideWith((ref) => true),
        roomProvider.overrideWith((ref) => frame.FakeRoom(
            ref,
            RoomState(
              role: role,
              code: 'K7QM2X',
              knockingName: 'Aisha',
              room: names.isEmpty
                  ? null
                  : frame.room(names, knocks: [
                      for (final k in knocks) RoomKnock(k, k, 1)
                    ], asks: [
                      if (song)
                        RoomAsk('a1', 'song', 'aisha', 'Aisha',
                            _song(asked.$1, asked.$2, asked.$3), 1)
                    ]),
            ),
            'you')),
      ]);
}

/// The Welcome, [step] screens on, with what the design has picked.
Future<void> _welcome(WidgetTester t, String name, int step,
    {Future<void> Function()? then,
    List<Override> more = const [],
    Size size = const Size(393, 852),
    double text = 1}) async {
  SharedPreferences.setMockInitialValues({});
  NoorArtwork.debugImageFor = (url) {
    final singer = kWelcomeSingers
        .where((s) => url.startsWith(s.photoUrl.split('=').first))
        .firstOrNull;
    return standInArt(singer == null
        ? url
        : 'im/a-${singer.name.toLowerCase().replaceAll(' ', '-')}.jpg');
  };
  addTearDown(() => NoorArtwork.debugImageFor = _art);
  await shot(t, name, const NoorWelcomeGate(child: SizedBox()),
      size: size,
      text: text,
      overrides: [
        dailyProvider.overrideWith((ref) => _Today(ref)),
        playerProvider
            .overrideWith((ref) => _Player(const NebulaPlayerState())),
        connectionProvider.overrideWith((ref) => _Online()),
        singerPageProvider.overrideWith(
            (ref, id) async => ArtistPage(id: id, name: '', similar: _eleven)),
        ...more,
      ], before: () async {
    Future<void> tap(String text) async {
      await t.pump(const Duration(milliseconds: 400));
      await t.ensureVisible(find.text(text));
      await t.pump();
      await t.tap(find.text(text));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
    }

    await t.pump();
    if (step > 0) {
      await tap('Get started');
      await tap('Arijit Singh');
      await tap('Shreya Ghoshal');
    }
    if (step > 1) {
      await tap('Continue');
      await tap('Hindi');
      await tap('Punjabi');
    }
    if (step > 2) await tap('Continue');
    await then?.call();
  });
}

class _Today extends DailyNotifier {
  _Today(super.ref) {
    state = DailyState(
        ready: true,
        message: DailyMessage(
            kind: DailyMessage.picked,
            message: '**Start** with artists you picked',
            why: '',
            songs: [
              for (final n in const [
                'Tum Hi Ho',
                'Raataan Lambiyan',
                'Excuses',
                'Brown Munde',
                'Satranga'
              ])
                if (_nine.where((s) => s.$2 == n).firstOrNull case final s?)
                  _song(s.$1, s.$2, s.$3)
                else
                  _song(n.toLowerCase().replaceAll(' ', '-'), n, '')
            ]));
  }
  @override
  Future<void> work() async {}
}

/// The frame over an empty page.
Future<void> _frame(WidgetTester t, String name, int place,
    {NebulaPlayerStatus status = NebulaPlayerStatus.playing,
    Song? song,
    bool silent = false,
    int rest = 20,
    RoomSnapshot? room,
    String me = '',
    Future<void> Function()? then,
    NoorPage? page,
    List<Override> more = const [],
    Map<String, Object> prefs = const {},
    Size size = const Size(393, 852),
    double text = 1}) async {
  SharedPreferences.setMockInitialValues({
    'noor_hint_slide_cover': true,
    SuggestSwitches.key: SuggestSwitches.allOff,
    ...prefs
  });
  await shot(
      t,
      name,
      NoorStage(
          pageFor: page != null
              ? null
              : (_) => const Column(children: [
                    NoorTopRow(
                        action: NoorCircleButton(
                            icon: NoorGlyph.settings,
                            label: 'Settings',
                            onTap: _nothing)),
                  ])),
      size: size,
      text: text,
      rest: rest,
      overrides: [
        playerProvider.overrideWith((ref) => _Player(silent
            ? const NebulaPlayerState()
            : NebulaPlayerState(song: song ?? _songs[0], status: status))),
        singerByNameProvider.overrideWith((ref, name) async =>
            _eleven.where((a) => a.name == name).firstOrNull),
        songDetailsSourceProvider.overrideWithValue(_Details()),
        albumNamedProvider.overrideWith((ref, key) async => null),
        singersNamedProvider.overrideWith((ref, names) async => const [
              ArtistRef(
                  id: 'a',
                  name: 'Arijit Singh',
                  photoUrl: '${_google}a-arijit-singh.jpg=w226')
            ]),
        if (room != null)
          roomProvider.overrideWith((ref) => _Room(ref, room, me)),
        songPlaceProvider.overrideWithValue(const PlaybackProgress(
            Duration(minutes: 2, seconds: 46),
            Duration(minutes: 4, seconds: 28))),
        playingListProvider.overrideWith(
            (ref) => PlayingList(id: 'l', title: 'L', songs: _songs)),
        ...more,
      ], before: () async {
    final dock = find.byType(NoorDock);
    NoorStageScope.of(t.element(dock))!.moveTo(place);
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    if (page != null) {
      NoorStageScope.of(t.element(dock))!.open(page);
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
    }
    await then?.call();
  });
}

void _nothing() {}

/// Every part of lib/widgets/noor3 on one page.
class _Parts extends StatelessWidget {
  const _Parts();

  @override
  Widget build(BuildContext context) {
    const side = EdgeInsets.symmetric(horizontal: 20);
    return ListView(
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        const NoorTopRow(
            action: NoorCircleButton(
                icon: NoorGlyph.settings, label: 'Settings', onTap: _nothing)),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: NoorHeading('Songs that match **your taste**',
              style: NoorLook.message, balanced: true),
        ),
        MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: const NoorPageHeader(
              title: 'Artist',
              action: NoorCircleButton(
                  icon: NoorGlyph.heart,
                  iconSize: 19,
                  iconFilled: true,
                  toggled: true,
                  label: 'Keep in Artists',
                  onTap: _nothing)),
        ),
        const SizedBox(height: 6),
        const Center(
          child: NoorPicture(
              shape: NoorShape.wave,
              size: 268,
              gap: 18,
              url: 'im/a-arijit-singh-560.jpg'),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 14, 24, 0),
          child: NoorHeading.name('Arijit Singh'),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 18, 16, 14),
          child: Row(children: [
            Expanded(
                child: NoorPill('Play all',
                    icon: NoorGlyph.play,
                    iconSize: 14,
                    filled: true,
                    onTap: _nothing)),
            SizedBox(width: 10),
            Expanded(
                child: NoorPill('Shuffle',
                    icon: NoorGlyph.shuffle, onTap: _nothing)),
          ]),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 22, 20, 10),
          child: NoorHeading('**Fans** also like'),
        ),
        NoorStrip(shape: NoorShape.wave, items: [
          for (final (name, id) in [
            ('Shreya Ghoshal', 'a-shreya-ghoshal'),
            ('Atif Aslam', 'a-atif-aslam'),
            ('Jubin Nautiyal', 'a-jubin-nautiyal'),
            ('AP Dhillon', 'a-ap-dhillon'),
          ])
            NoorStripItem(name: name, url: 'im/$id.jpg', onTap: _nothing),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Wrap(spacing: 8, children: [
            for (final n in ['All', 'Songs', 'Artists', 'Albums'])
              NoorChip(n, chosen: n == 'All', onTap: _nothing),
          ]),
        ),
        const Padding(
          padding: side,
          child: Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                NoorSwitch(on: true, label: 'On', onChanged: _change),
                NoorSwitch(on: false, label: 'Off', onChanged: _change),
                NoorCircleButton(
                    icon: NoorGlyph.shuffle,
                    label: 'Shuffle',
                    size: 44,
                    iconSize: 18,
                    onTap: _nothing),
                NoorCircleButton(
                    icon: NoorGlyph.play,
                    label: 'Play',
                    size: 44,
                    iconSize: 16,
                    filled: true,
                    onTap: _nothing),
              ]),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Wrap(spacing: 14, runSpacing: 14, children: [
            NoorPicture(
                shape: NoorShape.star,
                size: 158,
                gap: 13,
                url: 'im/kesariya.jpg'),
            NoorPicture(
                shape: NoorShape.round,
                size: 158,
                gap: 11,
                url: 'im/satranga.jpg'),
          ]),
        ),
        const NoorEmpty(
            shape: NoorShape.star,
            icon: NoorGlyph.playlist,
            title: 'No playlists yet',
            line: 'Swipe any song left to start one.',
            action: NoorPill('Allow access', filled: true, onTap: _nothing)),
      ],
    );
  }
}

void _change(bool on) {}
