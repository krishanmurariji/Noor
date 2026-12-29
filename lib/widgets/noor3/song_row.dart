import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/gesture_settings_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/now_playing_provider.dart';
import '../../providers/song_actions_provider.dart';
import '../../screens/noor_stage_scope.dart';
import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import '../noor_toast.dart';
import 'noor_picture.dart';
import 'noor_tap.dart';
import 'playlist_ring.dart';

/// The lists a song can stand in. It decides what can be done with it there.
enum NoorSongList {
  queue,
  history,
  liked,
  playlist,

  /// Local songs, albums, singers, search: nothing to take the song out of.
  other;

  /// A finger that holds a song can move it.
  bool get moves => this != other;
  bool get deletes => this == history || this == liked || this == playlist;
}

/// The row whose actions are open: one at a time.
final openRowProvider = StateProvider<Object?>((ref) => null);

/// Says what was done, with Undo when it can be taken back.
void sayDone(OverlayState? overlay, Done? done) {
  if (done == null || overlay == null || !overlay.mounted) return;
  final undo = done.undo;
  NoorToast.showIn(overlay, done.said,
      action: undo == null ? null : 'Undo', onAction: undo);
}

/// A swipe that begins to the left. One to the right belongs to what is
/// behind the list.
class _LeftSwipe extends HorizontalDragGestureRecognizer {
  /// The row is open: it can be pushed back too.
  bool both = false;

  @override
  bool hasSufficientGlobalDistanceToAccept(
          PointerDeviceKind pointerDeviceKind, double? deviceTouchSlop) =>
      (both ? globalDistanceMoved.abs() : -globalDistanceMoved) >
      computeHitSlop(pointerDeviceKind, gestureSettings);
}

/// A song in a list: cover, name, singer. A tap plays it; swiped to the left
/// (or with ⋯) it shows its actions. The same row everywhere.
class NoorSongRow extends ConsumerStatefulWidget {
  const NoorSongRow({
    super.key,
    required this.song,
    required this.list,
    this.index = 0,
    this.count = 1,
    this.onTap,
    this.onMove,
    this.ground = NoorLook.page,
  });

  final Song song;
  final NoorSongList list;

  /// Its place in the list, for TalkBack's "Move up" and the queue.
  final int index, count;

  /// Instead of playing it in its own list. The song that plays opens the
  /// player all the same.
  final VoidCallback? onTap;

  /// Moves it to another place: TalkBack's way to drag.
  final void Function(int from, int to)? onMove;

  /// The colour behind the row, which slides over its actions.
  final Color ground;

  /// How high a row is, so long lists need not measure each one.
  static double heightOf(BuildContext context) {
    final text = MediaQuery.textScalerOf(context);
    final lines = (text.scale(15) + text.scale(12.5)) * 1.3 + 2;
    return lines + 16 > NoorLook.songRow
        ? (lines + 16).ceilToDouble()
        : NoorLook.songRow;
  }

  @override
  ConsumerState<NoorSongRow> createState() => _NoorSongRowState();
}

