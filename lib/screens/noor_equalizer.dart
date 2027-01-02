import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/audio_handler.dart';
import '../services/equalizer_settings.dart';
import '../theme/noor_look.dart';
import '../widgets/noor3/noor_buttons.dart';
import '../widgets/noor3/noor_heading.dart';
import '../widgets/noor3/noor_switch.dart';
import 'noor_settings.dart' show SettingsPage;

/// The name of what is chosen, as people read it.
String equalizerName(EqState eq) =>
    eq.preset == kEqCustom ? 'Your own' : eq.preset;

/// Opens the phone's own equalizer where there is one: it can do more, and on
/// some phones Noor's would silence the music. False when there is none.
Future<bool> openPhoneEqualizer(WidgetRef ref) async {
  try {
    if (!await ref.read(systemEqualizerProvider.future)) return false;
    return await ref.read(audioHandlerProvider).openSystemEqualizer();
  } catch (_) {
    return false;
  }
}

/// Noor's own equalizer: a curve to pull up and down, and ready-made ones.
class NoorEqualizer extends ConsumerWidget {
  const NoorEqualizer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eq = ref.watch(equalizerProvider);
    final set = ref.read(equalizerProvider.notifier);
    // The phone tells its bands once something played. Until then the preset
    // shows at the usual five, and cannot be moved.
    final known = eq.bands.isNotEmpty;
    final gains =
        known ? eq.gains : (presetNamed(eq.preset) ?? kEqPresets.first).gains;
    return SettingsPage(
      title: 'Equalizer',
      action: NoorSwitch(on: eq.on, label: 'Equalizer', onChanged: set.setOn),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: NoorHeading.name(equalizerName(eq), align: TextAlign.start),
        ),
        AnimatedOpacity(
          opacity: eq.on ? 1 : .35,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : NoorLook.quick,
          child: _Curve(
            hz: known ? eq.bands : kEqReferenceHz,
            gains: gains,
            least: math.max(eq.minDb, -10),
            most: math.min(eq.maxDb, 10),
            onMove: known ? set.setBand : null,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Text(
              known
                  ? 'Hz, from low to high. Drag a dot.'
                  : 'Hz, from low to high. Play a song to move the dots.',
              textAlign: TextAlign.center,
              style: NoorLook.small.copyWith(fontSize: 13.5)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in kEqPresets)
              NoorChip(p.name, chosen: p.name == eq.preset, onTap: () {
                HapticFeedback.selectionClick();
                set.choose(p.name);
              }),
          ]),
        ),
      ],
    );
  }
}

class _Curve extends StatefulWidget {
  const _Curve({
    required this.hz,
    required this.gains,
    required this.least,
    required this.most,
    required this.onMove,
  });
  final List<double> hz, gains;
  final double least, most;
  final void Function(int band, double db)? onMove;

  @override
  State<_Curve> createState() => _CurveState();
}

class _CurveState extends State<_Curve> {
  /// Where the finger brought the dot, before it is rounded to whole dB.
  double _at = 0;

  static String _db(double v) {
    final n = v.round();
    return n > 0 ? '+$n' : '$n';
  }

  void _move(int band, double db) {
    final to = db.clamp(widget.least, widget.most).roundToDouble();
    if (to == widget.gains[band].roundToDouble()) return;
    HapticFeedback.selectionClick();
    widget.onMove?.call(band, to);
  }

  @override
  Widget build(BuildContext context) {
    final can = widget.onMove != null;
    return SizedBox(
      height: 216 + 2 * MediaQuery.textScalerOf(context).scale(26),
      child: Stack(children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _CurvePainter(
              gains: widget.gains,
              under: [for (final hz in widget.hz) bandLabel(hz)],
              scaler: MediaQuery.textScalerOf(context),
            ),
          ),
        ),
        Positioned.fill(
          child: Row(children: [
            for (final (i, hz) in widget.hz.indexed)
              Expanded(
                child: Semantics(
                  container: true,
                  slider: true,
                  enabled: can,
                  label: '${bandLabel(hz)} hertz',
                  value: '${_db(widget.gains[i])} decibels',
                  increasedValue: '${_db(widget.gains[i] + 1)} decibels',
                  decreasedValue: '${_db(widget.gains[i] - 1)} decibels',
                  onIncrease: can ? () => _move(i, widget.gains[i] + 1) : null,
                  onDecrease: can ? () => _move(i, widget.gains[i] - 1) : null,
                  child: GestureDetector(
                    key: ValueKey('eq-band-$i'),
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onVerticalDragStart:
                        can ? (_) => _at = widget.gains[i] : null,
                    onVerticalDragUpdate: can
                        ? (d) {
                            _at = (_at - d.delta.dy / _CurvePainter.perDb)
                                .clamp(widget.least, widget.most);
                            _move(i, _at);
                          }
                        : null,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(
      {required this.gains, required this.under, required this.scaler});
  final List<double> gains;
  final List<String> under;
  final TextScaler scaler;

  static const perDb = 9.0;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2;
    final wide = size.width / gains.length;
    double x(int i) => wide * (i + .5);
    double y(double db) => middle - db.clamp(-10, 10) * perDb;

    final line = Paint()
      ..color = NoorLook.line
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, middle), Offset(size.width, middle), line);
    for (var i = 0; i < gains.length; i++) {
      canvas.drawLine(
          Offset(x(i), middle - 108), Offset(x(i), middle + 108), line);
      _write(canvas, _CurveState._db(gains[i]), Offset(x(i), middle - 120),
          NoorLook.ink,
          above: true);
      _write(canvas, under[i], Offset(x(i), middle + 118), NoorLook.soft);
    }

    final curve = Path()
      ..moveTo(0, y(gains.first))
      ..lineTo(x(0), y(gains.first));
    for (var i = 1; i < gains.length; i++) {
      curve.cubicTo(x(i - 1) + wide / 2, y(gains[i - 1]), x(i) - wide / 2,
          y(gains[i]), x(i), y(gains[i]));
    }
    curve.lineTo(size.width, y(gains.last));
    canvas.drawPath(
        curve,
        Paint()
          ..color = NoorLook.ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.7);
    for (var i = 0; i < gains.length; i++) {
      canvas.drawCircle(
          Offset(x(i), y(gains[i])), 11, Paint()..color = NoorLook.ink);
    }
  }

  void _write(Canvas canvas, String text, Offset at, Color color,
      {bool above = false}) {
    final p = TextPainter(
      text: TextSpan(
          text: text,
          style: NoorLook.small.copyWith(fontSize: 13, color: color)),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    p.paint(
        canvas, Offset(at.dx - p.width / 2, above ? at.dy - p.height : at.dy));
    p.dispose();
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.scaler != scaler ||
      old.gains.length != gains.length ||
      [for (var i = 0; i < gains.length; i++) old.gains[i] == gains[i]]
          .contains(false);
}
