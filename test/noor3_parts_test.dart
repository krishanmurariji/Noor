// The small parts every new screen is made of: they do what they say, fingers
// and TalkBack find them, and they fit the smallest phone with large text.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/theme/noor_artwork.dart';
import 'package:noor/theme/noor_icons.dart';
import 'package:noor/theme/noor_licenses.dart';
import 'package:noor/theme/noor_look.dart';
import 'package:noor/theme/noor_shapes.dart';
import 'package:noor/widgets/noor3/noor_buttons.dart';
import 'package:noor/widgets/noor3/noor_empty.dart';
import 'package:noor/widgets/noor3/noor_heading.dart';
import 'package:noor/widgets/noor3/noor_picture.dart';
import 'package:noor/widgets/noor3/noor_strip.dart';
import 'package:noor/widgets/noor3/noor_switch.dart';
import 'package:noor/widgets/noor3/noor_top.dart';

Future<void> show(WidgetTester t, Widget part,
    {double width = 393, double text = 1, bool still = false}) async {
  t.view.physicalSize = Size(width, 852);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(text), disableAnimations: still),
      child: child!,
    ),
    home: Material(
      color: NoorLook.page,
      child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [part])),
    ),
  ));
}

/// 48 by 48 for the finger, a name for TalkBack, readable.
Future<void> checkReach(WidgetTester t) async {
  final handle = t.ensureSemantics();
  await expectLater(t, meetsGuideline(androidTapTargetGuideline));
  await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(t, meetsGuideline(textContrastGuideline));
  handle.dispose();
}

BoxDecoration boxOf(WidgetTester t, Type part) => t
    .widgetList<Container>(find.descendant(
        of: find.byType(part), matching: find.byType(Container)))
    .first
    .decoration! as BoxDecoration;

