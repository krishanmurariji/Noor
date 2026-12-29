import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/library_provider.dart';
import '../../providers/song_actions_provider.dart';
import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import 'noor_picture.dart';
import 'playlist_sheets.dart';
import 'song_row.dart' show sayDone;

/// The playlists swing out of the button at [from] (on the screen) and stand
/// around it, with "New playlist" in the middle. A tap puts [song] in, or
/// takes it out again.
Future<void> showPlaylistRing(BuildContext context, Song song,
    {required Offset from}) async {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  final app = ProviderScope.containerOf(context, listen: false);
  final lists = app.read(playlistProvider.notifier);
  if (!lists.isLoaded) await lists.loaded;
  if (!context.mounted) return;
  final n = app.read(playlistProvider).length;
  final still = MediaQuery.disableAnimationsOf(context);
  final chosen = await Navigator.of(context, rootNavigator: true)
      .push(PageRouteBuilder<Object>(
    opaque: false,
    transitionDuration: still
        ? Duration.zero
        : Duration(milliseconds: 300 + 60 * math.max(0, n - 1)),
    reverseTransitionDuration:
        still ? Duration.zero : const Duration(milliseconds: 280),
    transitionsBuilder: (_, __, ___, child) => child,
    pageBuilder: (_, open, __) => _Ring(song: song, from: from, open: open),
  ));
  if (chosen is Playlist) {
    sayDone(overlay,
        await app.read(songActionsProvider).toggleInPlaylist(chosen, song));
  } else if (chosen == _Ring.create && context.mounted) {
    showNewPlaylist(context, song: song);
  }
}

class _Ring extends ConsumerStatefulWidget {
  const _Ring({required this.song, required this.from, required this.open});
  final Song song;
  final Offset from;
  final Animation<double> open;

  static const create = 'new';

  @override
  ConsumerState<_Ring> createState() => _RingState();
}

class _RingState extends ConsumerState<_Ring> {
  static const _star = 54.0, _wide = 74.0;

  /// Tapped: it shows the check for a moment before everything folds back.
  String? _picked;

  Future<void> _pick(Playlist p) async {
    if (_picked != null) return;
    HapticFeedback.mediumImpact();
    setState(() => _picked = p.id);
    await Future<void>.delayed(const Duration(milliseconds: 260));
    if (mounted) Navigator.pop(context, p);
  }

  void _middle(bool full) {
    if (_picked != null) return;
    HapticFeedback.selectionClick();
    Navigator.pop(context, full ? null : _Ring.create);
  }

  @override
  Widget build(BuildContext context) {
    final lists = ref.watch(playlistProvider);
    final n = lists.length;
    final full = n >= kMaxPlaylists;
    final screen = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    // The names may grow a little; more would run into each other.
    final text = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2);

    // A few stand in half a circle, more all the way round.
    final round = n > 5;
    final most = screen.width / 2 - _star / 2 - 8;
    final r = math.min(
        most,
        round
            ? math.max(96.0, n * 72 / (2 * math.pi))
            : math.max(96.0, (n - 1) * 78 / math.pi));
    final above = r + _star / 2 + 12, below = r + _star / 2 + 34;
    final top = pad.top + 8, bottom = screen.height - pad.bottom - 8;
    final up = round || widget.from.dy - top > above;
    final y = widget.from.dy
        .clamp(top + (up ? above : 40), bottom - (round || !up ? below : 60));
    final middle = Offset(screen.width / 2, y.toDouble());

