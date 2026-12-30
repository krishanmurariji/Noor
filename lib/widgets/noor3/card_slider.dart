import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../theme/noor_artwork.dart';
import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import 'noor_picture.dart';
import 'noor_tap.dart';

/// One list of the Library.
class NoorCardItem {
  const NoorCardItem(
      {required this.id,
      required this.name,
      required this.icon,
      this.line = '',
      this.url = '',
      this.plays = true,
      this.onRemove});
  final String id, name, line, url;
  final NoorGlyph icon;

  /// It has songs, or an album that will have them in a moment.
  final bool plays;

  /// Null: it always stays (History, Liked songs, Local music).
  final VoidCallback? onRemove;
}

/// Wide cards side by side, each with the picture and the name of a list. The
/// edge of the next one looks in from the right; they follow the finger, and
/// after the last comes the first. The one in front has a button to play it.
///
/// Hold a card and all become narrow: drag it to its new place.
class NoorCardSlider extends StatefulWidget {
  const NoorCardSlider({
    super.key,
    required this.items,
    required this.open,
    required this.onOpen,
    required this.onOrder,
    required this.onHeld,
    this.onPlay,
  });

  final List<NoorCardItem> items;
  final int open;
  final void Function(String id) onOpen;
  final void Function(List<String> ids) onOrder;

  /// The card a finger holds, or null. The page shows where to delete it.
  final void Function(NoorCardItem?) onHeld;

  /// For the open one; null while its songs are not there yet.
  final VoidCallback? onPlay;

  static const gap = 12.0, side = NoorLook.gutter;

  /// Of a card, on a screen (or a part of it) so wide.
  static double wideFor(double room) => math.min(room * .86, 420);
  static double _cardFor(double room) =>
      (wideFor(room) * .31).clamp(100.0, 130.0);

  /// With the button that hangs out below.
  static double heightFor(double room) => _cardFor(room) + NoorCardShape.below;

  /// While one is held.
  static const narrow = 48.0, narrowGap = 12.0;

  @override
  State<NoorCardSlider> createState() => NoorCardSliderState();
}

class NoorCardSliderState extends State<NoorCardSlider> {
  final _scroll = ScrollController();

  /// Pages go on without end in both directions; page p shows item p % n.
  PageController? _pages;
  int _at = 0;

  /// Where it slides by itself. The pages it passes are not opened.
  int? _target;

  /// Other lists or another order: the pages begin anew.
  int _era = 0;

  /// The order while a finger moves one.
  List<String>? _order;
  String? _held;
  double _finger = 0, _anchor = 0;
  int _heldAt = 0;
  Timer? _edge;

  int get _n => widget.items.length;

  /// How high a card is.
  double _high = 0;

  @override
  void initState() {
    super.initState();
    _at = _n * 1000 + widget.open;
  }

