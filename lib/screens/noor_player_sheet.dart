import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/library_provider.dart';
import '../providers/now_playing_provider.dart';
import '../providers/room_provider.dart';
import '../theme/noor_icons.dart';
import '../theme/noor_look.dart';
import '../theme/noor_shapes.dart';
import '../widgets/noor3/noor_buttons.dart';
import '../widgets/noor3/noor_picture.dart';
import '../widgets/noor3/noor_small_sheet.dart';
import '../widgets/room_capsule.dart';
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
    final nameMore = math.max(
        0.0, text.scale(25) * 1.24 + text.scale(14) * 1.3 - (31 + 18.2));
    coverTop = 105 + timeMore;
    // As large as fits between the time and the name; on a tall phone it
    // grows with it.
    final room = sheet - dock - 178 - timeMore - nameMore;
    cover = math.max(120, math.min(room, math.max(250, screen.width * .72)));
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

  /// The same when the player fills the screen.
  static const smallCover = 105.0;
  double get smallCoverTop => top + 72;

  double get sheetTop => screen.height - sheet;

  /// The queue leaves the small cover free; on a short phone it is a little
  /// lower than the player was.
  double get queueTop => math.max(sheetTop, smallCoverTop + smallCover + 20);
}

/// The player: 70 % of the screen at p = 1, all of it at p = 2, where the
/// cover is small and the queue covers the rest.
class NoorPlayerSheet extends ConsumerWidget {
  const NoorPlayerSheet(
      {super.key, required this.p, required this.size, required this.onBack});

  final Animation<double> p;
  final NoorFrameSize size;

  /// The arrow: from the queue to the player, from there to the page.
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowPlayingProvider);
    final song = now.song;
    if (song == null) return const SizedBox.shrink();
    final liked = ref.watch(isSongLikedProvider(song));
    final width = size.screen.width;

    final cover = _Cover(now: now, size: size.cover);
    final bigName = Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Flexible(
          child: Text(song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NoorLook.sheetTitle.copyWith(
                  height: 31 / 25,
                  letterSpacing: -.3,
                  fontWeight: FontWeight.w400)),
        ),
        if (liked) ...[
          const SizedBox(width: 9),
          Semantics(
            label: 'Liked',
            child: const NoorIcon(NoorGlyph.heart,
                size: 17, filled: true, color: NoorLook.ink),
          ),
        ],
      ]),
      Text(now.line,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NoorLook.small.copyWith(fontSize: 14)),
    ]);
    final smallName =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(song.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NoorLook.section
              .copyWith(height: 27 / 22, fontWeight: NoorLook.strong)),
      const SizedBox(height: 2),
      Text(now.line,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NoorLook.small.copyWith(fontSize: 13.5)),
      const SizedBox(height: 8),
      // A small phone with large text: smaller, but all of it.
      const FittedBox(fit: BoxFit.scaleDown, child: _Time(small: true)),
    ]);
    final header = _Header(onBack: onBack);
    const time = Center(child: _Time());

    return NoorPull(
      least: 0,
      most: 2,
      child: AnimatedBuilder(
        animation: p,
        builder: (context, _) {
          final t = math.max(0.0, p.value - 1);
          double at(double a, double b) => lerpDouble(a, b, t)!;
          final early = 1 - math.min(1.0, 2 * t).toDouble();
          final late_ = math.max(0.0, 2 * t - 1);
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
              if (early > 0) ...[
                Positioned(
                    left: 0,
                    right: 0,
                    top: 80,
                    child: Opacity(opacity: early, child: time)),
                Positioned(
                    left: 24,
                    right: 24,
                    top: size.coverTop + size.cover + 6,
                    child: Opacity(opacity: early, child: bigName)),
              ],
              Positioned(
                left: at((width - size.cover) / 2, 22),
                top: at(size.coverTop, size.smallCoverTop),
                child: Transform.scale(
                  alignment: Alignment.topLeft,
                  scale: at(1, NoorFrameSize.smallCover / size.cover),
                  child: cover,
                ),
              ),
              if (late_ > 0)
                Positioned(
                    left: 22 + NoorFrameSize.smallCover + 17,
                    right: 20,
                    top: size.smallCoverTop - 2,
                    child: Opacity(opacity: late_, child: smallName)),
            ]),
          );
        },
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.onBack});
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(roomProvider);
    final room = state.room;
    final together = state.inRoom && room != null && room.members.length > 1;
    return Row(children: [
      NoorCircleButton(icon: NoorGlyph.back, label: 'Back', onTap: onBack),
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
      NoorCircleButton(
          icon: NoorGlyph.together,
          iconSize: 19,
          label: 'Listen together',
          filled: together,
          // Today's room button does everything (code, join, who is there)
          // until the page "Listen together" exists.
          onTap: () => NoorStageScope.of(context)?.showSheet(
              '**Listen** together',
              (_) => const Padding(
                    padding: EdgeInsets.fromLTRB(20, 10, 20, 12),
                    child: Center(child: RoomPill()),
                  ))),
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
    return RepaintBoundary(
      child: Text.rich(
        TextSpan(
            text: noorTime(place.position),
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

class _Cover extends StatelessWidget {
  const _Cover({required this.now, required this.size});
  final NowPlaying now;
  final double size;

  @override
  Widget build(BuildContext context) {
    final wave = now.playing ? kNoorWave : 0.0;
    return Semantics(
      container: true,
      image: true,
      label: 'Cover of ${now.song!.title}',
      child: SizedBox.square(
        dimension: size,
        child: Stack(alignment: Alignment.center, children: [
          Positioned.fill(child: _Ring(wave: wave)),
          NoorPicture(
              shape: NoorShape.wave,
              wave: wave,
              size: size - 40,
              iconSize: 40,
              url: now.song!.thumbnailUrl),
        ]),
      ),
    );
  }
}

class _Ring extends ConsumerWidget {
  const _Ring({required this.wave});
  final double wave;

  @override
  Widget build(BuildContext context, WidgetRef ref) => RepaintBoundary(
        child: CustomPaint(
          painter: NoorRingPainter(
            shape: NoorShape.wave,
            line: NoorLook.line,
            ink: NoorLook.ink,
            wave: wave,
            inset: 2,
            played: ref.watch(songPlaceProvider).fraction,
          ),
        ),
      );
}