    double angle(int i) => round
        ? -math.pi / 2 + i * 2 * math.pi / n
        : n == 1
            ? (up ? -math.pi / 2 : math.pi / 2)
            : up
                ? math.pi + i * math.pi / (n - 1)
                : math.pi - i * math.pi / (n - 1);

    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: text),
      child: Material(
        type: MaterialType.transparency,
        child: DefaultTextStyle(
          style: NoorLook.small,
          child: AnimatedBuilder(
            animation: widget.open,
            builder: (context, _) {
              final v = widget.open.value;
              final total = 300.0 + 60 * math.max(0, n - 1);
              // The button in the middle is there first.
              final m = Curves.easeOut.transform((v * 3).clamp(0.0, 1.0));
              final mid = Offset.lerp(widget.from, middle, m)!;
              return Stack(clipBehavior: Clip.none, children: [
                Positioned.fill(
                  child: Semantics(
                    button: true,
                    label: 'Close',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (_picked == null) Navigator.pop(context);
                      },
                      child: Opacity(
                          opacity: v,
                          child: ColoredBox(
                              color: NoorLook.page.withValues(alpha: .93))),
                    ),
                  ),
                ),
                if (round)
                  Positioned(
                    left: middle.dx - r,
                    top: middle.dy - r,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: m,
                        child: Container(
                          width: 2 * r,
                          height: 2 * r,
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: NoorLook.line)),
                        ),
                      ),
                    ),
                  ),
                for (final (i, p) in lists.indexed)
                  _playlist(p, angle(i), r, middle, v, i, total),
                Positioned(
                  left: mid.dx - 50,
                  top: mid.dy - 28,
                  width: 100,
                  child: _new(full, m),
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }

  Widget _playlist(Playlist p, double target, double r, Offset middle, double v,
      int i, double total) {
    // One after the other, each on a curve out of the button.
    final from = 60 * i / total, to = (60 * i + 300) / total;
    final e = Curves.ease.transform(((v - from) / (to - from)).clamp(0.0, 1.0));
    final a = target * e;
    final at = Offset.lerp(widget.from, middle, e)! +
        Offset(math.cos(a), math.sin(a)) * (r * e);
    final has = p.songs.any((s) => s.isSameSongAs(widget.song));
    // While it is tapped it already shows what it will be.
    final shows = _picked == p.id ? !has : has;
    return Positioned(
      left: at.dx - _wide / 2,
      top: at.dy - _star / 2,
      width: _wide,
      child: Opacity(
        opacity: e,
        child: Semantics(
          container: true,
          button: true,
          selected: has,
          label: has ? 'Take out of ${p.name}' : 'Add to ${p.name}',
          excludeSemantics: true,
          onTap: () => _pick(p),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _pick(p),
            child: Column(children: [
              Transform.rotate(
                angle: math.pi / 4 * (1 - e),
                child: AnimatedScale(
                  scale: _picked == p.id ? 1.14 : 1,
                  duration: NoorLook.quick,
                  curve: NoorLook.ease,
                  child: Stack(alignment: Alignment.center, children: [
                    NoorPicture(
                        shape: NoorShape.star,
                        size: _star,
                        url: p.songs.firstOrNull?.thumbnailUrl ?? ''),
                    AnimatedScale(
                      scale: shows ? 1 : 0,
                      duration: NoorLook.quick,
                      curve: NoorLook.ease,
                      child: Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                            shape: BoxShape.circle, color: NoorLook.ink),
                        child: const NoorIcon(NoorGlyph.check,
                            size: 15, color: NoorLook.onInk),
                      ),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 3),
              Text(p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: NoorLook.small
                      .copyWith(fontSize: 11.5, color: NoorLook.ink)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _new(bool full, double m) => Semantics(
        container: true,
        button: true,
        label: full ? 'Close. 10 playlists is the most' : 'New playlist',
        excludeSemantics: true,
        onTap: () => _middle(full),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _middle(full),
          child: Column(children: [
            Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                  shape: BoxShape.circle, color: NoorLook.ink),
              child: Transform.rotate(
                angle: math.pi / 2 * m,
                child: NoorIcon(full ? NoorGlyph.close : NoorGlyph.plus,
                    size: 21, color: NoorLook.onInk),
              ),
            ),
            const SizedBox(height: 5),
            Opacity(
              opacity: m,
              child: Text(full ? '10 is the most' : 'New playlist',
                  textAlign: TextAlign.center,
                  style: NoorLook.small.copyWith(
                      fontSize: 11.5,
                      fontWeight: NoorLook.strong,
                      color: NoorLook.ink)),
            ),
          ]),
        ),
      );
}