void main() {
  group('round button', () {
    testWidgets('taps, also at the edge of a small one', (t) async {
      var taps = 0;
      await show(
          t,
          NoorCircleButton(
              icon: NoorGlyph.shuffle,
              label: 'Shuffle',
              size: 44,
              onTap: () => taps++));
      final place = t.getRect(find.byType(NoorCircleButton));
      expect(place.size, const Size(48, 48));
      await t.tapAt(place.center);
      await t.tapAt(place.topCenter + const Offset(0, 1));
      expect(taps, 2);
      expect(t.getSize(find.byType(Container).first), const Size(44, 44));
      await checkReach(t);
    });

    testWidgets('TalkBack hears its name, that it is a button, and on or off',
        (t) async {
      final handle = t.ensureSemantics();
      await show(t,
          NoorCircleButton(icon: NoorGlyph.back, label: 'Back', onTap: () {}));
      expect(
          t.getSemantics(find.byType(NoorCircleButton)),
          matchesSemantics(
              label: 'Back',
              isButton: true,
              hasEnabledState: true,
              isEnabled: true,
              isFocusable: true,
              hasTapAction: true,
              hasFocusAction: true));
      await show(
          t,
          NoorCircleButton(
              icon: NoorGlyph.heart,
              label: 'Keep in Artists',
              toggled: true,
              onTap: () {}));
      expect(t.getSemantics(find.byType(NoorCircleButton)),
          isSemantics(hasToggledState: true, isToggled: true));
      handle.dispose();
    });

    testWidgets('the main one is black with a white icon', (t) async {
      await show(
          t,
          NoorCircleButton(
              icon: NoorGlyph.play, label: 'Play', filled: true, onTap: () {}));
      expect(boxOf(t, NoorCircleButton).color, NoorLook.ink);
      expect(t.widget<NoorIcon>(find.byType(NoorIcon)).color, NoorLook.onInk);
    });

    testWidgets('without something to do it says so', (t) async {
      final handle = t.ensureSemantics();
      await show(
          t,
          const NoorCircleButton(
              icon: NoorGlyph.play, label: 'Play', onTap: null));
      expect(t.getSemantics(find.byType(NoorCircleButton)),
          isSemantics(hasEnabledState: true, isEnabled: false));
      handle.dispose();
    });

    testWidgets('a keyboard sees where it is and presses it', (t) async {
      var taps = 0;
      await show(
          t,
          NoorCircleButton(
              icon: NoorGlyph.back, label: 'Back', onTap: () => taps++));
      bool lined() => t
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .where((d) => d.position == DecorationPosition.foreground)
          .any((d) => (d.decoration as BoxDecoration).border != null);
      expect(lined(), isFalse);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      expect(lined(), isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(taps, 1);
    });
  });

  group('pill', () {
    testWidgets('is 52 high, fills its place and taps', (t) async {
      var taps = 0;
      await show(
          t,
          SizedBox(
              width: 170,
              child: NoorPill('Play all',
                  icon: NoorGlyph.play, filled: true, onTap: () => taps++)));
      expect(t.getSize(find.byType(NoorPill)), const Size(170, 52));
      await t.tap(find.text('Play all'));
      expect(taps, 1);
      await checkReach(t);
    });

    testWidgets('long words on a small phone go on in a second line',
        (t) async {
      await show(
          t,
          SizedBox(
              width: 120,
              child: NoorPill('Continue with Google',
                  icon: NoorGlyph.play, onTap: () {})),
          width: 280,
          text: 1.35);
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byType(NoorPill)).height, greaterThan(52));
    });
  });

  testWidgets('a chip: the chosen one is black and TalkBack says chosen',
      (t) async {
    final handle = t.ensureSemantics();
    String? tapped;
    await show(
        t,
        Row(children: [
          for (final n in ['All', 'Songs'])
            NoorChip(n, chosen: n == 'All', onTap: () => tapped = n)
        ]));
    expect(boxOf(t, NoorChip).color, NoorLook.ink);
    expect(t.getSemantics(find.byType(NoorChip).first),
        isSemantics(label: 'All', isButton: true, isSelected: true));
    expect(t.getSemantics(find.byType(NoorChip).last),
        isSemantics(label: 'Songs', isButton: true, isSelected: false));
    await t.tap(find.text('Songs'));
    expect(tapped, 'Songs');
    handle.dispose();
    await checkReach(t);
  });

  group('switch', () {
    double knob(WidgetTester t) =>
        t.getTopLeft(find.byType(AnimatedAlign)).dx -
        t.getTopLeft(find.byType(NoorSwitchPicture)).dx +
        (t.widget<AnimatedAlign>(find.byType(AnimatedAlign)).alignment ==
                Alignment.centerRight
            ? 20
            : 0);

    testWidgets('turns with a tap, then rests', (t) async {
      var on = false;
      await show(
          t,
          StatefulBuilder(
              builder: (_, set) => NoorSwitch(
                  on: on,
                  label: 'Equalizer',
                  onChanged: (v) => set(() => on = v))));
      expect(knob(t), 3);
      await t.tap(find.byType(NoorSwitch));
      await t.pump();
      expect(on, isTrue);
      expect(t.hasRunningAnimations, isTrue);
      await t.pumpAndSettle();
      expect(knob(t), 23);
      // Battery: nothing moves afterwards.
      expect(t.hasRunningAnimations, isFalse);
      await checkReach(t);
    });

    testWidgets('TalkBack hears a switch and its state', (t) async {
      final handle = t.ensureSemantics();
      await show(
          t, NoorSwitch(on: true, label: 'Equalizer', onChanged: (_) {}));
      expect(
          t.getSemantics(find.byType(NoorSwitch)),
          isSemantics(
              label: 'Equalizer',
              hasToggledState: true,
              isToggled: true,
              isButton: false,
              hasTapAction: true));
      handle.dispose();
    });

    testWidgets('jumps when the phone asks for less motion', (t) async {
      Widget part(bool on) =>
          NoorSwitch(on: on, label: 'Equalizer', onChanged: (_) {});
      await show(t, part(false), still: true);
      await show(t, part(true), still: true);
      await t.pump();
      expect(t.hasRunningAnimations, isFalse);
    });
  });

  group('heading', () {
    List<(String, FontWeight?)> words(WidgetTester t) {
      final out = <(String, FontWeight?)>[];
      final rich = t.widget<RichText>(find.descendant(
          of: find.byType(NoorHeading), matching: find.byType(RichText)));
      void walk(InlineSpan s, FontWeight? w) {
        if (s is! TextSpan) return;
        final weight = s.style?.fontWeight ?? w;
        if (s.text != null) out.add((s.text!, weight));
        s.children?.forEach((c) => walk(c, weight));
      }

      walk(rich.text, null);
      return out;
    }

    testWidgets('words between stars are bold, the rest is light', (t) async {
      await show(t, const NoorHeading('More of **Arijit** for you'));
      expect(words(t), [
        ('More of ', FontWeight.w300),
        ('Arijit', FontWeight.w700),
        (' for you', FontWeight.w300)
      ]);
    });

    testWidgets('one star alone stays a star', (t) async {
      await show(t, const NoorHeading('A * B ** C'));
      expect(words(t), [('A * B ** C', FontWeight.w300)]);
    });

    testWidgets('a name: the last word is light, one word is bold', (t) async {
      await show(t, const NoorHeading.name('Al **B Singh'));
      expect(words(t),
          [('Al\u00A0**B', FontWeight.w700), (' Singh', FontWeight.w300)]);
      await show(t, const NoorHeading.name('Shubh'));
      expect(words(t), [('Shubh', FontWeight.w700)]);
    });

    testWidgets('TalkBack reads it whole, as a heading', (t) async {
      final handle = t.ensureSemantics();
      await show(
          t,
          const NoorHeading('Songs that match **your taste**',
              style: NoorLook.message, balanced: true));
      expect(t.getSemantics(find.byType(NoorHeading)),
          isSemantics(label: 'Songs that match your taste', isHeader: true));
      handle.dispose();
    });

    testWidgets('balanced: as many lines as before, of a more even length',
        (t) async {
      const words = 'New arrivals from artists you play';
      for (final (width, text) in [(280.0, 1.35), (393.0, 1.0), (600.0, .85)]) {
        Future<Size> size({required bool balanced}) async {
          await show(t,
              NoorHeading(words, style: NoorLook.message, balanced: balanced),
              width: width, text: text);
          expect(t.takeException(), isNull);
          return t.getSize(find.byType(RichText));
        }

        final plain = await size(balanced: false);
        final even = await size(balanced: true);
        expect(even.height, plain.height, reason: '$width');
        expect(even.width, lessThanOrEqualTo(plain.width), reason: '$width');
      }
    });

    testWidgets('balanced also where the page gives it a fixed width',
        (t) async {
      // The test's letters are squares of 31: 10 fit in a line.
      for (final align in [TextAlign.start, TextAlign.center]) {
        await show(
            t,
            SizedBox(
                width: 320,
                child: NoorHeading('aa bb cc dd',
                    style: NoorLook.message, align: align, balanced: true)));
        final words = t.getRect(find.byType(RichText));
        expect(words.width, lessThan(200));
        expect(words.center.dx,
            align == TextAlign.center ? closeTo(393 / 2, 1) : lessThan(150));
      }
    });

    testWidgets('bold words stay together when they fit', (t) async {
      await show(
          t,
          const NoorHeading('Songs for **you two**',
              style: NoorLook.message, balanced: true));
      expect(words(t).last.$1, 'you\u00A0two');
    });
  });

  group('picture', () {
    testWidgets('each kind has its own shape and its own icon', (t) async {
      for (final (shape, icon) in [
        (NoorShape.wave, NoorGlyph.music),
        (NoorShape.star, NoorGlyph.playlist),
        (NoorShape.round, NoorGlyph.album)
      ]) {
        await show(t, NoorPicture(shape: shape, size: 92));
        final clip = t.widget<ClipPath>(find.byType(ClipPath)).clipper;
        expect((clip! as NoorShapeClipper).shape, shape);
        expect(t.widget<NoorIcon>(find.byType(NoorIcon)).glyph, icon);
        expect(find.byType(NoorArtwork), findsNothing);
      }
    });

    testWidgets('the ring is part of its size', (t) async {
      await show(
          t, const NoorPicture(shape: NoorShape.star, size: 158, gap: 13));
      expect(t.getSize(find.byType(NoorPicture)), const Size(158, 158));
      expect(t.getSize(find.byType(ClipPath)), const Size(132, 132));
    });

    testWidgets('shows the middle square of a wide cover', (t) async {
      NoorArtwork.debugImageFor =
          (_) => MemoryImage(Uint8List.fromList(kTransparentPng));
      addTearDown(() => NoorArtwork.debugImageFor = null);
      await show(
          t, const NoorPicture(shape: NoorShape.wave, size: 46, url: 'x'));
      expect(t.widget<NoorArtwork>(find.byType(NoorArtwork)).fit, BoxFit.cover);
      expect(t.getSize(find.byType(NoorArtwork)), const Size(46, 46));
    });

    testWidgets('a letter instead of a picture, white on black', (t) async {
      await show(
          t,
          const NoorPicture(
              shape: NoorShape.wave,
              size: 58,
              fill: NoorLook.ink,
              child: Text('K')));
      final text = t.widget<RichText>(find.byType(RichText));
      expect(text.text.style!.color, NoorLook.onInk);
      expect(find.byType(NoorIcon), findsNothing);
    });

    testWidgets('TalkBack skips it', (t) async {
      final handle = t.ensureSemantics();
      await show(t,
          const NoorPicture(shape: NoorShape.wave, size: 58, child: Text('K')));
      expect(find.bySemanticsLabel('K'), findsNothing);
      handle.dispose();
    });
  });

  testWidgets('an empty list says what is missing and offers help', (t) async {
    var taps = 0;
    for (final (width, text) in [(280.0, 1.35), (393.0, 1.0)]) {
      await show(
          t,
          NoorEmpty(
              shape: NoorShape.wave,
              icon: NoorGlyph.phone,
              title: 'Play the music on this phone',
              line: 'Noor needs your permission to see your music files.',
              action:
                  NoorPill('Allow access', filled: true, onTap: () => taps++)),
          width: width,
          text: text);
      expect(t.takeException(), isNull);
      await t.tap(find.text('Allow access'));
      await checkReach(t);
    }
    expect(taps, 2);
    expect(find.text('Play the music on this phone'), findsOneWidget);
  });

  group('first row of a page', () {
    testWidgets('stands below the status bar', (t) async {
      t.view.padding = const FakeViewPadding(top: 54);
      await show(t, const NoorTopRow());
      expect(t.getCenter(find.text('Noor')).dy, closeTo(96, 1));
      expect(t.getTopLeft(find.text('Noor')).dx, 20);
    });

    testWidgets('the title stays in the middle, with and without a button',
        (t) async {
      for (final action in [
        null,
        NoorCircleButton(icon: NoorGlyph.heart, label: 'Keep', onTap: () {})
      ]) {
        await show(t, NoorPageHeader(title: 'Artist', action: action));
        expect(t.getCenter(find.text('Artist')).dx, closeTo(393 / 2, .5));
        await checkReach(t);
      }
    });

    testWidgets('a long title is cut on a small phone', (t) async {
      await show(
          t,
          const NoorPageHeader(
              title: 'A very long name of a singer that never ends'),
          width: 280,
          text: 1.35);
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byType(NoorPageHeader)).height, 68);
    });

    testWidgets('back leaves the page, or does what the page wants', (t) async {
      await show(
          t,
          Builder(
              builder: (context) => TextButton(
                  onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                          builder: (_) => const Material(
                              child: Align(
                                  alignment: Alignment.topCenter,
                                  child: NoorPageHeader(title: 'Album'))))),
                  child: const Text('open'))));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.tap(find.byType(NoorCircleButton));
      await t.pumpAndSettle();
      expect(find.text('Album'), findsNothing);

      var asked = 0;
      await show(t, NoorPageHeader(title: 'Album', onBack: () => asked++));
      await t.tap(find.byType(NoorCircleButton));
      expect(asked, 1);
    });
  });

  group('strip', () {
    testWidgets('slides, and builds only what is seen', (t) async {
      String? opened;
      await show(
          t,
          NoorStrip(shape: NoorShape.round, items: [
            for (var i = 0; i < 40; i++)
              NoorStripItem(name: 'Album $i', onTap: () => opened = 'Album $i')
          ]));
      expect(find.byType(NoorPicture).evaluate().length, lessThan(10));
      await t.tap(find.text('Album 1'));
      expect(opened, 'Album 1');
      await t.drag(find.byType(NoorStrip), const Offset(-300, 0));
      await t.pumpAndSettle();
      expect(find.text('Album 0'), findsNothing);
      await checkReach(t);
    });

    testWidgets('long names and large text stay on one line', (t) async {
      await show(
          t,
          NoorStrip(shape: NoorShape.wave, size: 76, items: [
            NoorStripItem(
                name: 'A singer with a very long name',
                icon: NoorGlyph.person,
                onTap: () {})
          ]),
          width: 280,
          text: 1.35);
      expect(t.takeException(), isNull);
      expect(t.widget<NoorIcon>(find.byType(NoorIcon)).glyph, NoorGlyph.person);
    });

    testWidgets('takes no room when there is nothing', (t) async {
      await show(t, const NoorStrip(shape: NoorShape.round, items: []));
      expect(t.getSize(find.byType(NoorStrip)).height, 0);
    });
  });

  testWidgets('the licences of the typefaces and icons are in the app',
      (t) async {
    addNoorLicenses();
    final entries =
        (await t.runAsync(() => LicenseRegistry.licenses.toList()))!;
    for (final name in noorLicenses.keys) {
      final entry = entries.lastWhere((e) => e.packages.contains(name));
      final text = entry.paragraphs.map((p) => p.text).join(' ');
      expect(text, contains('Copyright'), reason: name);
      expect(text.length, greaterThan(500), reason: name);
    }
  });
}

/// One see-through pixel.
const kTransparentPng = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0, //
  0x1F, 0x15, 0xC4, 0x89, 0, 0, 0, 0x0A, 0x49, 0x44, 0x41, 0x54, //
  0x78, 0x9C, 0x63, 0, 1, 0, 0, 5, 0, 1, 0x0D, 0x0A, 0x2D, 0xB4, //
  0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82
];
