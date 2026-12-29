import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/singer_provider.dart';
import '../../services/ytmusic_service.dart';
import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import 'noor_picture.dart';
import 'noor_tap.dart';

/// At most this many singers show their photo, the rest is a number.
const _most = 5;

/// What TalkBack says: everyone, and what a tap does.
String _said(List<String> names) =>
    '${names.length > 1 ? 'Singers: ' : ''}${names.join(', ')}. Song details';

/// Everyone who sings a song, in the player: the first with photo and name,
/// the others as circles that lie over each other. All of it is one button.
class NoorSingerGroup extends StatelessWidget {
  const NoorSingerGroup(this.names, {super.key, required this.onTap});
  final List<String> names;
  final VoidCallback onTap;

  static const _size = 40.0, _step = 27.0;

  @override
  Widget build(BuildContext context) {
    final others = names.skip(1).take(_most - 1).toList();
    final more = names.length - _most;
    final circles = [
      for (final n in others) _Circle(name: n, size: _size),
      if (more > 0) _Circle(more: more, size: _size),
    ];
    return NoorTap(
      onTap: onTap,
      label: _said(names),
      radius: 22,
      around: const EdgeInsets.symmetric(vertical: 2),
      child: ExcludeSemantics(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: _First(names.first)),
          if (circles.isNotEmpty)
            SizedBox(
              // The first circle lies over the end of the pill.
              width: circles.length * _step + _size - _step - 10,
              height: _size,
              child: Stack(clipBehavior: Clip.none, children: [
                for (final (i, c) in circles.indexed)
                  Positioned(left: i * _step - 10, child: c),
              ]),
            ),
        ]),
      ),
    );
  }
}

/// The same above the queue, where there is little room: only photos, one
/// under the other.
class NoorSingerStack extends StatelessWidget {
  const NoorSingerStack(this.names,
      {super.key, required this.height, required this.onTap});
  final List<String> names;

  /// All of it. One singer alone is this large.
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Three, so each face can still be told; the rest is a number.
    final shown = names.take(names.length == 4 ? 4 : 3).toList();
    final more = names.length - shown.length;
    final n = shown.length + (more > 0 ? 1 : 0);
    // The more there are, the more of each lies under the next one.
    final step = n == 1 ? 0.0 : const [.72, .66, .6][n - 2];
    final size = height / (1 + (n - 1) * step);
    return NoorTap(
      onTap: onTap,
      label: _said(names),
      radius: size / 2,
      around: EdgeInsets.symmetric(horizontal: math.max(0, 48 - size) / 2),
      child: SizedBox(
        width: size,
        height: height,
        child: ExcludeSemantics(
          child: Stack(children: [
            for (final (i, name) in shown.indexed)
              Positioned(
                  top: i * step * size,
                  child: _Circle(name: name, size: size, alone: n == 1)),
            if (more > 0)
              Positioned(
                  top: shown.length * step * size,
                  child: _Circle(more: more, size: size)),
          ]),
        ),
      ),
    );
  }
}

class _First extends ConsumerWidget {
  const _First(this.name);
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photo = ref.watch(songSingerProvider(name))?.photoUrl ?? '';
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.fromLTRB(5, 4, 16, 4),
      decoration: BoxDecoration(
          color: NoorLook.raised,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: NoorLook.line)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        NoorPicture(
            shape: NoorShape.round,
            size: 34,
            fill: NoorLook.panel,
            icon: NoorGlyph.person,
            url: photo.isEmpty ? '' : sizedImage(photo, 120)),
        const SizedBox(width: 9),
        Flexible(
          child: Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NoorLook.row.copyWith(fontSize: 13.5)),
        ),
      ]),
    );
  }
}

/// One photo, or how many more there are, with a rim that sets it off from
/// the one under it.
class _Circle extends ConsumerWidget {
  const _Circle(
      {this.name, this.more = 0, required this.size, this.alone = false});
  final String? name;
  final int more;
  final double size;
  final bool alone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = this.name;
    final photo =
        name == null ? '' : ref.watch(songSingerProvider(name))?.photoUrl ?? '';
    final rim = alone ? 0.0 : 2.0;
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(rim),
      decoration:
          const BoxDecoration(shape: BoxShape.circle, color: NoorLook.page),
      child: NoorPicture(
        shape: NoorShape.round,
        size: size - 2 * rim,
        fill: name == null ? NoorLook.ink : NoorLook.panel,
        icon: NoorGlyph.person,
        url: photo.isEmpty ? '' : sizedImage(photo, 240),
        child: name == null
            ? Text('+$more',
                textScaler: TextScaler.noScaling,
                style: NoorLook.small.copyWith(
                    fontSize: 12,
                    fontWeight: NoorLook.strong,
                    color: NoorLook.onInk))
            : null,
      ),
    );
  }
}
