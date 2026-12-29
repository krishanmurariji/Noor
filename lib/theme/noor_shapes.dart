import 'dart:math' as math;

import 'package:flutter/rendering.dart';

/// Noor's three shapes. A shape says what a thing is: songs and singers are
/// waves, playlists are stars, albums are circles.
enum NoorShape { wave, star, round }

/// How deep the wave is while a song plays. Paused it is 0: a plain circle.
const double kNoorWave = .05;

/// How far the edge is from the middle, as a share of the radius, at [angle]
/// (0 at the top, clockwise).
double noorEdge(NoorShape shape, double angle, {double wave = kNoorWave}) =>
    switch (shape) {
      NoorShape.wave => 1 - wave + wave * math.cos(8 * angle),
      NoorShape.star => 1 - .13 * math.sin(6 * angle).abs(),
      NoorShape.round => 1,
    };

/// The point of the edge at [angle].
Offset noorPoint(NoorShape shape, Offset middle, double radius, double angle,
    {double wave = kNoorWave}) {
  final r = radius * noorEdge(shape, angle, wave: wave);
  return middle + Offset(math.sin(angle) * r, -math.cos(angle) * r);
}

/// The outline of [shape]. With [share] below 1 only that part of the way
/// round is drawn, from the top: the part of the song that has played.
Path noorOutline(NoorShape shape, Offset middle, double radius,
    {double wave = kNoorWave, double share = 1}) {
  final part = share.clamp(0.0, 1.0);
  final path = Path();
  if (part == 0) return path;
  final steps = math.max(2, (180 * part).round());
  for (var i = 0; i <= steps; i++) {
    final p = noorPoint(shape, middle, radius, i / steps * part * 2 * math.pi,
        wave: wave);
    i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
  }
  if (part == 1) path.close();
  return path;
}

/// Cuts a picture to one of the shapes.
class NoorShapeClipper extends CustomClipper<Path> {
  const NoorShapeClipper(this.shape, {this.wave = kNoorWave});

  final NoorShape shape;
  final double wave;

  @override
  Path getClip(Size size) =>
      noorOutline(shape, size.center(Offset.zero), size.shortestSide / 2,
          wave: wave);

  @override
  bool shouldReclip(NoorShapeClipper old) =>
      old.shape != shape || old.wave != wave;
}

/// The thin line around a picture. With [played] it is the song's progress:
/// the played part in [ink], and with [knob] a dot to drag along the ring.
class NoorRingPainter extends CustomPainter {
  const NoorRingPainter({
    required this.shape,
    required this.line,
    this.ink,
    this.wave = kNoorWave,
    this.played,
    this.knob = 0,
    this.width = 1,
    this.inkWidth = 1.8,
    this.inset = 1,
  });

  final NoorShape shape;
  final Color line;
  final Color? ink;
  final double wave;

  /// 0 to 1, or null for a plain ring.
  final double? played;

  /// The radius of the dot (0: none).
  final double knob;
  final double width, inkWidth;

  /// Kept free around the ring, so the line is not cut off.
  final double inset;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - inset;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width
      ..color = line;
    canvas.drawPath(noorOutline(shape, middle, radius, wave: wave), stroke);
    final share = played;
    final dark = ink;
    if (share == null || dark == null) return;
    canvas.drawPath(
        noorOutline(shape, middle, radius, wave: wave, share: share),
        stroke
          ..strokeWidth = inkWidth
          ..color = dark);
    if (knob > 0) {
      canvas.drawCircle(
          noorPoint(shape, middle, radius, share.clamp(0.0, 1.0) * 2 * math.pi,
              wave: wave),
          knob,
          Paint()..color = dark);
    }
  }

  @override
  bool shouldRepaint(NoorRingPainter old) =>
      old.shape != shape ||
      old.wave != wave ||
      old.played != played ||
      old.line != line ||
      old.ink != ink ||
      old.knob != knob ||
      old.width != width ||
      old.inkWidth != inkWidth ||
      old.inset != inset;
}

/// Where a finger on the ring is, from 0 to 1 (0 at the top, clockwise).
double noorShareAt(Offset finger, Offset middle) {
  final a = math.atan2(finger.dx - middle.dx, middle.dy - finger.dy);
  return (a < 0 ? a + 2 * math.pi : a) / (2 * math.pi);
}

/// The bottom bar: round corners and a dip in the middle that holds the black
/// button. The dip keeps its size on every width.
Path noorBar(Size size) {
  final w = size.width, h = size.height, m = w / 2;
  return Path()
    ..moveTo(0, 28)
    ..cubicTo(0, 12.54, 12.54, 0, 28, 0)
    ..lineTo(m - 66, 0)
    ..cubicTo(m - 44, 0, m - 44, 37, m, 37)
    ..cubicTo(m + 44, 37, m + 44, 0, m + 66, 0)
    ..lineTo(w - 28, 0)
    ..cubicTo(w - 12.54, 0, w, 12.54, w, 28)
    ..lineTo(w, h)
    ..lineTo(0, h)
    ..close();
}

class NoorBarPainter extends CustomPainter {
  const NoorBarPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawPath(noorBar(size), Paint()..color = color);

  @override
  bool shouldRepaint(NoorBarPainter old) => old.color != color;

  /// Taps in the dip belong to what is behind the bar.
  @override
  bool hitTest(Offset position) => false;
}
