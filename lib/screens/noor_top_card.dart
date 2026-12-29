import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/now_playing_provider.dart';
import '../theme/noor_look.dart';
import 'noor_dock.dart';

/// A page that comes down from the top as a card and ends above the bottom
/// bar, or above the keyboard while that is open. The page it was opened from
/// stays behind it; a tap there closes it.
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

class _TopCard extends ConsumerWidget {
  const _TopCard({required this.open, required this.child});
  final Animation<double> open;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final hasSong = ref.watch(nowPlayingProvider.select((n) => n.song != null));
    final dock = NoorDock.height(MediaQuery.viewPaddingOf(context).bottom);
    // Without a song only the black button stands above the bar.
    final covered =
        hasSong ? dock : dock - NoorLook.cardPeek + NoorLook.blackButton / 2;
    final way = open.drive(CurveTween(curve: NoorLook.ease));
    final still = MediaQuery.disableAnimationsOf(context);
    return Stack(children: [
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true, // the arrow in the card says it better
          onTap: () => Navigator.maybePop(context),
          child: FadeTransition(
              opacity: open, child: const ColoredBox(color: NoorLook.veil)),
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
          child: ClipRRect(
            borderRadius:
                const BorderRadius.vertical(bottom: NoorLook.sheetCorner),
            child: child,
          ),
        ),
      ),
    ]);
  }
}
