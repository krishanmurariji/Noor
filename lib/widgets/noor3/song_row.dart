import 'dart:async';
import 'dart:math' as math;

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
import '../../services/suggestions.dart' show PlaylistHint, Suggestions;
import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import '../noor_toast.dart';
import 'list_parts.dart';
import 'noor_buttons.dart';
import 'noor_picture.dart';
import 'noor_tap.dart';
import 'play_pause.dart';
import 'playlist_ring.dart';
import 'song_details.dart';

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

/// A song in a list: cover, name, singer and Play. Only Play plays it. A tap on
/// the rest opens what is known of it, two taps like it or take that back;
/// swiped to the left it shows its actions. The same row everywhere.
class NoorSongRow extends ConsumerStatefulWidget {
  const NoorSongRow({
    super.key,
    required this.song,
    required this.list,
    this.index = 0,
    this.count = 1,
    this.onPlay,
    this.onOpen,
    this.opened = false,
    this.onMove,
    this.ground = NoorLook.page,
    this.says,
    this.onAdd,
    this.addLabel = 'Add',
    this.onRefuse,
  });

  final Song song;
  final NoorSongList list;

  /// What Noor suggests about it, for TalkBack. A song of the list itself has
  /// a coloured ring for it too.
  final String? says;

  /// A suggested song: the thumb puts it into the list. The thumb alone tells it
  /// from the others.
  final VoidCallback? onAdd;
  final String addLabel;

  /// Its Delete: not to be suggested again. It is in no list yet.
  final VoidCallback? onRefuse;

  /// Its place in the list, for TalkBack's "Move up" and the queue.
  final int index, count;

  /// Instead of playing it in the list it belongs to. On the song that plays
  /// the button pauses it.
  final VoidCallback? onPlay;

