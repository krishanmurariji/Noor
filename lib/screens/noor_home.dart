import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';
import '../providers/connection_provider.dart';
import '../providers/daily_provider.dart';
import '../providers/gesture_settings_provider.dart';
import '../providers/now_playing_provider.dart';
import '../providers/player_provider.dart';
import '../providers/queue_rules.dart';
import '../services/daily_message.dart';
import '../theme/noor_icons.dart';
import '../theme/noor_look.dart';
import '../theme/noor_shapes.dart';
import '../widgets/noor3/noor_buttons.dart';
import '../widgets/noor3/noor_heading.dart';
import '../widgets/noor3/noor_picture.dart';
import '../widgets/noor3/noor_spinner.dart';
import '../widgets/noor3/noor_tap.dart';
import '../widgets/noor3/noor_top.dart';
import '../widgets/noor3/play_pause.dart';
import '../widgets/noor_toast.dart';
import 'noor_dock.dart';
import 'noor_stage_scope.dart';

/// Home: one message a day and the seven songs that go with it. Nothing
/// scrolls.
class NoorHome extends ConsumerStatefulWidget {
  const NoorHome({super.key});

  @override
  ConsumerState<NoorHome> createState() => _NoorHomeState();
}

class _NoorHomeState extends ConsumerState<NoorHome> {
  static const _kSwipeUpSaid = 'noor_hint_swipe_up';

  Timer? _hint;

  @override
  void dispose() {
    _hint?.cancel();
    super.dispose();
  }

