import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import 'noor_tap.dart';

/// The smallest place a finger hits without looking.
const _finger = 48.0;

/// The outline of a button, or [NoorLook.ink] all over when it is [filled].
BoxDecoration _box(bool filled, double radius, Color line) => BoxDecoration(
      color: filled ? NoorLook.ink : null,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: filled ? NoorLook.ink : line),
    );

/// The colour of what stands in a button.
Color _on(bool filled, bool works) => filled
    ? NoorLook.onInk
    : works
        ? NoorLook.ink
        : NoorLook.soft;

/// A round button with an icon. [filled] is the main one of its group, or one
/// that is on.
///
/// It takes 48 by 48 px of the page even when the drawing is smaller, so leave
/// 4 px less room beside a [size] of 44 than the prototype does.
class NoorCircleButton extends StatelessWidget {
  const NoorCircleButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.size = 48,
    this.iconSize = 20,
    this.filled = false,
    this.iconFilled = false,
    this.toggled,
    this.line = NoorLook.line,
  });

  final NoorGlyph icon;

  /// What it does, for TalkBack: "Back", "Shuffle".
  final String label;
  final VoidCallback? onTap;

  /// 48, or 44 in tight rows.
  final double size;
  final double iconSize;
  final bool filled;

  /// The heart of something that is liked or kept.
  final bool iconFilled;

  /// For a button that is on or off, so TalkBack says which.
  final bool? toggled;

  /// [NoorLook.lineOnPanel] on the song card.
  final Color line;

  @override
  Widget build(BuildContext context) => NoorTap(
        onTap: onTap,
        label: label,
        toggled: toggled,
        radius: size / 2,
        around: EdgeInsets.all(math.max(0, _finger - size) / 2),
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: _box(filled, size / 2, line),
          child: NoorIcon(icon,
              size: iconSize,
              filled: iconFilled,
              color: _on(filled, onTap != null)),
        ),
      );
}

/// A wide button with words. [filled] is the main one.
class NoorPill extends StatelessWidget {
  const NoorPill(
    this.text, {
    super.key,
    required this.onTap,
    this.icon,
    this.iconSize = 17,
    this.filled = false,
  });

  final String text;
  final VoidCallback? onTap;
  final NoorGlyph? icon;
  final double iconSize;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final color = _on(filled, onTap != null);
    // Two side by side on a small phone: less room at the ends, so large text
    // is not broken in the middle of a word.
    final ends = MediaQuery.sizeOf(context).width < 340 ? 10.0 : 20.0;
    return NoorTap(
      onTap: onTap,
      radius: 26,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: EdgeInsets.symmetric(horizontal: ends, vertical: 6),
        decoration: _box(filled, 26, NoorLook.line),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              NoorIcon(icon!, size: iconSize, color: color),
              const SizedBox(width: 10),
            ],
            // Large text goes on in a second line instead of being cut.
            Flexible(
              child: Text(text,
                  textAlign: TextAlign.center,
                  style: NoorLook.button.copyWith(color: color)),
            ),
          ],
        ),
      ),
    );
  }
}

/// One choice of a few: "All", "Songs", "Singers". The [chosen] one is black.
///
/// It takes 48 px in height for the finger and is drawn 44 high.
class NoorChip extends StatelessWidget {
  const NoorChip(
    this.text, {
    super.key,
    this.chosen,
    required this.onTap,
  });

  final String text;

  /// Null: it does something, and is not one of a few to choose from.
  final bool? chosen;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => NoorTap(
        onTap: onTap,
        selected: chosen,
        radius: 22,
        around: const EdgeInsets.symmetric(vertical: 2),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44, minWidth: _finger),
          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 4),
          decoration: _box(chosen ?? false, 22, NoorLook.line),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(text,
                    textAlign: TextAlign.center,
                    style: NoorLook.chip
                        .copyWith(color: _on(chosen ?? false, onTap != null))),
              ),
            ],
          ),
        ),
      );
}
