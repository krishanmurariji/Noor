import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/library_provider.dart';
import '../../providers/library_shows_provider.dart';
import '../../providers/song_actions_provider.dart';
import '../../services/daily_message.dart' show shortTitle;
import '../../services/rooms/room.dart' show cleanText;
import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import 'noor_picture.dart';
import 'song_row.dart' show sayDone;

/// A name needs this many letters.
const kPlaylistNameLeast = 2;

/// The playlists swing out of the button at [from] (on the screen) and stand
/// around it, with "New playlist" in the middle. A tap puts [song] in, or
/// takes it out again.
///
/// "New playlist" grows into a field for the name. Its × folds it back to the
/// circle of playlists; the check makes the playlist, and a thumb goes up.
Future<void> showPlaylistRing(BuildContext context, Song song,
    {required Offset from}) async {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  final app = ProviderScope.containerOf(context, listen: false);
  final lists = app.read(playlistProvider.notifier);
  if (!lists.isLoaded) await lists.loaded;
  if (!context.mounted) return;
  final n = app.read(filledPlaylistsProvider).length;
  final still = MediaQuery.disableAnimationsOf(context);
  final chosen = await Navigator.of(context, rootNavigator: true)
      .push(PageRouteBuilder<Playlist>(
    opaque: false,
    transitionDuration: still
        ? Duration.zero
        : Duration(milliseconds: 300 + 60 * math.max(0, n - 1)),
    reverseTransitionDuration:
        still ? Duration.zero : const Duration(milliseconds: 280),
    transitionsBuilder: (_, __, ___, child) => child,
    pageBuilder: (_, open, __) => _Ring(song: song, from: from, open: open),
  ));
  if (chosen != null) {
    sayDone(overlay,
        await app.read(songActionsProvider).toggleInPlaylist(chosen, song));
  }
}

class _Ring extends ConsumerStatefulWidget {
  const _Ring({required this.song, required this.from, required this.open});
  final Song song;
  final Offset from;
  final Animation<double> open;

  @override
  ConsumerState<_Ring> createState() => _RingState();
}

class _RingState extends ConsumerState<_Ring> with TickerProviderStateMixin {
  static const _star = 54.0, _wide = 74.0, _button = 56.0;

  /// Tapped: it shows the check for a moment before everything folds back.
  String? _picked;

  // ── A new one ─────────────────────────────────────────────────────────────

  /// 0: the round button, 1: a field as wide as the screen allows.
  late final _field =
      AnimationController(vsync: this, duration: NoorLook.sheet);

