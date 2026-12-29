import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/now_playing_provider.dart';
import '../providers/room_provider.dart';
import '../providers/song_actions_provider.dart';
import '../theme/noor_look.dart';
import '../widgets/noor3/noor_heading.dart';
import '../widgets/noor3/noor_small_sheet.dart';
import '../widgets/noor3/playlist_sheets.dart';
import '../widgets/noor3/song_row.dart';
import 'noor_stage_scope.dart';

/// What plays after the song. It starts with the next one: the song that
/// plays is right above it, in the player.
class NoorQueueSheet extends ConsumerWidget {
  const NoorQueueSheet({super.key, required this.bottom});

  /// What the dock covers of it.
  final double bottom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(playModeProvider);
    final repeats = mode == NoorPlayMode.repeatSong;
    final songs = ref.watch(upcomingProvider);
    final title = ref.watch(nowPlayingProvider.select((n) => n.song?.title));
    // Whoever leads the room decides the order.
    final guest = ref.watch(roomProvider.select((r) => r.isListener));

    return Material(
      color: NoorLook.raised,
      borderRadius: const BorderRadius.vertical(top: NoorLook.sheetCorner),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        NoorPull(
          least: 1,
          most: 2,
          child: Column(children: [
            const SizedBox(height: 9),
            const NoorHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 17, 20, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  NoorHeading(
                      switch (mode) {
                        NoorPlayMode.inOrder => '**Queue**',
                        NoorPlayMode.shuffle => '**Queue** shuffled',
                        NoorPlayMode.repeatSong => '**Queue** on hold',
                      },
                      style: NoorLook.sheetTitle.copyWith(
                          fontSize: 28, height: 32 / 28, letterSpacing: -.5)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                        repeats ? '$title repeats' : songCount(songs.length),
                        textAlign: TextAlign.end,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NoorLook.small.copyWith(fontSize: 13)),
                  ),
                ],
              ),
            ),
          ]),
        ),
        Expanded(
          child: songs.isEmpty
              ? NoorPull(
                  least: 1,
                  most: 2,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(40, 0, 40, bottom),
                    child: Center(
                      child: Text('Swipe any song left to add it here.',
                          textAlign: TextAlign.center,
                          style: NoorLook.body.copyWith(color: NoorLook.soft)),
                    ),
                  ),
                )
              : Opacity(
                  // Nothing here plays while one song repeats.
                  opacity: repeats ? .5 : 1,
                  child: _PullsAtTop(
                      child: CustomScrollView(
                          physics: const AlwaysScrollableScrollPhysics(
                              parent: ClampingScrollPhysics()),
                          slivers: [
                        NoorSongSliver(
                          songs: songs,
                          list: NoorSongList.queue,
                          ground: NoorLook.raised,
                          lifted: NoorLook.bar,
                          onTap: (song) {
                            HapticFeedback.lightImpact();
                            ref
                                .read(playingActionsProvider)
                                .playFromQueue(song);
                          },
                          onMove:
                              guest ? null : ref.read(songActionsProvider).move,
                        ),
                        SliverToBoxAdapter(
                            child: SizedBox(height: bottom + 16)),
                      ])),
                ),
        ),
      ]),
    );
  }
}

/// A list that stands at its top and is pulled down further takes the whole
/// queue with it, so it need not be caught by its head.
class _PullsAtTop extends StatefulWidget {
  const _PullsAtTop({required this.child});
  final Widget child;

  @override
  State<_PullsAtTop> createState() => _PullsAtTopState();
}

class _PullsAtTopState extends State<_PullsAtTop> {
  /// How far the queue follows the finger, in px. Null: the list scrolls.
  double? _pulled;

  bool _heard(ScrollNotification n) {
    final stage = NoorStageScope.of(context);
    if (stage == null || n.metrics.axis != Axis.vertical) return false;
    if (n is OverscrollNotification) {
      final by = n.dragDetails?.delta.dy;
      if (by == null || (_pulled == null && n.overscroll >= 0)) return false;
      if (_pulled == null) stage.pullStart(1, 2);
      _follow(stage, by);
    } else if (n is ScrollUpdateNotification && _pulled != null) {
      // The finger goes up again: the queue goes up with it.
      if (n.dragDetails?.delta.dy case final by?) _follow(stage, by);
    } else if (n is ScrollEndNotification) {
      final dy = _pulled;
      _pulled = null;
      if (dy == null) return false;
      stage.pullEnd(dy, fast: (n.dragDetails?.primaryVelocity ?? 0) > 300);
    }
    return false;
  }

  void _follow(NoorStageControl stage, double by) {
    final to = (_pulled ?? 0) + by;
    stage.pull(_pulled = to < 0 ? 0 : to);
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _heard,
        // The list does not stretch: it is the queue that moves.
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
          child: widget.child,
        ),
      );
}
