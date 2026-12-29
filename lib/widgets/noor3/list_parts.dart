import 'package:flutter/material.dart';

import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import 'noor_buttons.dart';
import 'noor_heading.dart';
import 'noor_picture.dart';

/// Room at the end of a page, so its last row can be scrolled free of the
/// song card and the bar.
double noorPageEnd(BuildContext context) =>
    NoorLook.barHeight(MediaQuery.viewPaddingOf(context).bottom) +
    NoorLook.cardPeek +
    28;

/// The top of an album, a playlist or a singer: the picture, the name, a line
/// under it, and Play and Shuffle side by side.
class NoorListHead extends StatelessWidget {
  const NoorListHead({
    super.key,
    required this.shape,
    required this.url,
    required this.name,
    required this.line,
    this.onPlay,
    this.onShuffle,
    this.play = 'Play',
    this.size = 224,
    this.gap = 16,
    this.icon,
    this.under,
  });

  final NoorShape shape;
  final String url, name, line, play;

  /// Null: nothing to play yet.
  final VoidCallback? onPlay, onShuffle;
  final double size, gap;
  final NoorGlyph? icon;

  /// Between the line and the buttons: about a singer.
  final Widget? under;

  @override
  Widget build(BuildContext context) {
    // A small phone gets a smaller picture, so the songs begin on its screen.
    final wide = (MediaQuery.sizeOf(context).width * .68).clamp(150.0, size);
    return Column(children: [
      const SizedBox(height: 4),
      NoorPicture(shape: shape, size: wide, gap: gap, url: url, icon: icon),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
        child: SizedBox(
            width: double.infinity,
            child: Center(child: NoorHeading.name(name))),
      ),
      if (line.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
          child: Text(line,
              textAlign: TextAlign.center,
              style: NoorLook.small.copyWith(fontSize: 13.5)),
        ),
      if (under != null) under!,
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
        child: Row(children: [
          Expanded(
              child: NoorPill(play,
                  filled: true,
                  icon: NoorGlyph.play,
                  iconSize: 14,
                  onTap: onPlay)),
          const SizedBox(width: 10),
          Expanded(
              child: NoorPill('Shuffle',
                  icon: NoorGlyph.shuffle, onTap: onShuffle)),
        ]),
      ),
    ]);
  }
}

/// While a page is on its way: its shape, breathing. It stands still for who
/// wants no movement.
class NoorBreathing extends StatefulWidget {
  const NoorBreathing({super.key, required this.shape, this.size = 224});
  final NoorShape shape;
  final double size;

  @override
  State<NoorBreathing> createState() => _NoorBreathingState();
}

class _NoorBreathingState extends State<NoorBreathing>
    with SingleTickerProviderStateMixin {
  late final _breath = AnimationController(
      vsync: this,
      value: 1,
      lowerBound: .45,
      duration: const Duration(milliseconds: 1100));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _breath
        ..stop()
        ..value = 1;
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Loading',
        child: Center(
          child: FadeTransition(
            opacity: _breath,
            child: NoorPicture(
                shape: widget.shape,
                size: widget.size,
                child: const SizedBox.shrink()),
          ),
        ),
      );
}

/// Something could not be loaded: what, and "Try again".
class NoorFailed extends StatelessWidget {
  const NoorFailed(this.text, {super.key, this.onRetry, this.more});
  final String text;
  final VoidCallback? onRetry;

  /// Another way on.
  final Widget? more;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(40, 30, 40, 0),
        child: Column(children: [
          Semantics(
            liveRegion: true,
            child: Text(text,
                textAlign: TextAlign.center,
                style: NoorLook.body.copyWith(color: NoorLook.soft)),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 20),
            NoorPill('Try again', onTap: onRetry),
          ],
          if (more != null) ...[const SizedBox(height: 10), more!],
        ]),
      );
}