  /// The thumb that goes up when it is made.
  late final _thumb = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700));
  final _name = TextEditingController();
  final _focus = FocusNode();
  bool _making = false, _saving = false;

  /// The name of the playlist that was just made.
  String? _made;

  bool get _still => MediaQuery.disableAnimationsOf(context);

  @override
  void dispose() {
    _field.dispose();
    _thumb.dispose();
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _pick(Playlist p) async {
    if (_picked != null || _making) return;
    HapticFeedback.mediumImpact();
    setState(() => _picked = p.id);
    await Future<void>.delayed(const Duration(milliseconds: 260));
    if (mounted) Navigator.pop(context, p);
  }

  void _middle(bool full) {
    if (_picked != null || _making) return;
    HapticFeedback.selectionClick();
    if (full) return Navigator.pop(context);
    setState(() => _making = true);
    _still ? _field.value = 1 : _field.animateTo(1, curve: NoorLook.ease);
    _focus.requestFocus();
  }

  /// Back to the circle of playlists. What was written is gone.
  void _cancel() {
    if (!_making || _saving) return;
    HapticFeedback.selectionClick();
    _focus.unfocus();
    void back() {
      if (!mounted) return;
      _name.clear();
      setState(() => _making = false);
    }

    if (_still) {
      _field.value = 0;
      back();
    } else {
      _field.animateBack(0, curve: NoorLook.ease).whenComplete(back);
    }
  }

  /// What is wrong with the name. Null: it can be made.
  String? _wrong(String text) {
    final name = cleanText(text, 60);
    if (name.isEmpty) return 'Name your playlist';
    if (name.runes.length < kPlaylistNameLeast) {
      return 'At least $kPlaylistNameLeast letters';
    }
    final taken = ref
        .read(filledPlaylistsProvider)
        .any((p) => p.name.trim().toLowerCase() == name.toLowerCase());
    return taken ? 'You already have one with this name' : null;
  }

  Future<void> _create() async {
    if (_saving || !_making) return;
    if (_wrong(_name.text) != null) {
      HapticFeedback.selectionClick();
      _focus.requestFocus(); // the keyboard's own "done" closed it
      return;
    }
    _saving = true;
    HapticFeedback.mediumImpact();
    final still = _still;
    final Playlist made;
    try {
      made = await ref
          .read(playlistProvider.notifier)
          .createWith(_name.text, widget.song);
    } on PlaylistLimitException {
      _saving = false;
      return;
    }
    if (!mounted) return;
    _focus.unfocus();
    setState(() => _made = made.name);
    if (still) {
      _field.value = 0;
      _thumb.value = 1;
    } else {
      unawaited(_field.animateBack(0,
          duration: NoorLook.quick, curve: Curves.easeInOut));
      unawaited(_thumb.forward());
    }
    // Long enough to be read.
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    if (mounted) Navigator.pop(context);
  }

  void _outside() {
    if (_picked != null || _made != null) return;
    if (!_making) return Navigator.pop(context);
    // A slip beside the field must not lose a name.
    _name.text.trim().isEmpty ? _cancel() : _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final lists = ref.watch(filledPlaylistsProvider);
    final n = lists.length;
    final full = n >= kMaxPlaylists;
    final screen = MediaQuery.sizeOf(context);
    final pad = MediaQuery.viewPaddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // The names may grow a little; more would run into each other.
    final text = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2);

    // A few stand in half a circle, more all the way round.
    final round = n > 5;
    final most = screen.width / 2 - _star / 2 - 8;
    final r = math.min(
        most,
        round
            ? math.max(96.0, n * 72 / (2 * math.pi))
            : math.max(96.0, (n - 1) * 78 / math.pi));
    final above = r + _star / 2 + 12, below = r + _star / 2 + 34;
    final top = pad.top + 8, bottom = screen.height - pad.bottom - 8;
    final up = round || widget.from.dy - top > above;
    final y = widget.from.dy
        .clamp(top + (up ? above : 40), bottom - (round || !up ? below : 60));
    final middle = Offset(screen.width / 2, y.toDouble());
    // The field stays clear of the keyboard, with the line under it.
    final fieldY = math.max(
        top + 40,
        math.min(
            middle.dy, screen.height - math.max(keyboard, pad.bottom) - 86));

    double angle(int i) => round
        ? -math.pi / 2 + i * 2 * math.pi / n
        : n == 1
            ? (up ? -math.pi / 2 : math.pi / 2)
            : up
                ? math.pi + i * math.pi / (n - 1)
                : math.pi - i * math.pi / (n - 1);

    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: text),
      child: PopScope(
        canPop: !_making || _made != null,
        onPopInvokedWithResult: (gone, _) {
          if (!gone) _cancel();
        },
        child: Material(
          type: MaterialType.transparency,
          child: DefaultTextStyle(
            style: NoorLook.small,
            child: AnimatedBuilder(
              animation: Listenable.merge([widget.open, _field, _thumb]),
              builder: (context, _) {
                final v = widget.open.value;
                final total = 300.0 + 60 * math.max(0, n - 1);
                // The button in the middle is there first.
                final m = Curves.easeOut.transform((v * 3).clamp(0.0, 1.0));
                final f = _field.value;
                // Made: the others do not come back out.
                final away = _made != null ? 1.0 : f;
                final spot = Offset.lerp(widget.from, middle, m)!;
                final mid = Offset(
                    spot.dx, spot.dy + (fieldY - spot.dy) * (_making ? f : 0));
                return Stack(clipBehavior: Clip.none, children: [
                  Positioned.fill(
                    child: Semantics(
                      button: true,
                      label: _making ? 'Close the keyboard' : 'Close',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _outside,
                        child: Opacity(
                            opacity: v,
                            child: ColoredBox(
                                color: NoorLook.page
                                    .withValues(alpha: .93 + .05 * away))),
                      ),
                    ),
                  ),
                  if (round)
                    Positioned(
                      left: middle.dx - r,
                      top: middle.dy - r,
                      child: IgnorePointer(
                        child: Opacity(
                          opacity: m * (1 - away),
                          child: Container(
                            width: 2 * r,
                            height: 2 * r,
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: NoorLook.line)),
                          ),
                        ),
                      ),
                    ),
                  for (final (i, p) in lists.indexed)
                    if (away < 1)
                      _playlist(p, angle(i), r, middle, v, away, i, total),
                  ..._new(full, m, f, mid, screen.width),
                ]);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _playlist(Playlist p, double target, double r, Offset middle, double v,
      double away, int i, double total) {
    // One after the other, each on a curve out of the button.
    final from = 60 * i / total, to = (60 * i + 300) / total;
    // While a new one gets its name they are folded into the button.
    final e =
        Curves.ease.transform(((v - from) / (to - from)).clamp(0.0, 1.0)) *
            (1 - away);
    final a = target * e;
    final at = Offset.lerp(widget.from, middle, e)! +
        Offset(math.cos(a), math.sin(a)) * (r * e);
    final has = p.songs.any((s) => s.isSameSongAs(widget.song));
    // While it is tapped it already shows what it will be.
    final shows = _picked == p.id ? !has : has;
    return Positioned(
      left: at.dx - _wide / 2,
      top: at.dy - _star / 2,
      width: _wide,
      child: IgnorePointer(
          ignoring: _making,
          child: ExcludeSemantics(
              excluding: _making,
              child: Opacity(
                opacity: e.clamp(0.0, 1.0),
                child: Semantics(
                  container: true,
                  button: true,
                  selected: has,
                  label: has ? 'Take out of ${p.name}' : 'Add to ${p.name}',
                  excludeSemantics: true,
                  onTap: () => _pick(p),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _pick(p),
                    child: Column(children: [
                      Transform.rotate(
                        angle: math.pi / 4 * (1 - e),
                        child: AnimatedScale(
                          scale: _picked == p.id ? 1.14 : 1,
                          duration: NoorLook.quick,
                          curve: NoorLook.ease,
                          child: Stack(alignment: Alignment.center, children: [
                            NoorPicture(
                                shape: NoorShape.star,
                                size: _star,
                                url: p.songs.firstOrNull?.thumbnailUrl ?? ''),
                            AnimatedScale(
                              scale: shows ? 1 : 0,
                              duration: NoorLook.quick,
                              curve: NoorLook.ease,
                              child: Container(
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: NoorLook.ink),
                                child: const NoorIcon(NoorGlyph.check,
                                    size: 15, color: NoorLook.onInk),
                              ),
                            ),
                          ]),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: NoorLook.small
                              .copyWith(fontSize: 11.5, color: NoorLook.ink)),
                    ]),
                  ),
                ),
              ))),
    );
  }

  /// The button in the middle, the field it grows into, the thumb it ends as,
  /// and the line under it.
  List<Widget> _new(
      bool full, double m, double f, Offset mid, double screenWidth) {
    final wide = math.min(screenWidth - 32, 380.0);
    final width = _button + (wide - _button) * f;
    final made = _made;
    final under = Positioned(
      left: mid.dx - wide / 2,
      top: mid.dy + _button / 2 + (made != null ? 22 : 5) + 4 * f,
      width: wide,
      child: IgnorePointer(
        child: Opacity(
          opacity: made != null ? _thumb.value : m,
          child: ValueListenableBuilder(
            valueListenable: _name,
            builder: (_, value, __) => Semantics(
              liveRegion: _making,
              // Before that the button itself says it.
              excludeSemantics: !_making && made == null,
              child: Text(
                  made != null
                      ? '$made is ready'
                      : _making
                          ? _wrong(value.text) ??
                              '${shortTitle(widget.song)} goes in first'
                          : full
                              ? '10 is the most'
                              : 'New playlist',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: NoorLook.small.copyWith(
                      fontSize: made != null
                          ? 17
                          : _making
                              ? 13.5
                              : 11.5,
                      fontWeight: _making && made == null
                          ? FontWeight.w400
                          : NoorLook.strong,
                      color: NoorLook.ink)),
            ),
          ),
        ),
      ),
    );

    if (made != null && f == 0) return [_thumbUp(mid), under];

    final icon = Transform.rotate(
      // A plus; an eighth of a turn further it is an ×.
      angle: math.pi / 2 * m + math.pi / 4 * f,
      child: NoorIcon(full ? NoorGlyph.close : NoorGlyph.plus,
          size: 21, color: NoorLook.onInk),
    );
    return [
      Positioned(
        left: mid.dx - width / 2,
        top: mid.dy - _button / 2,
        width: width,
        height: _button,
        child: Semantics(
          container: true,
          button: !_making,
          label: _making
              ? null
              : full
                  ? 'Close. 10 playlists is the most'
                  : 'New playlist',
          onTap: _making ? null : () => _middle(full),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: _making ? _focus.requestFocus : () => _middle(full),
            child: DecoratedBox(
              decoration: BoxDecoration(
                  color: NoorLook.ink,
                  borderRadius: BorderRadius.circular(_button / 2)),
              child: Stack(clipBehavior: Clip.hardEdge, children: [
                if (_making)
                  Positioned(
                    left: _button - 2,
                    right: _button,
                    top: 0,
                    bottom: 0,
                    child: Opacity(
                        opacity: ((f - .5) * 2).clamp(0.0, 1.0),
                        child: f > .5 ? Center(child: _writing()) : null),
                  ),
                Positioned(
                  left: 0,
                  top: 0,
                  child: Semantics(
                    button: _making,
                    label: _making ? 'Cancel' : null,
                    onTap: _making ? _cancel : null,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: _making ? _cancel : null,
                      child: SizedBox.square(
                          dimension: _button, child: Center(child: icon)),
                    ),
                  ),
                ),
                if (_making) Positioned(right: 6, top: 6, child: _check()),
              ]),
            ),
          ),
        ),
      ),
      under,
    ];
  }

  Widget _writing() {
    final style = NoorLook.body.copyWith(fontSize: 16, color: NoorLook.onInk);
    return Semantics(
      label: 'Playlist name',
      child: TextField(
        controller: _name,
        focusNode: _focus,
        autofocus: true,
        textInputAction: TextInputAction.done,
        textCapitalization: TextCapitalization.sentences,
        inputFormatters: [LengthLimitingTextInputFormatter(60)],
        onSubmitted: (_) => _create(),
        cursorColor: NoorLook.onInk,
        style: style,
        decoration: InputDecoration(
          isCollapsed: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          hintText: 'Monday morning',
          hintMaxLines: 1,
          hintStyle: style.copyWith(color: NoorLook.line),
        ),
      ),
    );
  }

  /// Pops up once the name can be used.
  Widget _check() => ValueListenableBuilder(
        valueListenable: _name,
        builder: (_, value, __) {
          final good = _wrong(value.text) == null;
          return IgnorePointer(
            ignoring: !good,
            child: ExcludeSemantics(
              excluding: !good,
              child: Semantics(
                button: true,
                label: 'Create the playlist',
                onTap: _create,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: _create,
                  child: AnimatedScale(
                    scale: good ? 1 : 0,
                    duration: _still ? Duration.zero : NoorLook.quick,
                    curve: Curves.easeOutBack,
                    child: Container(
                      width: _button - 12,
                      height: _button - 12,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                          shape: BoxShape.circle, color: NoorLook.onInk),
                      child: const NoorIcon(NoorGlyph.check,
                          size: 19, color: NoorLook.ink),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );

  /// The button grows a little, the thumb swings up in it, and a wave runs out
  /// around it.
  Widget _thumbUp(Offset mid) {
    final v = _thumb.value;
    final grow = Curves.easeOutBack.transform((v / .5).clamp(0.0, 1.0));
    final swing = Curves.elasticOut.transform(((v - .1) / .9).clamp(0.0, 1.0));
    final out = Curves.easeOut.transform(((v - .2) / .8).clamp(0.0, 1.0));
    const box = 200.0;
    return Positioned(
      left: mid.dx - box / 2,
      top: mid.dy - box / 2,
      child: IgnorePointer(
        child: SizedBox.square(
          dimension: box,
          child: Stack(alignment: Alignment.center, children: [
            if (out > 0 && out < 1)
              Opacity(
                opacity: 1 - out,
                child: CustomPaint(
                    size: Size.square(76 + 110 * out),
                    painter: const NoorRingPainter(
                        shape: NoorShape.wave, line: NoorLook.ink)),
              ),
            Transform.scale(
              scale: 1 + .36 * grow,
              child: Container(
                width: _button,
                height: _button,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                    shape: BoxShape.circle, color: NoorLook.ink),
                child: Transform.rotate(
                  angle: .9 * (1 - swing),
                  child: Transform.scale(
                    scale: swing.clamp(0.0, 1.2),
                    child: const NoorIcon(NoorGlyph.thumb,
                        size: 25, color: NoorLook.onInk),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
