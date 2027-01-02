import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'noor_look.dart';

/// A page of the app. When it is known where it was asked for, it grows out of
/// that place as a circle until it fills the screen, and goes back into it.
class NoorPageRoute<T> extends MaterialPageRoute<T> {
  NoorPageRoute({required super.builder, super.settings, this.from});

  /// The middle of the button or the picture that was tapped, on the screen.
  final Offset? from;

  /// The page under this one comes out of this place, through this one.
  Offset? get gives => _gives;
  Offset? _gives;

  static const _grows = Duration(milliseconds: 520),
      _shrinks = Duration(milliseconds: 400);

  @override
  Duration get transitionDuration =>
      from == null ? super.transitionDuration : _grows;

  @override
  Duration get reverseTransitionDuration => _gives != null
      ? _grows
      : from == null
          ? super.reverseTransitionDuration
          : _shrinks;

  /// Before it is closed: the button of the page under it was tapped.
  void giveWay(Offset to) {
    _gives = to;
    controller?.reverseDuration = reverseTransitionDuration;
  }
}

/// The circle, with a darker wave that runs ahead of it: the pages have the
/// same colour, so without it the edge would hardly show.
class NoorCircleTurn extends StatelessWidget {
  const NoorCircleTurn(
      {super.key,
      required this.animation,
      required this.at,
      required this.opens,
      required this.child});
  final Animation<double> animation;
  final Offset at;

  /// The page is inside of the circle; else it is what lies around it.
  final bool opens;
  final Widget child;

  static const _ahead = Interval(0, .82, curve: Curves.easeInOutCubic),
      _page = Interval(.14, 1, curve: Curves.easeInOutCubic);

  @override
  Widget build(BuildContext context) {
    // The page keeps its place in the tree, so nothing in it begins anew.
    final v = opens ? animation.value : 1 - animation.value;
    final rests = animation.value == 1;
    final wave = rests ? 0.0 : _ahead.transform(v.clamp(0.0, 1.0));
    final page = rests ? 0.0 : _page.transform(v.clamp(0.0, 1.0));
    return CustomPaint(
      foregroundPainter: rests ? null : _Wave(at, wave, page),
      child: ClipPath(
        clipBehavior: rests ? Clip.none : Clip.antiAlias,
        clipper: rests ? null : _Circle(at, opens ? page : wave, opens),
        child: child,
      ),
    );
  }

  /// Far enough to reach the corner that is furthest away.
  static double _far(Offset at, Size size) => Offset(
          math.max(at.dx, size.width - at.dx),
          math.max(at.dy, size.height - at.dy))
      .distance;
}

class _Circle extends CustomClipper<Path> {
  const _Circle(this.at, this.part, this.inside);
  final Offset at;
  final double part;
  final bool inside;

  @override
  Path getClip(Size size) {
    final circle = Rect.fromCircle(
        center: at, radius: part * NoorCircleTurn._far(at, size));
    return inside
        ? (Path()..addOval(circle))
        : (Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addOval(circle));
  }

  @override
  bool shouldReclip(_Circle old) =>
      old.part != part || old.at != at || old.inside != inside;
}

class _Wave extends CustomPainter {
  const _Wave(this.at, this.wave, this.page);
  final Offset at;
  final double wave, page;

  @override
  void paint(Canvas canvas, Size size) {
    final far = NoorCircleTurn._far(at, size);
    canvas
      ..clipRect(Offset.zero & size)
      ..drawPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addOval(Rect.fromCircle(center: at, radius: wave * far))
            ..addOval(Rect.fromCircle(center: at, radius: page * far)),
          Paint()..color = NoorLook.panel);
  }

  @override
  bool shouldRepaint(_Wave old) =>
      old.wave != wave || old.page != page || old.at != at;
}
