import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/library_provider.dart';
import '../providers/now_playing_provider.dart';
import '../providers/room_provider.dart';
import '../providers/singer_provider.dart';
import '../services/ytmusic_service.dart';
import '../theme/noor_icons.dart';
import '../theme/noor_look.dart';
import '../theme/noor_shapes.dart';
import '../widgets/noor3/noor_buttons.dart';
import '../widgets/noor3/noor_picture.dart';
import '../widgets/noor3/noor_small_sheet.dart';
import '../widgets/noor3/noor_tap.dart';
import '../widgets/noor3/song_details.dart';
import 'noor_cover.dart';
import 'noor_dock.dart';
import 'noor_singers.dart' show openSingerPage;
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
    final room = sheet - dock - 178 - timeMore - nameMore;
    cover = math.max(120, math.min(room, math.max(250, screen.width * .72)));
    smallCover = math.min(105, screen.width * .267);
    singer = math.min(76, screen.width * .193);
    detailsTop = coverTop + math.max(48, text.scale(20) * 1.2) + 6;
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

  /// Where the small cover stands while the details are open.
  late final double detailsTop;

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

  @override
  void didUpdateWidget(NoorPlayerSheet old) {
    super.didUpdateWidget(old);
    if (old.details == widget.details) return;
    final to = widget.details ? 1.0 : 0.0;
    MediaQuery.disableAnimationsOf(context)
        ? _d.value = to
        : _d.animateTo(to, curve: NoorLook.ease);
  }

  @override
  void dispose() {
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
    final singer = firstSingerOf(song);
    // Loading or failed: said where the second line of the name would be.
    final status = now.loading || now.failed ? now.line : null;

    Text title(int lines, [TextAlign align = TextAlign.start]) =>
        Text(song.title,
            maxLines: lines,
            textAlign: align,
            overflow: TextOverflow.ellipsis,
            style: NoorLook.sheetTitle.copyWith(
                fontSize: 20,
                height: 1.2,
                letterSpacing: -.3,
                fontWeight: FontWeight.w500));
    final said = status == null
        ? null
        : Semantics(
            liveRegion: true,
            child: Text(status,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NoorLook.small.copyWith(fontSize: 13)));

    final cover = NoorCover(size: size.cover, p: p, details: widget.details);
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
                  if (liked) ...[
                    const SizedBox(width: 8),
                    Semantics(
                      label: 'Liked',
                      child: const NoorIcon(NoorGlyph.heart,
                          size: 16, filled: true, color: NoorLook.ink),
                    ),
                  ],
                ]),
                if (said != null) said,
              ]),
        ),
        if (singer != null) ...[
          const SizedBox(width: 14),
          // Too narrow for two names: the photo alone.
          if (width / textScale < 260)
            _SingerCircle(singer, size: 48)
          else
            ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width * .42),
                child: _SingerPill(singer)),
        ],
      ]),
    );
    final detailsName = Row(children: [
      const SizedBox(width: 48), // as wide as the ×, so the name is centred
      Expanded(child: Center(child: title(1, TextAlign.center))),
      NoorCircleButton(
          icon: NoorGlyph.close,
          iconSize: 16,
          size: 40,
          label: 'Close the details',
          onTap: () => NoorStageScope.of(context)?.showDetails(false)),
    ]);
    final smallName = Column(mainAxisSize: MainAxisSize.min, children: [
      Text(song.title,
          // Beside a small cover large text has room for one line.
          maxLines: size.smallCover < 66 * textScale ? 1 : 2,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: NoorLook.row
              .copyWith(fontSize: 17, height: 1.25, letterSpacing: -.2)),
      const SizedBox(height: 6),
      if (said != null)
        said
      else
        // A small phone with large text: smaller, but all of it.
        const FittedBox(fit: BoxFit.scaleDown, child: _Time(small: true)),
    ]);
    const header = _Header();
    const time = Center(child: _Time());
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
          return DecoratedBox(
            decoration: BoxDecoration(
              color: NoorLook.page,
              borderRadius: BorderRadius.vertical(
                  top: Radius.circular(NoorLook.sheetCorner.x * (1 - t))),
            ),
            child: Stack(children: [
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
              if (early > 0)
                Positioned(
                    left: 0,
                    right: 0,
                    top: 80,
                    child: Opacity(opacity: early, child: time)),
              if (big > 0)
                Positioned(
                    left: 20,
                    right: 20,
                    top: size.coverTop + size.cover + 8,
                    child: Opacity(opacity: big, child: bigName)),
              if (told > 0) ...[
                Positioned(
                    left: 20,
                    right: 16,
                    top: size.coverTop,
                    child: Opacity(opacity: told, child: detailsName)),
                Positioned(
                  left: 0,
                  right: 0,
                  top: size.detailsTop,
                  bottom: size.screen.height - size.sheet + size.dock,
                  child: Opacity(
                    opacity: told,
                    child: NoorSongDetails(song, corner: small),
                  ),
                ),
              ],
              Positioned(
                left: at(open((width - size.cover) / 2, 20), 20),
                top: at(
                    open(size.coverTop, size.detailsTop), size.smallCoverTop),
                child: Transform.scale(
                  alignment: Alignment.topLeft,
                  scale: at(open(1, small / size.cover), small / size.cover),
                  child: cover,
                ),
              ),
              if (late_ > 0)
                Positioned(
                  left: 20 + small + 10,
                  right: 20,
                  top: size.smallCoverTop,
                  height: small,
                  child: Opacity(
                    opacity: late_,
                    child: Row(children: [
                      Expanded(child: smallName),
                      const SizedBox(width: 10),
                      if (singer != null)
                        _SingerCircle(singer, size: size.singer)
                      else
                        SizedBox(width: size.singer),
                    ]),
                  ),
                ),
            ]),
          );
        },
      ),
    );
  }
}