class _NoorSongRowState extends ConsumerState<NoorSongRow>
    with SingleTickerProviderStateMixin {
  static const _wide = 198.0;
  final _token = Object();

  /// How far it is slid to the left, in px.
  late final AnimationController _x =
      AnimationController.unbounded(vsync: this);
  bool _open = false;

  Song get _song => widget.song;
  SongActions get _actions => ref.read(songActionsProvider);

  @override
  void didUpdateWidget(NoorSongRow old) {
    super.didUpdateWidget(old);
    if (old.song.videoId != _song.videoId && _open) _shut();
  }

  @override
  void dispose() {
    _x.dispose();
    super.dispose();
  }

  void _slideTo(double x) =>
      _x.animateTo(x, duration: NoorLook.quick, curve: NoorLook.ease);

  void _reveal() {
    if (!_open) {
      HapticFeedback.selectionClick();
      setState(() => _open = true);
    }
    ref.read(openRowProvider.notifier).state = _token;
    _slideTo(_wide);
  }

  void _shut() {
    if (_open) setState(() => _open = false);
    _slideTo(0);
  }

  // ── Swipe ─────────────────────────────────────────────────────────────────

  double _from = 0, _dx = 0;

  void _dragEnd(DragEndDetails d) {
    final speed = d.primaryVelocity ?? 0;
    final stays = _open
        ? _dx < 40 && speed < 500
        : _dx < -55 || (speed < -500 && _dx < -NoorLook.flickFar);
    stays ? _reveal() : _shut();
  }

  // ── What a tap does ───────────────────────────────────────────────────────

  void _tapped() {
    if (_open) return _shut();
    final onTap = widget.onTap;
    if (widget.list == NoorSongList.queue && onTap != null) return onTap();
    HapticFeedback.lightImpact();
    final now = ref.read(nowPlayingProvider);
    if (now.live && now.song?.videoId == _song.videoId) {
      NoorStageScope.of(context)?.moveTo(1);
      return;
    }
    onTap == null ? _actions.play(_song) : onTap();
  }

  bool _guestInQueue() {
    if (widget.list != NoorSongList.queue || !_actions.guest) return false;
    NoorToast.show(context, 'Only ${_actions.leader} can change the queue');
    return true;
  }

  Future<void> _do(_Action action) async {
    HapticFeedback.mediumImpact();
    _shut();
    // The row may be gone by the time there is something to say.
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    switch (action) {
      case _Action.playlist:
        // Out of the button that was tapped, the middle one of the three.
        final box = context.findRenderObject()! as RenderBox;
        showPlaylistRing(context, _song,
            from: box.localToGlobal(
                Offset(box.size.width - 102, box.size.height / 2 - 9)));
      case _Action.queue:
        sayDone(overlay, _actions.toggleQueue(_song));
      case _Action.like:
        sayDone(overlay, _actions.toggleLike(_song));
      case _Action.delete:
        sayDone(overlay, await _actions.deleteEverywhere(_song));
      case _Action.next:
        if (!_guestInQueue()) {
          sayDone(overlay, _actions.playNext(widget.index));
        }
      case _Action.last:
        if (!_guestInQueue()) {
          sayDone(overlay, _actions.playLast(widget.index));
        }
      case _Action.leave:
        if (!_guestInQueue()) {
          sayDone(overlay, _actions.leaveQueue(widget.index));
        }
    }
  }

  /// Icon, the word under it, and what TalkBack says.
  List<(_Action, NoorGlyph, String, String)> _offered(bool queued, bool liked) {
    const playlist =
        (_Action.playlist, NoorGlyph.playlist, 'Playlist', 'Add to a playlist');
    if (widget.list == NoorSongList.queue) {
      return [
        widget.index > 0
            ? (_Action.next, NoorGlyph.playNext, 'Play next', 'Play next')
            : (_Action.last, NoorGlyph.playLast, 'Play last', 'Play last'),
        playlist,
        (_Action.leave, NoorGlyph.trash, 'Delete', 'Take out of the queue'),
      ];
    }
    return [
      queued
          ? (_Action.queue, NoorGlyph.check, 'Queued', 'Take out of the queue')
          : (_Action.queue, NoorGlyph.queue, 'Queue', 'Add to queue'),
      playlist,
      widget.list.deletes
          ? (_Action.delete, NoorGlyph.trash, 'Delete', 'Delete')
          : liked
              ? (_Action.like, NoorGlyph.heart, 'Unlike', 'Unlike')
              : (_Action.like, NoorGlyph.heart, 'Like', 'Like'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<Object?>(openRowProvider, (_, open) {
      if (_open && open != _token) _shut();
    });
    final inQueue = widget.list == NoorSongList.queue;
    final playing = !inQueue &&
        ref.watch(
            nowPlayingProvider.select((n) => n.song?.videoId == _song.videoId));
    final queued = !inQueue && ref.watch(isQueuedProvider(_song.videoId));
    final liked = widget.list == NoorSongList.other &&
        ref.watch(isSongLikedProvider(_song));
    final swipes = ref.watch(gestureOnProvider(NoorGesture.songCardSwipe));
    final offered = _offered(queued, liked);
    final height = NoorSongRow.heightOf(context);
    final onMove = widget.onMove;

    final row = MergeSemantics(
        child: Semantics(
      customSemanticsActions: {
        for (final (action, _, _, said) in offered)
          CustomSemanticsAction(label: said): () => _do(action),
        if (onMove != null && widget.index > 0)
          const CustomSemanticsAction(label: 'Move up'): () =>
              onMove(widget.index, widget.index - 1),
        if (onMove != null && widget.index < widget.count - 1)
          const CustomSemanticsAction(label: 'Move down'): () =>
              onMove(widget.index, widget.index + 1),
      },
      child: NoorTap(
        onTap: _tapped,
        radius: 18,
        selected: playing ? true : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(children: [
            NoorPicture(
                shape: NoorShape.wave, size: 46, url: _song.thumbnailUrl),
            const SizedBox(width: 14),
            Expanded(
              child: Container(
                height: height,
                padding: EdgeInsets.only(right: inQueue && swipes ? 0 : 36),
                alignment: Alignment.centerLeft,
                decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: NoorLook.line))),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: playing
                            ? NoorLook.row.copyWith(fontWeight: NoorLook.strong)
                            : NoorLook.row),
                    const SizedBox(height: 2),
                    Text(_song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NoorLook.small),
                  ],
                ),
              ),
            ),
          ]),
        ),
      ),
    ));

    final face = ColoredBox(
      color: widget.ground,
      child: Stack(children: [
        row,
        // In the queue a swipe is enough, unless it is switched off.
        if (!inQueue || !swipes)
          Positioned(
            right: 8,
            top: 0,
            bottom: 0,
            width: 48,
            child: ExcludeSemantics(
              // TalkBack has the actions on the row itself.
              child: NoorTap(
                onTap: () => _open ? _shut() : _reveal(),
                label: 'Actions for ${_song.title}',
                radius: 24,
                child: const Center(
                    child: NoorIcon(NoorGlyph.more,
                        size: 19, color: NoorLook.ink)),
              ),
            ),
          ),
      ]),
    );

    return PopScope(
      canPop: !_open,
      onPopInvokedWithResult: (left, _) {
        if (!left) _shut();
      },
      child: TapRegion(
        // A tap anywhere else closes it.
        onTapOutside: _open ? (_) => _shut() : null,
        child: SizedBox(
          height: height,
          child: ClipRect(
            child: Stack(children: [
              Positioned(
                right: 12,
                top: 0,
                bottom: 0,
                child: AnimatedBuilder(
                  animation: _x,
                  // Nothing is behind a row that lies flat.
                  builder: (_, child) =>
                      _x.value > 0 ? child! : const SizedBox.shrink(),
                  child: _Buttons(offered: offered, open: _open, onTap: _do),
                ),
              ),
              AnimatedBuilder(
                animation: _x,
                builder: (_, child) => Transform.translate(
                    offset: Offset(-_x.value, 0), child: child),
                child: RawGestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  gestures: {
                    if (swipes)
                      _LeftSwipe:
                          GestureRecognizerFactoryWithHandlers<_LeftSwipe>(
                              _LeftSwipe.new,
                              (r) => r
                                ..both = _open
                                ..onStart = ((_) {
                                  _x.stop();
                                  _from = _x.value;
                                  _dx = 0;
                                })
                                ..onUpdate = ((d) {
                                  _dx += d.primaryDelta ?? 0;
                                  _x.value = (_from - _dx).clamp(0, 215);
                                })
                                ..onEnd = _dragEnd),
                    if (!widget.list.moves && !_open)
                      LongPressGestureRecognizer:
                          GestureRecognizerFactoryWithHandlers<
                                  LongPressGestureRecognizer>(
                              () => LongPressGestureRecognizer(
                                  duration: NoorLook.holdCover),
                              (r) => r.onLongPress = _reveal),
                  },
                  child: face,
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

enum _Action { queue, playlist, like, delete, next, last, leave }

/// The three round buttons behind a row.
class _Buttons extends StatelessWidget {
  const _Buttons(
      {required this.offered, required this.open, required this.onTap});
  final List<(_Action, NoorGlyph, String, String)> offered;
  final bool open;
  final void Function(_Action) onTap;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        excluding: !open,
        child: IgnorePointer(
          ignoring: !open,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final (i, (action, icon, word, said)) in offered.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              NoorTap(
                onTap: () => onTap(action),
                label: said,
                radius: 21,
                child: SizedBox(
                  width: 56,
                  child: ExcludeSemantics(
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i == 1 ? NoorLook.ink : null,
                              border: Border.all(
                                  color: i == 1 ? NoorLook.ink : NoorLook.line),
                            ),
                            child: NoorIcon(icon,
                                size: 18,
                                filled: word == 'Unlike',
                                color: i == 1 ? NoorLook.onInk : NoorLook.ink),
                          ),
                          const SizedBox(height: 3),
                          SizedBox(
                            height: 15,
                            child: FittedBox(
                              child: Text(word,
                                  maxLines: 1,
                                  softWrap: false,
                                  textScaler: TextScaler.noScaling,
                                  style:
                                      NoorLook.small.copyWith(fontSize: 11.5)),
                            ),
                          ),
                        ]),
                  ),
                ),
              ),
            ],
          ]),
        ),
      );
}

