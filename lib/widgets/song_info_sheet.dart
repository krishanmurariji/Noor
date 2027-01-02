import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import '../screens/singer_screen.dart' show SongSingers;
import '../services/song_details.dart';
import '../theme/noor_artwork.dart';
import '../theme/noor_disc.dart';
import '../theme/noor_palette.dart';
import '../theme/noor_song_card.dart';

/// Opens the song's details from the top of the player (swipe down there).
///
/// The page dims and softly blurs; the panel drops in like a record sleeve
/// pulled from a shelf. Once it lands, the record slides half out of its
/// sleeve and starts to turn, with the song's numbers beside it, and the
/// singers (as pills that open their pages) come in under the title. Swipe it back up (it follows the finger), tap outside, or tap
/// the handle to put it away.
Future<void> showSongInfo(BuildContext context, Song song,
    {VoidCallback? onAddToPlaylist}) {
  HapticFeedback.selectionClick();
  return Navigator.of(context).push(PageRouteBuilder<void>(
    opaque: false,
    barrierDismissible: true,
    barrierLabel: 'Close details',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 1100),
    reverseTransitionDuration: const Duration(milliseconds: 380),
    pageBuilder: (_, anim, __) => SongInfoSheet(
        song: song, animation: anim, onAddToPlaylist: onAddToPlaylist),
    transitionsBuilder: (context, anim, _, child) {
      // The backdrop: dim + blur, quicker than the panel.
      final t = NoorTheme.of(context);
      final a = Curves.easeOut.transform((anim.value / 0.35).clamp(0.0, 1.0));
      return Stack(children: [
        Positioned.fill(
            child: Semantics(
          button: true,
          label: 'Close the song details',
          child: GestureDetector(
            onTap: () => Navigator.of(context).maybePop(),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8 * a, sigmaY: 8 * a),
              child: ColoredBox(
                  color:
                      (t.isDark ? Colors.black : t.ac).withOpacity(0.28 * a)),
            ),
          ),
        )),
        child,
      ]);
    },
  ));
}

class SongInfoSheet extends ConsumerStatefulWidget {
  const SongInfoSheet({
    super.key,
    required this.song,
    required this.animation,
    this.onAddToPlaylist,
  });

  final Song song;
  final Animation<double> animation;

  /// Closes the sheet and opens the add-to-playlist panel.
  final VoidCallback? onAddToPlaylist;

  @override
  ConsumerState<SongInfoSheet> createState() => _SongInfoSheetState();
}

