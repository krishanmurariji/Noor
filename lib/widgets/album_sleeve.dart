import 'package:flutter/material.dart';

import '../services/ytmusic_service.dart';
import '../theme/noor_artwork.dart';
import '../theme/noor_disc.dart';
import '../theme/noor_palette.dart';
import '../theme/noor_song_card.dart';

/// An album as a record sleeve: the square cover with its record slid half
/// out to the right. The record turns while [spinning].
class AlbumSleeve extends StatefulWidget {
  const AlbumSleeve(
      {super.key,
      required this.coverUrl,
      this.size = 96,
      this.spinning = false});
  final String coverUrl;
  final double size;
  final bool spinning;

  /// Width of the whole sleeve (cover plus the record sticking out).
  static double widthFor(double size) => size * 1.5;

  @override
  State<AlbumSleeve> createState() => _AlbumSleeveState();
}

class _AlbumSleeveState extends State<AlbumSleeve>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn =
      AnimationController(vsync: this, duration: const Duration(seconds: 9));

  @override
  void initState() {
    super.initState();
    if (widget.spinning) _turn.repeat();
  }

  @override
  void didUpdateWidget(AlbumSleeve old) {
    super.didUpdateWidget(old);
    if (widget.spinning && !_turn.isAnimating) _turn.repeat();
    if (!widget.spinning && _turn.isAnimating) _turn.stop();
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    final s = widget.size;
    final disc = s * 0.92;
    final radius = BorderRadius.circular(s * 0.12);
    return SizedBox(
      width: AlbumSleeve.widthFor(s),
      height: s,
      child: Stack(children: [
        Positioned(
          left: s * 0.52,
          top: (s - disc) / 2,
          child: RotationTransition(
            turns: _turn,
            child: NoorDisc(url: widget.coverUrl, size: disc, dim: 0.25),
          ),
        ),
        Container(
          width: s,
          height: s,
          decoration: BoxDecoration(
            borderRadius: radius,
            color: t.tint(0.2),
            border: Border.all(color: t.ac, width: 0.8),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withOpacity(t.isDark ? 0.5 : 0.25),
                  blurRadius: 8,
                  offset: const Offset(3, 0)),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: widget.coverUrl.isEmpty
                ? Icon(Icons.album_outlined, color: t.ac, size: s * 0.4)
                : NoorArtwork(url: widget.coverUrl),
          ),
        ),
      ]),
    );
  }
}

/// One album in a list: the sleeve, its name and a line under it, and a
/// button on the right ([trailing]: save, or play).
class AlbumSleeveCard extends StatelessWidget {
  const AlbumSleeveCard({
    super.key,
    required this.album,
    required this.onTap,
    this.subtitle,
    this.trailing,
    this.current = false,
  });
  final AlbumRef album;
  final VoidCallback onTap;
  final String? subtitle;
  final Widget? trailing;

  /// This album is the one playing.
  final bool current;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Semantics(
        button: true,
        label: '${album.title}, ${subtitle ?? album.line}',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            height: 116,
            padding: const EdgeInsets.fromLTRB(10, 0, 12, 0),
            decoration: BoxDecoration(
              color: current ? t.wash.withOpacity(0.06) : t.bg,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: t.ac, width: current ? 1.2 : 0.8),
            ),
            child: Row(children: [
              AlbumSleeve(coverUrl: album.coverUrl, spinning: current),
              const SizedBox(width: 6),
              Expanded(
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.5,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(album.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: noorSongTitleStyle(t.ac, size: 21)),
                      const SizedBox(height: 3),
                      Text(subtitle ?? album.line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: noorArtistStyle(t.mute, size: 13)),
                    ],
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ]),
          ),
        ),
      ),
    );
  }
}

/// The round save button (a bookmark), filled once saved.
class SaveAlbumButton extends StatelessWidget {
  const SaveAlbumButton(
      {super.key, required this.saved, required this.onTap, this.size = 44});
  final bool saved;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return Semantics(
      button: true,
      toggled: saved,
      label: saved ? 'Saved album' : 'Save album',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.square(
          dimension: size < 48 ? 48 : size,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: saved ? t.ac : Colors.transparent,
                border: Border.all(color: t.ac, width: 1),
              ),
              child: Icon(
                  saved
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  size: size * 0.45,
                  color: saved ? t.bg : t.ac),
            ),
          ),
        ),
      ),
    );
  }
}

/// The heart that saves a singer (filled once saved).
class SaveSingerButton extends StatelessWidget {
  const SaveSingerButton(
      {super.key, required this.saved, required this.onTap, this.size = 44});
  final bool saved;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return Semantics(
      button: true,
      toggled: saved,
      label: saved ? 'Saved singer' : 'Save singer',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.square(
          dimension: size < 48 ? 48 : size,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: saved ? t.ac : Colors.transparent,
                border: Border.all(color: t.ac, width: 1),
              ),
              child: Icon(
                  saved
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  size: size * 0.45,
                  color: saved ? t.bg : t.ac),
            ),
          ),
        ),
      ),
    );
  }
}
