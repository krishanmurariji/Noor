import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/noor_look.dart';

/// Noor's messages: a black pill above the bottom of the screen that goes
/// away on its own. Tap it to send it away sooner. One at a time: a new
/// message replaces the one showing.
class NoorToast {
  NoorToast._();

  static OverlayEntry? _entry;

  /// A message is on the screen: a hint waits for another time.
  static bool get showing => _entry != null;

  /// What stands at the bottom of the screen now, in px: the message keeps
  /// above it. The frame sets it (the dock, or the player when it is open).
  static final below = ValueNotifier<double>(0);

  /// Shows [message] above the page [context] belongs to. With [action], a
  /// button such as "Undo" sits at the end and the message stays longer.
  static void show(
    BuildContext context,
    String message, {
    String? action,
    VoidCallback? onAction,
    Duration? duration,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    showIn(overlay, message,
        action: action, onAction: onAction, duration: duration);
  }

  /// Same, for code without a page context (the app's own notices).
  static void showIn(
    OverlayState overlay,
    String message, {
    String? action,
    VoidCallback? onAction,
    Duration? duration,
  }) {
    hide();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _Message(
        message: message,
        action: action,
        onAction: onAction,
        showFor: duration ??
            (action != null
                ? const Duration(seconds: 5)
                : const Duration(milliseconds: 2600)),
        onGone: () {
          if (identical(_entry, entry)) hide();
        },
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }

  /// Takes the message away at once: another page opened.
  static void hide() {
    final entry = _entry;
    _entry = null;
    if (entry != null && entry.mounted) entry.remove();
  }
}

class _Message extends StatefulWidget {
  const _Message({
    required this.message,
    required this.showFor,
    required this.onGone,
    this.action,
    this.onAction,
  });

  final String message;
  final String? action;
  final VoidCallback? onAction;
  final Duration showFor;
  final VoidCallback onGone;

  @override
  State<_Message> createState() => _MessageState();
}

class _MessageState extends State<_Message> with TickerProviderStateMixin {
  late final AnimationController _open =
      AnimationController(vsync: this, duration: NoorLook.quick);

  /// How long it stays (a ticker, so nothing is left pending if the page
  /// goes away). It draws nothing.
  late final AnimationController _life = AnimationController(
      vsync: this,
      duration: widget.showFor,
      // The phone's "less motion" shortens every animation; the time to read
      // must stay.
      animationBehavior: AnimationBehavior.preserve);

  bool _started = false;
  bool _closing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // With TalkBack it takes a while to reach the button.
    if (widget.action != null &&
        MediaQuery.accessibleNavigationOf(context) &&
        widget.showFor < const Duration(seconds: 10)) {
      _life.duration = const Duration(seconds: 10);
    }
    MediaQuery.disableAnimationsOf(context) ? _open.value = 1 : _open.forward();
    _life.forward().whenComplete(_close);
  }

  Future<void> _close() async {
    if (_closing || !mounted) return;
    _closing = true;
    _life.stop();
    await _open.reverse();
    if (mounted) widget.onGone();
  }

  @override
  void dispose() {
    _open.dispose();
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = NoorLook.button.copyWith(fontSize: 14, color: NoorLook.onInk);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final pill = Semantics(
      liveRegion: true,
      container: true,
      child: GestureDetector(
        onTap: _close,
        excludeFromSemantics: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: 50, maxWidth: 350),
          padding:
              EdgeInsets.only(left: 20, right: widget.action == null ? 20 : 4),
          decoration: const BoxDecoration(
              color: NoorLook.ink,
              borderRadius: BorderRadius.all(Radius.circular(26))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(widget.message, style: text),
              ),
            ),
            if (widget.action != null)
              Semantics(
                button: true,
                child: InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.onAction?.call();
                    _close();
                  },
                  child: Container(
                    constraints:
                        const BoxConstraints(minHeight: 50, minWidth: 48),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    alignment: Alignment.center,
                    child: Text(widget.action!,
                        style: text.copyWith(
                            fontWeight: NoorLook.strong,
                            decoration: TextDecoration.underline,
                            decorationColor: NoorLook.onInk)),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
    final moving = CurvedAnimation(parent: _open, curve: NoorLook.ease);
    return ValueListenableBuilder<double>(
      valueListenable: NoorToast.below,
      child: Material(
        type: MaterialType.transparency,
        child: Center(
          child: AnimatedBuilder(
            animation: moving,
            child: pill,
            builder: (_, child) => Opacity(
              opacity: moving.value,
              child: Transform.translate(
                  offset: Offset(0, 16 * (1 - moving.value)), child: child),
            ),
          ),
        ),
      ),
      builder: (_, below, child) => Positioned(
        left: 16,
        right: 16,
        bottom: math.max(below, keyboard) + 22,
        child: child!,
      ),
    );
  }
}
