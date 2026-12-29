import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../theme/noor_artwork.dart';
import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import 'noor_picture.dart';

/// One list of the Library.
class NoorPillItem {
  const NoorPillItem(
      {required this.id,
      required this.name,
      required this.icon,
      this.url = '',
      this.onRemove});
  final String id, name, url;
  final NoorGlyph icon;

  /// Null: it always stays (History, Liked songs, Local music).
  final VoidCallback? onRemove;
}

/// Tall pills side by side. The open one is wide, its neighbours are narrow; a
/// tap opens another one, and after the last comes the first.
///
/// Hold a pill and all become narrow: drag it to its new place.
class NoorPillSlider extends StatefulWidget {
  const NoorPillSlider({
    super.key,
    required this.items,
    required this.open,
    required this.onOpen,
    required this.onOrder,
    required this.onHeld,
  });

  final List<NoorPillItem> items;
  final int open;
  final void Function(String id) onOpen;
  final void Function(List<String> ids) onOrder;

  /// The pill a finger holds, or null. The page shows where to delete it.
  final void Function(NoorPillItem?) onHeld;

  static const height = 152.0, narrow = 48.0, gap = 12.0, side = 14.0;

  @override
  State<NoorPillSlider> createState() => _NoorPillSliderState();
}

class _NoorPillSliderState extends State<NoorPillSlider> {
  final _scroll = ScrollController();

  /// The order while a finger moves one.
  List<String>? _order;
  String? _held;
  double _finger = 0, _anchor = 0;
  int _heldAt = 0;
  Timer? _edge;

  @override
  void dispose() {
    _edge?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _lift(NoorPillItem item) {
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
    if (_scroll.hasClients) _scroll.jumpTo(0);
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
    final items = widget.items;
    final n = items.length;
    final open = widget.open;
    final moving = _order != null;
    final time = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 450);
    final byId = {for (final i in items) i.id: i};

    // With three or more, the neighbour across the end stands on the other
    // side of the open one: the last before the first, the first after the
    // last.
    final List<NoorPillItem> shown;
    if (moving) {
      shown = [
        for (final id in _order!)
          if (byId.remove(id) case final item?) item,
        ...byId.values,
      ];
    } else {
      shown = [...items];
      if (n >= 3 && open == 0) shown.insert(0, shown.removeLast());
      if (n >= 3 && open == n - 1) shown.add(shown.removeAt(0));
    }
    final at = {for (final (i, x) in items.indexed) x.id: i};

    return SizedBox(
      height: NoorPillSlider.height,
      child: LayoutBuilder(builder: (context, box) {
        const step = NoorPillSlider.narrow + NoorPillSlider.gap;
        const half = NoorPillSlider.gap / 2;
        final room = box.maxWidth - 2 * NoorPillSlider.side;
        final beside = math.min(n - 1, 2);
        final wide = room - NoorPillSlider.gap - beside * step;

        Widget pill(NoorPillItem item) {
          final i = at[item.id]!;
          final isOpen = !moving && i == open;
          final away = (i - open + n) % n;
          final seen = moving || isOpen || away == 1 || away == n - 1;
          return DragTarget<String>(
            key: ValueKey(item.id),
            onWillAcceptWithDetails: (d) {
              if (!moving || d.data == item.id) return false;
              _over(item.id);
              return true;
            },
            builder: (_, __, ___) => LongPressDraggable<String>(
              data: item.id,
              maxSimultaneousDrags: seen && n > 1 ? 1 : 0,
              delay: const Duration(milliseconds: 380),
              dragAnchorStrategy: (_, __, ___) => const Offset(
                  NoorPillSlider.narrow / 2, NoorPillSlider.height / 2),
              onDragStarted: () => _lift(item),
              onDragUpdate: (d) => _finger = d.globalPosition.dx,
              onDragEnd: (_) => _drop(),
              feedback: SizedBox(
                width: NoorPillSlider.narrow,
                height: NoorPillSlider.height,
                child: _Pill(item: item, open: false),
              ),
              child: Listener(
                onPointerDown: (e) => _finger = e.position.dx,
                child: Semantics(
                  container: true,
                  button: true,
                  selected: isOpen,
                  label: item.name,
                  hidden: !seen,
                  onTap: () => widget.onOpen(item.id),
                  customSemanticsActions: {
                    if (i > 0)
                      const CustomSemanticsAction(label: 'Move left'): () =>
                          _step(item.id, -1),
                    if (i < n - 1)
                      const CustomSemanticsAction(label: 'Move right'): () =>
                          _step(item.id, 1),
                    if (item.onRemove case final remove?)
                      const CustomSemanticsAction(label: 'Delete'): remove,
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: moving ? null : () => widget.onOpen(item.id),
                    child: AnimatedContainer(
                      duration: time,
                      curve: Curves.easeOutCubic,
                      width: isOpen
                          ? wide
                          : seen
                              ? NoorPillSlider.narrow
                              : 0,
                      margin: EdgeInsets.symmetric(horizontal: seen ? half : 0),
                      child: seen
                          ? AnimatedOpacity(
                              duration: NoorLook.switchTime,
                              opacity: _held == item.id ? .25 : 1,
                              child: _Pill(item: item, open: isOpen),
                            )
                          : null,
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          physics: moving
              ? const ClampingScrollPhysics()
              : const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: NoorPillSlider.side),
          child: Row(children: [
            // The narrow ones gather round the held one, whose place stays
            // under the finger.
            AnimatedContainer(
              duration: time,
              curve: Curves.easeOutCubic,
              width: !moving
                  ? 0
                  : (_anchor - NoorPillSlider.side - _heldAt * step - step / 2)
                      .clamp(0.0, math.max(0.0, room - n * step)),
            ),
            for (final item in shown) pill(item),
          ]),
        );
      }),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.item, required this.open});
  final NoorPillItem item;
  final bool open;

  @override
  Widget build(BuildContext context) {
    const round = BorderRadius.all(Radius.circular(NoorPillSlider.narrow / 2));
    return ExcludeSemantics(
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration:
            const BoxDecoration(color: NoorLook.raised, borderRadius: round),
        foregroundDecoration: BoxDecoration(
            borderRadius: round, border: Border.all(color: NoorLook.line)),
        child: Stack(fit: StackFit.expand, children: [
          if (item.url.isNotEmpty) ...[
            NoorArtwork(url: item.url),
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
          ] else
            Center(
              child: AnimatedScale(
                scale: open ? 1 : .5,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 450),
                curve: Curves.easeOutCubic,
                child: OverflowBox(
                  maxWidth: 80,
                  maxHeight: 80,
                  child: NoorPicture(
                      shape: NoorShape.wave,
                      size: 80,
                      fill: NoorLook.page,
                      icon: item.icon,
                      iconSize: 28),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
