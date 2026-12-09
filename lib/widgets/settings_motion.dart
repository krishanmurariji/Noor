import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/noor_palette.dart';

/// The moving parts of Settings: the gesture glyphs that act out their
/// gesture, the quality selector with its sliding highlight, the update
/// halo, and the entrance of each section.
///
/// Every animation is one-shot (nothing loops forever except while an update
/// is really being checked or installed), and all of them are skipped when
/// the system asks for reduced motion.
bool _still(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

// ── Entrance ────────────────────────────────────────────────────────────────

/// Fades and lifts [child] into place when Settings opens, [index] steps
/// after the first, so the sections arrive one after another.
class SettingsReveal extends StatelessWidget {
  const SettingsReveal({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (_still(context)) return child;
    final delay = (index * 55).clamp(0, 500);
    final total = 380 + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, v, child) => Opacity(
        opacity: v,
        child:
            Transform.translate(offset: Offset(0, (1 - v) * 14), child: child),
      ),
    );
  }
}

// ── Gesture glyphs ─────────────────────────────────────────────────────────

/// How a gesture's glyph moves when it shows itself.
enum GlyphMotion { sideways, up, down, left, spin }

/// A gesture's icon in its thin ring that acts the gesture out: once when
/// Settings opens (one after another, [order]), and again whenever the
/// gesture is switched on. Switched off, it dims and a line crosses it.
class GestureGlyph extends StatefulWidget {
  const GestureGlyph({
    super.key,
    required this.icon,
    required this.motion,
    required this.on,
    this.order = 0,
  });

  final IconData icon;
  final GlyphMotion motion;
  final bool on;
  final int order;

  @override
  State<GestureGlyph> createState() => _GestureGlyphState();
}

class _GestureGlyphState extends State<GestureGlyph>
    with TickerProviderStateMixin {
  late final AnimationController _play;
  late final AnimationController _strike = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      value: widget.on ? 0 : 1);

  /// The demonstration starts this far into [_play] (the stagger when
  /// Settings opens; none when switched on later).
  double _start = 0;

  @override
  void initState() {
    super.initState();
    final delay = 260 + widget.order * 140;
    const act = 820;
    _start = delay / (delay + act);
    _play = AnimationController(
        vsync: this, duration: Duration(milliseconds: delay + act));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.on && !_still(context)) _play.forward();
    });
  }

  @override
  void didUpdateWidget(GestureGlyph old) {
    super.didUpdateWidget(old);
    if (old.on == widget.on) return;
    if (_still(context)) {
      _strike.value = widget.on ? 0 : 1;
      return;
    }
    if (widget.on) {
      _strike.reverse();
      _start = 0;
      _play.duration = const Duration(milliseconds: 820);
      _play.forward(from: 0);
    } else {
      _play.stop();
      _play.value = 0;
      _strike.forward();
    }
  }

  @override
  void dispose() {
    _play.dispose();
    _strike.dispose();
    super.dispose();
  }

  /// 0 → 1 → 0 over the demonstration, eased.
  double get _swing {
    final v = _play.value;
    if (v <= _start) return 0;
    final p = (v - _start) / (1 - _start);
    return math.sin(p * math.pi) * Curves.easeOut.transform(1 - p * 0.3);
  }

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([_play, _strike]),
      builder: (context, _) {
        final s = _swing;
        final p =
            _play.value <= _start ? 0.0 : (_play.value - _start) / (1 - _start);
        Widget icon = Icon(widget.icon, size: 18, color: t.ac);
        icon = switch (widget.motion) {
          GlyphMotion.sideways => Transform.translate(
              offset: Offset(math.sin(p * math.pi * 2) * 6, 0), child: icon),
          GlyphMotion.up =>
            Transform.translate(offset: Offset(0, -s * 6), child: icon),
          GlyphMotion.down =>
            Transform.translate(offset: Offset(0, s * 6), child: icon),
          GlyphMotion.left =>
            Transform.translate(offset: Offset(-s * 7, 0), child: icon),
          GlyphMotion.spin => Transform.rotate(
              angle: Curves.easeInOutCubic.transform(p) * math.pi * 2,
              child: icon),
        };
        final off = _strike.value;
        return Container(
          key: const ValueKey('gesture-glyph'),
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Color.lerp(t.bg, t.wash, s)!,
            border: Border.all(
                color: Color.lerp(t.ac, t.soft, off)!, width: 0.8 + s * 0.6),
          ),
          child: CustomPaint(
            foregroundPainter: _Strike(off, t.ac),
            child: Center(child: Opacity(opacity: 1 - off * 0.55, child: icon)),
          ),
        );
      },
    );
  }
}

/// The line across a switched-off gesture, drawn from corner to corner.
class _Strike extends CustomPainter {
  _Strike(this.v, this.color);
  final double v;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (v <= 0) return;
    final a = Offset(size.width * 0.24, size.height * 0.24);
    final b = Offset(size.width * 0.76, size.height * 0.76);
    canvas.drawLine(
        a,
        Offset.lerp(a, b, v)!,
        Paint()
          ..color = color
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_Strike old) => old.v != v || old.color != color;
}

