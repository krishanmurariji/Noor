import 'package:flutter/material.dart';

import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import 'noor_buttons.dart';
import 'noor_heading.dart';
import 'noor_morph.dart';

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
    this.icon = NoorGlyph.music,
    this.under,
    this.first = '',
    this.loading = false,
  });

  final NoorShape shape;
  final String url, name, line, play;

  /// Null: nothing to play yet.
  final VoidCallback? onPlay, onShuffle;
  final double size, gap;
  final NoorGlyph icon;

  /// Between the line and the buttons: about a singer.
  final Widget? under;

  /// A smaller picture that is known already, and whether the rest of the
  /// page is still on its way.
  final String first;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    // A small phone gets a smaller picture, so the songs begin on its screen.
    final wide = (MediaQuery.sizeOf(context).width * .68).clamp(150.0, size);
    return Column(children: [
      const SizedBox(height: 4),
      NoorComingPicture(
          shape: shape,
          size: wide,
          gap: gap,
          url: url,
          first: first,
          loading: loading,
          icon: icon),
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
      // What is under it makes room without a jump.
      if (MediaQuery.disableAnimationsOf(context))
        under ?? const SizedBox.shrink()
      else
        AnimatedSize(
          duration: NoorLook.sheet,
          curve: NoorLook.ease,
          alignment: Alignment.topCenter,
          child: under ?? const SizedBox(width: double.infinity),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
        child: Row(children: [
          Expanded(
              child: NoorPill(play,
                  filled: onPlay != null,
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
