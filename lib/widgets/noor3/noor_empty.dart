import 'package:flutter/material.dart';

import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import 'noor_picture.dart';

/// A list with nothing in it yet: the shape of what will be there, what is
/// missing, and in one line how to get it.
class NoorEmpty extends StatelessWidget {
  const NoorEmpty({
    super.key,
    required this.shape,
    required this.icon,
    required this.title,
    required this.line,
    this.action,
  });

  final NoorShape shape;
  final NoorGlyph icon;
  final String title;
  final String line;

  /// A [NoorPill], when one tap helps: "Allow access".
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(40, 84, 40, 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: NoorPicture(
                  shape: shape, size: 150, gap: 26, icon: icon, iconSize: 26),
            ),
            const SizedBox(height: 26),
            Text(title,
                textAlign: TextAlign.center, style: NoorLook.emptyTitle),
            const SizedBox(height: 8),
            Text(line, textAlign: TextAlign.center, style: NoorLook.small),
            if (action != null) ...[
              const SizedBox(height: 24),
              Center(child: action),
            ],
          ],
        ),
      );
}
