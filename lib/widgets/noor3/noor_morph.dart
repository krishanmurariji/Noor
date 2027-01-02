import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/noor_artwork.dart';
import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';

/// While something is on its way: a shape that melts from one of Noor's
/// shapes into the next and turns slowly. When it is there ([loading] false)
/// it melts into its own [shape] and stands still.
///
/// For who wants no movement it is its own shape from the start.
class NoorMorph extends StatefulWidget {
  const NoorMorph({
    super.key,
    required this.shape,
    this.size = 224,
    this.gap,
    this.loading = true,
    this.child,
  });

  final NoorShape shape;

  /// The width of all of it, with the ring.
  final double size;

  /// With a thin ring around it, this far outside.
  final double? gap;
  final bool loading;

  /// Inside of it, cut to the shape.
  final Widget? child;

  @override
  State<NoorMorph> createState() => _NoorMorphState();
}

class _NoorMorphState extends State<NoorMorph> with TickerProviderStateMixin {
  /// Once through all three shapes.
  late final _loop = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 4200));

  /// 1: its own shape, at rest.
  late final _rest = AnimationController(
      vsync: this,
      value: widget.loading ? 0 : 1,
      duration: const Duration(milliseconds: 520));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _go();
  }

  @override
  void didUpdateWidget(NoorMorph old) {
    super.didUpdateWidget(old);
    if (old.loading != widget.loading) _go();
  }

  void _go() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _loop.stop();
      _rest.value = 1;
    } else if (widget.loading) {
      if (_rest.value > 0) _rest.animateBack(0);
      if (!_loop.isAnimating) _loop.repeat();
    } else if (_loop.isAnimating) {
      // Nothing moves any more once it has its shape. Asked of the loop, not
      // of the shape: a picture that is there one frame later finds the shape
      // still whole, and the loop would then never stop.
      _rest.animateTo(1, curve: Curves.easeInOut).whenComplete(() {
        if (mounted && !widget.loading) _loop.stop();
      });
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    _rest.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final inside = Stack(fit: StackFit.expand, children: [
      const ColoredBox(color: NoorLook.raised),
      if (widget.child != null) widget.child!,
    ]);
    final gap = widget.gap;
    return Semantics(
      label: widget.loading ? 'Loading' : null,
      child: Center(
        child: RepaintBoundary(
          child: SizedBox.square(
            dimension: widget.size,
            child: AnimatedBuilder(
              animation: Listenable.merge([_loop, _rest]),
              child: inside,
              builder: (_, child) {
                final form = _Form(widget.shape, _loop.value, _rest.value);
                final cut = ClipPath(clipper: _FormClipper(form), child: child);
                return gap == null
                    ? cut
                    : CustomPaint(
                        painter: _FormRing(form),
                        child:
                            Padding(padding: EdgeInsets.all(gap), child: cut),
                      );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The outline at one moment: between two shapes, a little turned.
class _Form {
  const _Form(this.own, this.time, this.rest);
  final NoorShape own;

  /// 0 to 1, once through all shapes; and how far it is at rest.
  final double time, rest;

  Path path(Size size, double inset) {
    final all = [own, ...NoorShape.values.where((s) => s != own)];
    final at = time * all.length;
    final from = all[at.floor() % all.length];
    final to = all[(at.floor() + 1) % all.length];
    // Each one is held for a moment before it melts.
    final melt =
        Curves.easeInOutCubic.transform(((at % 1 - .12) / .76).clamp(0.0, 1.0));
    // A quarter turn each time round: wave and star look the same after it.
    final turn = time * math.pi / 2;
    final middle = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - inset;
    final path = Path();
    const steps = 180;
    for (var i = 0; i < steps; i++) {
      final a = i / steps * 2 * math.pi;
      final b = a - turn;
      final moving = noorEdge(from, b, wave: .07) * (1 - melt) +
          noorEdge(to, b, wave: .07) * melt;
      final r = radius * (moving * (1 - rest) + noorEdge(own, a) * rest);
      final p = middle + Offset(math.sin(a) * r, -math.cos(a) * r);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path..close();
  }

  @override
  bool operator ==(Object other) =>
      other is _Form &&
      other.own == own &&
      other.rest == rest &&
      (other.time == time || rest == 1);

  @override
  int get hashCode => Object.hash(own, rest);
}

class _FormClipper extends CustomClipper<Path> {
  const _FormClipper(this.form);
  final _Form form;

  @override
  Path getClip(Size size) => form.path(size, 0);

  @override
  bool shouldReclip(_FormClipper old) => old.form != form;
}

class _FormRing extends CustomPainter {
  const _FormRing(this.form);
  final _Form form;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
      form.path(size, 1),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = NoorLook.line);

  @override
  bool shouldRepaint(_FormRing old) => old.form != form;
}

/// The large picture on top of a page. It melts until both the page and the
/// picture are there, so there is never an empty shape that only waits.
class NoorComingPicture extends StatefulWidget {
  const NoorComingPicture({
    super.key,
    required this.shape,
    required this.size,
    required this.url,
    this.first = '',
    this.gap,
    this.icon = NoorGlyph.music,
    this.loading = false,
  });

  final NoorShape shape;
  final double size;
  final String url;

  /// A small one that was on the screen before: it shows meanwhile.
  final String first;
  final double? gap;
  final NoorGlyph icon;

  /// The page is still on its way.
  final bool loading;

  /// A picture that takes longer than this comes in without the melting.
  static const longest = Duration(seconds: 6);

  @override
  State<NoorComingPicture> createState() => _NoorComingPictureState();
}

class _NoorComingPictureState extends State<NoorComingPicture> {
  ImageStream? _stream;
  late final _listener = ImageStreamListener((image, _) {
    image.dispose();
    _there();
  }, onError: (_, __) => _there());
  Timer? _enough;
  bool _waits = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream == null) _load();
  }

  @override
  void didUpdateWidget(NoorComingPicture old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _load();
  }

  void _load() {
    _stop();
    final url = widget.url;
    _waits = url.startsWith('http');
    if (!_waits) return;
    _enough = Timer(NoorComingPicture.longest, _there);
    _stream = NoorArtwork.providerFor(url)
        .resolve(createLocalImageConfiguration(context))
      ..addListener(_listener);
  }

  void _stop() {
    _enough?.cancel();
    _stream?.removeListener(_listener);
    _stream = null;
  }

  void _there() {
    _enough?.cancel();
    if (!_waits) return;
    _waits = false;
    // Known already: it answers while this is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loading = widget.loading || _waits;
    return NoorMorph(
      shape: widget.shape,
      size: widget.size,
      gap: widget.gap,
      loading: loading,
      child: ExcludeSemantics(
        child: Stack(fit: StackFit.expand, children: [
          if (!loading)
            Center(child: NoorIcon(widget.icon, size: 26, color: NoorLook.ink)),
          if (widget.first.isNotEmpty) NoorArtwork(url: widget.first),
          if (widget.url.isNotEmpty) NoorArtwork(url: widget.url),
        ]),
      ),
    );
  }
}

/// Where the songs will be, while they are on their way.
class NoorComingSongs extends StatelessWidget {
  const NoorComingSongs({super.key, this.rows = 3});
  final int rows;

  static Widget _bar(double width, double height) => FractionallySizedBox(
        widthFactor: width,
        child: Container(
            height: height,
            decoration: BoxDecoration(
                color: NoorLook.raised,
                borderRadius: BorderRadius.circular(height / 2))),
      );

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Column(children: [
          for (var i = 0; i < rows; i++)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              child: Row(children: [
                const SizedBox.square(
                    dimension: 46,
                    child: NoorMorph(shape: NoorShape.wave, size: 46)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _bar(const [.52, .38, .6][i % 3], 12),
                        const SizedBox(height: 9),
                        _bar(const [.3, .24, .34][i % 3], 9),
                      ]),
                ),
              ]),
            ),
        ]),
      );
}

/// What was loaded comes in softly instead of all at once.
class NoorFadeIn extends StatefulWidget {
  const NoorFadeIn({super.key, required this.slivers});
  final List<Widget> slivers;

  @override
  State<NoorFadeIn> createState() => _NoorFadeInState();
}

class _NoorFadeInState extends State<NoorFadeIn>
    with SingleTickerProviderStateMixin {
  late final _in = AnimationController(vsync: this, duration: NoorLook.morph);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_in.value > 0) return;
    MediaQuery.disableAnimationsOf(context) ? _in.value = 1 : _in.forward();
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SliverFadeTransition(
      opacity: _in, sliver: SliverMainAxisGroup(slivers: widget.slivers));
}
