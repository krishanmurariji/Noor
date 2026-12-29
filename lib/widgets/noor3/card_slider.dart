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

/// Large cards side by side, each with the picture and the name of a list. A
/// part of the next one looks in from the right; it follows the finger, and
/// after the last comes the first.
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
    this.line,
    this.onPlay,
    this.onShuffle,
  });

  final List<NoorCardItem> items;
  final int open;
  final void Function(String id) onOpen;
  final void Function(List<String> ids) onOrder;

  /// The card a finger holds, or null. The page shows where to delete it.
  final void Function(NoorCardItem?) onHeld;

  /// Of the open one, when more is known than its item says.
  final String? line;

  /// For the open one; null while its songs are not there yet.
  final VoidCallback? onPlay, onShuffle;

  static const height = 190.0, gap = 10.0, side = NoorLook.gutter;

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
    return SizedBox(
      height: NoorCardSlider.height,
      child: LayoutBuilder(builder: (context, box) {
        return Stack(clipBehavior: Clip.none, children: [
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
          if (moving) Positioned.fill(child: _row(box.maxWidth)),
        ]);
      }),
    );
  }

  Widget _cards(double room) {
    const side = NoorCardSlider.side, gap = NoorCardSlider.gap;
    if (_n == 1) {
      return Padding(
          padding: const EdgeInsets.symmetric(horizontal: side),
          child: _card(0));
    }
    // About a sixth of the screen for the next one.
    final step = math.min(room * .83 - side, 390.0) + gap;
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
                child: _card(p),
              ),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _card(int page) {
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
          const Offset(NoorCardSlider.narrow / 2, NoorCardSlider.height / 2),
      onDragStarted: () => _lift(item),
      onDragUpdate: (d) => _finger = d.globalPosition.dx,
      onDragEnd: (_) => _drop(),
      feedback: SizedBox(
        width: NoorCardSlider.narrow,
        height: NoorCardSlider.height,
        child: _Narrow(item),
      ),
      child: Listener(
        onPointerDown: (e) => _finger = e.position.dx,
        child: _Card(
          item: item,
          line: isOpen ? widget.line ?? item.line : item.line,
          open: isOpen,
          onOpen: open,
          onPlay: isOpen ? widget.onPlay : null,
          onShuffle: isOpen ? widget.onShuffle : null,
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
                      height: NoorCardSlider.height,
                      child: _Narrow(item)),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

const _round = BorderRadius.all(Radius.circular(28));

class _Card extends StatelessWidget {
  const _Card(
      {required this.item,
      required this.line,
      required this.open,
      required this.onOpen,
      required this.onPlay,
      required this.onShuffle,
      required this.actions});
  final NoorCardItem item;
  final String line;
  final bool open;
  final VoidCallback onOpen;
  final VoidCallback? onPlay, onShuffle;
  final Map<CustomSemanticsAction, VoidCallback> actions;

  /// The lower part is dark, so white words can be read on any picture.
  static const _dark = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: [.2, .6, 1],
      colors: [Color(0x00000000), Color(0x8C000000), Color(0xCC000000)]);

  @override
  Widget build(BuildContext context) {
    final picture = item.url.isNotEmpty;
    final ink = picture ? NoorLook.onInk : NoorLook.ink;
    final words = ExcludeSemantics(
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NoorLook.section.copyWith(
                    fontSize: 25,
                    height: 1.2,
                    letterSpacing: -.6,
                    fontWeight: picture ? NoorLook.strong : null,
                    color: ink)),
            if (line.isNotEmpty)
              Text(line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NoorLook.small
                      .copyWith(color: picture ? NoorLook.onInk : null)),
          ]),
    );
    final buttons = !item.plays
        ? null
        : Row(mainAxisSize: MainAxisSize.min, children: [
            _CardButton(
                icon: NoorGlyph.shuffle,
                label: 'Shuffle',
                line: picture ? const Color(0x99FFFFFF) : NoorLook.line,
                color: ink,
                open: open,
                onTap: onShuffle),
            const SizedBox(width: 6),
            _CardButton(
                icon: NoorGlyph.play,
                label: 'Play',
                fill: ink,
                color: picture ? NoorLook.ink : NoorLook.onInk,
                open: open,
                onTap: onPlay),
          ]);
    return ClipRRect(
      borderRadius: _round,
      child: Stack(fit: StackFit.expand, children: [
        Semantics(
          container: true,
          button: true,
          selected: open,
          label: item.name,
          value: line,
          onTap: onOpen,
          customSemanticsActions: actions,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: onOpen,
            child: ExcludeSemantics(
              child: Stack(fit: StackFit.expand, children: [
                const ColoredBox(color: NoorLook.raised),
                if (picture) ...[
                  NoorArtwork(url: item.url),
                  const DecoratedBox(decoration: BoxDecoration(gradient: _dark))
                ] else
                  Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: NoorPicture(
                          shape: NoorShape.wave,
                          size: 72,
                          fill: NoorLook.page,
                          icon: item.icon,
                          iconSize: 26),
                    ),
                  ),
              ]),
            ),
          ),
        ),
        Positioned(
          left: 18,
          right: 14,
          bottom: 14,
          child: LayoutBuilder(builder: (context, box) {
            final large = MediaQuery.textScalerOf(context).scale(100) / 100;
            if (buttons == null) return IgnorePointer(child: words);
            // Too narrow for both: the buttons go under the name.
            if (box.maxWidth / large < 215) {
              return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    IgnorePointer(child: words),
                    const SizedBox(height: 6),
                    Align(alignment: Alignment.centerRight, child: buttons),
                  ]);
            }
            return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(child: IgnorePointer(child: words)),
              const SizedBox(width: 10),
              buttons,
            ]);
          }),
        ),
      ]),
    );
  }
}

/// Play and Shuffle on a card. On a card that only looks in they are drawn,
/// and a tap there opens the card.
class _CardButton extends StatelessWidget {
  const _CardButton(
      {required this.icon,
      required this.label,
      required this.color,
      required this.open,
      required this.onTap,
      this.fill,
      this.line});
  final NoorGlyph icon;
  final String label;
  final Color color;
  final Color? fill, line;
  final bool open;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final drawing = Container(
      width: 48,
      height: 48,
      alignment: Alignment.center,
      decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: fill,
          border: line == null ? null : Border.all(color: line!)),
      child: NoorIcon(icon, size: 17, color: color),
    );
    if (!open) return IgnorePointer(child: ExcludeSemantics(child: drawing));
    return NoorTap(onTap: onTap, label: label, radius: 24, child: drawing);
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
