import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import 'noor_picture.dart';
import 'noor_tap.dart';

/// An album or a playlist in the Library.
class NoorGridItem {
  const NoorGridItem({
    required this.id,
    required this.name,
    required this.line,
    required this.url,
    required this.onTap,
    this.onRemove,
    this.icon,
    this.fill = NoorLook.raised,
  });

  final String id, name, line, url;
  final VoidCallback onTap;

  /// Null: it cannot be removed or moved ("New playlist").
  final VoidCallback? onRemove;
  final NoorGlyph? icon;
  final Color fill;
}

/// Ringed pictures in two columns, the right one a little lower. While
/// [editing] each has a × and can be held and moved.
class NoorGrid extends StatefulWidget {
  const NoorGrid({
    super.key,
    required this.shape,
    required this.gap,
    required this.items,
    this.editing = false,
    this.onOrder,
  });

  final NoorShape shape;

  /// Between ring and picture.
  final double gap;
  final List<NoorGridItem> items;
  final bool editing;
  final void Function(List<String> ids)? onOrder;

  @override
  State<NoorGrid> createState() => _NoorGridState();
}

class _NoorGridState extends State<NoorGrid> {
  /// The order while a finger moves one.
  List<String>? _order;
  String? _held;

  List<NoorGridItem> get _items {
    final order = _order;
    if (order == null) return widget.items;
    final byId = {for (final i in widget.items) i.id: i};
    return [
      for (final id in order)
        if (byId.remove(id) case final item?) item,
      ...byId.values,
    ];
  }

  void _lift(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      _held = id;
      _order = [for (final i in widget.items) i.id];
    });
  }

  void _over(String id) {
    final order = _order;
    final held = _held;
    if (order == null || held == null || held == id) return;
    final to = order.indexOf(id);
    setState(() => order
      ..remove(held)
      ..insert(to, held));
  }

  void _drop() {
    final order = _order;
    if (order != null) widget.onOrder?.call(order);
    if (mounted) setState(() => _order = _held = null);
  }

  /// TalkBack's way to move one.
  void _step(int from, int by) {
    final ids = [for (final i in widget.items) i.id];
    ids.insert(from + by, ids.removeAt(from));
    widget.onOrder?.call(ids);
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context).width;
    // Two on a phone, more on a tablet.
    final columns = math.max(2, ((screen - 24) / 184).floor());
    final wide = math.min(158.0, (screen - 32 - 8 * (columns - 1)) / columns);
    final text = MediaQuery.textScalerOf(context);
    final height = (wide + 10 + (text.scale(14) + text.scale(12.5)) * 1.35 + 21)
        .ceilToDouble();
    final items = _items;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      sliver: SliverCrossAxisGroup(slivers: [
        for (var c = 0; c < columns; c++)
          SliverCrossAxisExpanded(
            flex: 1,
            sliver: SliverPadding(
              padding: EdgeInsets.only(top: c.isOdd ? 34 : 0),
              sliver: SliverFixedExtentList.builder(
                itemExtent: height,
                itemCount: (items.length + columns - 1 - c) ~/ columns,
                itemBuilder: (_, row) {
                  final i = row * columns + c;
                  return KeyedSubtree(
                      key: ValueKey(items[i].id), child: _tile(items, i, wide));
                },
              ),
            ),
          ),
      ]),
    );
  }

  Widget _tile(List<NoorGridItem> items, int i, double wide) {
    final item = items[i];
    final own = item.onRemove != null;
    final picture = NoorPicture(
        shape: widget.shape,
        size: wide,
        gap: widget.gap,
        url: item.url,
        icon: item.icon,
        iconSize: 26,
        fill: item.fill);
    final words = Column(children: [
      const SizedBox(height: 10),
      Text(item.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: NoorLook.row.copyWith(fontSize: 14)),
      if (item.line.isNotEmpty)
        Text(item.line,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: NoorLook.small),
    ]);
    if (!widget.editing || !own) {
      return Center(
        child: SizedBox(
          width: wide,
          child: Align(
            alignment: Alignment.topCenter,
            child: NoorTap(
                onTap: item.onTap,
                radius: 24,
                child: Column(children: [picture, words])),
          ),
        ),
      );
    }
    final movable = widget.items.where((x) => x.onRemove != null).length > 1;
    final tile = SizedBox(
      width: wide,
      child: Stack(clipBehavior: Clip.none, children: [
        Column(children: [picture, words]),
        Positioned(
          right: -4,
          top: -4,
          child: NoorTap(
            onTap: item.onRemove,
            label: 'Remove ${item.name}',
            radius: 16,
            around: const EdgeInsets.all(8),
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                  shape: BoxShape.circle, color: NoorLook.ink),
              child: const NoorIcon(NoorGlyph.close,
                  size: 16, color: NoorLook.onInk),
            ),
          ),
        ),
      ]),
    );
    if (!movable) return Center(child: tile);
    return Center(
      child: DragTarget<String>(
        onWillAcceptWithDetails: (d) {
          _over(item.id);
          return true;
        },
        builder: (_, __, ___) => Semantics(
          customSemanticsActions: {
            if (i > 0)
              CustomSemanticsAction(label: 'Move ${item.name} forward'): () =>
                  _step(i, -1),
            if (i + 1 < items.length && items[i + 1].onRemove != null)
              CustomSemanticsAction(label: 'Move ${item.name} back'): () =>
                  _step(i, 1),
          },
          child: LongPressDraggable<String>(
            data: item.id,
            delay: NoorLook.holdSong,
            hapticFeedbackOnStart: false,
            maxSimultaneousDrags: _held == null || _held == item.id ? 1 : 0,
            onDragStarted: () => _lift(item.id),
            // Both are also told when this place was built anew meanwhile.
            onDragCompleted: _drop,
            onDraggableCanceled: (_, __) => _drop(),
            feedback: Transform.scale(scale: 1.05, child: picture),
            childWhenDragging: Opacity(opacity: .25, child: tile),
            child: tile,
          ),
        ),
      ),
    );
  }
}