// ── Moving songs ────────────────────────────────────────────────────────────

/// Hold a song, then drag it. A quick drag still scrolls.
class _HoldToMove extends ReorderableDragStartListener {
  const _HoldToMove(
      {super.key,
      required super.index,
      required super.enabled,
      required super.child});

  @override
  MultiDragGestureRecognizer createRecognizer() =>
      DelayedMultiDragGestureRecognizer(
          delay: NoorLook.holdSong, debugOwner: this);
}

/// Songs one under the other, for a [CustomScrollView]. With [onMove] they
/// can be held and dragged to another place; nothing on the screen says so.
class NoorSongSliver extends StatelessWidget {
  const NoorSongSliver({
    super.key,
    required this.songs,
    required this.list,
    this.onTap,
    this.onMove,
    this.ground = NoorLook.page,
    this.lifted = NoorLook.raised,
  });

  final List<Song> songs;
  final NoorSongList list;
  final void Function(Song song)? onTap;

  /// From where to where, the place counted without the song itself.
  final void Function(int from, int to)? onMove;
  final Color ground;

  /// The colour of the song a finger holds.
  final Color lifted;

  Widget _row(int i, [Color? on]) => NoorSongRow(
        song: songs[i],
        list: list,
        index: i,
        count: songs.length,
        ground: on ?? ground,
        onTap: onTap == null ? null : () => onTap!(songs[i]),
        onMove: onMove,
      );

  @override
  Widget build(BuildContext context) {
    final height = NoorSongRow.heightOf(context);
    final move = onMove;
    // One song can be in a broken list twice: its place makes the key whole.
    final seen = <String, int>{};
    final keys = [
      for (final s in songs)
        ValueKey(
            '${s.videoId}/${seen.update(s.videoId, (n) => n + 1, ifAbsent: () => 0)}')
    ];
    if (move == null) {
      return SliverFixedExtentList.builder(
        itemExtent: height,
        itemCount: songs.length,
        itemBuilder: (_, i) => KeyedSubtree(key: keys[i], child: _row(i)),
      );
    }
    return SliverReorderableList(
      itemExtent: height,
      itemCount: songs.length,
      onReorderStart: (_) => HapticFeedback.selectionClick(),
      onReorderItem: move,
      proxyDecorator: (child, i, _) => Transform.scale(
        scale: 1.03,
        child: Material(
          color: lifted,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: DefaultTextStyle(
              style: NoorLook.body,
              child: _row(i.clamp(0, songs.length - 1), lifted)),
        ),
      ),
      itemBuilder: (_, i) => _HoldToMove(
          key: keys[i], index: i, enabled: songs.length > 1, child: _row(i)),
    );
  }
}
