import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Where [key]'s widget lies inside of [within], or null when it is not there.
Rect? noorPlaceOf(GlobalKey key, RenderBox within) {
  final box = key.currentContext?.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  return MatrixUtils.transformRect(
      box.getTransformTo(within), Offset.zero & box.size);
}

/// One word of a text and its two places. Where it is cut off it has a place
/// too, behind the words that show there, so it comes along with them.
class NoorWord {
  const NoorWord(this.text, this.from, this.to,
      {this.cutFrom = false, this.cutTo = false});
  final String text;
  final Rect from, to;
  final bool cutFrom, cutTo;
}

/// The words of the same text at two places, once large and once small.
List<NoorWord> noorWords(GlobalKey from, GlobalKey to, RenderBox within) {
  final a = from.currentContext?.findRenderObject(),
      b = to.currentContext?.findRenderObject();
  if (a is! RenderParagraph || b is! RenderParagraph) return const [];
  final text = a.text.toPlainText();
  if (b.text.toPlainText() != text) return const [];
  Rect? place(RenderParagraph p, Match m) {
    final boxes = p.getBoxesForSelection(
        TextSelection(baseOffset: m.start, extentOffset: m.end));
    if (boxes.isEmpty) return null;
    return MatrixUtils.transformRect(
        p.getTransformTo(within), boxes.first.toRect());
  }

  final all = [
    for (final m in RegExp(r'\S+').allMatches(text))
      (m[0]!, place(a, m), place(b, m)),
  ];
  // The last word that shows at both ends: the others keep their distance.
  final both = all.where((w) => w.$2 != null && w.$3 != null).lastOrNull;
  if (both == null) return const [];
  final (_, bothFrom!, bothTo!) = both;
  Rect beside(Rect place, Rect here, Rect there) {
    final scale = there.height / here.height;
    return Rect.fromLTWH(
        there.left + (place.left - here.left) * scale,
        there.top + (place.top - here.top) * scale,
        place.width * scale,
        place.height * scale);
  }

  return [
    for (final (word, from, to) in all)
      if (from != null || to != null)
        NoorWord(word, from ?? beside(to!, bothTo, bothFrom),
            to ?? beside(from!, bothFrom, bothTo),
            cutFrom: from == null, cutTo: to == null),
  ];
}

/// A text on its way between two places: every word goes to its own, so it
/// may break into other lines there. [at] is 0 at the first place, 1 at the
/// second; [aside] goes around what is in between.
class NoorWordFlight extends CustomPainter {
  NoorWordFlight(
      {required this.words,
      required this.at,
      required this.aside,
      required this.style,
      required this.scaler});
  final List<NoorWord> words;
  final double at, aside;
  final TextStyle style;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    for (final w in words) {
      final from = w.from, to = w.to;
      final seen = (w.cutFrom ? (at * 2 - 1).clamp(0.0, 1.0) : 1.0) *
          (w.cutTo ? (1 - at * 2).clamp(0.0, 1.0) : 1.0);
      if (seen <= 0) continue;
      final painter = TextPainter(
          text: TextSpan(
              text: w.text,
              style: style.copyWith(
                  color:
                      style.color!.withValues(alpha: style.color!.a * seen))),
          textScaler: scaler,
          textDirection: TextDirection.ltr)
        ..layout();
      final box = painter
          .getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: w.text.length))
          .firstOrNull
          ?.toRect();
      if (box != null && box.height > 0) {
        final high = lerpDouble(from.height, to.height, at)!;
        final left = lerpDouble(from.left, to.left, at)! + aside;
        final middle = lerpDouble(from.center.dy, to.center.dy, at)!;
        canvas
          ..save()
          ..translate(left, middle)
          ..scale(high / box.height);
        painter.paint(canvas, Offset(-box.left, -box.center.dy));
        canvas.restore();
      }
      painter.dispose();
    }
  }

  @override
  bool shouldRepaint(NoorWordFlight old) =>
      old.at != at || old.aside != aside || old.words != words;
}

/// How far something goes to the side on its way, so it passes the cover: most
/// in the middle, nothing at both ends. [right] is its right edge without it.
double noorAside(double at, double most, double right, double limit) =>
    math.max(0, math.min(math.sin(at * math.pi) * most, limit - right));
