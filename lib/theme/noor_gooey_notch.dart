import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// The delete notch at the top of Home: a drop of liquid that hangs from the
/// top edge (where the camera is) and stretches down towards a held
/// playlist, held to the edge by a thin neck, like a metaball. It reaches
/// further the nearer the card comes ([orb] is where its round end is) and
/// turns from [liquid] to [hot] when the card is over it ([armed], 0–1).
/// The delete icon itself is a widget drawn on top, at [orb].
class NoorGooeyNotchPainter extends CustomPainter {
  NoorGooeyNotchPainter({
    required this.orb,
    required this.reach,
    required this.armed,
    required this.liquid,
    required this.hot,
    this.gulp = 0,
  });

  /// Where the drop's round end is, in this painter's coordinates. The neck
  /// always starts at the top edge, in the middle.
  final Offset orb;

  /// How far down the drop is allowed to go: [orb].dy / [reach] is how
  /// stretched it is (0–1).
  final double reach;
  final double armed;

  /// Swells the drop while it swallows a card (0–1).
  final double gulp;
  final Color liquid;
  final Color hot;

  /// The drop's radius for [armed] and [gulp].
  static double radiusFor(double armed, double gulp) =>
      lerpDouble(20, 26, armed)! * (1 + 0.18 * gulp);

  @override
  void paint(Canvas canvas, Size size) {
    if (orb.dy <= 1) return;
    final ax = size.width / 2;
    final stretch = (orb.dy / reach).clamp(0.0, 1.0);
    // The same water: the neck narrows as the drop hangs lower.
    final baseHalf = lerpDouble(50, 30, stretch)!;
    final r = radiusFor(armed, gulp);

    final d = orb - Offset(ax, 0);
    final len = math.max(d.distance, 0.001);
    final u = d / len; // down the neck
    final side = Offset(u.dy, -u.dx); // to the drop's right
    final leftT = orb - side * r;

    // The waist: surface tension pinches the neck as it stretches.
    final pinch = lerpDouble(0.82, 0.34, stretch)!;
    final mid = Offset((ax + orb.dx) / 2, orb.dy * 0.48);
    final waistL = mid - side * (r * pinch);
    final waistR = mid + side * (r * pinch);
    final shoulder = orb.dy * 0.24;

    final path = Path()
      ..moveTo(ax - baseHalf, 0)
      ..cubicTo(
          ax - baseHalf, shoulder, waistL.dx, waistL.dy, leftT.dx, leftT.dy)
      // Round the bottom of the drop, from its left to its right.
      ..arcTo(Rect.fromCircle(center: orb, radius: r),
          math.atan2(leftT.dy - orb.dy, leftT.dx - orb.dx), -math.pi, false)
      ..cubicTo(waistR.dx, waistR.dy, ax + baseHalf, shoulder, ax + baseHalf, 0)
      ..close();

    final tint = Color.lerp(liquid, hot, armed)!;

    // A soft glow once the card is over it.
    if (armed > 0.01) {
      canvas.drawCircle(
        orb,
        r * 2.1,
        Paint()
          ..shader = RadialGradient(colors: [
            hot.withOpacity(0.38 * armed),
            hot.withOpacity(0),
          ]).createShader(Rect.fromCircle(center: orb, radius: r * 2.1)),
      );
    }

    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [tint.withOpacity(0.9), tint],
        ).createShader(Rect.fromLTRB(0, 0, size.width, orb.dy + r)),
    );
    // A thin wet rim.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withOpacity(lerpDouble(0.18, 0.45, armed)!),
    );
  }

  @override
  bool shouldRepaint(NoorGooeyNotchPainter old) =>
      old.orb != orb ||
      old.reach != reach ||
      old.armed != armed ||
      old.gulp != gulp ||
      old.liquid != liquid ||
      old.hot != hot;
}

/// A damped spring for one number, stepped once a frame (mass 1).
class NoorSpring {
  NoorSpring(this.value);
  double value;
  double _speed = 0;

  /// Moves towards [target] by [dt] seconds. [ratio] 1 settles without a
  /// bounce; lower bounces, like liquid.
  void step(double target, double dt,
      {double stiffness = 400, double ratio = 0.68}) {
    final damping = 2 * ratio * math.sqrt(stiffness);
    // Small steps keep it steady even after a dropped frame.
    var left = dt.clamp(0.0, 0.1);
    while (left > 0) {
      final h = math.min(left, 1 / 240);
      _speed += (stiffness * (target - value) - damping * _speed) * h;
      value += _speed * h;
      left -= h;
    }
  }

  void snap(double to) {
    value = to;
    _speed = 0;
  }
}