  @override
  void didUpdateWidget(NoorCardSlider old) {
    super.didUpdateWidget(old);
    if (!listEquals([for (final i in old.items) i.id],
        [for (final i in widget.items) i.id])) {
      _anew();
      return;
    }
    if (_at % _n == widget.open) return;
    // Opened from somewhere else: the short way round.
    final by = (widget.open - _at) % _n;
    final to = _at + (by > _n / 2 ? by - _n : by);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && to % _n == widget.open) _go(to, jump: by != 1);
    });
  }

  void _anew() {
    _at = _n * 1000 + widget.open;
    _target = null;
    _era++;
    _forget();
  }

  void _forget() {
    final old = _pages;
    _pages = null;
    // The page view that uses it is still there in this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  @override
  void dispose() {
    _edge?.cancel();
    _scroll.dispose();
    _pages?.dispose();
    super.dispose();
  }

  /// A swipe on the songs: the next card, or the one before.
  void step(int by) {
    if (_n < 2 || _order != null) return;
    _go(_at + by);
    _opened();
  }

  void _opened() => widget.onOpen(widget.items[_at % _n].id);

  void _go(int page, {bool jump = false}) {
    setState(() => _at = page);
    final pages = _pages;
    if (pages == null || !pages.hasClients) return;
    _target = page;
    if (jump || MediaQuery.disableAnimationsOf(context)) {
      pages.jumpToPage(page);
      _target = null;
      return;
    }
    pages
        .animateToPage(page,
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic)
        .whenComplete(() {
      if (_target == page) _target = null;
    });
  }

  /// The card in front is another one now.
  void _front(int page) {
    if (_target != null || page == _at) return;
    setState(() => _at = page);
    _opened();
  }

  void _lift(NoorCardItem item) {
    final box = context.findRenderObject()! as RenderBox;
    setState(() {
      _held = item.id;
      _order = [for (final i in widget.items) i.id];
      _heldAt = _order!.indexOf(item.id);
      _anchor = _finger - box.localToGlobal(Offset.zero).dx;
    });
    widget.onHeld(item);
    // Held near a side, a long row goes on under the finger.
    _edge = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!_scroll.hasClients || !mounted) return;
      final width = MediaQuery.sizeOf(context).width;
      final by = _finger < 44
          ? -5.0
          : _finger > width - 44
              ? 5.0
              : 0.0;
      final at = _scroll.position;
      final to = (at.pixels + by).clamp(0.0, at.maxScrollExtent);
      if (by != 0 && to != at.pixels) _scroll.jumpTo(to);
    });
  }

  void _over(String id) {
    final order = _order, held = _held;
    if (order == null || held == null || held == id) return;
    HapticFeedback.selectionClick();
    final to = order.indexOf(id);
    setState(() => order
      ..remove(held)
      ..insert(to, held));
  }

  void _drop() {
    _edge?.cancel();
    final order = _order;
    if (order == null) return;
    if (!mounted) return;
    setState(() => _order = _held = null);
    widget.onHeld(null);
    widget.onOrder(order);
  }

  /// TalkBack's way to move one.
  void _step(String id, int by) {
    final ids = [for (final i in widget.items) i.id];
    final at = ids.indexOf(id);
    if (at + by < 0 || at + by >= ids.length) return;
    ids.insert(at + by, ids.removeAt(at));
    widget.onOrder(ids);
  }

  @override
  Widget build(BuildContext context) {
    final moving = _order != null;
    return LayoutBuilder(builder: (context, box) {
      _high = NoorCardSlider._cardFor(box.maxWidth);
      return SizedBox(
        height: NoorCardSlider.heightFor(box.maxWidth),
        child: Stack(clipBehavior: Clip.none, children: [
          // The cards stay under the narrow ones: the finger holds one of
          // them.
          Positioned.fill(
            child: IgnorePointer(
              ignoring: moving,
              child: ExcludeSemantics(
                excluding: moving,
                child: AnimatedOpacity(
                  opacity: moving ? 0 : 1,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : NoorLook.quick,
                  child: _cards(box.maxWidth),
                ),
              ),
            ),
          ),
          if (moving)
            Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: _high,
                child: _row(box.maxWidth)),
        ]),
      );
    });
  }

  Widget _cards(double room) {
    const side = NoorCardSlider.side, gap = NoorCardSlider.gap;
    if (_n == 1) {
      return Padding(
          padding: const EdgeInsets.symmetric(horizontal: side),
          child: _card(0));
    }
    // The edge of the next one stays on the screen.
    final step = NoorCardSlider.wideFor(room) + gap;
    // A page view puts the page in its middle. It begins so far left of the
    // screen that its middle is where the open card belongs.
    final before = math.max(0.0, room - step - 2 * (side - gap / 2));
    final wide = room + before;
    final part = step / wide;
    if (_pages != null && (_pages!.viewportFraction - part).abs() > .0001) {
      _target = null;
      _era++;
      _forget();
    }
    final pages =
        _pages ??= PageController(initialPage: _at, viewportFraction: part);
    return Stack(clipBehavior: Clip.none, children: [
      Positioned(
        left: -before,
        top: 0,
        bottom: 0,
        width: wide,
        child: NotificationListener<ScrollEndNotification>(
          onNotification: (_) {
            // Caught by a finger on its way and brought back.
            final page = pages.hasClients ? pages.page?.round() : null;
            if (page != null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && identical(pages, _pages)) _front(page);
              });
            }
            return false;
          },
          child: PageView.builder(
            key: ValueKey(_era),
            controller: pages,
            onPageChanged: _front,
            itemBuilder: (_, p) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: gap / 2),
              child: ExcludeSemantics(
                // Off the screen, or there a second time.
                excluding: p != _at && p != _at + 1,
                child: AnimatedBuilder(
                    animation: pages, builder: (_, __) => _card(p, pages)),
              ),
            ),
          ),
        ),
      ),
    ]);
  }

  /// How far the card is from the front, in cards. Without movements it is
  /// either there or not.
  double _far(int page, PageController? pages) {
    if (pages == null || _n == 1) return 0;
    if (MediaQuery.disableAnimationsOf(context)) {
      return (page - _at).clamp(-1, 1).toDouble();
    }
    // Before the first layout nobody knows.
    final now = pages.hasClients && pages.position.haveDimensions
        ? pages.page ?? _at.toDouble()
        : _at.toDouble();
    return page - now;
  }

  Widget _card(int page, [PageController? pages]) {
    final i = page % _n;
    final item = widget.items[i];
    final isOpen = i == widget.open && (_n == 1 || page == _at);
    void open() {
      if (_n == 1 || page == _at) return;
      _go(page);
      _opened();
    }

    return LongPressDraggable<String>(
      data: item.id,
      maxSimultaneousDrags: _n > 1 || item.onRemove != null ? 1 : 0,
      delay: const Duration(milliseconds: 380),
      dragAnchorStrategy: (_, __, ___) =>
          Offset(NoorCardSlider.narrow / 2, _high / 2),
      onDragStarted: () => _lift(item),
      onDragUpdate: (d) => _finger = d.globalPosition.dx,
      onDragEnd: (_) => _drop(),
      feedback: SizedBox(
        width: NoorCardSlider.narrow,
        height: _high,
        child: _Narrow(item),
      ),
      child: Listener(
        onPointerDown: (e) => _finger = e.position.dx,
        child: _Card(
          item: item,
          far: _far(page, pages),
          high: _high,
          open: isOpen,
          onOpen: open,
          onPlay: isOpen ? widget.onPlay : null,
          actions: {
            if (i > 0)
              const CustomSemanticsAction(label: 'Move left'): () =>
                  _step(item.id, -1),
            if (i < _n - 1)
              const CustomSemanticsAction(label: 'Move right'): () =>
                  _step(item.id, 1),
            if (item.onRemove case final remove?)
              const CustomSemanticsAction(label: 'Delete'): remove,
          },
        ),
      ),
    );
  }

  /// All lists, narrow, to put the held one between them.
  Widget _row(double width) {
    const step = NoorCardSlider.narrow + NoorCardSlider.narrowGap;
    const side = 14.0;
    final byId = {for (final i in widget.items) i.id: i};
    final shown = [
      for (final id in _order!)
        if (byId.remove(id) case final item?) item,
      ...byId.values,
    ];
    final still = MediaQuery.disableAnimationsOf(context);
    return SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: side),
      child: Row(children: [
        // They gather round the held one, whose place stays under the finger.
        SizedBox(
          width: (_anchor - side - _heldAt * step - step / 2)
              .clamp(0.0, math.max(0.0, width - 2 * side - _n * step)),
        ),
        for (final item in shown)
          DragTarget<String>(
            key: ValueKey(item.id),
            onWillAcceptWithDetails: (d) {
              if (d.data == item.id) return false;
              _over(item.id);
              return true;
            },
            builder: (_, __, ___) => Semantics(
              label: item.name,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: NoorCardSlider.narrowGap / 2),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: still ? 1 : 0, end: 1),
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, child) => Opacity(
                      opacity: v * (_held == item.id ? .25 : 1),
                      child: Transform.scale(scale: .8 + .2 * v, child: child)),
                  child: SizedBox(
                      width: NoorCardSlider.narrow,
                      height: _high,
                      child: _Narrow(item)),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// How the card looks on its way: [far] is 0 in front, 1 one place to the
/// right, -1 one to the left. The card in front opens at the bottom and its
/// button comes up into the gap; a card that leaves closes again. Its picture
/// moves slower than the card, as if it lay behind it.
class _Card extends StatelessWidget {
  const _Card(
      {required this.item,
      required this.far,
      required this.high,
      required this.open,
      required this.onOpen,
      required this.onPlay,
      required this.actions});
  final NoorCardItem item;
  final double far, high;
  final bool open;
  final VoidCallback onOpen;
  final VoidCallback? onPlay;
  final Map<CustomSemanticsAction, VoidCallback> actions;

  /// Dark where the name is, so white can be read on any picture.
  static const _dark = LinearGradient(
      stops: [0, .62, 1],
      colors: [Color(0xA8000000), Color(0x80000000), Color(0x1F000000)]);

  /// How far the picture lags behind.
  static const _lag = 34.0;

  @override
  Widget build(BuildContext context) {
    final picture = item.url.isNotEmpty;
    final away = far.abs().clamp(0.0, 1.0);
    final up = item.plays
        ? Curves.easeOutCubic.transform((1 - away * 1.7).clamp(0.0, 1.0))
        : 0.0;
    final long = item.name.length > 13;
    final name = ExcludeSemantics(
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.5,
        child: Text(item.name,
            maxLines: long ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: NoorLook.section.copyWith(
                fontSize: long ? 22 : 30,
                height: 1.15,
                letterSpacing: long ? -.4 : -.8,
                fontWeight: FontWeight.w500,
                color: picture ? NoorLook.onInk : NoorLook.ink)),
      ),
    );
    final body = Stack(fit: StackFit.expand, children: [
      const ColoredBox(color: NoorLook.raised),
      if (picture) ...[
        Positioned(
          left: -_lag,
          right: -_lag,
          top: 0,
          bottom: 0,
          child: Transform.translate(
              offset: Offset(-far.clamp(-1.0, 1.0) * _lag, 0),
              child: RepaintBoundary(child: NoorArtwork(url: item.url))),
        ),
        const DecoratedBox(decoration: BoxDecoration(gradient: _dark)),
      ],
      Positioned(
        left: picture ? 22 : 16,
        right: item.plays ? 98 : 20,
        top: 6,
        bottom: 6,
        child: Transform.translate(
          offset: Offset(far.clamp(-1.0, 1.0) * 46, 0),
          child: Opacity(
            opacity: 1 - away,
            child: Row(children: [
              if (!picture) ...[
                ExcludeSemantics(
                  child: NoorPicture(
                      shape: NoorShape.wave,
                      size: 62,
                      fill: NoorLook.page,
                      icon: item.icon,
                      iconSize: 23),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                // A short name is whole, if need be smaller.
                child: long
                    ? name
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: name),
              ),
            ]),
          ),
        ),
      ),
    ]);
    return Transform.scale(
      // The one that leaves sinks back a little.
      scale: far < 0 ? 1 - .1 * away : 1 - .04 * away,
      child: LayoutBuilder(
        builder: (context, box) {
          final middle = NoorCardShape.button(Size(box.maxWidth, high), up);
          return Stack(clipBehavior: Clip.none, children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: high,
              child: Semantics(
                container: true,
                button: true,
                selected: open,
                label: item.name,
                value: item.line,
                onTap: onOpen,
                customSemanticsActions: actions,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: onOpen,
                  child: ClipPath(clipper: NoorCardShape(up), child: body),
                ),
              ),
            ),
            if (up > 0)
              Positioned(
                left: middle.dx - 24,
                top: middle.dy - 24,
                child: Transform.scale(
                    scale: up, child: _Play(open: open, onTap: onPlay)),
              ),
          ]);
        },
      ),
    );
  }
}

