import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';
import '../providers/gesture_settings_provider.dart';
import '../providers/library_provider.dart';
import '../providers/now_playing_provider.dart';
import '../providers/player_provider.dart';
import '../providers/room_provider.dart';
import '../theme/noor_icons.dart';
import '../theme/noor_look.dart';
import '../theme/noor_shapes.dart';
import '../widgets/noor3/noor_picture.dart';
import '../widgets/noor_toast.dart';
import 'noor_stage_scope.dart';

/// The cover in the player with the ring around it: a wave while the song
/// plays, a circle when it is paused.
///
/// Tap it to pause and go on, twice to like the song, slide it for another
/// song, hold it for the details (and again to close them), drag the dot on the ring to another place in the song.
class NoorCover extends ConsumerStatefulWidget {
  const NoorCover(
      {super.key, required this.size, required this.p, this.details = false});

  /// The box with the ring. The picture is 20 px inside of it.
  final double size;

  /// Where the sheets are. The small cover above the queue does not slide.
  final Animation<double> p;

  /// Small, beside the details of the song.
  final bool details;

  @override
  ConsumerState<NoorCover> createState() => _NoorCoverState();
}

class _NoorCoverState extends ConsumerState<NoorCover>
    with TickerProviderStateMixin {
  static const _kSlideSaid = 'noor_hint_slide_cover';

  /// 1: a wave, 0: a circle.
  late final AnimationController _wave = AnimationController(
      vsync: this,
      duration: NoorLook.morph,
      value: ref.read(nowPlayingProvider).playing ? 1 : 0);
  late final Animation<double> _deep = _wave
      .drive(CurveTween(curve: Curves.easeInOut))
      .drive(Tween(begin: 0, end: kNoorWave));

  /// How far the picture is slid aside, in px. At [_gone] it has faded away.
  late final AnimationController _x =
      AnimationController.unbounded(vsync: this);
  static const _gone = 300.0;
  double _dx = 0;
  bool _changing = false;

  /// The heart over the cover.
  late final AnimationController _heart = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 800));

  Timer? _second, _hint;

  @override
  void initState() {
    super.initState();
    _hint = Timer(const Duration(milliseconds: 700), _slideHint);
  }

  @override
  void dispose() {
    _second?.cancel();
    _hint?.cancel();
    _wave.dispose();
    _x.dispose();
    _heart.dispose();
    super.dispose();
  }

  /// Once, in the first opened player.
  Future<void> _slideHint() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted ||
        prefs.getBool(_kSlideSaid) == true ||
        NoorToast.showing ||
        NoorStageScope.of(context)?.place != 1 ||
        ref.read(roomProvider).isListener ||
        !ref.read(gestureOnProvider(NoorGesture.playerRecordSwipe))) {
      return; // the next opened player says it
    }
    unawaited(prefs.setBool(_kSlideSaid, true));
    NoorToast.show(context, 'Slide the cover for the next song');
  }

  // ── Fingers ───────────────────────────────────────────────────────────────

  bool get _slides => widget.p.value <= 1.01 && !_changing && !widget.details;

  Future<void> _slideEnd(DragEndDetails d) async {
    if (_changing) return;
    final speed = d.primaryVelocity ?? 0;
    final far = _dx.abs() > NoorLook.dragFar ||
        (_dx.abs() > NoorLook.flickFar && speed.abs() > 300 && speed * _dx > 0);
    final by = _dx < 0 ? 1 : -1;
    _dx = 0;
    if (!far || ref.read(roomProvider).isListener) {
      if (far) ref.read(playingActionsProvider).step(by); // says who picks
      unawaited(
          _x.animateTo(0, duration: NoorLook.quick, curve: NoorLook.ease));
      return;
    }
    _changing = true;
    HapticFeedback.selectionClick();
    await _x.animateTo(-by * _gone,
        duration: const Duration(milliseconds: 190), curve: Curves.easeOut);
    if (!mounted) return;
    ref.read(playingActionsProvider).step(by);
    // The next cover comes in from the other side.
    _x.value = by * _gone;
    _changing = false;
    unawaited(_x.animateTo(0,
        duration: const Duration(milliseconds: 280), curve: NoorLook.ease));
  }

  /// It follows the finger and fades a little; gone it is at [_gone].
  static double _seen(double x) {
    final far = x.abs();
    return far <= 180
        ? 1 - far / 300
        : (.4 * (1 - (far - 180) / (_gone - 180))).clamp(0.0, 1.0);
  }

  void _tapped() {
    if (_second == null) {
      // A second tap may follow: that one is for the heart.
      _second = Timer(NoorLook.doubleTapCover, () {
        _second = null;
        if (!mounted) return;
        HapticFeedback.lightImpact();
        ref.read(playingActionsProvider).playPause();
      });
      return;
    }
    _second!.cancel();
    _second = null;
    final song = ref.read(nowPlayingProvider).song;
    if (song == null) return;
    HapticFeedback.mediumImpact();
    // Only a like shows the heart; tapped again it is quietly taken back.
    if (!ref.read(isSongLikedProvider(song))) _heart.forward(from: 0);
    ref.read(likedProvider.notifier).toggle(song);
  }

  void _details() {
    _second?.cancel();
    _second = null;
    HapticFeedback.selectionClick();
    final stage = NoorStageScope.of(context);
    if (stage == null) return;
    // Above the queue: back to the player, then the details.
    if (stage.place != 1) stage.moveTo(1);
    stage.showDetails(!widget.details);
  }

  // ── The picture ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(nowPlayingProvider.select((n) => n.playing), (_, on) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _wave.value = on ? 1 : 0;
      } else {
        on ? _wave.forward() : _wave.reverse();
      }
    });
    final song = ref.watch(nowPlayingProvider.select((n) => n.song));
    if (song == null) return SizedBox.square(dimension: widget.size);
    final liked = ref.watch(isSongLikedProvider(song));
    final slides = ref.watch(gestureOnProvider(NoorGesture.playerRecordSwipe));
    final inner = widget.size - 40;

    return SizedBox.square(
      dimension: widget.size,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: Semantics(
            container: true,
            image: true,
            label: 'Cover of ${song.title}',
            onTap: () => ref.read(playingActionsProvider).playPause(),
            customSemanticsActions: {
              const CustomSemanticsAction(label: 'Next song'): () =>
                  ref.read(playingActionsProvider).step(1),
              const CustomSemanticsAction(label: 'Previous song'): () =>
                  ref.read(playingActionsProvider).step(-1),
              CustomSemanticsAction(label: liked ? 'Unlike' : 'Like'): () =>
                  ref.read(likedProvider.notifier).toggle(song),
              CustomSemanticsAction(
                  label: widget.details
                      ? 'Close the details'
                      : 'Song details'): _details,
            },
            child: RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              gestures: {
                TapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                        TapGestureRecognizer.new, (r) => r.onTap = _tapped),
                LongPressGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                            LongPressGestureRecognizer>(
                        () => LongPressGestureRecognizer(
                            duration: NoorLook.holdCover),
                        (r) => r.onLongPress = _details),
                if (slides)
                  HorizontalDragGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                              HorizontalDragGestureRecognizer>(
                          HorizontalDragGestureRecognizer.new,
                          (r) => r
                            ..onStart = ((_) => _dx = 0)
                            ..onUpdate = ((d) {
                              if (!_slides) return;
                              _x.value = _dx += d.primaryDelta ?? 0;
                            })
                            ..onEnd = _slideEnd
                            ..onCancel = (() => _dx = 0)),
              },
              child: Center(child: _picture(song, inner)),
            ),
          ),
        ),
        Positioned.fill(child: _Ring(wave: _deep)),
        Positioned.fill(
          child: IgnorePointer(
            child: Center(
              child: AnimatedBuilder(
                animation: _heart,
                builder: (_, child) {
                  final v = _heart.value;
                  if (v == 0 || v == 1) return const SizedBox.shrink();
                  return Opacity(
                    opacity: v < .2 ? v / .2 : (v > .7 ? (1 - v) / .3 : 1),
                    child: Transform.scale(scale: _heartSize(v), child: child),
                  );
                },
                child: const NoorIcon(NoorGlyph.heart,
                    size: 70, filled: true, color: NoorLook.onInk),
              ),
            ),
          ),
        ),
        Positioned.fill(child: _Others(scale: widget.size / 250)),
      ]),
    );
  }

  static double _heartSize(double v) => v < .3
      ? .4 + .7 * Curves.easeOut.transform(v / .3)
      : v < .5
          ? 1.1 - .1 * (v - .3) / .2
          : 1;

  Widget _picture(Song song, double size) => AnimatedBuilder(
        animation: _x,
        child: AnimatedBuilder(
          animation: _deep,
          builder: (_, __) => NoorPicture(
              shape: NoorShape.wave,
              wave: _deep.value,
              size: size,
              iconSize: 40,
              url: song.thumbnailUrl),
        ),
        builder: (_, child) => Opacity(
          opacity: _seen(_x.value),
          child: Transform.translate(offset: Offset(_x.value, 0), child: child),
        ),
      );
}

