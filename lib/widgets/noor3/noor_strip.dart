import 'package:flutter/material.dart';

import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import 'noor_picture.dart';
import 'noor_tap.dart';

/// One picture of a [NoorStrip].
class NoorStripItem {
  const NoorStripItem({
    required this.name,
    required this.onTap,
    this.url = '',
    this.icon,
  });

  final String name;
  final String url;
  final VoidCallback onTap;

  /// What it shows without a picture, when it is not the icon of its shape.
  final NoorGlyph? icon;
}

/// Pictures with their names in a row that slides sideways: a singer's
/// albums, the singers other fans like. Only the ones you see are loaded.
class NoorStrip extends StatelessWidget {
  const NoorStrip({
    super.key,
    required this.shape,
    required this.items,
    this.size = 92,
  });

  final NoorShape shape;
  final List<NoorStripItem> items;

  /// The width of a picture.
  final double size;

  static const _style = NoorLook.small;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    // The names stay on one line, which grows with the size of the text.
    final line = MediaQuery.textScalerOf(context).scale(_style.fontSize!) *
        _style.height!;
    return SizedBox(
      height: (size + 7 + line).ceilToDouble() + 1,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: NoorLook.gutter),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (_, i) => SizedBox(
          width: size,
          child: NoorTap(
            onTap: items[i].onTap,
            radius: 12,
            child: Column(
              children: [
                NoorPicture(
                    shape: shape,
                    size: size,
                    url: items[i].url,
                    icon: items[i].icon),
                const SizedBox(height: 7),
                Text(items[i].name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: _style.copyWith(color: NoorLook.ink)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
