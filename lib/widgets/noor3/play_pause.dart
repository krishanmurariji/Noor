import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/noor_look.dart';
import 'noor_spinner.dart';
import 'noor_tap.dart';

/// Play that becomes pause: the two halves of the arrow swing apart into the
/// two bars, and back.
class NoorPlayPause extends StatefulWidget {
  const NoorPlayPause(
      {super.key,
      required this.playing,
      required this.size,
      required this.color});

  /// True shows the two bars.
  final bool playing;
  final double size;
  final Color color;

  static const time = Duration(milliseconds: 400);

  @override
  State<NoorPlayPause> createState() => _NoorPlayPauseState();
}

class _NoorPlayPauseState extends State<NoorPlayPause>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: NoorPlayPause.time, value: widget.playing ? 1 : 0);

  @override
  void didUpdateWidget(NoorPlayPause old) {
    super.didUpdateWidget(old);
    if (old.playing == widget.playing) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = widget.playing ? 1 : 0;
    } else {
      widget.playing ? _c.forward() : _c.reverse();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(
            size: Size.square(widget.size), painter: _Halves(_c, widget.color)),
      );
}

/// On a grid of 24, like the icons. The bars lean together into an open arrow,
/// and the arrow fills.
class _Halves extends CustomPainter {
  _Halves(this.swing, this.color) : super(repaint: swing);

  /// 0 is play, 1 is pause.
  final Animation<double> swing;
  final Color color;

  /// Rounds the corners.
  static const _round = 1.2;

  /// The arrow: its two corners on the left, and the tip.
  static const _top = Offset(7.6, 4),
      _low = Offset(7.6, 20),
      _tip = Offset(20.3, 12);

  /// Half of how wide a bar is.
  static const _half = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Curves.easeInOut.transform(swing.value);
    final full = 1 - (p / .3).clamp(0.0, 1.0);
    final up = ((p - .24) / .76).clamp(0.0, 1.0);
    canvas.scale(size.width / 24, size.height / 24);
    // One path, so no line shows where the halves of the arrow meet.
    final path = Path();
    _bar(path, _top, 8, up, full, 1);
    _bar(path, _low, 16, up, full, -1);
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = _round
          ..color = color);
  }

  /// One arm of the arrow, from [corner] to the tip, that stands upright
  /// around [x] at [up] = 1. At [full] = 1 it fills its half of the arrow,
  /// which lies to its right ([side] 1) or left (-1) on the way to the tip.
  static void _bar(
      Path path, Offset corner, double x, double up, double full, int side) {
    const middle = Offset(7.6, 12);
    final way = _tip - corner, long = way.distance;
    final along = way / long;
    final inside = Offset(-along.dy, along.dx) * side.toDouble();
    // The arm turns around its middle. Both turn the same way, as one.
    final from = (corner + _tip) / 2 + inside * _half;
    final at = Offset.lerp(from, Offset(x, 12), up)!;
    final lean = math.atan2(along.dy, along.dx);
    final angle = lean + (math.pi / 2 - lean) * up;
    final a = Offset(math.cos(angle), math.sin(angle));
    final b = Offset(-a.dy, a.dx) * side.toDouble();
    final reach = long / 2 + (7.4 - long / 2) * up;
    final corners = [
      at - a * reach - b * _half,
      at + a * reach - b * _half,
      Offset.lerp(at + a * reach + b * _half, _tip, full)!,
      Offset.lerp(at - a * reach + b * _half, middle, full)!,
    ];
    // Both go round the same way, else there is a hole where they cross.
    path.addPolygon(side > 0 ? corners : corners.reversed.toList(), true);
  }

  @override
  bool shouldRepaint(_Halves old) => old.color != color || old.swing != swing;
}

/// The round button that plays and pauses. While the song is on its way an arc
/// runs along its edge; the arrow stays, so it can swing when it is there.
class NoorPlayCircle extends StatelessWidget {
  const NoorPlayCircle({
    super.key,
    required this.playing,
    required this.loading,
    required this.label,
    required this.onTap,
    this.size = 48,
    this.iconSize = 16,
    this.filled = false,
    this.line = NoorLook.line,
  });

  final bool playing, loading;

  /// For TalkBack: "Pause", "Play Kesariya".
  final String label;
  final VoidCallback? onTap;
  final double size, iconSize;

  /// Black, with a white icon.
  final bool filled;
  final Color line;

  @override
  Widget build(BuildContext context) => NoorTap(
        onTap: loading ? null : onTap,
        label: loading ? 'Loading' : label,
        radius: size / 2,
        around: EdgeInsets.all(math.max(0, 48 - size) / 2),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: filled ? 1 : 0),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : NoorPlayPause.time,
          curve: Curves.easeInOut,
          builder: (_, black, __) {
            // The black grows from around the icon, which turns white at the
            // same moment, so it can always be seen.
            final on = Color.lerp(
                NoorLook.ink, NoorLook.onInk, (black / .16).clamp(0.0, 1.0))!;
            return Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  // Else the page shines through between disc and edge.
                  color: black == 1 ? NoorLook.ink : null,
                  border: Border.all(
                      color: Color.lerp(line, NoorLook.ink, black)!)),
              child: Stack(alignment: Alignment.center, children: [
                if (black > 0 && black < 1)
                  Positioned.fill(
                    child: Transform.scale(
                      scale: .5 + .5 * black,
                      child: DecoratedBox(
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: NoorLook.ink.withValues(
                                  alpha: (black / .16).clamp(0.0, 1.0)))),
                    ),
                  ),
                NoorPlayPause(playing: playing, size: iconSize, color: on),
                if (loading)
                  Positioned.fill(
                    child: Padding(
                      padding: EdgeInsets.all(3 * black),
                      child: NoorSpinner(
                          size: size - 2 - 6 * black, color: on, line: 1.8),
                    ),
                  ),
              ]),
            );
          },
        ),
      );
}
