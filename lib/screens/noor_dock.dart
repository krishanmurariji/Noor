import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/gesture_settings_provider.dart';
import '../providers/now_playing_provider.dart';
import '../providers/room_provider.dart';
import '../theme/noor_icons.dart';
import '../theme/noor_look.dart';
import '../theme/noor_shapes.dart';
import '../widgets/noor3/noor_buttons.dart';
import '../widgets/noor3/noor_picture.dart';
import '../widgets/noor3/noor_spinner.dart';
import '../widgets/noor3/noor_tap.dart';
import 'noor_stage_scope.dart';

/// The bottom of the app: the card of the song (or of the queue) that peeks
/// out, the white bar with a button on either side, and the black button in
/// its dip.
class NoorDock extends StatelessWidget {
  const NoorDock({
    super.key,
    required this.p,
    required this.place,
    required this.page,
    required this.choosing,
    required this.onCentre,
    required this.onCentreTwice,
    required this.onCentreHeld,
  });

  /// Where the sheets are now, from 0 to 2.
  final Animation<double> p;

  /// Where they rest (or go): 0 page, 1 player, 2 queue.
  final int place;
  final NoorPage page;

  /// The play mode being chosen on the black button.
  final NoorPlayMode? choosing;

  final VoidCallback onCentre, onCentreTwice, onCentreHeld;

  static double height(double bottomInset) =>
      NoorLook.barHeight(bottomInset) + NoorLook.cardPeek;

  @override
  Widget build(BuildContext context) {
    final bar = NoorLook.barHeight(MediaQuery.viewPaddingOf(context).bottom);
    // A button never points at the open page: it turns into Home there.
    final left = page == NoorPage.library || page == NoorPage.list
        ? NoorPage.home
        : NoorPage.library;
    final right = page == NoorPage.singers ||
            page == NoorPage.singer ||
            page == NoorPage.songs
        ? NoorPage.home
        : NoorPage.singers;

    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth;
      final middle = width < 340 ? width * .2 : 78.0;
      return SizedBox(
        height: bar + NoorLook.cardPeek,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(child: _Card(p: p, seen: page.dock)),
          Positioned(
            left: 0,
            right: 0,
            top: NoorLook.cardPeek,
            height: bar,
            // The bar keeps touches from the page behind it.
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: () {},
              child: const RepaintBoundary(
                child: CustomPaint(painter: NoorBarPainter(NoorLook.bar)),
              ),
            ),
          ),
          Positioned(
              left: middle - 52,
              top: NoorLook.cardPeek + 8,
              child: _SideButton(left)),
          Positioned(
              left: width - middle - 52,
              top: NoorLook.cardPeek + 8,
              child: _SideButton(right)),
          if (choosing != null)
            Positioned(
              left: width / 2 - 56,
              width: 112,
              top: NoorLook.cardPeek + 42,
              child: ExcludeSemantics(
                child: Text(choosing!.title,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: NoorLook.small.copyWith(
                        fontSize: 12,
                        fontWeight: NoorLook.strong,
                        color: NoorLook.ink)),
              ),
            ),
          Positioned(
            left: width / 2 - NoorLook.blackButton / 2,
            top: NoorLook.cardPeek + 1 - NoorLook.blackButton / 2,
            child: _CentreButton(
              player: place >= 1,
              listens: page == NoorPage.search,
              choosing: choosing,
              onTap: onCentre,
              onTwice: onCentreTwice,
              onHeld: onCentreHeld,
            ),
          ),
        ]),
      );
    });
  }
}

class _SideButton extends StatelessWidget {
  const _SideButton(this.page);
  final NoorPage page;

  @override
  Widget build(BuildContext context) {
    final (icon, name) = switch (page) {
      NoorPage.library => (NoorGlyph.library, 'Library'),
      NoorPage.singers => (NoorGlyph.singers, 'Singers'),
      _ => (NoorGlyph.home, 'Home'),
    };
    return NoorTap(
      onTap: () {
        HapticFeedback.selectionClick();
        NoorStageScope.of(context)?.open(page);
      },
      radius: 20,
      child: SizedBox(
        width: 104,
        height: 68,
        // Large text: a little less room between the two, not a cut name.
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          NoorIcon(icon, size: 21, color: NoorLook.ink),
          const SizedBox(height: 4),
          Text(name,
              maxLines: 1,
              style:
                  NoorLook.small.copyWith(fontSize: 12, color: NoorLook.ink)),
        ]),
      ),
    );
  }
}

