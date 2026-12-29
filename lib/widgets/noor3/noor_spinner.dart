import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// An arc that turns while something loads. Only put it on the screen while
/// that is so: it keeps the screen awake.
class NoorSpinner extends StatefulWidget {
  const NoorSpinner({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  State<NoorSpinner> createState() => _NoorSpinnerState();
}

class _NoorSpinnerState extends State<NoorSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn =
      AnimationController(vsync: this, duration: const Duration(seconds: 1));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Less motion asked by the phone: the arc stands still.
    if (MediaQuery.disableAnimationsOf(context)) {
      _turn.stop();
    } else if (!_turn.isAnimating) {
      _turn.repeat();
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: RotationTransition(
          turns: _turn,
          child: CustomPaint(
              size: Size.square(widget.size), painter: _Arc(widget.color)),
        ),
      );
}

class _Arc extends CustomPainter {
  const _Arc(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    canvas.drawArc(
        Rect.fromCircle(center: size.center(Offset.zero), radius: 9 * k),
        -math.pi / 2,
        289 / 180 * math.pi,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2 * k
          ..color = color);
  }

  @override
  bool shouldRepaint(_Arc old) => old.color != color;
}
