import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/library_provider.dart';
import '../providers/now_playing_provider.dart';
import '../providers/room_provider.dart';
import '../providers/singer_provider.dart';
import '../services/daily_message.dart' show shortTitle;
import '../services/song_details.dart';
import '../theme/noor_icons.dart';
import '../theme/noor_look.dart';
import '../widgets/noor3/noor_buttons.dart';
import '../widgets/noor3/noor_flight.dart';
import '../widgets/noor3/noor_small_sheet.dart';
import '../widgets/noor3/singer_group.dart';
import '../widgets/noor3/song_details.dart';
import 'noor_cover.dart';
import 'noor_dock.dart';
import 'noor_stage_scope.dart';

/// Where everything in the frame is, for one screen. All of it is counted
/// from the numbers of a 393 by 852 screen in design/noor-v3/SPEC.md.
class NoorFrameSize {
  NoorFrameSize(BuildContext context, this.screen)
      : top = MediaQuery.viewPaddingOf(context).top,
        dock = NoorDock.height(MediaQuery.viewPaddingOf(context).bottom),
        sheet = NoorLook.sheetHeight(screen.height) {
    final text = MediaQuery.textScalerOf(context);
    final timeMore = math.max(0.0, text.scale(15) * 1.3 - 19.5);
    // Two lines for the name; the pill of the singer beside it is 48.
    final nameMore = math.max(0.0, text.scale(20) * 1.2 * 2 - 49);
    coverTop = 105 + timeMore;
    // As large as fits between the time and the name; on a tall phone it
    // grows with it.
    final room = sheet - dock - 186 - timeMore - nameMore;
    cover = math.max(120, math.min(room, math.max(250, screen.width * .72)));
    smallCover = math.min(105, screen.width * .267);
    singer = math.min(76, screen.width * .193);
  }

  final Size screen;

  /// The status bar.
  final double top;
  final double dock;

  /// The player at 70 %.
  final double sheet;

  /// The cover with its ring, and where it starts in the player.
  late final double cover;
  late final double coverTop;

  /// The same above the queue and in the details, and the singer across from
  /// it.
  late final double smallCover;
  late final double singer;
  double get smallCoverTop => top + 72;

  double get sheetTop => screen.height - sheet;

  /// The queue leaves the small cover free; on a short phone it is a little
  /// lower than the player was.
  double get queueTop => math.max(sheetTop, smallCoverTop + smallCover + 20);
}

/// The player: 70 % of the screen at p = 1, all of it at p = 2, where the
/// cover is small and the queue covers the rest. With [details] the cover
/// goes to the corner and what is known of the song takes its place.
class NoorPlayerSheet extends ConsumerStatefulWidget {
  const NoorPlayerSheet(
      {super.key, required this.p, required this.size, required this.details});

  final Animation<double> p;
  final NoorFrameSize size;
  final bool details;

  @override
  ConsumerState<NoorPlayerSheet> createState() => _NoorPlayerSheetState();
}

