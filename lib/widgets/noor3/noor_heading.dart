import 'package:flutter/material.dart';

import '../../theme/noor_look.dart';

/// Words with the important ones bold: `NoorHeading('**Top** songs')`. The
/// rest is light. TalkBack reads it as a heading.
class NoorHeading extends StatelessWidget {
  const NoorHeading(
    this.text, {
    super.key,
    this.style = NoorLook.section,
    this.align = TextAlign.start,
    this.maxLines,
    this.balanced = false,
  }) : _isName = false;

  /// The name of a singer, album or playlist: all bold but its last word.
  /// Stars in a name stay stars.
  const NoorHeading.name(
    String name, {
    super.key,
    this.style = NoorLook.message,
    this.align = TextAlign.center,
    this.maxLines = 2,
    this.balanced = true,
  })  : text = name,
        _isName = true;

  final String text;
  final TextStyle style;
  final TextAlign align;
  final int? maxLines;

  /// Lines of about the same length instead of a full one and a lonely word,
  /// and bold words that stay together: "Songs that / match **your taste**".
  final bool balanced;
  final bool _isName;

  /// The pieces of the text, and whether each is bold.
  List<(String, bool)> get _pieces {
    if (_isName) {
      final name = text.trim();
      final cut = name.lastIndexOf(' ');
      return cut < 0
          ? [(name, true)]
          : [(name.substring(0, cut), true), (name.substring(cut), false)];
    }
    final out = <(String, bool)>[];
    var from = 0;
    for (final m in RegExp(r'\*\*(.+?)\*\*').allMatches(text)) {
      if (m.start > from) out.add((text.substring(from, m.start), false));
      out.add((m[1]!, true));
      from = m.end;
    }
    if (from < text.length) out.add((text.substring(from), false));
    return out;
  }

  TextSpan _span(List<(String, bool)> pieces) =>
      TextSpan(style: style, children: [
        for (final (words, bold) in pieces)
          TextSpan(
              text: words,
              style:
                  bold ? const TextStyle(fontWeight: NoorLook.strong) : null),
      ]);

  @override
  Widget build(BuildContext context) {
    final pieces = _pieces;
    return Semantics(
      header: true,
      child: balanced
          ? LayoutBuilder(
              builder: (context, box) => _balanced(context, pieces, box))
          : _text(pieces, pieces),
    );
  }

  Widget _text(List<(String, bool)> shown, List<(String, bool)> said) =>
      Text.rich(
        _span(shown),
        textAlign: align,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
        semanticsLabel: said.map((p) => p.$1).join(),
      );

  Widget _balanced(
      BuildContext context, List<(String, bool)> pieces, BoxConstraints box) {
    final room = box.maxWidth;
    if (!room.isFinite) return _text(pieces, pieces);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    // Bold words that fit on one line are tied together.
    final tied = [
      for (final (words, bold) in pieces)
        if (bold && _widthOf(painter, words) <= room)
          (words.replaceAll(' ', '\u00A0'), true)
        else
          (words, bold)
    ];
    painter.text = _span(tied);
    painter.layout(maxWidth: room);
    final lines = painter.computeLineMetrics().length;
    var wide = room;
    if (lines > 1) {
      // The narrowest box that still needs no extra line.
      var narrow = painter.minIntrinsicWidth.clamp(0.0, room);
      while (wide - narrow > .1) {
        final middle = (wide + narrow) / 2;
        painter.layout(maxWidth: middle);
        painter.computeLineMetrics().length > lines
            ? narrow = middle
            : wide = middle;
      }
    }
    painter.dispose();
    // The Align matters: a page gives its full width to what stands in it, and
    // the words would go back to filling it.
    return Align(
      alignment: align == TextAlign.center
          ? Alignment.topCenter
          : AlignmentDirectional.topStart,
      heightFactor: 1,
      child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: wide),
          child: _text(tied, pieces)),
    );
  }

  double _widthOf(TextPainter painter, String words) {
    painter.text = _span([(words, true)]);
    painter.layout();
    return painter.width;
  }
}
