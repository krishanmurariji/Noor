import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/song.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../providers/queue_rules.dart';
import '../providers/room_provider.dart';
import '../services/rooms/room.dart';
import '../theme/noor_palette.dart';
import '../theme/noor_song_card.dart';
import '../widgets/room_sheet.dart' show RoomMembersRow, RoomNamePill;
import '../widgets/song_row.dart';

/// Up next, rising from the bottom of the player, headed "Queue". It lists
/// what plays: the songs added with "Add to queue" right after the playing
/// song, in the list it belongs to (the album or singer being played, its
/// playlist, else My Favorites, else My History; just the song itself when
/// nothing has been played before). Hold a song and drag it to change the
/// order.
///
/// In a room with others (or opened from the room pill) the same sheet is
/// the room: the room's name pill (rename, leave; swipe right for Sync,
/// Share and asking to be the star), everyone as circles, then Now playing
/// and Up next. The star's Up next is their queue, to drag about as ever;
/// a listener sees the star's and taps a song to ask for it.
class UpNextScreen extends ConsumerWidget {
  const UpNextScreen({super.key, this.room = false});

  /// Opened from the room pill: the room shows even with nobody else in it
  /// (to rename it or get a new code).
  final bool room;

  /// A song was dragged from [from] to [to] (ReorderableListView's indexes):
  /// rearranges the list it belongs to (the playlist, My Favorites or My
  /// History) and tells the player the new order.
  Future<void> _move(
      WidgetRef ref, Song current, List<Song> list, int from, int to) async {
    if (to > from) to -= 1;
    if (from == to || from < 0 || from >= list.length) return;
    HapticFeedback.selectionClick();
    final id = list[from].videoId;
    final source = contextSourceFor(current,
        playlists: ref.read(playlistProvider),
        liked: ref.read(likedSongsProvider),
        onDevice: ref.read(myMusicProvider),
        album: ref.read(playingListProvider),
        queued: ref.read(userQueueProvider));
    switch (source.kind) {
      case 'queue':
        ref.read(userQueueProvider.notifier).state =
            ref.read(userQueueProvider)!.moved(id, to);
      case 'music':
        break; // the phone's own order stays; only what plays next moves
      case 'list':
        final album = ref.read(playingListProvider)!;
        ref.read(playingListProvider.notifier).state = PlayingList(
            id: album.id,
            title: album.title,
            songs: moveSongInList(list, id, to));
      case 'playlist':
        await ref
            .read(playlistProvider.notifier)
            .moveSong(source.playlistId!, id, to);
      case 'liked':
        await ref.read(likedProvider.notifier).move(id, to);
      default:
        await ref.read(historyProvider.notifier).move(id, to);
    }
    await ref
        .read(playerProvider.notifier)
        .setQueueOrder(moveSongInList(list, id, to));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NoorTheme.of(context);
    final ps = ref.watch(playerProvider);
    final song = ps.displaySong;
    final h = MediaQuery.of(context).size.height;

    // Whatever list it is (album, playlist, favorites, history, or with
    // songs added to it), this is the queue.
    const title = 'Queue';
    final list = song == null ? const [] : ref.watch(playQueueProvider)(song);
    final rs = ref.watch(roomProvider);
    final rm = rs.room;
    final inRoom = rs.inRoom && rm != null && (room || rm.members.length > 1);

    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          // Tap above the sheet to close it.
          Positioned.fill(
            child: Semantics(
              button: true,
              label: 'Close the queue',
              child: GestureDetector(onTap: () => Navigator.pop(context)),
            ),
          ),
          AnimatedPadding(
            duration: const Duration(milliseconds: 180),
            // Rides up with the keyboard (when a new playlist is named).
            padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: GestureDetector(
                onVerticalDragEnd: (d) {
                  if ((d.primaryVelocity ?? 0) > 300) Navigator.pop(context);
                },
                child: Container(
                  // Never taller than the space left above the keyboard.
                  height: min(
                      h * (inRoom ? 0.85 : 0.65),
                      MediaQuery.sizeOf(context).height -
                          MediaQuery.viewInsetsOf(context).bottom -
                          MediaQuery.paddingOf(context).top -
                          24),
                  decoration: BoxDecoration(
                    color: t.bg,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(32)),
                    border: Border.all(color: t.ac, width: 0.8),
                    boxShadow: [
                      BoxShadow(
                          color: t.ac.withOpacity(0.12),
                          blurRadius: 24,
                          offset: const Offset(0, -6)),
                    ],
                  ),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      children: [
                        // The handle: tap to close. Its touch area is
                        // 48 px tall and wide, and TalkBack names it.
                        Semantics(
                          button: true,
                          label: 'Close the queue',
                          excludeSemantics: true,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => Navigator.pop(context),
                            child: SizedBox(
                              width: 96,
                              height: 48,
                              child: Center(
                                child: Container(
                                  height: 4,
                                  width: 40,
                                  margin: const EdgeInsets.only(top: 4),
                                  decoration: BoxDecoration(
                                      color: t.soft,
                                      borderRadius: BorderRadius.circular(4)),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (inRoom)
                          Expanded(
                              child: _RoomQueue(
                                  room: rm,
                                  state: rs,
                                  song: song,
                                  list: list.cast(),
                                  move: (from, to) =>
                                      _move(ref, song!, list.cast(), from, to)))
                        else ...[
                          NoorLinedLabel(title),
                          const SizedBox(height: 8),
                          Expanded(
                            child: list.isEmpty
                                ? Center(
                                    child: Text('No song available',
                                        style: TextStyle(
                                            color: t.ac,
                                            fontWeight: FontWeight.w600)))
                                // Hold a song and drag it: the list it
                                // comes from is rearranged, and what plays
                                // next follows.
                                : ReorderableListView.builder(
                                    padding:
                                        const EdgeInsets.fromLTRB(0, 4, 0, 30),
                                    physics: const BouncingScrollPhysics(),
                                    itemCount: list.length,
                                    proxyDecorator: (child, _, anim) =>
                                        AnimatedBuilder(
                                      animation: anim,
                                      builder: (_, c) => Transform.scale(
                                        scale: 1 +
                                            0.04 *
                                                Curves.easeOut
                                                    .transform(anim.value),
                                        child: Material(
                                          color: Colors.transparent,
                                          elevation: 6 * anim.value,
                                          shadowColor: t.ac.withOpacity(0.35),
                                          borderRadius: BorderRadius.circular(
                                              kNoorCardRadius),
                                          child: c,
                                        ),
                                      ),
                                      child: child,
                                    ),
                                    onReorder: (from, to) => _move(
                                        ref, song!, list.cast(), from, to),
                                    itemBuilder: (_, i) {
                                      final s = list[i];
                                      final isCurrent =
                                          song?.videoId == s.videoId;
                                      void play() {
                                        HapticFeedback.lightImpact();
                                        if (isCurrent) {
                                          ref
                                              .read(playerProvider.notifier)
                                              .togglePlay();
                                        } else {
                                          ref
                                              .read(playerProvider.notifier)
                                              .playSong(s, queue: list.cast());
                                        }
                                      }

                                      return NoorSongRow(
                                        key: ValueKey('upnext_${s.videoId}'),
                                        song: s,
                                        // Hold to move; swipe left for the
                                        // song's actions.
                                        holdForActions: false,
                                        current: isCurrent,
                                        playing: isCurrent &&
                                            ps.status ==
                                                NebulaPlayerStatus.playing,
                                        loading: isCurrent &&
                                            ps.status ==
                                                NebulaPlayerStatus.loading,
                                        onPlayPause: play,
                                        onTap: play,
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The sheet in a room: the name pill and everyone, then Now playing and
/// Up next.
class _RoomQueue extends ConsumerWidget {
  const _RoomQueue(
      {required this.room,
      required this.state,
      required this.song,
      required this.list,
      required this.move});
  final RoomSnapshot room;
  final RoomState state;
  final Song? song;
  final List<Song> list;

  /// Moves a song in the whole list (its indexes, as ReorderableListView's).
  final Future<void> Function(int from, int to) move;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NoorTheme.of(context);
    final ps = ref.watch(playerProvider);
    final player = ref.read(playerProvider.notifier);
    final star = state.isStar;
    final playing = ps.status == NebulaPlayerStatus.playing;
    final loading = ps.status == NebulaPlayerStatus.loading;

    final Song? now = star ? song : room.play?.song;
    final List<Song> next = star
        ? list.where((s) => s.videoId != song?.videoId).toList()
        : room.queue.where((s) => s.videoId != now?.videoId).toList();

    String? note;
    if (star && (now?.isLocal ?? false)) {
      note = "This song is on your phone, so the others can't hear it.";
    } else if (!star && (room.play?.fromPhone ?? false)) {
      note = '${room.starName} is playing a song from their phone, '
          'which only they can hear.';
    }

    Widget emptyText(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
          child: Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(color: t.mute, fontSize: 12.5)),
        );

    // The star drags their Up next about; it is the queue without the
    // playing song, so its places are turned back into the whole list's.
    int whole(int i) => i < next.length ? list.indexOf(next[i]) : list.length;

    final Widget upNext;
    if (next.isEmpty) {
      upNext = Align(
          alignment: Alignment.topCenter,
          child: emptyText('Nothing queued after this song.'));
    } else if (star) {
      upNext = ReorderableListView.builder(
        key: const ValueKey('room-upnext'),
        padding: const EdgeInsets.fromLTRB(0, 4, 0, 30),
        physics: const BouncingScrollPhysics(),
        itemCount: next.length,
        onReorder: (from, to) => move(whole(from), whole(to)),
        itemBuilder: (_, i) {
          final s = next[i];
          void play() {
            HapticFeedback.lightImpact();
            player.playSong(s, queue: list);
          }

          return NoorSongRow(
              key: ValueKey('upnext_${s.videoId}'),
              song: s,
              holdForActions: false,
              onPlayPause: play,
              onTap: play);
        },
      );
    } else {
      upNext = ListView.builder(
        key: const ValueKey('room-upnext'),
        padding: const EdgeInsets.fromLTRB(0, 4, 0, 30),
        physics: const BouncingScrollPhysics(),
        itemCount: next.length,
        itemBuilder: (_, i) {
          final s = next[i];
          // Not this phone's queue: a tap asks the star for the song.
          void ask() {
            HapticFeedback.selectionClick();
            ref.read(roomProvider.notifier).askForSong(s);
          }

          return NoorSongRow(
              key: ValueKey('upnext_${s.videoId}'),
              song: s,
              actions: false,
              onPlayPause: ask,
              onTap: ask);
        },
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: RoomNamePill(room: room, star: star),
      ),
      const SizedBox(height: 10),
      RoomMembersRow(room: room, state: state),
      if (note != null) emptyText(note),
      const SizedBox(height: 14),
      NoorLinedLabel(star ? 'Now playing' : '${room.starName} is playing'),
      const SizedBox(height: 6),
      if (now == null)
        emptyText('Nothing is playing yet.')
      else
        NoorSongRow(
          key: const ValueKey('room-now-playing'),
          song: now,
          current: true,
          actions: star,
          holdForActions: false,
          playing: playing,
          loading: loading,
          onPlayPause: player.togglePlay,
          onTap: player.togglePlay,
        ),
      const SizedBox(height: 10),
      const NoorLinedLabel('Up next'),
      if (!star && next.isNotEmpty)
        emptyText('Tap a song to ask ${room.starName} to play it.'),
      const SizedBox(height: 4),
      Expanded(child: upNext),
    ]);
  }
}

/// The Queue sheet, rising from the bottom of the screen. [room]: opened
/// from the room pill, so the room shows even with nobody else in it.
Future<void> showQueueSheet(BuildContext context, {bool room = false}) =>
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      pageBuilder: (_, __, ___) => UpNextScreen(room: room),
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: const Duration(milliseconds: 320),
      transitionsBuilder: (_, anim, __, child) => SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
            .animate(CurvedAnimation(
                parent: anim,
                curve: Curves.easeOutCubic,
                reverseCurve: Curves.easeInCubic)),
        child: child,
      ),
    ));