class _NoorPlayerSheetState extends ConsumerState<NoorPlayerSheet>
    with SingleTickerProviderStateMixin {
  /// 1: the details are open.
  late final AnimationController _d = AnimationController(
      vsync: this, duration: NoorLook.sheet, value: widget.details ? 1 : 0);

  // What goes over into the queue with the cover, at both of its places.
  final _stack = GlobalKey();
  final _nameBig = GlobalKey(), _nameSmall = GlobalKey();
  final _timeBig = GlobalKey(), _timeSmall = GlobalKey();
  final _saidBig = GlobalKey(), _saidSmall = GlobalKey();
  final _singersBig = NoorSingerSpots(), _singersSmall = NoorSingerSpots();
  _Places? _places;

  @override
  void initState() {
    super.initState();
    widget.p.addListener(_leaves);
  }

  /// On its way between the player and the queue.
  bool _between = false;
  void _leaves() {
    final p = widget.p.value, now = p > 1 && p < 2;
    // Before the first picture of the movement, while all lies still.
    if (now && !_between) _measure();
    _between = now;
  }

  void _measure() {
    final stack = _stack.currentContext?.findRenderObject();
    if (stack is! RenderBox || !stack.hasSize) return;
    _places = _Places(
        words: noorWords(_nameBig, _nameSmall, stack),
        time: (noorPlaceOf(_timeBig, stack), noorPlaceOf(_timeSmall, stack)),
        said: (noorPlaceOf(_saidBig, stack), noorPlaceOf(_saidSmall, stack)),
        singers: (_singersBig.placesIn(stack), _singersSmall.placesIn(stack)),
        pill: noorPlaceOf(_singersBig.pill, stack));
  }

  @override
  void didUpdateWidget(NoorPlayerSheet old) {
    super.didUpdateWidget(old);
    if (old.p != widget.p) {
      old.p.removeListener(_leaves);
      widget.p.addListener(_leaves);
    }
    if (old.details == widget.details) return;
    final to = widget.details ? 1.0 : 0.0;
    MediaQuery.disableAnimationsOf(context)
        ? _d.value = to
        : _d.animateTo(to, curve: NoorLook.ease);
  }

  @override
  void dispose() {
    widget.p.removeListener(_leaves);
    _d.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p, size = widget.size;
    final now = ref.watch(nowPlayingProvider);
    final song = now.song;
    if (song == null) return const SizedBox.shrink();
    final liked = ref.watch(isSongLikedProvider(song));
    final width = size.screen.width;
    final textScale = MediaQuery.textScalerOf(context).scale(100) / 100;
    // Asked for only while the player is open and the song plays, so it is
    // never in the way of the song itself.
    final known = song.isLocal || now.loading || now.failed
        ? null
        : ref.watch(songDetailsProvider(song.videoId)).valueOrNull;
    final named = allSingersOf(song, known);
    final singers = song.isLocal
        ? named
        : ref.watch(singersWithPageProvider(named.join('\n')));
    final many = singers.length > 1;
    void details() {
      HapticFeedback.selectionClick();
      final stage = NoorStageScope.of(context);
      if (stage == null) return;
      if (stage.place != 1) stage.moveTo(1);
      stage.showDetails(true);
    }

    // Loading or failed: said where the second line of the name would be.
    final status = now.loading || now.failed ? now.line : null;

    // Another song or other singers while it moves: other places.
    if (_between) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _measure();
      });
    }
    final nameStyle = NoorLook.sheetTitle.copyWith(
        fontSize: 20,
        height: 1.2,
        letterSpacing: -.3,
        fontWeight: FontWeight.w500);
    Text title(int lines) => Text(shortTitle(song),
        key: _nameBig,
        maxLines: lines,
        overflow: TextOverflow.ellipsis,
        style: nameStyle);
    final said = status == null
        ? null
        : Semantics(
            liveRegion: true,
            child: Text(status,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NoorLook.small.copyWith(fontSize: 13)));

    final cover = NoorCover(size: size.cover, p: p, details: widget.details);
    final heart = [
      if (liked) ...[
        const SizedBox(width: 8),
        Semantics(
          label: 'Liked',
          child: const NoorIcon(NoorGlyph.heart,
              size: 16, filled: true, color: NoorLook.ink),
        ),
      ],
    ];
    // Whoever sings stands across from the name, one or many.
    final bigName = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(children: [
        Expanded(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(child: title(said == null ? 2 : 1)),
                  ...heart
                ]),
                if (said != null) KeyedSubtree(key: _saidBig, child: said),
              ]),
        ),
        if (singers.isNotEmpty) ...[
          const SizedBox(width: 14),
          NoorSingerGroup(singers,
              most: width * (many ? .54 : .42),
              // Too narrow for two names: the photos alone.
              photosOnly: width / textScale < 260,
              spots: _singersBig,
              onTap: details),
        ],
      ]),
    );
    // The time stands over the name, as in the player: so they do not cross
    // on their way.
    final smallName = Column(mainAxisSize: MainAxisSize.min, children: [
      if (said == null) ...[
        // A small phone with large text: smaller, but all of it.
        FittedBox(
            fit: BoxFit.scaleDown, child: _Time(key: _timeSmall, small: true)),
        const SizedBox(height: 6),
      ],
      Text(shortTitle(song),
          key: _nameSmall,
          // Beside a small cover large text has room for one line.
          maxLines: size.smallCover < 66 * textScale ? 1 : 2,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: NoorLook.row
              .copyWith(fontSize: 17, height: 1.25, letterSpacing: -.25)),
      if (said != null) ...[
        const SizedBox(height: 6),
        KeyedSubtree(key: _saidSmall, child: said),
      ],
    ]);
    final header = _Header(details: widget.details);
    final time = Center(child: _Time(key: _timeBig));
    final small = size.smallCover;

    return NoorPull(
      least: 0,
      most: 2,
      child: AnimatedBuilder(
        animation: Listenable.merge([p, _d]),
        builder: (context, _) {
          final t = math.max(0.0, p.value - 1);
          final d = _d.value;
          // From the player (or its details) to the queue.
          double at(double a, double b) => lerpDouble(a, b, t)!;
          double open(double a, double b) => lerpDouble(a, b, d)!;
          final early = 1 - math.min(1.0, 2 * t).toDouble();
          final late_ = math.max(0.0, 2 * t - 1);
          final big = early * (1 - math.min(1.0, 2 * d));
          final told = early * math.max(0.0, 2 * d - 1);
          // On the way the name, the time and the singers go from the one
          // place to the other. Both places stay laid out, to know where.
          final places = t > 0 && t < 1 ? _places : null;
          return DecoratedBox(
            decoration: BoxDecoration(
              color: NoorLook.page,
              borderRadius: BorderRadius.vertical(
                  top: Radius.circular(NoorLook.sheetCorner.x * (1 - t))),
            ),
            child: Stack(key: _stack, children: [
              Positioned(
                top: 9,
                left: 0,
                right: 0,
                child: Opacity(
                    opacity: 1 - t, child: const Center(child: NoorHandle())),
              ),
              Positioned(
                  left: 20,
                  right: 20,
                  top: at(22, size.top + 14),
                  child: header),
              Positioned(
                  left: 0,
                  right: 0,
                  top: 80,
                  child: Offstage(
                      offstage: early == 0 || places?.time.$2 != null,
                      child: Opacity(opacity: early, child: time))),
              Positioned(
                  left: 20,
                  right: 20,
                  top: size.coverTop + size.cover + 8,
                  child: Offstage(
                      offstage: big == 0 || places != null,
                      child: Opacity(opacity: big, child: bigName))),
              if (told > 0) ...[
                Positioned(
                  left: 20,
                  right: 20,
                  top: size.coverTop,
                  bottom: size.screen.height - size.sheet + size.dock + 12,
                  child: NoorSongDetails(song, corner: small, open: told),
                ),
              ],
              Positioned(
                left: at(open((width - size.cover) / 2, 20), 20),
                top: at(size.coverTop, size.smallCoverTop),
                child: Transform.scale(
                  alignment: Alignment.topLeft,
                  scale: at(open(1, small / size.cover), small / size.cover),
                  child: cover,
                ),
              ),
              Positioned(
                left: 20 + small + 10,
                right: 20,
                top: size.smallCoverTop,
                height: small,
                child: Offstage(
                    offstage: late_ == 0 || places != null,
                    child: Opacity(
                      opacity: late_,
                      child: Row(children: [
                        Expanded(child: smallName),
                        const SizedBox(width: 10),
                        if (singers.isNotEmpty)
                          NoorSingerStack(singers,
                              height: many ? small : size.singer,
                              spots: _singersSmall,
                              onTap: details)
                        else
                          SizedBox(width: size.singer),
                      ]),
                    )),
              ),
              if (places != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: _Flight(
                      places: places,
                      at: t,
                      // Out of the details nothing but the time is there yet.
                      seen: math.max(1 - math.min(1.0, 2 * d), late_),
                      aside: width * .21,
                      style: nameStyle,
                      first: singers.firstOrNull ?? '',
                      said: said,
                      time: const _Time(),
                    ),
                  ),
                ),
            ]),
          );
        },
      ),
    );
  }
}