void _openSinger(BuildContext context, WidgetRef ref, String name) =>
    openSingerPage(context,
        artist: ref.read(songSingerProvider(name)), name: name);

/// The singer in the player: their photo and their name.
class _SingerPill extends ConsumerWidget {
  const _SingerPill(this.name);
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photo = ref.watch(songSingerProvider(name))?.photoUrl ?? '';
    return NoorTap(
      onTap: () => _openSinger(context, ref, name),
      label: 'Open $name',
      radius: 22,
      around: const EdgeInsets.symmetric(vertical: 2),
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.fromLTRB(5, 4, 14, 4),
        decoration: BoxDecoration(
            color: NoorLook.raised,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: NoorLook.line)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          NoorPicture(
              shape: NoorShape.round,
              size: 34,
              fill: NoorLook.panel,
              icon: NoorGlyph.person,
              url: photo.isEmpty ? '' : sizedImage(photo, 120)),
          const SizedBox(width: 9),
          Flexible(
            child: Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NoorLook.row.copyWith(fontSize: 13.5)),
          ),
        ]),
      ),
    );
  }
}

/// The singer above the queue: only the photo.
class _SingerCircle extends ConsumerWidget {
  const _SingerCircle(this.name, {required this.size});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photo = ref.watch(songSingerProvider(name))?.photoUrl ?? '';
    return NoorTap(
      onTap: () => _openSinger(context, ref, name),
      label: 'Open $name',
      radius: size / 2,
      child: NoorPicture(
          shape: NoorShape.round,
          size: size,
          icon: NoorGlyph.person,
          url: photo.isEmpty ? '' : sizedImage(photo, 240)),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(roomProvider);
    final room = state.room;
    final together = state.inRoom && room != null && room.members.length > 1;
    return Row(children: [
      NoorCircleButton(
          icon: NoorGlyph.together,
          iconSize: 19,
          label: 'Listen together',
          filled: together,
          onTap: () => NoorStageScope.of(context)?.open(NoorPage.room)),
      Expanded(
        child: Text(
            !together
                ? 'Now playing'
                : state.isStar
                    ? 'You lead the room'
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
  const _Time({this.small = false});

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
