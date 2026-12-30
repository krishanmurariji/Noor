import 'package:flutter/material.dart';

import '../../theme/noor_look.dart';

/// Noor's logo: the two o's of the word "Noor", in the letters of the word.
/// The app icon and Android's launch screen (`drawable/splash_logo.xml`) hold
/// the same drawing.
class NoorMark extends StatelessWidget {
  const NoorMark({super.key, this.width = 120, this.color = NoorLook.ink});

  final double width;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
      size: Size(width, width * _high / _wide), painter: _MarkPainter(color));
}

/// What shows while the app gets ready: the same page and logo as Android's
/// launch screen, in the same place and size, so the two join up unseen. It is
/// drawn and not a picture, because a picture would come a moment late.
class NoorOpening extends StatelessWidget {
  const NoorOpening({super.key});

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(color: NoorLook.page, child: Center(child: NoorMark()));
}

// The letter o of the font Fascinate, in the units of the font, where up is
// more: the outside and the bright side. First a point, then curves of two
// points each.
const _o = <List<double>>[
  [
    670,
    -35,
    595,
    -35,
    520,
    -23,
    445,
    -11,
    376.5,
    15,
    308,
    41,
    249,
    83,
    190,
    125,
    146.5,
    186,
    103,
    247,
    78,
    327.5,
    53,
    408,
    53,
    512,
    53,
    614,
    78,
    694.5,
    103,
    775,
    146.5,
    836,
    190,
    897,
    249,
    939.5,
    308,
    982,
    376.5,
    1008.5,
    445,
    1035,
    520,
    1047,
    595,
    1059,
    670,
    1059,
    739,
    1059,
    811.5,
    1050.5,
    884,
    1042,
    952.5,
    1019.5,
    1021,
    997,
    1081.5,
    958.5,
    1142,
    920,
    1187.5,
    860,
    1233,
    800,
    1259.5,
    716.5,
    1286,
    633,
    1286,
    520,
    1286,
    404,
    1260,
    317.5,
    1234,
    231,
    1188.5,
    169.5,
    1143,
    108,
    1083,
    68,
    1023,
    28,
    954.5,
    5.5,
    886,
    -17,
    813,
    -26,
    740,
    -35,
    670,
    -35
  ],
  [
    977,
    205,
    1008,
    205,
    1038.5,
    218.5,
    1069,
    232,
    1092.5,
    267,
    1116,
    302,
    1130.5,
    363.5,
    1145,
    425,
    1145,
    520,
    1145,
    610,
    1130.5,
    668,
    1116,
    726,
    1092,
    759.5,
    1068,
    793,
    1038,
    806,
    1008,
    819,
    977,
    819,
    953,
    819,
    923.5,
    809,
    894,
    799,
    868.5,
    766.5,
    843,
    734,
    826,
    673.5,
    809,
    613,
    809,
    512,
    809,
    411,
    823,
    350,
    837,
    289,
    860,
    257,
    883,
    225,
    913.5,
    215,
    944,
    205,
    977,
    205
  ],
];

/// From one o to the next, the left edge and the top of an o.
const double _next = 1339, _left = 53, _top = 1059;

/// The size of the two together.
const double _wide = 2572, _high = 1094;

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / _wide;
    final path = Path()..fillType = PathFillType.evenOdd;
    for (final from in const [0.0, _next]) {
      double x(double v) => (v - _left + from) * k;
      double y(double v) => (_top - v) * k;
      for (final p in _o) {
        path.moveTo(x(p[0]), y(p[1]));
        for (var i = 2; i < p.length; i += 4) {
          path.quadraticBezierTo(
              x(p[i]), y(p[i + 1]), x(p[i + 2]), y(p[i + 3]));
        }
        path.close();
      }
    }
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color;
}