/// Where everything is that goes from the player to the queue: first there,
/// then here.
class _Places {
  const _Places(
      {required this.words,
      required this.time,
      required this.said,
      required this.singers,
      required this.pill});
  final List<NoorWord> words;
  final (Rect?, Rect?) time, said;
  final (Map<String, Rect>, Map<String, Rect>) singers;
  final Rect? pill;
}

/// The name, the time and the singers between the player and the queue.
class _Flight extends StatelessWidget {
  const _Flight(
      {required this.places,
      required this.at,
      required this.seen,
      required this.aside,
      required this.style,
      required this.first,
      required this.said,
      required this.time});
  final _Places places;
  final double at, seen, aside;
  final TextStyle style;
  final String first;
  final Widget? said;
  final Widget time;

  @override
  Widget build(BuildContext context) {
    final limit = MediaQuery.sizeOf(context).width - 20;
    final (big, small) = places.singers;
    // The whole name goes the same way around the cover.
    var right = 0.0;
    for (final w in places.words) {
      right = math.max(right, lerpDouble(w.from.right, w.to.right, at)!);
    }
    // Up to the photos, which go along on the right.
    double left(Iterable<Rect> all) =>
        all.fold(limit + 10, (least, r) => math.min(least, r.left));
    final free = lerpDouble(
            left([...big.values, if (places.pill != null) places.pill!]),
            left(small.values),
            at)! -
        8;
    // One thing with the same words here and there.
    Widget moves((Rect?, Rect?) way, Widget child, {double by = 0}) {
      final (from, to) = way;
      if (from == null || to == null) return const SizedBox.shrink();
      final now = Rect.lerp(from, to, at)!;
      return Positioned.fromRect(
        rect: now.translate(noorAside(at, by, now.right, limit), 0),
        child: FittedBox(child: child),
      );
    }

    return Stack(children: [
      Positioned.fill(
        child: Opacity(
          opacity: seen,
          child: Stack(children: [
            Positioned.fill(
              child: NoorSingerFlight(
                  from: big,
                  to: small,
                  pill: places.pill == null ? null : (first, places.pill!),
                  at: at),
            ),
            Positioned.fill(
              child: CustomPaint(
                painter: NoorWordFlight(
                    words: places.words,
                    at: at,
                    aside: noorAside(at, aside, right, free),
                    style: style,
                    scaler: MediaQuery.textScalerOf(context)),
              ),
            ),
            if (said case final said?) moves(places.said, said),
          ]),
        ),
      ),
      moves(places.time, time, by: aside),
    ]);
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.details});

  /// The details of the song are open: the arrow leaves them, as on a page.
  final bool details;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(roomProvider);
    final room = state.room;
    final together = state.inRoom && room != null && room.members.length > 1;
    final silent = ref.watch(roomSilentProvider);
    return Row(children: [
      if (details)
        NoorCircleButton(
            icon: NoorGlyph.back,
            label: 'Close the details',
            onTap: () => NoorStageScope.of(context)?.showDetails(false))
      else
        NoorCircleButton(
            icon: NoorGlyph.together,
            iconSize: 19,
            label: 'Listen together',
            filled: together,
            onTap: () => NoorStageScope.of(context)?.open(NoorPage.room)),
      Expanded(
        child: Text(
            details
                ? 'Song details'
                : !together
                    ? 'Now playing'
                    : state.isStar
                        ? 'You lead the room'
                        : silent
                            ? "${room.starName} isn't answering"
                            : '${room.starName} leads',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NoorLook.body),
      ),
      const NoorPlayButton(),
    ]);
  }
}

/// "02:46 | 04:28".
class _Time extends ConsumerWidget {
  const _Time({super.key, this.small = false});

  /// Beside the small cover.
  final bool small;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = ref.watch(songPlaceProvider);
    final known = place.duration > Duration.zero;
    final held = ref.watch(draggedPlaceProvider);
    return RepaintBoundary(
      child: Text.rich(
        TextSpan(
            text:
                noorTime(held == null ? place.position : place.duration * held),
            style: NoorLook.row.copyWith(
                fontSize: small ? 13.5 : null, fontFeatures: NoorLook.digits),
            children: [
              if (known)
                TextSpan(
                    text: '  |  ${noorTime(place.duration)}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w400, color: NoorLook.soft)),
            ]),
        maxLines: 1,
      ),
    );
  }
}
