import 'package:flutter/material.dart';

import 'noor_look.dart';
import 'noor_page_route.dart';

/// How a page comes and goes: as a circle out of what was tapped (see
/// [NoorPageRoute]), else it fades in while it rises 14 px. While a finger
/// swipes Back, [back] (Android's own movement) takes over.
class NoorPageTurn extends PageTransitionsBuilder {
  const NoorPageTurn(this.back);
  final PageTransitionsBuilder back;

  @override
  Duration get transitionDuration => NoorLook.pageIn;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // [back] has to stay in place all the time: it is what listens for the
    // swipe. Without one it gets nothing to move.
    final swiped = route.popGestureInProgress;
    return back.buildTransitions<T>(
      route,
      context,
      swiped ? animation : kAlwaysCompleteAnimation,
      swiped ? secondaryAnimation : kAlwaysDismissedAnimation,
      _turn(route, swiped ? kAlwaysCompleteAnimation : animation, child),
    );
  }

  static Widget _turn(
      PageRoute<Object?> route, Animation<double> animation, Widget child) {
    if (route is NoorPageRoute) {
      final gives = route.gives, at = gives ?? route.from;
      if (at != null) {
        return NoorCircleTurn(
            animation: animation, at: at, opens: gives == null, child: child);
      }
    }
    return _Rise(animation: animation, child: child);
  }
}

class _Rise extends StatelessWidget {
  const _Rise({required this.animation, required this.child});
  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final eased = animation.drive(CurveTween(curve: NoorLook.ease));
    return FadeTransition(
      opacity: eased,
      child: AnimatedBuilder(
        animation: eased,
        child: child,
        builder: (_, child) => Transform.translate(
            offset: Offset(0, 14 * (1 - eased.value)), child: child),
      ),
    );
  }
}