/// A card with round corners. At [up] = 1 its lower edge makes room for the
/// round button, in one soft line; at 0 the edge is straight.
class NoorCardShape extends CustomClipper<Path> {
  const NoorCardShape(this.up);
  final double up;

  /// The corners, the gap for the button, and how soft its two ends are.
  static const corner = 22.0, gap = 30.0, soft = 8.0;

  /// How far the button hangs out below the card.
  static const below = 12.0;

  /// The middle of the button. It comes up from under the card.
  static Offset button(Size card, double up) =>
      Offset(card.width - 60, card.height - 24 + below + 20 * (1 - up));

  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height;
    const round = Radius.circular(corner);
    final path = Path()
      ..moveTo(corner, 0)
      ..lineTo(w - corner, 0)
      ..arcToPoint(Offset(w, corner), radius: round)
      ..lineTo(w, h - corner)
      ..arcToPoint(Offset(w - corner, h), radius: round);
    final c = button(size, up);
    // A small circle on the edge touches the gap from outside: there the line
    // goes over from one to the other.
    final dy = h - soft - c.dy;
    final wide = gap * up, reach = wide + soft;
    if (up > 0 && dy > -reach) {
      final dx = math.sqrt(reach * reach - dy * dy);
      const small = Radius.circular(soft);
      final on = wide / reach;
      path
        ..lineTo(c.dx + dx, h)
        ..arcToPoint(c + Offset(dx, dy) * on, radius: small)
        ..arcToPoint(c + Offset(-dx, dy) * on,
            radius: Radius.circular(wide), largeArc: dy > 0, clockwise: false)
        ..arcToPoint(Offset(c.dx - dx, h), radius: small);
    }
    return path
      ..lineTo(corner, h)
      ..arcToPoint(Offset(0, h - corner), radius: round)
      ..lineTo(0, corner)
      ..arcToPoint(const Offset(corner, 0), radius: round)
      ..close();
  }

  @override
  bool shouldReclip(NoorCardShape old) => old.up != up;
}