  /// Opens and closes the details under it.
  final VoidCallback? onOpen;
  final bool opened;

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
    with TickerProviderStateMixin {
  static const _wide = 198.0;
  final _token = Object();

  /// How far it is slid to the left, in px.
  late final AnimationController _x =
      AnimationController.unbounded(vsync: this);
  bool _open = false;

  /// The heart over the cover, whole for a like and empty when it is taken
  /// back.
  late final AnimationController _heart = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 800));
  bool _likes = true;

  /// Runs after a tap: a second one may follow.
  Timer? _second;

  Song get _song => widget.song;
  SongActions get _actions => ref.read(songActionsProvider);

  @override
  void didUpdateWidget(NoorSongRow old) {
    super.didUpdateWidget(old);
    if (old.song.videoId == _song.videoId) return;
    _second?.cancel();
    _second = null;
    if (_open) _shut();
  }

  @override
  void dispose() {
    _second?.cancel();
    _heart.dispose();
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
    if (_second == null) {
      _second = Timer(NoorLook.doubleTapCover, () {
        _second = null;
        if (!mounted) return;
        HapticFeedback.selectionClick();
        widget.onOpen?.call();
      });
      return;
    }
    _second!.cancel();
    _second = null;
    _like();
  }

  /// Two taps, as on the cover in the player. The heart says that it is liked;
  /// taken back there are words too, with Undo.
  void _like() {
    HapticFeedback.mediumImpact();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final done = _actions.toggleLike(_song);
    setState(() => _likes = done.undo == null);
    _heart.forward(from: 0);
    if (done.undo != null) sayDone(overlay, done);
  }

  void _play() {
    if (_open) return _shut();
    HapticFeedback.lightImpact();
    final now = ref.read(nowPlayingProvider);
    if (now.live && now.song?.videoId == _song.videoId) {
      ref.read(playingActionsProvider).playPause();
      return;
    }
    final onPlay = widget.onPlay;
    onPlay == null ? _actions.play(_song) : onPlay();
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
      case _Action.refuse:
        widget.onRefuse?.call();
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
      if (widget.onRefuse != null)
        (_Action.refuse, NoorGlyph.trash, 'Delete', 'Do not suggest again')
      else if (widget.list.deletes)
        (_Action.delete, NoorGlyph.trash, 'Delete', 'Delete')
      else
        liked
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
    final liked = widget.list == NoorSongList.liked ||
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
        // TalkBack has its own two taps.
        if (!offered.any((o) => o.$1 == _Action.like))
          CustomSemanticsAction(label: liked ? 'Unlike' : 'Like'): _like,
        if (onMove != null && widget.index > 0)
          const CustomSemanticsAction(label: 'Move up'): () =>
              onMove(widget.index, widget.index - 1),
        if (onMove != null && widget.index < widget.count - 1)
          const CustomSemanticsAction(label: 'Move down'): () =>
              onMove(widget.index, widget.index + 1),
      },
      expanded: widget.opened,
      hint: widget.says,
      child: NoorTap(
        onTap: _tapped,
        radius: 18,
        selected: playing ? true : null,
        child: Container(
          height: height,
          padding: const EdgeInsets.only(left: 20),
          child: Row(children: [
            Stack(children: [
              NoorSongPicture(
                  url: _song.thumbnailUrl,
                  playing: playing,
                  hint: widget.says != null && widget.onAdd == null),
              _Heart(_heart, whole: _likes),
            ]),
            const SizedBox(width: 12),
            Expanded(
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
          ]),
        ),
      ),
    ));

    final face = ColoredBox(
      color: widget.ground,
      child: Stack(children: [
        Row(children: [
          Expanded(child: row),
          // Only for who switched the swipe off: there has to be another way.
          if (!swipes)
            ExcludeSemantics(
              // TalkBack has the actions on the row itself.
              child: NoorTap(
                onTap: () => _open ? _shut() : _reveal(),
                label: 'Actions for ${_song.title}',
                radius: 24,
                child: const SizedBox.square(
                  dimension: 48,
                  child: Center(
                      child: NoorIcon(NoorGlyph.more,
                          size: 19, color: NoorLook.ink)),
                ),
              ),
            )
          else
            const SizedBox(width: 8),
          if (widget.onAdd case final add?)
            NoorCircleButton(
              icon: NoorGlyph.thumb,
              size: 40,
              iconSize: 17,
              label: widget.addLabel,
              onTap: () {
                if (_open) return _shut();
                HapticFeedback.mediumImpact();
                add();
              },
            ),
          _PlayButton(song: _song, onTap: _play),
          const SizedBox(width: 16),
        ]),
        if (!widget.opened)
          const Positioned(
            left: 20 + NoorSongPicture.width + 12,
            right: 20,
            bottom: 0,
            child: IgnorePointer(
                child: SizedBox(
                    height: 1, child: ColoredBox(color: NoorLook.line))),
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

/// Shows for a moment on the cover that a song was liked, or is not any more.
/// It stands on black, so it can be seen on any picture.
class _Heart extends StatelessWidget {
  const _Heart(this.run, {required this.whole});
  final Animation<double> run;
  final bool whole;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: run,
        builder: (_, __) {
          final v = run.value;
          if (v == 0 || v == 1) return const SizedBox.shrink();
          final still = MediaQuery.disableAnimationsOf(context);
          return Opacity(
            opacity: v < .15 ? v / .15 : (v > .75 ? (1 - v) / .25 : 1),
            child: ClipPath(
              clipper: const NoorShapeClipper(NoorShape.wave),
              child: Container(
                width: NoorSongPicture.size,
                height: NoorSongPicture.size,
                alignment: Alignment.center,
                color: NoorLook.ink,
                child: Transform.scale(
                  scale: still
                      ? 1
                      : .5 +
                          .5 *
                              Curves.easeOutBack
                                  .transform(math.min(1, v * 2.5)),
                  child: NoorIcon(NoorGlyph.heart,
                      size: 22, filled: whole, color: NoorLook.onInk),
                ),
              ),
            ),
          );
        },
      );
}

/// Plays the song; pauses it when it is the one that plays.
class _PlayButton extends ConsumerWidget {
  const _PlayButton({required this.song, required this.onTap});
  final Song song;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (playing, loading) = ref.watch(nowPlayingProvider.select((n) {
      final mine = n.live && n.song?.videoId == song.videoId;
      return (mine && n.playing, mine && n.loading);
    }));
    return NoorPlayCircle(
      playing: playing,
      loading: loading,
      label: '${playing ? 'Pause' : 'Play'} ${song.title}',
      size: 40,
      iconSize: 14,
      filled: playing,
      onTap: onTap,
    );
  }
}

enum _Action { queue, playlist, like, delete, refuse, next, last, leave }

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

/// Songs one under the other, for a [CustomScrollView]. A tap opens one into a
/// card with what is known of it, one at a time. With [onMove] they can be held
/// and dragged to another place; nothing on the screen says so.
class NoorSongSliver extends StatefulWidget {
  const NoorSongSliver({
    super.key,
    required this.songs,
    required this.list,
    this.onPlay,
    this.onMove,
    this.ground = NoorLook.page,
    this.lifted = NoorLook.raised,
    this.raised = NoorLook.bar,
    this.similar = const [],
    this.similarTo = '',
    this.onPlaySimilar,
    this.onAddSimilar,
    this.onRefuseSimilar,
    this.hints = const {},
  });

  final List<Song> songs;

  /// Suggested songs: they stand behind the second song, each with a thumb that
  /// puts it into the list, called [similarTo], and a Delete behind it that
  /// takes it away for good.
  final List<Song> similar;
  final String similarTo;
  final void Function(Song song)? onPlaySimilar, onAddSimilar, onRefuseSimilar;

  /// The songs that would fit better in another playlist, by video id.
  final Map<String, PlaylistHint> hints;

  final NoorSongList list;
  final void Function(Song song)? onPlay;

  /// From where to where, the place counted without the song itself.
  final void Function(int from, int to)? onMove;
  final Color ground;

  /// The colour of the song a finger holds, and of the card of an open one.
  final Color lifted, raised;

  @override
  State<NoorSongSliver> createState() => _NoorSongSliverState();
}

class _NoorSongSliverState extends State<NoorSongSliver>
    with TickerProviderStateMixin {
  /// The open song, and the one that closes while it opens.
  String? _opened, _closing;
  late final AnimationController _in = _new(), _out = _new(), _grow = _new();

  /// 1 when the suggested songs have their whole height.
  late final AnimationController _come = _new()..value = 1;
  bool _similar = true;
  AnimationController _new() =>
      AnimationController(vsync: this, duration: NoorLook.sheet);

  /// How high the details are. They load as one low row; when all of it is
  /// there the card grows once, from [_from] to [_to].
  double _from = 0, _to = 0, _closingHigh = 0;
  double get _high => _from + (_to - _from) * _grow.value;

  void _heightIs(double height, BuildContext row) {
    if (height == _to) return;
    setState(() {
      // Known at once: it opens as high as it will be.
      _from = _in.value < .2 ? height : _high;
      _to = height;
      _run(_grow, 0, 1);
    });
    _show(row);
  }

  List<Song> get songs => widget.songs;

  @override
  void didUpdateWidget(NoorSongSliver old) {
    super.didUpdateWidget(old);
    // They come a moment after the list. Whoever is further down already must
    // not see the songs move away.
    if (old.similar.isEmpty || !_similar) {
      _similar = widget.similar.isEmpty ||
          (Scrollable.maybeOf(context)?.position.pixels ?? 0) <= 1;
      if (_similar && widget.similar.isNotEmpty) _run(_come, 0, 1);
    }
    // It left the list.
    if (_opened != null && !_items().any((i) => i.key == _opened)) {
      _opened = null;
      _in.value = 0;
    }
  }

  @override
  void dispose() {
    _in.dispose();
    _out.dispose();
    _grow.dispose();
    _come.dispose();
    super.dispose();
  }

  /// One song can be in a broken list twice: its place makes the key whole.
  List<String> _keys() {
    final seen = <String, int>{};
    return [
      for (final s in songs)
        '${s.videoId}/${seen.update(s.videoId, (n) => n + 1, ifAbsent: () => 0)}'
    ];
  }

  /// Every row: the songs, with their place in the list, and the suggested
  /// ones, which have none.
  List<({Song song, int? at, String key})> _items() {
    final keys = _keys();
    final own = [
      for (final (i, s) in songs.indexed) (song: s, at: i, key: keys[i])
    ];
    return [
      ...own.take(Suggestions.place),
      if (_similar)
        for (final s in widget.similar)
          (song: s, at: null, key: 'similar/${s.videoId}'),
      ...own.skip(Suggestions.place),
    ];
  }

  void _run(AnimationController c, double from, double to) {
    c.value = from;
    MediaQuery.disableAnimationsOf(context)
        ? c.value = to
        : c.animateTo(to, curve: NoorLook.ease);
  }

  void _toggle(String key, BuildContext row) {
    setState(() {
      if (_opened != null) {
        _closing = _opened;
        _closingHigh = _high;
        _run(_out, _in.value, 0);
      }
      if (_opened == key) {
        _opened = null;
        _in.value = 0;
        return;
      }
      _opened = key;
      _from = _to = NoorSongFacts.heightOf(context);
      _run(_in, 0, 1);
    });
    _show(row);
  }

  /// The card that opens low on the screen comes up from behind the bar.
  void _show(BuildContext row) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!row.mounted || _opened == null) return;
        final box = row.findRenderObject();
        final scroll = Scrollable.maybeOf(row)?.position;
        if (box is! RenderBox || !box.hasSize || scroll == null) return;
        final end = box.localToGlobal(Offset.zero).dy +
            NoorSongRow.heightOf(row) +
            _to +
            _rim;
        final free = MediaQuery.sizeOf(row).height - noorPageEnd(row) + 16;
        if (end <= free) return;
        // Its first line stays in sight, also when the card is higher than the
        // list.
        final list = scroll.context.notificationContext?.findRenderObject();
        final top = list is RenderBox ? list.localToGlobal(Offset.zero).dy : 0;
        final by =
            math.min(end - free, box.localToGlobal(Offset.zero).dy - top);
        if (by <= 0) return;
        final to = scroll.pixels + by;
        MediaQuery.disableAnimationsOf(row)
            ? scroll.jumpTo(to)
            : scroll.animateTo(to,
                duration: NoorLook.sheet, curve: NoorLook.ease);
      });

  /// Kept free over and under the card.
  static const _rim = 8.0;

  /// 0: a plain row, 1: an open card.
  double _openness(String key) => key == _opened
      ? _in.value
      : key == _closing
          ? _out.value
          : 0;

  double _more(String key) =>
      _openness(key) * ((key == _opened ? _high : _closingHigh) + _rim);

  Widget _row(({Song song, int? at, String key}) item, [Color? on]) =>
      Builder(builder: (context) {
        final (:song, :at, :key) = item;
        final own = at != null;
        final hint = own ? widget.hints[song.videoId] : null;
        final open = key == _opened;
        final e = _openness(key);
        final ground =
            Color.lerp(on ?? widget.ground, widget.raised, e.clamp(0, 1))!;
        // Always the same parts, so a row does not begin anew as it opens.
        return ClipPath(
          clipBehavior: e > 0 ? Clip.antiAlias : Clip.none,
          clipper: _CardShape(e),
          child: ColoredBox(
            color: ground,
            child: Column(children: [
              NoorSongRow(
                song: song,
                list: own ? widget.list : NoorSongList.other,
                index: at ?? 0,
                count: songs.length,
                says: !own
                    ? 'Suggested'
                    : hint == null
                        ? null
                        : 'Fits ${hint.moves ? 'better ' : ''}in '
                            '${hint.playlist.name}',
                onAdd: own ? null : () => widget.onAddSimilar?.call(song),
                addLabel: 'Add ${song.title} to ${widget.similarTo}',
                onRefuse: own ? null : () => widget.onRefuseSimilar?.call(song),
                ground: ground,
                opened: open,
                onOpen: () => _toggle(key, context),
                onPlay: switch (own ? widget.onPlay : widget.onPlaySimilar) {
                  null => null,
                  final play => () => play(song),
                },
                onMove: own ? widget.onMove : null,
              ),
              if (e > 0)
                Expanded(
                  child: ExcludeSemantics(
                    excluding: !open,
                    child: IgnorePointer(
                      ignoring: !open,
                      child: Opacity(
                        opacity: (e * 2 - 1).clamp(0.0, 1.0),
                        child: OverflowBox(
                          alignment: Alignment.topCenter,
                          minHeight: 0,
                          maxHeight: double.infinity,
                          child: NoorSongFacts(song, hint: hint, onHeight: (h) {
                            if (mounted && key == _opened) {
                              _heightIs(h, context);
                            }
                          }),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        );
      });

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([_in, _out, _grow, _come]),
        builder: (context, _) => _list(context),
      );

  Widget _list(BuildContext context) {
    final height = NoorSongRow.heightOf(context);
    final move = widget.onMove;
    final items = _items();
    double? extent(int i, _) => i < 0 || i >= items.length
        ? null
        : (height + _more(items[i].key)) *
            (items[i].at == null ? _come.value : 1);
    Widget row(int i, [Color? on]) {
      final child = _row(items[i], on);
      if (items[i].at != null || _come.value == 1) return child;
      // Cut off while it grows.
      return ClipRect(
        child: OverflowBox(
            alignment: Alignment.topCenter,
            minHeight: height,
            maxHeight: height,
            child: child),
      );
    }

    if (move == null) {
      return SliverVariedExtentList.builder(
        itemExtentBuilder: extent,
        itemCount: items.length,
        itemBuilder: (_, i) =>
            KeyedSubtree(key: ValueKey(items[i].key), child: row(i)),
      );
    }
    return SliverReorderableList(
      itemExtentBuilder: extent,
      itemCount: items.length,
      onReorderStart: (_) => HapticFeedback.selectionClick(),
      onReorderItem: (from, to) {
        final at = items[from].at;
        if (at == null) return;
        // Suggested songs it was dropped behind are not places in the list.
        final rest = [...items]..removeAt(from);
        final place = rest.take(to).where((i) => i.at != null).length;
        if (place != at) move(at, place);
      },
      proxyDecorator: (child, i, _) {
        final at = i.clamp(0, items.length - 1);
        return Transform.scale(
          scale: 1.03,
          child: Material(
            color: widget.lifted,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: DefaultTextStyle(
                style: NoorLook.body, child: row(at, widget.lifted)),
          ),
        );
      },
      itemBuilder: (_, i) => _HoldToMove(
          key: ValueKey(items[i].key),
          index: i,
          // An open card is not carried about.
          enabled: songs.length > 1 &&
              items[i].at != null &&
              items[i].key != _opened,
          child: row(i)),
    );
  }
}

/// A row that becomes a card with round corners.
class _CardShape extends CustomClipper<Path> {
  const _CardShape(this.open);
  final double open;

  @override
  Path getClip(Size size) => Path()
    ..addRRect(RRect.fromRectAndRadius(
        Rect.fromLTRB(
            8 * open, 2 * open, size.width - 8 * open, size.height - 4 * open),
        Radius.circular(26 * open)));

  @override
  bool shouldReclip(_CardShape old) => old.open != open;
}