// ── Quality selector ───────────────────────────────────────────────────────

/// One choice in [QualitySelector].
class QualityChoice {
  const QualityChoice({
    required this.id,
    required this.label,
    required this.detail,
    required this.bars,
    this.adaptive = false,
  });
  final String id;
  final String label;
  final String detail;

  /// How many of the five level bars are lit.
  final int bars;

  /// Auto: the last lit bars are drawn as outlines (they rise and fall with
  /// the network).
  final bool adaptive;
}

/// A pill with a highlight that glides to the chosen quality, the level bars
/// rising or falling to match, and the choice's description underneath.
class QualitySelector extends StatelessWidget {
  const QualitySelector({
    super.key,
    required this.choices,
    required this.selected,
    required this.onSelect,
  });

  final List<QualityChoice> choices;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    final still = _still(context);
    final d = Duration(milliseconds: still ? 0 : 420);
    final c = choices[selected];
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(children: [
        Container(
          height: 48,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: t.soft, width: 0.8),
          ),
          child: Stack(children: [
            AnimatedAlign(
              duration: d,
              curve: Curves.easeOutBack,
              alignment: Alignment(
                  choices.length == 1
                      ? 0
                      : -1 + 2 * selected / (choices.length - 1),
                  0),
              child: FractionallySizedBox(
                key: const ValueKey('quality-highlight'),
                widthFactor: 1 / choices.length,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: t.ac,
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
              ),
            ),
            Row(children: [
              for (var i = 0; i < choices.length; i++)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == selected,
                    label: '${choices[i].label}: ${choices[i].detail}',
                    excludeSemantics: true,
                    child: GestureDetector(
                      key: ValueKey('quality-${choices[i].id}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (i == selected) return;
                        HapticFeedback.selectionClick();
                        onSelect(i);
                      },
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: d,
                          // Merged with the app's text style: an animated
                          // style replaces the inherited one, font included.
                          style: DefaultTextStyle.of(context)
                              .style
                              .merge(TextStyle(
                                color: i == selected ? t.onAc : t.ac,
                                fontSize: 14,
                                fontWeight: i == selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                letterSpacing: 0.4,
                              )),
                          child: Text(choices[i].label,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          _Bars(lit: c.bars, adaptive: c.adaptive, duration: d),
          const SizedBox(width: 14),
          Expanded(
            child: AnimatedSwitcher(
              duration: d,
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                  position:
                      Tween(begin: const Offset(0, 0.35), end: Offset.zero)
                          .animate(CurvedAnimation(
                              parent: a, curve: Curves.easeOutCubic)),
                  child: child,
                ),
              ),
              layoutBuilder: (cur, prev) => Stack(
                  alignment: Alignment.centerLeft,
                  children: [...prev, if (cur != null) cur]),
              child: Text(c.detail,
                  key: ValueKey('quality-detail-${c.id}'),
                  style:
                      TextStyle(color: t.mute, fontSize: 12.5, height: 1.35)),
            ),
          ),
        ]),
      ]),
    );
  }
}