  /// Once, after the first song has started: how to open the player.
  Future<void> _swipeUpHint() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted || p.getBool(_kSwipeUpSaid) == true) return;
    _hint?.cancel();
    _hint = Timer(const Duration(milliseconds: 900), () {
      if (!mounted ||
          NoorStageScope.of(context)?.place != 0 ||
          ModalRoute.isCurrentOf(context) == false ||
          !ref.read(gestureOnProvider(NoorGesture.bottomCardSwipeUp))) {
        return; // the next song says it
      }
      unawaited(p.setBool(_kSwipeUpSaid, true));
      NoorToast.show(context, 'Swipe up to open the player');
    });
  }

  void _tap(HomeView view, Song song, {required bool middle}) {
    HapticFeedback.lightImpact();
    final now = ref.read(nowPlayingProvider);
    if (now.live && now.song == song) {
      middle
          ? ref.read(playingActionsProvider).playPause()
          : NoorStageScope.of(context)?.moveTo(1);
      return;
    }
    ref.read(playingListProvider.notifier).state = PlayingList(
        id: 'daily',
        title: view.message.replaceAll('*', ''),
        songs: view.songs);
    ref.read(playerProvider.notifier).playSong(song, queue: view.songs);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(nowPlayingProvider.select((n) => n.live && n.playing),
        (_, plays) {
      if (plays) unawaited(_swipeUpHint());
    });
    final view = ref.watch(homeViewProvider);
    final hasSong = ref.watch(nowPlayingProvider.select((n) => n.song != null));
    final stage = NoorStageScope.of(context);
    final size = MediaQuery.sizeOf(context);
    // The message is large already: on a small phone the phone's own large
    // text must not leave the covers without room.
    final small = size.width < 340 || size.height < 700;

    return NoorPull(
      least: 0,
      most: 1,
      enabled: hasSong &&
          ref.watch(gestureOnProvider(NoorGesture.bottomCardSwipeUp)),
      onDown: ref.watch(gestureOnProvider(NoorGesture.homeSwipeDownSearch))
          ? () => stage?.open(NoorPage.search)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NoorTopRow(
            action: NoorCircleButton(
              icon: NoorGlyph.settings,
              label: 'Settings',
              onTap: () => stage?.open(NoorPage.settings),
            ),
          ),
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: small ? 1 : double.infinity,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  NoorLook.gutter, 20, NoorLook.gutter, 0),
              child: ConstrainedBox(
                // Two lines, so the covers stay when it has one.
                constraints: const BoxConstraints(minHeight: 74),
                child: view.isWaiting
                    ? null
                    : NoorHeading(view.message,
                        style: NoorLook.message, balanced: true, maxLines: 3),
              ),
            ),
          ),
          Expanded(
            child: view.songs.isEmpty && !view.isWaiting
                ? _Nothing(
                    line: view.why,
                    pick: !ref.watch(connectionProvider
                        .select((c) => c == Connection.offline)))
                : _Scatter(
                    // Another message comes in afresh.
                    key: ValueKey(view.songs.map((s) => s.videoId).join(',')),
                    songs: view.songs,
                    why: view.why,
                    raised: !hasSong,
                    onTap: (song, middle) => _tap(view, song, middle: middle),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Where the covers stand in the design (393 wide), and how wide they are.
/// [y] counts from the top edge of the highest one.
typedef _Spot = ({double x, double y, double size});
const _middle = (x: 196.5, y: 143.5, size: 209.0);
const List<_Spot> _around = [
  (x: 62, y: 50, size: 88),
  (x: 330, y: 46, size: 92),
  (x: 50, y: 184, size: 72),
  (x: 344, y: 182, size: 72),
  (x: 72, y: 302, size: 84),
  (x: 322, y: 302, size: 84),
];

/// The lower edge of the two lowest ones.
const _foot = 344.0;

/// The lower edge of the ring of the middle one.
const _ring = 248.0;

class _Scatter extends StatefulWidget {
  const _Scatter({
    super.key,
    required this.songs,
    required this.why,
    required this.raised,
    required this.onTap,
  });

  /// Empty: seven blank shapes, while the message is being worked out.
  final List<Song> songs;
  final String why;

  /// No song card at the bottom, so there is more room.
  final bool raised;
  final void Function(Song song, bool middle) onTap;

  @override
  State<_Scatter> createState() => _ScatterState();
}

class _ScatterState extends State<_Scatter>
    with SingleTickerProviderStateMixin {
  static const _each = 500, _apart = 50, _all = _each + 60 + 5 * _apart;

  /// The covers appear one after another.
  late final _come = AnimationController(
      vsync: this, duration: const Duration(milliseconds: _all));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_come.isCompleted || _come.isAnimating) return;
    widget.songs.isEmpty || MediaQuery.disableAnimationsOf(context)
        ? _come.value = 1
        : _come.forward();
  }

  @override
  void dispose() {
    _come.dispose();
    super.dispose();
  }

  Widget _appear(int i, Widget child) {
    final from = i == 0 ? 0 : 60 + (i - 1) * _apart;
    final t = CurvedAnimation(
        parent: _come,
        curve:
            Interval(from / _all, (from + _each) / _all, curve: NoorLook.ease));
    return FadeTransition(
        opacity: t,
        child: ScaleTransition(scale: t.drive(_grow), child: child));
  }

  static final _grow = Tween(begin: .7, end: 1.0);

  static double _lineOf(BuildContext context, TextStyle style) =>
      MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth;
        final dock = NoorDock.height(MediaQuery.viewPaddingOf(context).bottom);
        final name = _lineOf(context, _Cover.name);
        final why = TextPainter(
          text: TextSpan(text: widget.why, style: _why),
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 2,
        )..layout(maxWidth: math.max(0, w - 2 * NoorLook.gutter));
        final whyHeight = why.height;
        why.dispose();

        // As large as the screen allows, with the song card showing: the
        // covers do not shrink when it comes.
        final free = box.maxHeight - dock;
        double fit(double under) =>
            math.min(w / 393, (free - 16 - 6 - name - under) / _foot);
        var k = fit(10 + whyHeight);
        // On a very small phone the covers need the room of the line.
        final says = k >= .55;
        if (!says) k = math.min(.55, fit(0));
        k = k.clamp(.3, 1.6);
        // Large text under the middle one can reach lower than the rest.
        while (k > .3 &&
            _ring * k +
                    _Middle.below(context, k) +
                    (says ? 10 + whyHeight : 0) >
                free - 8) {
          k -= .01;
        }
        final gap = (26 * k).clamp(10.0, 26.0);
        final height = math.max(_foot * k + 6 + name + (says ? gap : 0),
                _ring * k + _Middle.below(context, k) + (says ? 10 : 0)) +
            (says ? whyHeight : 0);
        final rest = math.max(0.0, free - height);
        final top = widget.raised
            ? (rest + NoorLook.cardPeek) * 66 / 143
            : rest * 32 / 59;
        // The two smallest go where they or their names have no room.
        final few = w < 320 || 40 * k < 6 + name;
        final still = MediaQuery.disableAnimationsOf(context);

        // On a short phone they get smaller but stay as far apart, so the names
        // do not run into the middle one.
        final wide = math.min(w / 393, math.max(k, 1.0));
        double x(double at) => w / 2 + (at - 196.5) * wide;
        // A name stays 4 px inside the screen.
        double room(double at) => math.max(
            48,
            math.min(
                math.max(108, 108 * k), 2 * math.min(x(at), w - x(at)) - 8));
        final songs = widget.songs;
        return ClipRect(
          child: Stack(clipBehavior: Clip.none, children: [
            AnimatedPositioned(
              duration:
                  still ? Duration.zero : const Duration(milliseconds: 400),
              curve: Curves.ease,
              left: 0,
              right: 0,
              top: top,
              height: height,
              child: Stack(clipBehavior: Clip.none, children: [
                // Under the others: its corners must not take their taps.
                if (songs.isEmpty)
                  _blank(x(_middle.x), _middle.y * k, 177 * k)
                else
                  _placed(
                    x(_middle.x),
                    _middle.y * k,
                    _middle.size * k,
                    below: _Middle.below(context, k),
                    child: _appear(
                      0,
                      _Middle(
                        song: songs.first,
                        size: _middle.size * k,
                        k: k,
                        // Between the two lowest covers, and their names.
                        titleRoom: 2 * (x(_middle.x) - x(72) - 42 * k) - 8,
                        singerRoom: 2 * (x(_middle.x) - x(72)) - room(72) - 8,
                        onTap: () => widget.onTap(songs.first, true),
                      ),
                    ),
                  ),
                for (final (i, spot) in _around.indexed)
                  if (!(few && (i == 2 || i == 3)))
                    if (songs.isEmpty)
                      _blank(x(spot.x), spot.y * k, spot.size * k)
                    else if (i + 1 < songs.length)
                      _placed(
                        x(spot.x),
                        spot.y * k,
                        spot.size * k,
                        below: 6 + name,
                        child: _appear(
                          i + 1,
                          _Cover(
                            song: songs[i + 1],
                            size: spot.size * k,
                            room: room(spot.x),
                            onTap: () => widget.onTap(songs[i + 1], false),
                          ),
                        ),
                      ),
                if (says)
                  Positioned(
                    left: NoorLook.gutter,
                    right: NoorLook.gutter,
                    bottom: 0,
                    child: Text(widget.why,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: _why),
                  ),
              ]),
            ),
          ]),
        );
      });

  static final _why = NoorLook.small.copyWith(fontSize: 13);

  /// A place to tap around the middle ([x], [y]) of a cover, never smaller
  /// than a finger, with [below] for the name.
  static Widget _placed(double x, double y, double size,
      {required double below, required Widget child}) {
    final tap = math.max(48.0, size);
    return Positioned(
        left: x - tap / 2,
        top: y - tap / 2,
        width: tap,
        height: (tap + size) / 2 + below,
        child: child);
  }

  static Widget _blank(double x, double y, double size) => Positioned(
      left: x - size / 2,
      top: y - size / 2,
      child: NoorPicture(
          shape: NoorShape.wave, size: size, child: const SizedBox()));
}