// ── The ring ────────────────────────────────────────────────────────────────

/// Takes the finger at once: on the dot nothing else is meant.
class _DotRecognizer extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

/// How far the song is. The dot can be dragged; the time above the cover
/// follows, and the song jumps there when the finger lets go.
class _Ring extends ConsumerStatefulWidget {
  const _Ring({required this.wave});
  final Animation<double> wave;

  @override
  ConsumerState<_Ring> createState() => _RingState();
}

class _RingState extends ConsumerState<_Ring> {
  static const _inset = 2.0, _dot = 6.5, _touch = 22.0;

  bool _dragging = false;

  void _to(Offset global) {
    final box = context.findRenderObject()! as RenderBox;
    final now =
        noorShareAt(box.globalToLocal(global), box.size.center(Offset.zero));
    final before = ref.read(draggedPlaceProvider) ?? now;
    // Past the top it stops: the end of a song is not its beginning.
    final share = (now - before).abs() > .5 ? (before > .5 ? 1.0 : 0.0) : now;
    ref.read(draggedPlaceProvider.notifier).state = share;
  }

  Future<void> _let() async {
    if (!_dragging) return;
    _dragging = false;
    final share = ref.read(draggedPlaceProvider);
    final length = ref.read(songPlaceProvider).duration;
    if (share != null && length > Duration.zero) {
      // Not quite the end: the song would be over before it is heard.
      final to = math.min(length.inMilliseconds * share,
          math.max(0.0, length.inMilliseconds - 1000));
      await ref
          .read(playerProvider.notifier)
          .seek(Duration(milliseconds: to.round()));
    }
    if (mounted && !_dragging) {
      ref.read(draggedPlaceProvider.notifier).state = null;
    }
  }

