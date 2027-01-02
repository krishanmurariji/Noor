import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/now_playing_provider.dart';
import '../theme/noor_look.dart';
import '../widgets/noor3/noor_small_sheet.dart' show NoorHandle;
import 'noor_dock.dart';

/// A page that comes down from the top as a card and ends above the bottom
/// bar, or above the keyboard while that is open. The page it was opened from
/// stays behind it; a tap there closes it, and so does pushing the card back
/// up: on its handle, or anywhere once its list is at the end.
class NoorTopCardRoute extends PageRouteBuilder<void> {
  NoorTopCardRoute({super.settings, required WidgetBuilder card})
      : super(
          opaque: false,
          transitionDuration: NoorLook.sheet,
          reverseTransitionDuration: NoorLook.quick,
          pageBuilder: (context, open, _) =>
              _TopCard(open: open, child: Builder(builder: card)),
          transitionsBuilder: (_, __, ___, child) => child,
        );
}

class _TopCard extends ConsumerStatefulWidget {
  const _TopCard({required this.open, required this.child});
  final Animation<double> open;
  final Widget child;

  @override
  ConsumerState<_TopCard> createState() => _TopCardState();
}

class _TopCardState extends ConsumerState<_TopCard>
    with SingleTickerProviderStateMixin {
  /// How far a finger has pushed the card up, in px.
  late final _up = AnimationController.unbounded(vsync: this);
  bool _closing = false;

  @override
  void dispose() {
    _up.dispose();
    super.dispose();
  }

  void _push(double by) {
    if (_closing) return;
    _up.value = (_up.value + by).clamp(0.0, 2000.0);
  }

  void _let([double speed = 0]) {
    if (_closing || _up.value == 0) return;
    final away = _up.value > NoorLook.dragFar ||
        (speed < -600 && _up.value > NoorLook.flickFar);
    if (away) return _close();
    MediaQuery.disableAnimationsOf(context)
        ? _up.value = 0
        : _up.animateTo(0, duration: NoorLook.quick, curve: NoorLook.ease);
  }

  void _close() {
    if (_closing) return;
    _closing = true; // it goes on from where the finger left it
    HapticFeedback.selectionClick();
    Navigator.maybePop(context);
  }

  /// A list in the card takes the finger itself. At its end it hands it on.
  bool _scrolled(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    if (n is OverscrollNotification &&
        n.dragDetails != null &&
        n.overscroll > 0) {
      _push(n.overscroll);
    } else if (n is ScrollEndNotification) {
      _let(n.dragDetails?.primaryVelocity ?? 0);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final hasSong = ref.watch(nowPlayingProvider.select((n) => n.song != null));
    final dock = NoorDock.height(MediaQuery.viewPaddingOf(context).bottom);
    // Without a song only the black button stands above the bar.
    final covered =
        hasSong ? dock : dock - NoorLook.cardPeek + NoorLook.blackButton / 2;
    final way = widget.open.drive(CurveTween(curve: NoorLook.ease));
    final still = MediaQuery.disableAnimationsOf(context);
    return Stack(children: [
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true, // the arrow in the card says it better
          onTap: () => Navigator.maybePop(context),
          child: FadeTransition(
              opacity: widget.open,
              child: const ColoredBox(color: NoorLook.veil)),
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        bottom: (keyboard > covered ? keyboard : covered) + 10,
        child: SlideTransition(
          position: still
              ? const AlwaysStoppedAnimation(Offset.zero)
              : way.drive(
                  Tween(begin: const Offset(0, -1.05), end: Offset.zero)),
          child: AnimatedBuilder(
            animation: _up,
            builder: (_, child) => Transform.translate(
                offset: Offset(0, -_up.value), child: child),
            child: GestureDetector(
              // Where nothing scrolls.
              excludeFromSemantics: true,
              onVerticalDragUpdate: (d) => _push(-(d.primaryDelta ?? 0)),
              onVerticalDragEnd: (d) => _let(d.primaryVelocity ?? 0),
              onVerticalDragCancel: _let,
              child: ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(bottom: NoorLook.sheetCorner),
                child: ColoredBox(
                  color: NoorLook.page,
                  child: Column(children: [
                    Expanded(
                      child: NotificationListener<ScrollNotification>(
                          onNotification: _scrolled, child: widget.child),
                    ),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true, // the arrow, again
                      onTap: _close,
                      child: const SizedBox(
                          width: double.infinity,
                          height: 30,
                          child: Center(child: NoorHandle())),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}
