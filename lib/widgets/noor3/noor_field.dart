import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/noor_look.dart';

/// Something to write in: a long round box, with what is wrong under it.
class NoorField extends StatelessWidget {
  const NoorField({
    super.key,
    required this.label,
    this.controller,
    this.focus,
    this.hint = '',
    this.error,
    this.most,
    this.autofocus = false,
    this.keyboard,
    this.action = TextInputAction.done,
    this.capitals = TextCapitalization.none,
    this.onChanged,
    this.onDone,
    this.before,
    this.after,
    this.correct = true,
    this.lines = 1,
  });

  /// What it is for, for TalkBack.
  final String label;
  final TextEditingController? controller;
  final FocusNode? focus;
  final String hint;
  final String? error;

  /// At most this many letters.
  final int? most;
  final bool autofocus, correct;

  /// It grows up to this many lines.
  final int lines;
  final TextInputType? keyboard;
  final TextInputAction action;
  final TextCapitalization capitals;
  final ValueChanged<String>? onChanged, onDone;
  final Widget? before, after;

  @override
  Widget build(BuildContext context) {
    final style = NoorLook.body.copyWith(fontSize: 16);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: EdgeInsets.only(
              left: before == null ? 20 : 17, right: after == null ? 20 : 2),
          decoration: BoxDecoration(
            color: NoorLook.raised,
            borderRadius: BorderRadius.circular(26),
            border:
                Border.all(color: error == null ? NoorLook.line : NoorLook.ink),
          ),
          child: Row(children: [
            if (before != null) ...[before!, const SizedBox(width: 10)],
            Expanded(
              child: Semantics(
                label: label,
                child: TextField(
                  controller: controller,
                  minLines: 1,
                  maxLines: lines,
                  focusNode: focus,
                  autofocus: autofocus,
                  autocorrect: correct,
                  enableSuggestions: correct,
                  keyboardType: keyboard,
                  textInputAction: action,
                  textCapitalization: capitals,
                  inputFormatters: [
                    if (most != null) LengthLimitingTextInputFormatter(most),
                  ],
                  onChanged: onChanged,
                  onSubmitted: onDone,
                  cursorColor: NoorLook.ink,
                  style: style,
                  decoration: InputDecoration(
                    isCollapsed: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    hintText: hint,
                    hintMaxLines: 1,
                    hintStyle: style.copyWith(color: NoorLook.soft),
                  ),
                ),
              ),
            ),
            if (after != null) after!,
          ]),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 7, 20, 0),
            child: Semantics(
              liveRegion: true,
              child: Text(error!,
                  style: NoorLook.small
                      .copyWith(fontSize: 13.5, color: NoorLook.ink)),
            ),
          ),
      ],
    );
  }
}