  void _by(Duration step) {
    final place = ref.read(songPlaceProvider);
    final to = place.position + step;
    ref.read(playerProvider.notifier).seek(to < Duration.zero
        ? Duration.zero
        : to > place.duration
            ? place.duration
            : to);
  }

  @override
  Widget build(BuildContext context) {
    final place = ref.watch(songPlaceProvider);
    final (loading, failed) =
        ref.watch(nowPlayingProvider.select((n) => (n.loading, n.failed)));
    final known = !loading && !failed && place.duration > Duration.zero;
    final share = !known
        ? 0.0
        : ref.watch(draggedPlaceProvider) ?? place.fraction.clamp(0.0, 1.0);
    const step = Duration(seconds: 10);
    String at(Duration d) => noorTime(d < Duration.zero ? Duration.zero : d);

    return Semantics(
      container: true,
      slider: known,
      label: known ? 'Place in the song' : null,
      value: known ? '${at(place.position)} of ${at(place.duration)}' : null,
      increasedValue: known ? at(place.position + step) : null,
      decreasedValue: known ? at(place.position - step) : null,
      onIncrease: known ? () => _by(step) : null,
      onDecrease: known ? () => _by(-step) : null,
      child: AnimatedBuilder(
        animation: widget.wave,
        builder: (context, _) => LayoutBuilder(builder: (context, box) {
          final middle = box.biggest.center(Offset.zero);
          final dot = noorPoint(NoorShape.wave, middle,
              box.maxWidth / 2 - _inset, share * 2 * math.pi,
              wave: widget.wave.value);
          return Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: NoorRingPainter(
                      shape: NoorShape.wave,
                      line: NoorLook.line,
                      ink: NoorLook.ink,
                      wave: widget.wave.value,
                      inset: _inset,
                      played: known ? share : null,
                      knob: _dot,
                    ),
                  ),
                ),
              ),
            ),
            if (known)
              Positioned(
                left: dot.dx - _touch,
                top: dot.dy - _touch,
                child: RawGestureDetector(
                  key: const ValueKey('ring dot'),
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  gestures: {
                    _DotRecognizer:
                        GestureRecognizerFactoryWithHandlers<_DotRecognizer>(
                            _DotRecognizer.new,
                            (r) => r
                              ..onStart = ((_) {
                                // In someone's room: says who decides that.
                                if (ref.read(roomProvider).isListener) {
                                  ref
                                      .read(playerProvider.notifier)
                                      .seek(place.position);
                                  return;
                                }
                                HapticFeedback.selectionClick();
                                _dragging = true;
                                ref.read(draggedPlaceProvider.notifier).state =
                                    share;
                              })
                              ..onUpdate = ((d) {
                                if (_dragging) _to(d.globalPosition);
                              })
                              ..onEnd = ((_) => _let())
                              ..onCancel = _let),
                  },
                  child: const SizedBox.square(dimension: 2 * _touch),
                ),
              ),
          ]);
        }),
      ),
    );
  }
}

