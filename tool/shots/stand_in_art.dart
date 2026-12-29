// The drawn covers and photos of the prototype
// (design/noor-v3/prototype/art.js), so a picture of the app can be laid
// beside a picture of the design. The project is public: no real covers here.
// Same name, same picture.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

const _palettes = [
  [0xFFD1495B, 0xFFEDAE49, 0xFF00798C, 0xFF30638E, 0xFFF4E9CD],
  [0xFFF26419, 0xFFF6AE2D, 0xFF2F4858, 0xFF33658A, 0xFFCFE3EA],
  [0xFF5F0F40, 0xFF9A031E, 0xFFFB8B24, 0xFFE36414, 0xFFF6E7CB],
  [0xFF264653, 0xFF2A9D8F, 0xFFE9C46A, 0xFFE76F51, 0xFFF6EAD7],
  [0xFF3D348B, 0xFF7678ED, 0xFFF7B801, 0xFFF35B04, 0xFFEFEAFB],
  [0xFF1B4332, 0xFF40916C, 0xFF95D5B2, 0xFFFFB703, 0xFFEDF6E5],
  [0xFF22223B, 0xFF4A4E69, 0xFFC9ADA7, 0xFFD98C5F, 0xFFF2E9E4],
  [0xFF355070, 0xFF6D597A, 0xFFB56576, 0xFFEAAC8B, 0xFFF7E3D4],
];

/// The same dice as the prototype's, so the same name gives the same picture.
double Function() _dice(String text) {
  const all = 0xFFFFFFFF;
  var h = 2166136261;
  for (final c in text.codeUnits) {
    h = ((h ^ c) * 16777619) & all;
  }
  return () {
    h = ((h ^ (h >> 15)) * 2246822507) & all;
    h = ((h ^ (h >> 13)) * 3266489909) & all;
    h ^= h >> 16;
    return h / 4294967296;
  };
}

/// For `NoorArtwork.debugImageFor`: 'im/kesariya.jpg' is a cover, a name that
/// starts with 'a-' is a singer.
ImageProvider standInArt(String url) => _StandIn(url
    .replaceFirst(RegExp(r'^im/'), '')
    .replaceFirst(RegExp(r'(-g)?(-full)?(-\d+)?\.jpg$'), ''));

class _StandIn extends ImageProvider<_StandIn> {
  const _StandIn(this.id);
  final String id;

  @override
  Future<_StandIn> obtainKey(ImageConfiguration c) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_StandIn key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(
          SynchronousFuture(ImageInfo(image: _draw(id))));

