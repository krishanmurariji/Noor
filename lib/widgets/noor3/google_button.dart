import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/account_provider.dart';
import '../../theme/noor_look.dart';
import '../noor_toast.dart';
import 'noor_spinner.dart';
import 'noor_tap.dart';

/// "Continue with Google". It opens Google's window, and says in a message
/// how it went; [onDone] only runs when they are signed in.
class NoorGoogleButton extends ConsumerWidget {
  const NoorGoogleButton({super.key, this.onDone});
  final void Function(SignedIn)? onDone;

  Future<void> _signIn(BuildContext context, WidgetRef ref) async {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final how = await ref.read(accountProvider.notifier).signIn();
    final done = how == SignedIn.newHere || how == SignedIn.withMusic;
    if (overlay != null && overlay.mounted) {
      NoorToast.showIn(
          overlay,
          switch (how) {
            SignedIn.closed => 'Not signed in',
            SignedIn.offline => 'Signing in needs internet',
            SignedIn.failed => 'Signing in did not work. Try again later',
            SignedIn.newHere || SignedIn.withMusic => 'Signed in',
          });
    }
    if (done) onDone?.call(how);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final step = ref.watch(accountProvider.select((a) => a.step));
    // Signing in ends when the library is there too.
    final busy = step == AccountStep.signingIn || step == AccountStep.syncing;
    return NoorTap(
      onTap: busy ? null : () => _signIn(context, ref),
      radius: 28,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
            color: NoorLook.ink, borderRadius: BorderRadius.circular(28)),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
                shape: BoxShape.circle, color: NoorLook.onInk),
            child: busy
                ? const NoorSpinner(size: 16, color: NoorLook.ink)
                : const CustomPaint(size: Size.square(17), painter: _G()),
          ),
          const SizedBox(width: 14),
          Flexible(
            child: Text(busy ? 'Signing in…' : 'Continue with Google',
                textAlign: TextAlign.center,
                style: NoorLook.button.copyWith(color: NoorLook.onInk)),
          ),
        ]),
      ),
    );
  }
}

/// Google's own G, as they ask for it on such a button.
class _G extends CustomPainter {
  const _G();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    void part(int color, Path path) =>
        canvas.drawPath(path..close(), Paint()..color = Color(color));
    part(
        0xFF4285F4,
        Path()
          ..moveTo(22.56, 12.25)
          ..relativeCubicTo(0, -.78, -.07, -1.53, -.2, -2.25)
          ..lineTo(12, 10)
          ..relativeLineTo(0, 4.26)
          ..relativeLineTo(5.92, 0)
          ..relativeCubicTo(-.26, 1.37, -1.04, 2.53, -2.21, 3.31)
          ..relativeLineTo(0, 2.77)
          ..relativeLineTo(3.57, 0)
          ..relativeCubicTo(2.08, -1.92, 3.28, -4.74, 3.28, -8.09));
    part(
        0xFF34A853,
        Path()
          ..moveTo(12, 23)
          ..relativeCubicTo(2.97, 0, 5.46, -.98, 7.28, -2.66)
          ..relativeLineTo(-3.57, -2.77)
          ..relativeCubicTo(-.98, .66, -2.23, 1.06, -3.71, 1.06)
          ..relativeCubicTo(-2.86, 0, -5.29, -1.93, -6.16, -4.53)
          ..lineTo(2.18, 14.1)
          ..relativeLineTo(0, 2.84)
          ..cubicTo(3.99, 20.53, 7.7, 23, 12, 23));
    part(
        0xFFFBBC05,
        Path()
          ..moveTo(5.84, 14.09)
          ..relativeCubicTo(-.22, -.66, -.35, -1.36, -.35, -2.09)
          ..relativeCubicTo(0, -.73, .13, -1.43, .35, -2.09)
          ..lineTo(5.84, 7.07)
          ..lineTo(2.18, 7.07)
          ..cubicTo(1.43, 8.55, 1, 10.22, 1, 12)
          ..relativeCubicTo(0, 1.78, .43, 3.45, 1.18, 4.93)
          ..relativeLineTo(2.85, -2.22)
          ..relativeLineTo(.81, -.62));
    part(
        0xFFEA4335,
        Path()
          ..moveTo(12, 5.38)
          ..relativeCubicTo(1.62, 0, 3.06, .56, 4.21, 1.64)
          ..relativeLineTo(3.15, -3.15)
          ..cubicTo(17.45, 2.09, 14.97, 1, 12, 1)
          ..cubicTo(7.7, 1, 3.99, 3.47, 2.18, 7.07)
          ..relativeLineTo(3.66, 2.84)
          ..relativeCubicTo(.87, -2.6, 3.3, -4.53, 6.16, -4.53));
  }

  @override
  bool shouldRepaint(_G old) => false;
}
