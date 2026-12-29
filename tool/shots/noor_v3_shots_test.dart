// ignore_for_file: invalid_use_of_visible_for_testing_member
// Pictures of the new design, to lay beside design/noor-v3/screens/. Not part
// of the test run:
//
//   flutter test tool/shots/noor_v3_shots_test.dart --update-goldens
//
// writes build/shots/v3-*.png. A new screen gets one `shot` per state.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/now_playing_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/queue_rules.dart';
import 'package:noor/screens/noor_dock.dart';
import 'package:noor/screens/noor_stage.dart';
import 'package:noor/screens/noor_stage_scope.dart';
import 'package:noor/theme/noor_artwork.dart';
import 'package:noor/theme/noor_icons.dart';
import 'package:noor/theme/noor_look.dart';
import 'package:noor/theme/noor_shapes.dart';
import 'package:noor/widgets/noor3/noor_buttons.dart';
import 'package:noor/widgets/noor3/noor_empty.dart';
import 'package:noor/widgets/noor3/noor_heading.dart';
import 'package:noor/widgets/noor3/noor_picture.dart';
import 'package:noor/widgets/noor3/noor_strip.dart';
import 'package:noor/widgets/noor3/noor_switch.dart';
import 'package:noor/widgets/noor3/noor_top.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    List<Override> overrides = const [],
    Future<void> Function()? before}) async {
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = size * 2;
  t.view.padding = const FakeViewPadding(top: 54 * 2, bottom: 20 * 2);
  t.view.viewPadding = t.view.padding;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Material(color: NoorLook.page, child: screen),
    ),
  ));
  await t.pump();
  await before?.call();
  for (var i = 0; i < 20; i++) {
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
    NoorArtwork.debugImageFor = standInArt;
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
  testWidgets('the frame: paused',
      (t) => _frame(t, 'frame-paused', 1, status: NebulaPlayerStatus.paused));
  testWidgets('the frame: choosing a play mode',
      (t) => _frame(t, 'frame-mode', 1, choosing: NoorPlayMode.shuffle));
  testWidgets("the frame: today's Home",
      (t) => _frame(t, 'frame-old-home', 0, old: true));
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

/// The frame over an empty page, or over today's Home ([old]).
Future<void> _frame(WidgetTester t, String name, int place,
    {NebulaPlayerStatus status = NebulaPlayerStatus.playing,
    Song? song,
    NoorPlayMode? choosing,
    bool old = false,
    Size size = const Size(393, 852),
    double text = 1}) async {
  SharedPreferences.setMockInitialValues({});
  await shot(
      t,
      name,
      NoorStage(
          pageFor: old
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
      overrides: [
        playerProvider.overrideWith((ref) => _Player(
            NebulaPlayerState(song: song ?? _songs[0], status: status))),
        songPlaceProvider.overrideWithValue(const PlaybackProgress(
            Duration(minutes: 2, seconds: 46),
            Duration(minutes: 4, seconds: 28))),
        playingListProvider.overrideWith(
            (ref) => PlayingList(id: 'l', title: 'L', songs: _songs)),
      ], before: () async {
    final dock = find.byType(NoorDock);
    NoorStageScope.of(t.element(dock))!.moveTo(place);
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    if (choosing == null) return;
    final button = t.getTopLeft(dock) + Offset(size.width / 2, 85);
    Future<void> tap() async {
      await t.tapAt(button);
      await t.pump(const Duration(milliseconds: 60));
    }

    await tap();
    await tap();
    await t.pump(const Duration(milliseconds: 400));
    for (var i = 0; i < choosing.index; i++) {
      await tap();
      await t.pump(const Duration(milliseconds: 400));
    }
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
              title: 'Singer',
              action: NoorCircleButton(
                  icon: NoorGlyph.heart,
                  iconSize: 19,
                  iconFilled: true,
                  toggled: true,
                  label: 'Keep in Singers',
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
            for (final n in ['All', 'Songs', 'Singers', 'Albums'])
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
