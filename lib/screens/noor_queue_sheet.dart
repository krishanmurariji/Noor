import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import '../providers/now_playing_provider.dart';
import '../theme/noor_look.dart';
import '../theme/noor_shapes.dart';
import '../widgets/noor3/noor_heading.dart';
import '../widgets/noor3/noor_picture.dart';
import '../widgets/noor3/noor_small_sheet.dart';
import '../widgets/noor3/noor_tap.dart';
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
    final count = songs.length == 1 ? '1 song' : '${songs.length} songs';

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
                    child: Text(repeats ? '$title repeats' : count,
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
              ? Padding(
                  padding: EdgeInsets.fromLTRB(40, 0, 40, bottom),
                  child: Center(
                    child: Text('Swipe any song left to add it here.',
                        textAlign: TextAlign.center,
                        style: NoorLook.body.copyWith(color: NoorLook.soft)),
                  ),
                )
              : Opacity(
                  // Nothing here plays while one song repeats.
                  opacity: repeats ? .5 : 1,
                  child: ListView.builder(
                    padding: EdgeInsets.only(bottom: bottom + 16),
                    itemCount: songs.length,
                    itemBuilder: (_, i) => _Row(songs[i]),
                  ),
                ),
        ),
      ]),
    );
  }
}

class _Row extends ConsumerWidget {
  const _Row(this.song);
  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) => NoorTap(
        radius: 18,
        onTap: () {
          HapticFeedback.lightImpact();
          ref.read(playingActionsProvider).playFromQueue(song);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(children: [
            NoorPicture(
                shape: NoorShape.wave, size: 46, url: song.thumbnailUrl),
            const SizedBox(width: 14),
            Expanded(
              child: Container(
                constraints: const BoxConstraints(minHeight: NoorLook.songRow),
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: NoorLook.line))),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NoorLook.row),
                    Text(song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NoorLook.small),
                  ],
                ),
              ),
            ),
          ]),
        ),
      );
}