// ── The others in the room ──────────────────────────────────────────────────

/// Who else listens, as small waves on the ring; the one who leads is black.
class _Others extends ConsumerWidget {
  const _Others({required this.scale});
  final double scale;

  static const _size = 40.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(roomProvider);
    final room = state.room;
    if (!state.inRoom || room == null || room.members.length < 2) {
      return const SizedBox.shrink();
    }
    final me = ref.read(roomProvider.notifier).uid;
    final others = room.members.where((m) => m.uid != me).toList();
    final more = others.length - 2;
    final shown = [
      for (final m in others.take(2))
        (m.initial, m.uid == room.starUid, m.name),
      ('You', state.isStar, 'You'),
      if (more > 0) ('+$more', false, '$more more'),
    ];
    const places = [Offset(4, 18), Offset(208, 18)];
    const you = Offset(206, 196), rest = Offset(4, 196);
    return IgnorePointer(
      child: Stack(clipBehavior: Clip.none, children: [
        for (final (i, (letter, leads, name)) in shown.indexed)
          Builder(builder: (context) {
            final at = name == 'You' && letter == 'You'
                ? you
                : letter.startsWith('+')
                    ? rest
                    : places[i];
            return Positioned(
              left: at.dx * scale,
              top: at.dy * scale,
              child: Semantics(
                label: leads
                    ? (name == 'You' ? 'You lead' : '$name leads')
                    : name == 'You'
                        ? 'You listen'
                        : '$name listens',
                child: NoorPicture(
                  shape: NoorShape.wave,
                  size: _size,
                  fill: leads ? NoorLook.ink : NoorLook.bar,
                  child: Text(letter,
                      textScaler: TextScaler.noScaling,
                      style: NoorLook.small.copyWith(
                          fontSize: letter.length > 1 ? 11 : 14,
                          fontWeight: NoorLook.strong,
                          color: leads ? NoorLook.onInk : NoorLook.ink)),
                ),
              ),
            );
          }),
      ]),
    );
  }
}
