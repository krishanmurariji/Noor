import 'package:flutter/material.dart';

import '../../theme/noor_artwork.dart';
import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';

/// A cover or a photo, cut to the shape that says what it is: a wave for a
/// song or a singer, a star for a playlist, a circle for an album. Without a
/// picture (none, not there yet, offline) the shape shows an icon.
///
/// TalkBack skips it: the name beside it says enough.
class NoorPicture extends StatelessWidget {
  const NoorPicture({
    super.key,
    required this.shape,
    required this.size,
    this.url = '',
    this.gap,
    this.icon,
    this.iconSize,
    this.child,
    this.fill = NoorLook.raised,
    this.line = NoorLook.line,
    this.lineWidth = 1,
    this.wave = kNoorWave,
  });

  final NoorShape shape;

  /// The width of all of it, with the ring.
  final double size;
  final String url;

  /// With a thin ring around it, this far outside the picture.
  final double? gap;

  /// What an empty shape shows, when it is not the icon of its kind.
  final NoorGlyph? icon;
  final double? iconSize;

  /// Instead of a picture: the first letter of a name.
  final Widget? child;

  /// The colour of the empty shape. On [NoorLook.ink] the icon is white.
  final Color fill;

  /// The colour of the ring.
  final Color line;
  final double lineWidth;

  /// How deep the wave is: 0 is a circle (a paused song).
  final double wave;

  NoorGlyph get _icon =>
      icon ??
      switch (shape) {
        NoorShape.wave => NoorGlyph.music,
        NoorShape.star => NoorGlyph.playlist,
        NoorShape.round => NoorGlyph.album,
      };

  @override
  Widget build(BuildContext context) {
    final inner = size - 2 * (gap ?? 0);
    final color = fill == NoorLook.ink ? NoorLook.onInk : NoorLook.ink;
    final picture = SizedBox.square(
      dimension: inner,
      child: ClipPath(
        clipper: NoorShapeClipper(shape, wave: wave),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: fill),
            Center(
              child: child == null
                  ? NoorIcon(_icon,
                      size: iconSize ?? (inner * .36).clamp(14.0, 26.0),
                      color: color)
                  : DefaultTextStyle.merge(
                      style: TextStyle(color: color), child: child!),
            ),
            if (child == null && url.isNotEmpty) NoorArtwork(url: url),
          ],
        ),
      ),
    );
    return ExcludeSemantics(
      child: gap == null
          ? picture
          : SizedBox.square(
              dimension: size,
              child: CustomPaint(
                painter: NoorRingPainter(
                    shape: shape, line: line, width: lineWidth, wave: wave),
                child: Center(child: picture),
              ),
            ),
    );
  }
}

/// The cover of a song in a list. The outline of a second one lies under it, a
/// little to the right, like a record that looks out of its sleeve. It is dark
/// while the song plays, and has the colour of [hint] when Noor suggests
/// something.
class NoorSongPicture extends StatelessWidget {
  const NoorSongPicture(
      {super.key, required this.url, this.playing = false, this.hint = false});
  final String url;
  final bool playing, hint;

  static const size = 46.0, out = 10.0, width = size + out;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        height: size,
        child: Stack(children: [
          Positioned(
            right: 0,
            child: CustomPaint(
              size: const Size.square(size),
              painter: NoorRingPainter(
                  shape: NoorShape.wave,
                  line: hint
                      ? NoorLook.hint
                      : playing
                          ? NoorLook.ink
                          : NoorLook.soft,
                  width: hint
                      ? 2.4
                      : playing
                          ? 1.8
                          : 1),
            ),
          ),
          NoorPicture(shape: NoorShape.wave, size: size, url: url),
        ]),
      );
}
