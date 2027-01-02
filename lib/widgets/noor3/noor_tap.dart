import 'package:flutter/material.dart';

import '../../theme/noor_look.dart';

/// Something to tap: what the buttons, chips and pictures have in common. It
/// is one element for TalkBack, and with a keyboard a line around it shows
/// where you are.
class NoorTap extends StatefulWidget {
  const NoorTap({
    super.key,
    required this.onTap,
    required this.radius,
    required this.child,
    this.label,
    this.selected,
    this.toggled,
    this.around = EdgeInsets.zero,
  });

  /// Null: it cannot be tapped now, and TalkBack says so.
  final VoidCallback? onTap;

  /// The round corners of [child], for the line of the keyboard.
  final double radius;
  final Widget child;

  /// For TalkBack. Leave it out when [child] has words of its own.
  final String? label;

  /// One of a group that is chosen or not.
  final bool? selected;

  /// Something that is on or off.
  final bool? toggled;

  /// Room around a small drawing that takes taps too: fingers need 48 px.
  final EdgeInsets around;

  @override
  State<NoorTap> createState() => _NoorTapState();
}

class _NoorTapState extends State<NoorTap> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Semantics(
          button: widget.toggled == null,
          enabled: widget.onTap != null,
          label: widget.label,
          selected: widget.selected,
          toggled: widget.toggled,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.onTap,
              onFocusChange: (on) => setState(() => _focused = on),
              splashFactory: NoSplash.splashFactory,
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
              child: Padding(
                padding: widget.around,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(widget.radius),
                    // 2 px wide, 3 px away from the drawing.
                    border: _focused
                        ? Border.all(
                            color: NoorLook.ink, width: 2, strokeAlign: 4)
                        : null,
                  ),
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      );
}