// ── The black button ──────────────────────────────────────────────────────

class _CentreButton extends ConsumerStatefulWidget {
  const _CentreButton({
    required this.player,
    required this.listens,
    required this.choosing,
    required this.onTap,
    required this.onTwice,
    required this.onHeld,
  });

  /// It plays and pauses; on a page it searches.
  final bool player;

  /// On the page Search it listens.
  final bool listens;
  final NoorPlayMode? choosing;
  final VoidCallback onTap, onTwice, onHeld;

  @override
  ConsumerState<_CentreButton> createState() => _CentreButtonState();
}

class _CentreButtonState extends ConsumerState<_CentreButton> {
  bool _down = false;

  /// Runs while a first tap waits for a second one.
  Timer? _second;

  @override
  void didUpdateWidget(_CentreButton old) {
    super.didUpdateWidget(old);
    // The player closed in between: that tap is over.
    if (!widget.player) _forget();
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  void _forget() {
    _second?.cancel();
    _second = null;
  }

  void _tapped() {
    setState(() => _down = false);
    if (!widget.player) return widget.onTap(); // nothing to wait for
    if (_second != null) {
      _forget();
      return widget.onTwice();
    }
    _second = Timer(NoorLook.doubleTapButton, () {
      _second = null;
      widget.onTap();
    });
  }

  void _held() {
    _forget();
    setState(() => _down = false);
    HapticFeedback.mediumImpact();
    widget.onHeld();
  }

  @override
  Widget build(BuildContext context) {
    final mode = widget.choosing;
    final (playing, loading) =
        ref.watch(nowPlayingProvider.select((n) => (n.playing, n.loading)));
    final light = mode != null;
    final color = light ? NoorLook.ink : NoorLook.onInk;

    final Widget icon;
    final String label;
    if (mode != null) {
      icon = NoorIcon(noorModeIcon(mode), size: 25, color: color);
      label = 'Play mode, ${mode.title}. Tap for the next one';
    } else if (!widget.player) {
      icon = NoorIcon(widget.listens ? NoorGlyph.mic : NoorGlyph.search,
          size: 23, color: color);
      label = widget.listens ? 'Search by voice' : 'Search';
    } else if (loading) {
      icon = NoorSpinner(size: 26, color: color);
      label = 'Loading';
    } else {
      icon = NoorIcon(playing ? NoorGlyph.pause : NoorGlyph.play,
          size: 25, color: color);
      label = playing ? 'Pause' : 'Play';
    }

    final scale = _down
        ? .8
        : light
            ? 1.08
            : widget.player
                ? 1.0
                : NoorLook.blackButtonOnPages / NoorLook.blackButton;

    return Semantics(
      container: true,
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: widget.onTap,
      customSemanticsActions: widget.player
          ? {
              CustomSemanticsAction(
                      label: light ? 'Save play mode' : 'Play mode'):
                  widget.onTwice,
              const CustomSemanticsAction(label: 'Search'): widget.onHeld,
            }
          : null,
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        gestures: {
          TapGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  TapGestureRecognizer.new,
                  (r) => r
                    ..onTapDown = ((_) => setState(() => _down = true))
                    ..onTapCancel = (() => setState(() => _down = false))
                    ..onTap = _tapped),
          if (widget.player)
            LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<
                    LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(duration: NoorLook.holdButton),
                (r) => r
                  // The black circle stays pressed in until the hold counts.
                  ..onLongPressDown = ((_) => setState(() => _down = true))
                  ..onLongPressCancel = (() => setState(() => _down = false))
                  ..onLongPress = _held),
        },
        child: AnimatedScale(
          scale: scale,
          duration: NoorLook.quick,
          child: AnimatedContainer(
            duration: NoorLook.switchTime,
            width: NoorLook.blackButton,
            height: NoorLook.blackButton,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: light ? NoorLook.bar : NoorLook.ink,
              border: Border.all(color: NoorLook.ink, width: 2),
            ),
            child: icon,
          ),
        ),
      ),
    );
  }
}