/// Five level bars, rising from short to tall; [lit] of them filled.
class _Bars extends StatelessWidget {
  const _Bars(
      {required this.lit, required this.adaptive, required this.duration});
  final int lit;
  final bool adaptive;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return SizedBox(
      key: const ValueKey('quality-bars'),
      height: 26,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < 5; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            AnimatedContainer(
              duration: duration + Duration(milliseconds: i * 40),
              curve: Curves.easeOutBack,
              width: 5,
              height: i < lit ? 8.0 + i * 4.5 : 5,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2.5),
                color: i < lit && !(adaptive && i >= lit - 1)
                    ? t.ac
                    : Colors.transparent,
                border: Border.all(color: i < lit ? t.ac : t.faint, width: 1),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Update halo ────────────────────────────────────────────────────────────

/// What the update halo is showing.
enum HaloState { idle, busy, progress, done, offer, problem }

/// The update icon in a ring that tells the state at a glance: a turning
/// arc while checking or installing, the ring filling as a download runs, a
/// check that springs in when Noor is up to date, a pulse when a new
/// version is offered and a shake when something went wrong.
class UpdateHalo extends StatefulWidget {
  const UpdateHalo({super.key, required this.state, this.progress = 0});
  final HaloState state;
  final double progress;

  @override
  State<UpdateHalo> createState() => _UpdateHaloState();
}

class _UpdateHaloState extends State<UpdateHalo> with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1100));
  late final AnimationController _pop = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650), value: 1);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync(null);
    });
  }

  @override
  void didUpdateWidget(UpdateHalo old) {
    super.didUpdateWidget(old);
    if (old.state != widget.state) _sync(old.state);
  }

  void _sync(HaloState? was) {
    final still = _still(context);
    if (widget.state == HaloState.busy && !still) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin.stop();
    }
    if (was != null && !still) _pop.forward(from: 0);
  }

  @override
  void dispose() {
    _spin.dispose();
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    final s = widget.state;
    final icon = switch (s) {
      HaloState.idle => Icons.autorenew_rounded,
      HaloState.busy => Icons.autorenew_rounded,
      HaloState.progress => Icons.south_rounded,
      HaloState.done => Icons.check_rounded,
      HaloState.offer => Icons.auto_awesome_rounded,
      HaloState.problem => Icons.priority_high_rounded,
    };
    return SizedBox(
      key: const ValueKey('update-halo'),
      width: 36,
      height: 36,
      child: AnimatedBuilder(
        animation: Listenable.merge([_spin, _pop]),
        builder: (context, _) {
          final pop = _pop.value;
          final scale = switch (s) {
            HaloState.done => Curves.elasticOut.transform(pop) * 0.4 + 0.6,
            HaloState.offer => 1 + math.sin(pop * math.pi) * 0.18,
            _ => 1.0,
          };
          final shake = s == HaloState.problem
              ? math.sin(pop * math.pi * 6) * (1 - pop) * 4
              : 0.0;
          return Transform.translate(
            offset: Offset(shake, 0),
            child: CustomPaint(
              painter: _HaloPainter(
                state: s,
                turn: _spin.value,
                progress: widget.progress,
                pulse: s == HaloState.offer ? 1 - pop : 0,
                color: t.ac,
                faint: t.faint,
              ),
              child: Center(
                child: Transform.scale(
                  scale: scale,
                  child: Icon(icon, size: 18, color: t.ac),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _HaloPainter extends CustomPainter {
  _HaloPainter({
    required this.state,
    required this.turn,
    required this.progress,
    required this.pulse,
    required this.color,
    required this.faint,
  });

  final HaloState state;
  final double turn;
  final double progress;
  final double pulse;
  final Color color;
  final Color faint;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(0.6, 0.6, size.width - 1.2, size.height - 1.2);
    final thin = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = color;
    final bold = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = color;
    switch (state) {
      case HaloState.busy:
        canvas.drawOval(r, thin..color = faint);
        canvas.drawArc(
            r, turn * math.pi * 2 - math.pi / 2, math.pi * 0.6, false, bold);
      case HaloState.progress:
        canvas.drawOval(r, thin..color = faint);
        canvas.drawArc(r, -math.pi / 2, math.pi * 2 * progress.clamp(0.0, 1.0),
            false, bold);
      default:
        canvas.drawOval(r, thin);
    }
    if (pulse > 0) {
      final grow = (1 - pulse) * 7;
      canvas.drawOval(
          r.inflate(grow),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = color.withOpacity(pulse * 0.7));
    }
  }

  @override
  bool shouldRepaint(_HaloPainter o) =>
      o.state != state ||
      o.turn != turn ||
      o.progress != progress ||
      o.pulse != pulse ||
      o.color != color;
}

/// The small outlined action at the end of the update row ("Check",
/// "Download", "Install" …), changing with a cross-fade.
class UpdateAction extends StatelessWidget {
  const UpdateAction({super.key, required this.label, this.onTap});
  final String? label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    final l = label;
    return AnimatedSwitcher(
      duration: Duration(milliseconds: _still(context) ? 0 : 260),
      transitionBuilder: (c, a) => FadeTransition(
          opacity: a, child: ScaleTransition(scale: a, child: c)),
      child: l == null
          ? const SizedBox(key: ValueKey('none'), width: 8)
          : Semantics(
              key: ValueKey(l),
              button: true,
              label: l,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onTap?.call();
                },
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  alignment: Alignment.center,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: t.ac, width: 0.9),
                    ),
                    child: Text(l,
                        style: TextStyle(
                            color: t.ac,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3)),
                  ),
                ),
              ),
            ),
    );
  }
}

// ── Maker ──────────────────────────────────────────────────────────────────

/// The developer's portrait in a ring of light that sweeps around once when
/// it comes into view.
class MakerPortrait extends StatefulWidget {
  const MakerPortrait({super.key, required this.image, this.size = 76});
  final ImageProvider image;
  final double size;

  @override
  State<MakerPortrait> createState() => _MakerPortraitState();
}

class _MakerPortraitState extends State<MakerPortrait>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_still(context)) {
        _c.value = 1;
      } else {
        _c.forward();
      }
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final v = Curves.easeInOutCubic.transform(_c.value);
        return Container(
          width: widget.size,
          height: widget.size,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: SweepGradient(
              transform: GradientRotation(v * math.pi * 2 - math.pi / 2),
              colors: [t.ac, t.faint, t.ac.withOpacity(0.6), t.ac],
              stops: const [0, 0.45, 0.8, 1],
            ),
          ),
          child: child,
        );
      },
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(shape: BoxShape.circle, color: t.bg),
        child: CircleAvatar(
            backgroundColor: t.wash, backgroundImage: widget.image),
      ),
    );
  }
}