/// One of the six around the middle: the cover and its name.
class _Cover extends ConsumerWidget {
  const _Cover({
    required this.song,
    required this.size,
    required this.room,
    required this.onTap,
  });

  final Song song;
  final double size;

  /// The most the name is wide.
  final double room;
  final VoidCallback onTap;

  static final name = NoorLook.small.copyWith(color: NoorLook.ink);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plays =
        ref.watch(nowPlayingProvider.select((n) => n.live && n.song == song));
    final title = shortTitle(song);
    return NoorTap(
      onTap: onTap,
      radius: size / 2,
      label: plays
          ? '$title, ${song.artist}, playing. Open the player'
          : 'Play $title, ${song.artist}',
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, box) => Stack(clipBehavior: Clip.none, children: [
            Positioned(
              left: (box.maxWidth - size) / 2,
              top: math.max(0, 48 - size) / 2,
              child: NoorPicture(
                  shape: NoorShape.wave, size: size, url: song.thumbnailUrl),
            ),
            Positioned(
              left: (box.maxWidth - room) / 2,
              width: room,
              top: math.max(0, 48 - size) / 2 + size + 6,
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: plays
                      ? name.copyWith(fontWeight: NoorLook.strong)
                      : name),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The big one, with a ring, a play button on its lower edge, its name and its
/// singer.
class _Middle extends ConsumerWidget {
  const _Middle({
    required this.song,
    required this.size,
    required this.k,
    required this.titleRoom,
    required this.singerRoom,
    required this.onTap,
  });

  final Song song;
  final double size, k;

  /// The most the name and the singer are wide.
  final double titleRoom, singerRoom;
  final VoidCallback onTap;

  static final _name = NoorLook.row.copyWith(fontSize: 17, height: 22 / 17);
  static final _singer = NoorLook.small.copyWith(fontSize: 13);

  static double _button(double k) => (50 * k).clamp(32.0, 60.0);

  static double _lineOf(BuildContext context, double size, double height) =>
      MediaQuery.textScalerOf(context).scale(size) * height;

  /// From the ring's lower edge to the name, which ends above the names of the
  /// two lowest covers.
  static double _toName(BuildContext context, double k) {
    final button = _button(k) * .4;
    return math.max(button + 2, math.min(button + 20 * k, _ends(context, k)));
  }

  static double _ends(BuildContext context, double k) =>
      (_foot - _ring) * k + 6 - _lineOf(context, 17, 22 / 17);

  /// What stands under the ring.
  static double below(BuildContext context, double k) {
    return _toName(context, k) +
        _lineOf(context, 17, 22 / 17) +
        _lineOf(context, 13, 1.3);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (plays, loads) = ref.watch(nowPlayingProvider.select((n) {
      final mine = n.live && n.song == song;
      return (mine && n.playing, mine && n.loading);
    }));
    final button = _button(k);
    // Without room above those names it has to stay between them.
    final titleRoom = _ends(context, k) < _button(k) * .4 + 2
        ? math.min(this.titleRoom, singerRoom)
        : this.titleRoom;
    final title = shortTitle(song);
    return NoorTap(
      onTap: onTap,
      radius: size / 2,
      label: '${loads ? 'Loading' : plays ? 'Pause' : 'Play'} '
          '$title, ${song.artist}',
      child: ExcludeSemantics(
        child: Stack(clipBehavior: Clip.none, children: [
          NoorPicture(
              shape: NoorShape.wave,
              size: size,
              gap: 16 * k,
              url: song.thumbnailUrl),
          Positioned(
            left: (size - button) / 2,
            top: size - button * .6,
            child: Container(
              width: button,
              height: button,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                  color: NoorLook.ink, shape: BoxShape.circle),
              child: Stack(alignment: Alignment.center, children: [
                NoorPlayPause(
                    playing: plays, size: button * .38, color: NoorLook.onInk),
                if (loads)
                  NoorSpinner(
                      size: button - 8, color: NoorLook.onInk, line: 1.8),
              ]),
            ),
          ),
          Positioned(
            left: (size - titleRoom) / 2,
            width: titleRoom,
            top: size + _toName(context, k),
            child: Column(children: [
              Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: _name),
              SizedBox(
                width: singerRoom,
                child: Text(DailyPicker.firstSinger(song),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: _singer),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// No songs to show: a large empty shape and what to do.
class _Nothing extends StatelessWidget {
  const _Nothing({required this.line, required this.pick});
  final String line;

  /// With the button to pick singers: that needs the internet.
  final bool pick;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(
            bottom:
                NoorLook.barHeight(MediaQuery.viewPaddingOf(context).bottom) +
                    NoorLook.blackButtonOnPages / 2),
        child: LayoutBuilder(
          builder: (context, box) {
            // The shape gives way first.
            final size = ((box.maxHeight - 260) * .9).clamp(90.0, 220.0);
            return Align(
              alignment: const Alignment(0, -.35),
              // Only a very small phone with large text can scroll here.
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(40, 8, 40, 8),
                primary: false,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  NoorPicture(
                      shape: NoorShape.wave,
                      size: size,
                      gap: size / 5,
                      icon: NoorGlyph.search,
                      iconSize: 26),
                  const SizedBox(height: 26),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300),
                    child: Text(line,
                        textAlign: TextAlign.center,
                        style:
                            NoorLook.small.copyWith(fontSize: 14, height: 1.4)),
                  ),
                  if (pick) ...[
                    const SizedBox(height: 22),
                    NoorPill('Pick artists',
                        onTap: () =>
                            NoorStageScope.of(context)?.open(NoorPage.pick)),
                  ],
                ]),
              ),
            );
          },
        ),
      );
}
