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
    List<Override> overrides = const []}) async {
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = size * 2;
  t.view.padding = const FakeViewPadding(top: 54 * 2, bottom: 20 * 2);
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