class _SongInfoSheetState extends ConsumerState<SongInfoSheet>
    with SingleTickerProviderStateMixin {
  /// The record's slow turn.
  late final AnimationController _spin =
      AnimationController(vsync: this, duration: const Duration(seconds: 6))
        ..repeat();

  /// How far the panel has been pulled back up by the finger (px).
  double _pull = 0;

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).maybePop();

  /// How far the finger has pulled past the end of the details.
  double _over = 0;
  bool _closing = false;

  bool _onScroll(ScrollNotification n) {
    if (_closing) return false;
    final m = n.metrics;
    if (n is ScrollUpdateNotification && n.dragDetails != null) {
      _over = math.max(0, m.pixels - m.maxScrollExtent);
      if (_over > 70) {
        _closing = true;
        _close();
      }
    } else if (n is OverscrollNotification && n.dragDetails != null) {
      _over += n.overscroll.clamp(0, double.infinity);
      if (_over > 70) {
        _closing = true;
        _close();
      }
    } else if (n is ScrollEndNotification) {
      final v = n.dragDetails?.primaryVelocity ?? 0;
      if (v < -700 && m.pixels >= m.maxScrollExtent - 1) {
        _closing = true;
        _close();
      }
      _over = 0;
    }
    return false;
  }

  /// 0→1 over [a, b] of the opening (the animation's own 0–1).
  double _step(double a, double b, [Curve curve = Curves.easeOutCubic]) {
    final v = widget.animation.value;
    // While closing, everything leaves together (no stagger backwards).
    if (widget.animation.status == AnimationStatus.reverse) return v;
    return curve.transform(((v - a) / (b - a)).clamp(0.0, 1.0));
  }

  /// A piece of the notes, coming in at [a]: fades in and rises a little.
  Widget _enter(double a, Widget child) {
    final v = _step(a, a + 0.3);
    return Opacity(
      opacity: v,
      child: Transform.translate(offset: Offset(0, 14 * (1 - v)), child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    final song = widget.song;
    final details = song.isLocal
        ? const AsyncValue<SongDetails?>.data(null)
        : ref.watch(songDetailsProvider(song.videoId));
    final d = details.valueOrNull;
    final mq = MediaQuery.of(context);
    final maxH = mq.size.height * 0.86;

    return AnimatedBuilder(
      animation: Listenable.merge([widget.animation, _spin]),
      builder: (context, _) {
        // The panel drops in from above (and follows the finger back up).
        final drop = _step(0, 0.42, Curves.easeOutCubic);
        final dy = -(1 - drop) * maxH - _pull;
        final sleeve = _step(0.22, 0.6, Curves.easeOutBack);
        final record = _step(0.42, 0.82, Curves.easeOutCubic);

        return Align(
          alignment: Alignment.topCenter,
          child: Transform.translate(
            offset: Offset(0, dy),
            child: GestureDetector(
              onVerticalDragUpdate: (g) =>
                  setState(() => _pull = math.max(0, _pull - g.delta.dy)),
              onVerticalDragEnd: (g) {
                if (_pull > 90 || (g.primaryVelocity ?? 0) < -400) {
                  _close();
                } else {
                  setState(() => _pull = 0);
                }
              },
              child: Material(
                type: MaterialType.transparency,
                child: Container(
                  width: double.infinity,
                  constraints: BoxConstraints(maxHeight: maxH),
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: t.bg,
                    borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(36)),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withOpacity(0.25),
                          blurRadius: 30,
                          offset: const Offset(0, 12)),
                    ],
                  ),
                  child: Stack(children: [
                    // The artwork, blown up and blurred: the room's light.
                    Positioned.fill(
                      child: ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
                        child: Transform.scale(
                            scale: 1.4,
                            child: NoorArtwork(url: song.thumbnailUrl)),
                      ),
                    ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              t.bg.withOpacity(0.55),
                              t.bg.withOpacity(0.88),
                              t.bg.withOpacity(0.97),
                            ],
                            stops: const [0, 0.38, 0.7],
                          ),
                        ),
                      ),
                    ),
                    // The details scroll, so they take vertical swipes:
                    // swiping up past their end (or when they fit) closes
                    // the panel, the same as swiping up anywhere else.
                    NotificationListener<ScrollNotification>(
                      onNotification: _onScroll,
                      child: _content(
                          context, t, song, details, d, mq, sleeve, record),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _content(
    BuildContext context,
    NoorTheme t,
    Song song,
    AsyncValue<SongDetails?> details,
    SongDetails? d,
    MediaQueryData mq,
    double sleeve,
    double record,
  ) {
    // The card: sleeve and half its record on the left, the numbers on
    // the right.
    final art = math.min(124.0, (mq.size.width - 44 - 28) * 0.36);
    final stats = <(IconData, String, String)>[
      if (d?.views != null)
        (
          Icons.visibility_outlined,
          SongDetails.compactCount(d!.views!),
          'views'
        ),
      if (d?.likes != null)
        (Icons.thumb_up_outlined, SongDetails.compactCount(d!.likes!), 'likes'),
      if (d?.published != null)
        (
          Icons.calendar_today_outlined,
          SongDetails.monthYear(d!.published!),
          'released'
        ),
      if (d?.duration != null && d!.duration! > Duration.zero)
        (Icons.schedule_rounded, SongDetails.clock(d.duration!), 'length'),
    ];
    final note = TextStyle(color: t.mute, fontSize: 13, height: 1.35);

    Widget numbers() {
      if (details.isLoading) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
              minHeight: 2,
              color: t.ac,
              backgroundColor: t.ac.withOpacity(0.12)),
        );
      }
      if (song.isLocal) return Text('A song on this phone', style: note);
      if (stats.isEmpty) {
        return Text(
            d == null
                ? 'More details could not be loaded right now (no connection or the music server is busy).'
                : 'The music server gives no numbers for this one.',
            style: note);
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (icon, value, label) in stats)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              // Shown whole, never cut ("Jul 2022", not "Jul 20…"): on a
              // narrow phone or with large text the line shrinks a little
              // to fit instead.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 15, color: t.mute),
                  const SizedBox(width: 6),
                  Text(value,
                      key: ValueKey('stat-$label'),
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                          color: t.ac,
                          fontSize: 15,
                          fontWeight: FontWeight.w800)),
                  const SizedBox(width: 5),
                  Text(label,
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                          color: t.mute,
                          fontSize: 11,
                          letterSpacing: 0.3,
                          fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
        ],
      );
    }

    return ListView(
      shrinkWrap: true,
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(22, mq.padding.top + 18, 22, 0),
      children: [
        // ── The card: sleeve, half a record, the numbers ────────────────
        ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: t.bg.withOpacity(0.55),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: t.faint, width: 0.8),
              ),
              child: Row(children: [
                SizedBox(
                  width: art * 1.5,
                  height: art,
                  child: Stack(clipBehavior: Clip.none, children: [
                    // The record slides half out of the sleeve and turns.
                    Positioned(
                      left: art * 0.08 + record * art * 0.42,
                      top: 0,
                      child: Opacity(
                        opacity: record.clamp(0.0, 1.0),
                        child: RotationTransition(
                          turns: _spin,
                          child: NoorDisc(url: song.thumbnailUrl, size: art),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      top: 0,
                      child: Transform.scale(
                        scale: 0.86 + 0.14 * sleeve,
                        alignment: Alignment.centerLeft,
                        child: Opacity(
                          opacity: sleeve.clamp(0.0, 1.0),
                          child: _Sleeve(url: song.thumbnailUrl, size: art),
                        ),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(width: 12),
                Expanded(child: _enter(0.55, numbers())),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 20),

        // ── Title and who put it out ───────────────────────────────────
        _enter(
            0.45,
            Text(song.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: noorSongTitleStyle(t.ac, size: 30))),
        const SizedBox(height: 6),
        _enter(
            0.5,
            Row(children: [
              Icon(
                  song.isLocal
                      ? Icons.phone_android_rounded
                      : Icons.smart_display_outlined,
                  size: 16,
                  color: t.mute),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                    song.isLocal
                        ? '${song.artist.isEmpty ? 'Unknown artist' : song.artist} · on this phone'
                        : (d?.channel ?? song.artist),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: t.ac,
                        fontSize: 14,
                        fontWeight: FontWeight.w600)),
              ),
              if (song.isOfficial) ...[
                const SizedBox(width: 6),
                Icon(Icons.verified_rounded, size: 15, color: t.ac),
              ],
            ])),

        // ── The singers: tap one for their page ─────────────────────────
        if (d != null) ...[
          const SizedBox(height: 14),
          _enter(0.6, SongSingers(song: song, details: d, pills: true)),
        ],

        const SizedBox(height: 10),

        // ── Handle: tap, or swipe up anywhere, to close ────────────────
        // 48 px tall: big enough to hit, and named for TalkBack.
        Semantics(
            button: true,
            label: 'Close the song details',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _close,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 22, 0, 21),
                child: Center(
                  child: Container(
                    width: 46,
                    height: 5,
                    decoration: BoxDecoration(
                      color: t.soft,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            )),
      ],
    );
  }
}

/// The record's sleeve: the artwork, with a sheen and its opening edge.
class _Sleeve extends StatelessWidget {
  const _Sleeve({required this.url, required this.size});
  final String url;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.3),
                blurRadius: 18,
                offset: const Offset(4, 8)),
          ],
        ),
        child: Stack(fit: StackFit.expand, children: [
          NoorArtwork(url: url),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withOpacity(0.18),
                  Colors.transparent,
                  Colors.black.withOpacity(0.12),
                ],
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 10,
            bottom: 10,
            width: 3,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.25),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ]),
      );
}