NoorGlyph noorModeIcon(NoorPlayMode mode) => switch (mode) {
      NoorPlayMode.inOrder => NoorGlyph.inOrder,
      NoorPlayMode.shuffle => NoorGlyph.shuffle,
      NoorPlayMode.repeatSong => NoorGlyph.repeatOne,
    };

// ── The cards ─────────────────────────────────────────────────────────────

/// The song on the page, the next song in the player: one card whose contents
/// change half way.
class _Card extends ConsumerWidget {
  const _Card({required this.p, required this.seen});
  final Animation<double> p;
  final bool seen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(nowPlayingProvider.select((n) => n.song != null))) {
      return const SizedBox.shrink();
    }
    final song = _SongCard(seen: seen);
    const queue = _QueueCard();
    return AnimatedBuilder(
      animation: p,
      builder: (context, _) {
        final u = math.min(p.value, 1.0), t = math.max(0.0, p.value - 1);
        return Transform.translate(
          offset: Offset(0, 130 * t),
          child: Container(
            alignment: Alignment.topCenter,
            decoration: const BoxDecoration(
              color: NoorLook.panel,
              borderRadius: BorderRadius.vertical(top: NoorLook.sheetCorner),
            ),
            child: SizedBox(
              height: 73,
              child: u < .5
                  ? Opacity(opacity: 1 - 2 * u, child: song)
                  : IgnorePointer(
                      ignoring: t > .5,
                      child: ExcludeSemantics(
                        excluding: t > .5,
                        child: Opacity(opacity: 2 * u - 1, child: queue),
                      ),
                    ),
            ),
          ),
        );
      },
    );
  }
}

/// Two lines of a card, one of them the name.
class _Lines extends StatelessWidget {
  const _Lines(
      {required this.name, required this.line, this.lineFirst = false});
  final String name, line;
  final bool lineFirst;

  @override
  Widget build(BuildContext context) {
    final lines = [
      Text(name,
          maxLines: 1, overflow: TextOverflow.ellipsis, style: NoorLook.row),
      Text(line,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NoorLook.small.copyWith(color: NoorLook.softOnPanel)),
    ];
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: lineFirst ? lines.reversed.toList() : lines,
    );
  }
}

class _SongCard extends ConsumerStatefulWidget {
  const _SongCard({required this.seen});

  /// The dock is on the screen: only then the ring moves.
  final bool seen;

  @override
  ConsumerState<_SongCard> createState() => _SongCardState();
}

