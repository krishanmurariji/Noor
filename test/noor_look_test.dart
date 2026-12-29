// Noor's look: text stays readable, the shapes keep their meaning, the bar
// keeps its dip on every width, every icon draws something.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/theme/noor_icons.dart';
import 'package:noor/theme/noor_look.dart';
import 'package:noor/theme/noor_shapes.dart';

/// WCAG contrast of two colours, 1 to 21.
double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

void main() {
  test('text is readable on everything it is written on', () {
    for (final back in [
      NoorLook.page,
      NoorLook.raised,
      NoorLook.panel,
      NoorLook.bar
    ]) {
      expect(contrast(NoorLook.ink, back), greaterThan(7));
    }
    for (final back in [NoorLook.page, NoorLook.raised, NoorLook.bar]) {
      expect(contrast(NoorLook.soft, back), greaterThanOrEqualTo(4.5));
    }
    expect(contrast(NoorLook.softOnPanel, NoorLook.panel),
        greaterThanOrEqualTo(4.5));
    expect(contrast(NoorLook.onInk, NoorLook.ink), greaterThan(7));
  });

  test('every text style names its letter spacing', () {
    for (final style in [
      NoorLook.logo,
      NoorLook.message,
      NoorLook.slider,
      NoorLook.sheetTitle,
      NoorLook.section,
      NoorLook.row,
      NoorLook.body,
      NoorLook.small,
      NoorLook.button,
      NoorLook.chip,
      NoorLook.emptyTitle,
    ]) {
      expect(style.letterSpacing, isNotNull, reason: '$style');
    }
  });

  test('a wave has eight crests, a star twelve points, an album none', () {
    int crests(NoorShape shape) {
      const n = 3600;
      double at(int i) => noorEdge(shape, (i % n) / n * 2 * math.pi);
      return [
        for (var i = 0; i < n; i++)
          if (at(i) > at(i + n - 1) && at(i) >= at(i + 1)) i
      ].length;
    }

    expect(crests(NoorShape.wave), 8);
    expect(crests(NoorShape.star), 12);
    expect(crests(NoorShape.round), 0);
  });

  test('a paused song is a circle', () {
    for (var a = 0.0; a < 2 * math.pi; a += .1) {
      expect(noorEdge(NoorShape.wave, a, wave: 0), 1);
    }
  });

  test('a shape never leaves its box, and progress starts at the top', () {
    for (final shape in NoorShape.values) {
      final b = noorOutline(shape, const Offset(50, 50), 50).getBounds();
      expect(b.left, greaterThanOrEqualTo(-.01));
      expect(b.top, greaterThanOrEqualTo(-.01));
      expect(b.right, lessThanOrEqualTo(100.01));
      expect(b.bottom, lessThanOrEqualTo(100.01));
    }
    final half =
        noorOutline(NoorShape.round, const Offset(50, 50), 50, share: .5)
            .getBounds();
    expect(half.left, closeTo(50, .01));
    expect(half.right, closeTo(100, .1));
  });

  test('a finger on the ring gives the place in the song', () {
    const m = Offset(100, 100);
    expect(noorShareAt(const Offset(100, 0), m), closeTo(0, 1e-9));
    expect(noorShareAt(const Offset(200, 100), m), closeTo(.25, 1e-9));
    expect(noorShareAt(const Offset(100, 200), m), closeTo(.5, 1e-9));
    expect(noorShareAt(const Offset(0, 100), m), closeTo(.75, 1e-9));
  });

  test('the bar keeps its dip in the middle on every width', () {
    for (final w in [280.0, 320.0, 393.0, 600.0]) {
      final bar = noorBar(Size(w, 84));
      expect(bar.contains(Offset(w / 2, 20)), isFalse, reason: '$w');
      expect(bar.contains(Offset(w / 2, 50)), isTrue, reason: '$w');
      expect(bar.contains(Offset(w / 2 - 90, 6)), isTrue, reason: '$w');
    }
  });

  test('every icon draws something, inside its grid', () {
    for (final g in NoorGlyph.values) {
      final b = g.path.getBounds();
      expect(b.isEmpty && b.width == 0 && b.height == 0, isFalse,
          reason: g.name);
      expect(b.left, greaterThanOrEqualTo(0), reason: g.name);
      expect(b.top, greaterThanOrEqualTo(0), reason: g.name);
      expect(b.right, lessThanOrEqualTo(24), reason: g.name);
      expect(b.bottom, lessThanOrEqualTo(24), reason: g.name);
    }
  });

  test('the player fits small screens and never passes the top', () {
    expect(NoorLook.sheetHeight(852), closeTo(596.4, .1));
    expect(NoorLook.sheetHeight(640), 516);
    expect(NoorLook.sheetHeight(480), 480);
  });

  test('the bar stands clear of every kind of phone navigation', () {
    expect(NoorLook.barHeight(0), 84);
    expect(NoorLook.barHeight(24), 88); // gestures
    expect(NoorLook.barHeight(48), 112); // three buttons
  });
}