  @override
  bool operator ==(Object other) => other is _StandIn && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

ui.Image _draw(String id) {
  final dice = _dice(id);
  final colors = [
    for (final c in _palettes[(dice() * _palettes.length).floor()]) Color(c)
  ];
  final scene = (dice() * 7).floor();
  final n = dice(), m = dice();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(2);
  id.startsWith('a-')
      ? _person(canvas, colors, n, m)
      : _cover(canvas, colors, scene, n);
  return recorder.endRecording().toImageSync(600, 600);
}

Paint _fill(Color c, [double opacity = 1]) =>
    Paint()..color = c.withValues(alpha: opacity);

void _circle(Canvas k, double x, double y, double r, Color c,
        [double opacity = 1]) =>
    k.drawCircle(Offset(x, y), r, _fill(c, opacity));

void _back(Canvas k, Color c) =>
    k.drawRect(const Rect.fromLTWH(0, 0, 300, 300), _fill(c));

void _hill(Canvas k, double y, double a, Color c) => k.drawPath(
    Path()
      ..moveTo(-10, y)
      ..cubicTo(60, y - a, 110, y + a, 170, y)
      ..cubicTo(230, y - a, 270, y - a, 310, y)
      ..lineTo(310, 310)
      ..lineTo(-10, 310)
      ..close(),
    _fill(c));

void _turned(Canvas k, double degrees, VoidCallback draw) {
  k
    ..save()
    ..translate(150, 150)
    ..rotate(degrees * math.pi / 180)
    ..translate(-150, -150);
  draw();
  k.restore();
}

void _cover(Canvas k, List<Color> colors, int scene, double n) {
  final [a, b, c, d, e] = colors;
  switch (scene) {
    case 0:
      _back(k, e);
      _circle(k, 90 + n * 110, 112, 58, b);
      _hill(k, 186, 26, c);
      _hill(k, 218, 20, d);
      _hill(k, 254, 16, a);
    case 1:
      _back(k, a);
      for (final (i, r) in [230.0, 180.0, 130.0, 80.0, 34.0].indexed) {
        _circle(k, n < .5 ? 40 : 260, 262, r, [b, c, d, e, a][i]);
      }
    case 2:
      _back(k, c);
      for (var i = 0; i < 8; i++) {
        _turned(
            k,
            i * 45 + n * 40,
            () => k.drawOval(
                Rect.fromCenter(
                    center: const Offset(150, 88), width: 60, height: 132),
                _fill(i.isOdd ? b : e)));
      }
      _circle(k, 150, 150, 34, d);
    case 3:
      _back(k, d);
      for (var i = 0; i < 4; i++) {
        k.drawPath(
            Path()
              ..moveTo(70.0 + i * 22, 300)
              ..lineTo(70.0 + i * 22, 150.0 + i * 14)
              ..relativeArcToPoint(Offset(160.0 - i * 44, 0),
                  radius: Radius.circular(80.0 - i * 22))
              ..lineTo(230.0 - i * 22, 300)
              ..close(),
            _fill([a, b, e, c][i]));
      }
      _circle(k, 60 + n * 180, 58, 20, e);
    case 4:
      _back(k, b);
      _turned(k, n < .5 ? -28 : 28, () {
        for (var i = 0; i < 6; i++) {
          k.drawRect(
              Rect.fromLTWH(-80, i * 62 - 24, 460, 31), _fill(i.isOdd ? a : c));
        }
      });
      _circle(k, 150, 150, 64, e);
      _circle(k, 150, 150, 20, d);
    case 5:
      _back(k, e);
      _circle(k, 112, 128, 78, b, .92);
      _circle(k, 188, 128, 78, c, .86);
      _circle(k, 150, 192, 78, n < .5 ? d : a, .86);
    default:
      _back(k, a);
      final up = -34 - n * 16;
      for (var i = 0; i < 7; i++) {
        final wave = Path()..moveTo(-10, 50.0 + i * 36);
        for (var j = 0; j < 4; j++) {
          wave.relativeQuadraticBezierTo(40, j.isEven ? up : -up, 80, 0);
        }
        k.drawPath(
            wave,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 13
              ..strokeCap = StrokeCap.round
              ..color = [b, c, d, e][i % 4]);
      }
  }
}

/// A person, without a face: hair, neck, shoulders.
void _person(Canvas k, List<Color> colors, double n, double m) {
  final [a, b, c, d, e] = colors;
  const skins = [0xFF8D5B3E, 0xFFA9714B, 0xFFC08A62, 0xFFD6A47C];
  const hairs = [0xFF1D1A1A, 0xFF2B211C, 0xFF3A2A22];
  final skin = Color(skins[(n * 4).floor()]);
  final hair = Color(hairs[(m * 3).floor()]);
  _back(k, n < .5 ? c : b);
  _circle(k, 150, 150, 118, n < .5 ? e : d, .55);
  if (m > .62) {
    k.drawPath(
        Path()
          ..moveTo(84, 128)
          ..relativeArcToPoint(const Offset(132, 0),
              radius: const Radius.circular(66))
          ..relativeLineTo(0, 104)
          ..lineTo(84, 232)
          ..close(),
        _fill(hair));
  }
  k.drawPath(
      Path()
        ..moveTo(34, 310)
        ..relativeCubicTo(6, -66, 58, -86, 116, -86)
        ..relativeCubicTo(58, 0, 110, 20, 116, 86)
        ..close(),
      _fill(a));
  k.drawPath(
      Path()
        ..moveTo(126, 176)
        ..relativeLineTo(48, 0)
        ..relativeLineTo(0, 44)
        ..relativeCubicTo(0, 16, -48, 16, -48, 0)
        ..close(),
      _fill(skin));
  k.drawPath(
      Path()
        ..moveTo(126, 196)
        ..relativeCubicTo(16, 14, 32, 14, 48, 0)
        ..relativeLineTo(0, 10)
        ..relativeCubicTo(-14, 16, -34, 16, -48, 0)
        ..close(),
      _fill(const Color(0xFF000000), .25));
  k.drawOval(
      Rect.fromCenter(center: const Offset(150, 136), width: 92, height: 112),
      _fill(skin));
  if (m < .2) {
    k.drawPath(
        Path()
          ..moveTo(100, 122)
          ..relativeArcToPoint(const Offset(100, 0),
              radius: const Radius.elliptical(50, 56))
          ..relativeLineTo(22, 8)
          ..relativeLineTo(-122, 4)
          ..close(),
        _fill(a));
  } else {
    k.drawPath(
        Path()
          ..moveTo(102, 134)
          ..relativeCubicTo(-8, -46, 18, -68, 50, -68)
          ..relativeCubicTo(32, 0, 54, 22, 46, 66)
          ..relativeCubicTo(-8, -24, -22, -32, -44, -32)
          ..relativeCubicTo(-22, 0, -44, 8, -52, 34)
          ..close(),
        _fill(hair));
  }
}