class _SongCardState extends ConsumerState<_SongCard>
    with SingleTickerProviderStateMixin {
  /// How far the card is slid aside, in px. At [_gone] it has faded away.
  late final AnimationController _x =
      AnimationController.unbounded(vsync: this);
  static const _gone = 120.0;
  double _dx = 0;
  bool _changing = false;

  @override
  void dispose() {
    _x.dispose();
    super.dispose();
  }

  Future<void> _end(DragEndDetails d) async {
    if (_changing) return;
    final speed = d.primaryVelocity ?? 0;
    final far = _dx.abs() > NoorLook.dragFar ||
        (_dx.abs() > NoorLook.flickFar && speed.abs() > 300 && speed * _dx > 0);
    final by = _dx < 0 ? 1 : -1;
    final guest = ref.read(roomProvider).isListener;
    if (!far || guest) {
      if (far) ref.read(playingActionsProvider).step(by); // says who picks
      _x.animateTo(0, duration: NoorLook.quick, curve: NoorLook.ease);
      return;
    }
    _changing = true;
    HapticFeedback.selectionClick();
    await _x.animateTo(-by * _gone,
        duration: const Duration(milliseconds: 190), curve: Curves.easeOut);
    if (!mounted) return;
    ref.read(playingActionsProvider).step(by);
    // The next song comes in from the other side.
    _x.value = by * _gone;
    _changing = false;
    _x.animateTo(0,
        duration: const Duration(milliseconds: 280), curve: NoorLook.ease);
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(nowPlayingProvider);
    final song = now.song;
    if (song == null) return const SizedBox.shrink();
    final slides = ref.watch(gestureOnProvider(NoorGesture.bottomCardSwipe));
    final lifts = ref.watch(gestureOnProvider(NoorGesture.bottomCardSwipeUp));

    final card = Padding(
      // The button takes 2 px more than it shows.
      padding: const EdgeInsets.only(left: 20, right: 18),
      child: Row(children: [
        Expanded(
          child: NoorTap(
            onTap: () => NoorStageScope.of(context)?.moveTo(1),
            label: 'Open the player',
            radius: 26,
            child: SizedBox(
              height: 72,
              child: Row(children: [
                SizedBox.square(
                  dimension: 52,
                  child: Stack(alignment: Alignment.center, children: [
                    Positioned.fill(child: _CardRing(moving: widget.seen)),
                    NoorPicture(
                        shape: now.playing ? NoorShape.wave : NoorShape.round,
                        size: 42,
                        url: song.thumbnailUrl),
                  ]),
                ),
                const SizedBox(width: 14),
                Expanded(child: _Lines(name: song.title, line: now.line)),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 10),
        if (now.loading)
          Semantics(
            label: 'Loading',
            child: Container(
              width: 44,
              height: 44,
              margin: const EdgeInsets.all(2),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: NoorLook.lineOnPanel)),
              child: const NoorSpinner(size: 18, color: NoorLook.ink),
            ),
          )
        else
          NoorCircleButton(
            icon: now.playing ? NoorGlyph.pause : NoorGlyph.play,
            label: now.playing ? 'Pause' : 'Play',
            size: 44,
            iconSize: 16,
            line: NoorLook.lineOnPanel,
            onTap: () {
              HapticFeedback.lightImpact();
              ref.read(playingActionsProvider).playPause();
            },
          ),
      ]),
    );

    return NoorPull(
      least: 0,
      most: 1,
      enabled: lifts,
      child: GestureDetector(
        excludeFromSemantics: true,
        onHorizontalDragStart: slides ? (_) => _dx = 0 : null,
        onHorizontalDragUpdate: slides
            ? (d) {
                if (_changing) return;
                _dx += d.primaryDelta ?? 0;
                _x.value = _dx * .6;
              }
            : null,
        onHorizontalDragEnd: slides ? _end : null,
        child: AnimatedBuilder(
          animation: _x,
          child: card,
          builder: (_, child) => Opacity(
            opacity: 1 - (_x.value.abs() / _gone).clamp(0.0, 1.0),
            child:
                Transform.translate(offset: Offset(_x.value, 0), child: child),
          ),
        ),
      ),
    );
  }
}

/// How far the song is, as a thin ring around its cover.
class _CardRing extends ConsumerWidget {
  const _CardRing({required this.moving});
  final bool moving;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(nowPlayingProvider.select((n) => n.playing));
    return RepaintBoundary(
      child: CustomPaint(
        painter: NoorRingPainter(
          shape: NoorShape.wave,
          line: NoorLook.lineOnPanel,
          ink: NoorLook.ink,
          inkWidth: 1.7,
          wave: playing ? kNoorWave : 0,
          played: moving ? ref.watch(songPlaceProvider).fraction : 0,
        ),
      ),
    );
  }
}

/// The next song, above the bar while the player is open. Never more than
/// one: the rest is in the queue it opens.
class _QueueCard extends ConsumerWidget {
  const _QueueCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(playModeProvider);
    final repeats = mode == NoorPlayMode.repeatSong;
    final next = repeats
        ? ref.watch(nowPlayingProvider.select((n) => n.song))
        : ref.watch(upcomingProvider.select((l) => l.isEmpty ? null : l.first));
    return NoorPull(
      least: 1,
      most: 2,
      child: NoorTap(
        onTap: () => NoorStageScope.of(context)?.moveTo(2),
        label: 'Open the queue',
        radius: 26,
        around: const EdgeInsets.symmetric(horizontal: 20),
        child: SizedBox(
          height: 72,
          child: Row(children: [
            NoorPicture(
                shape: NoorShape.wave,
                size: 46,
                url: next?.thumbnailUrl ?? '',
                icon: next == null ? NoorGlyph.queue : null),
            const SizedBox(width: 14),
            Expanded(
              child: _Lines(
                  lineFirst: true,
                  line: repeats ? 'Repeating' : 'Queue',
                  name: next?.title ?? 'Nothing after this song'),
            ),
            const SizedBox(width: 14),
            NoorIcon(
                mode == NoorPlayMode.inOrder
                    ? NoorGlyph.queue
                    : noorModeIcon(mode),
                size: 20,
                color: NoorLook.ink),
          ]),
        ),
      ),
    );
  }
}
