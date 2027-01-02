import 'package:flutter/material.dart';

import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import 'noor_buttons.dart';

/// The room above the first row of a page: the phone's status bar and a bit.
EdgeInsets _place(BuildContext context) => EdgeInsets.fromLTRB(NoorLook.gutter,
    MediaQuery.paddingOf(context).top + 16, NoorLook.gutter, 0);

/// The first row of Library and Singers: "Noor" or the name of the page in
/// the same letters, and one button.
class NoorTopRow extends StatelessWidget {
  const NoorTopRow({super.key, this.name = 'Noor', this.action});

  final String name;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: _place(context),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Semantics(
                    header: true,
                    // Large text on a small phone: smaller, but all of it.
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(name, style: NoorLook.logo))),
              ),
              if (action != null) action!,
            ],
          ),
        ),
      );
}

/// The first row of every other page: back, what the page is, and sometimes a
/// button.
class NoorPageHeader extends StatelessWidget {
  const NoorPageHeader({
    super.key,
    required this.title,
    this.onBack,
    this.action,
  });

  final String title;

  /// Leaves the page when left out.
  final VoidCallback? onBack;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: _place(context),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(
            children: [
              NoorCircleButton(
                icon: NoorGlyph.back,
                label: 'Back',
                onTap: onBack ?? () => Navigator.maybePop(context),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Semantics(
                    header: true,
                    child: Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: NoorLook.body),
                  ),
                ),
              ),
              // Without a button its place stays, so the title is in the
              // middle.
              action ?? const SizedBox(width: 48),
            ],
          ),
        ),
      );
}