/// Play, in the gap of the card. Only the card in front can be played.
class _Play extends StatelessWidget {
  const _Play({required this.open, required this.onTap});
  final bool open;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final drawing = Container(
      width: 48,
      height: 48,
      alignment: Alignment.center,
      decoration:
          const BoxDecoration(shape: BoxShape.circle, color: NoorLook.ink),
      child: const Padding(
        padding: EdgeInsets.only(left: 2),
        child: NoorIcon(NoorGlyph.play, size: 16, color: NoorLook.onInk),
      ),
    );
    if (!open) return IgnorePointer(child: ExcludeSemantics(child: drawing));
    return NoorTap(onTap: onTap, label: 'Play', radius: 24, child: drawing);
  }
}

class _Narrow extends StatelessWidget {
  const _Narrow(this.item);
  final NoorCardItem item;

  @override
  Widget build(BuildContext context) {
    const round = BorderRadius.all(Radius.circular(NoorCardSlider.narrow / 2));
    return ExcludeSemantics(
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration:
            const BoxDecoration(color: NoorLook.raised, borderRadius: round),
        foregroundDecoration: BoxDecoration(
            borderRadius: round, border: Border.all(color: NoorLook.line)),
        child: Stack(fit: StackFit.expand, children: [
          if (item.url.isNotEmpty) NoorArtwork(url: item.url),
          // Small in the corner: the picture is what counts.
          Positioned(
            left: 5,
            bottom: 5,
            child: NoorPicture(
                shape: NoorShape.wave,
                size: 36,
                fill: NoorLook.page,
                icon: item.icon,
                iconSize: 15),
          ),
        ]),
      ),
    );
  }
}
