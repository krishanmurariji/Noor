import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import 'noor_buttons.dart';
import 'noor_heading.dart';

/// The short line on top of every sheet.
class NoorHandle extends StatelessWidget {
  const NoorHandle({super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: 41,
        height: 4,
        decoration: const BoxDecoration(
            color: NoorLook.line,
            borderRadius: BorderRadius.all(Radius.circular(2))),
      );
}

/// A small sheet: song details, add to a playlist, listen together. The frame
/// ([NoorStageControl.showSheet]) brings it in and out; [open] goes from 0 to
/// 1. Closes with ×, a tap beside it, or a pull down.
class NoorSmallSheet extends StatefulWidget {
  const NoorSmallSheet({
    super.key,
    required this.open,
    required this.title,
    required this.onClose,
    required this.child,
  });

  final Animation<double> open;
  final String title;
  final VoidCallback onClose;
  final Widget child;

  @override
  State<NoorSmallSheet> createState() => _NoorSmallSheetState();
}

class _NoorSmallSheetState extends State<NoorSmallSheet> {
  double _pulled = 0;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final pad = MediaQuery.paddingOf(context);
    final screen = MediaQuery.sizeOf(context).height;
    final head = GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onVerticalDragUpdate: (d) =>
          setState(() => _pulled = math.max(0, _pulled + d.delta.dy)),
      onVerticalDragEnd: (d) {
        if (_pulled > NoorLook.dragFar ||
            (_pulled > NoorLook.flickFar && (d.primaryVelocity ?? 0) > 300)) {
          widget.onClose();
        } else {
          setState(() => _pulled = 0);
        }
      },
      onVerticalDragCancel: () => setState(() => _pulled = 0),
      child: Column(children: [
        const SizedBox(height: 9),
        const NoorHandle(),
        const SizedBox(height: 21),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Row(children: [
            Expanded(
                child: NoorHeading(widget.title, style: NoorLook.sheetTitle)),
            const SizedBox(width: 12),
            NoorCircleButton(
                icon: NoorGlyph.close,
                iconSize: 18,
                label: 'Close',
                onTap: widget.onClose),
          ]),
        ),
      ]),
    );
    return Stack(children: [
      Positioned.fill(
        child: BlockSemantics(
          child: FadeTransition(
            opacity: widget.open,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true, // the × says it better
              onTap: widget.onClose,
              child: const ColoredBox(color: NoorLook.scrim),
            ),
          ),
        ),
      ),
      Align(
        alignment: Alignment.bottomCenter,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 1.05), end: Offset.zero)
              .animate(widget.open),
          child: Transform.translate(
            offset: Offset(0, _pulled),
            child: Material(
              color: NoorLook.page,
              borderRadius:
                  const BorderRadius.vertical(top: NoorLook.sheetCorner),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight:
                        math.max(0, math.min(720, screen - pad.top - 12))),
                child: Padding(
                  // Above the keyboard.
                  padding: EdgeInsets.only(bottom: keyboard),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      head,
                      Flexible(
                        child: SingleChildScrollView(
                          padding: EdgeInsets.only(
                              bottom:
                                  keyboard > 0 ? 16 : math.max(36, pad.bottom)),
                          child: SizedBox(
                              width: double.infinity, child: widget.child),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}
