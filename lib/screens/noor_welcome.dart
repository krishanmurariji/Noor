import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/connection_provider.dart';
import '../providers/daily_provider.dart';
import '../providers/player_provider.dart';
import '../providers/singer_provider.dart';
import '../providers/welcome_provider.dart';
import '../services/ytmusic_service.dart';
import '../theme/noor_icons.dart';
import '../theme/noor_look.dart';
import '../theme/noor_shapes.dart';
import '../widgets/noor3/noor_buttons.dart';
import '../widgets/noor3/noor_heading.dart';
import '../widgets/noor3/noor_picture.dart';
import '../widgets/noor3/noor_spinner.dart';
import '../widgets/noor3/noor_tap.dart';
import '../widgets/noor3/noor_top.dart';

/// Shows the Welcome on a phone that has no songs yet, once, and [child]
/// after it. Somebody who already uses Noor sees [child] at once.
class NoorWelcomeGate extends ConsumerWidget {
  const NoorWelcomeGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final show = ref.watch(welcomeProvider);
    if (show == false) return child;
    // "Play Kesariya on Noor", said to the phone: then there is something
    // better to show than questions.
    ref.listen(playerProvider.select((p) => p.song != null), (_, plays) {
      if (plays) ref.read(welcomeProvider.notifier).done();
    });
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Color(0x00000000),
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: NoorLook.page,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Material(
        color: NoorLook.page,
        child: DefaultTextStyle(
          style: NoorLook.body,
          child: show == null ? const SizedBox.expand() : const NoorWelcome(),
        ),
      ),
    );
  }
}

/// Welcome, singers, languages, ready.
///
/// The screen for a Google account comes between the first two once there are
/// accounts (step 13 of design/noor-v3/PLAN.md). Until then nothing here
/// speaks of one.
class NoorWelcome extends ConsumerStatefulWidget {
  const NoorWelcome({super.key});

  @override
  ConsumerState<NoorWelcome> createState() => _NoorWelcomeState();
}

class _NoorWelcomeState extends ConsumerState<NoorWelcome> {
  int _step = 0;

  /// In the order they were picked.
  final _singers = <ArtistRef>[];
  final _languages = <NoorLanguage>[];

  /// What the first songs were last made from.
  String? _madeFrom;

  void _to(int step) {
    HapticFeedback.selectionClick();
    setState(() => _step = step);
  }

  void _toggle<T>(List<T> list, T one) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!list.remove(one)) list.add(one);
    });
  }

  Future<void> _keepSingers() => ref
      .read(savedSingersProvider.notifier)
      .choose(_singers, among: kWelcomeSingers);

  /// Everything is kept first, so the first songs are made from it.
  Future<void> _ready() async {
    final from = [
      for (final s in _singers) s.id,
      for (final l in _languages) l.name
    ].join(' ');
    final before = _madeFrom;
    if (from != before) {
      _madeFrom = from;
      await ref.read(languagesProvider.notifier).set([..._languages]);
      await _keepSingers();
      if (!mounted) return;
      // They went back and picked others.
      if (before != null) {
        unawaited(ref.read(dailyProvider.notifier).clear());
      }
    }
    _to(3);
  }

  /// "Skip" keeps what the screens before this one were told.
  Future<void> _skip() async {
    HapticFeedback.selectionClick();
    final welcome = ref.read(welcomeProvider.notifier);
    if (_step > 1) await _keepSingers();
    await welcome.done();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _step == 0,
        onPopInvokedWithResult: (gone, _) {
          if (!gone) _to(_step - 1);
        },
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : NoorLook.pageIn,
          child: KeyedSubtree(
            key: ValueKey(_step),
            child: switch (_step) {
              0 => _Hello(onStart: () => _to(1), onSkip: _skip),
              1 => _Page(
                  title: 'Your singers',
                  step: 0,
                  heading: '**Choose** your favorite **singers**',
                  onBack: () => _to(0),
                  onSkip: _skip,
                  body: _Singers(
                      picked: _singers, onTap: (s) => _toggle(_singers, s)),
                  footer: _Footer(
                      count: _singers.length,
                      line: 'Pick at least one',
                      onTap: _singers.isEmpty ? null : () => _to(2)),
                ),
              2 => _Page(
                  title: 'Your music',
                  step: 1,
                  heading: '**What** do you\n**listen** to?',
                  onBack: () => _to(1),
                  onSkip: _skip,
                  body: _Languages(
                      picked: _languages, onTap: (l) => _toggle(_languages, l)),
                  footer: _Footer(
                      count: _languages.length,
                      line: 'Any or none',
                      onTap: _ready),
                ),
              _ => _Ready(
                  singers: _singers,
                  languages: _languages,
                  onBack: () => _to(2),
                  onStart: () {
                    HapticFeedback.mediumImpact();
                    ref.read(welcomeProvider.notifier).done();
                  }),
            },
          ),
        ),
      );
}

/// Opened by "Pick singers" on Home: the same page, any time later.
class NoorPickSingers extends ConsumerStatefulWidget {
  const NoorPickSingers({super.key});

  @override
  ConsumerState<NoorPickSingers> createState() => _NoorPickSingersState();
}

class _NoorPickSingersState extends ConsumerState<NoorPickSingers> {
  late final _picked = [
    for (final s in ref.read(savedSingersProvider))
      if (kWelcomeSingers.contains(s)) s
  ];

  @override
  Widget build(BuildContext context) => _Page(
        title: 'Your singers',
        heading: '**Choose** your favorite **singers**',
        onBack: () => Navigator.maybePop(context),
        body: _Singers(
            picked: _picked,
            onTap: (s) {
              HapticFeedback.selectionClick();
              setState(() {
                if (!_picked.remove(s)) _picked.add(s);
              });
            }),
        footer: _Footer(
            count: _picked.length,
            line: 'Change it any time',
            button: 'Done',
            onTap: () {
              HapticFeedback.mediumImpact();
              ref
                  .read(savedSingersProvider.notifier)
                  .choose(_picked, among: kWelcomeSingers);
              Navigator.maybePop(context);
            }),
      );
}

// ── The first screen ────────────────────────────────────────────────────────

class _Hello extends StatelessWidget {
  const _Hello({required this.onStart, required this.onSkip});
  final VoidCallback onStart, onSkip;

  static Widget _at(double x, double y, double s, Widget Function(double) of,
          double size) =>
      Positioned(
          left: (x - size / 2) * s,
          top: (y - size / 2) * s,
          child: of(size * s));

  static Widget Function(double) _line(NoorShape shape) =>
      (size) => CustomPaint(
          size: Size.square(size),
          painter: NoorRingPainter(shape: shape, line: NoorLook.line));

  static Widget Function(double) _singer(NoorShape shape, String name) =>
      (size) => NoorPicture(
          shape: shape,
          size: size,
          icon: NoorGlyph.person,
          url: sizedImage(
              kWelcomeSingers.firstWhere((s) => s.name == name).photoUrl, 400));

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewPaddingOf(context);
    final under = inset.top + 68; // the first row
    final pictures = LayoutBuilder(builder: (context, box) {
      // They give way on a short phone and with large text, the words never.
      final s = math.max(
          .1,
          [
            box.maxWidth / 393,
            box.maxHeight / 594,
            (box.maxHeight - under) / 424,
          ].reduce(math.min));
      return Stack(clipBehavior: Clip.none, children: [
        Positioned(
          left: (box.maxWidth - 393 * s) / 2,
          top: math.max(0, under - 170 * s),
          width: 393 * s,
          height: 620 * s,
          child: ExcludeSemantics(
            child: Stack(clipBehavior: Clip.none, children: [
              _at(75, 92, s, _line(NoorShape.wave), 256),
              _at(420, 189, s, _line(NoorShape.wave), 140),
              _at(48, 390, s, _line(NoorShape.wave), 256),
              _at(292, 338, s, _line(NoorShape.star), 175),
              _at(340, 506, s, _line(NoorShape.round), 200),
              _at(44, 382, s, _singer(NoorShape.wave, 'Karan Aujla'), 167),
              _at(280, 264, s, _singer(NoorShape.star, 'Diljit Dosanjh'), 161),
              _at(332, 496, s, _singer(NoorShape.round, 'Arijit Singh'), 160),
            ]),
          ),
        ),
      ]);
    });
    final words = Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, math.max(52, inset.bottom)),
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: NoorHeading('**Every** song you\nlove, in **one place**',
                  style: NoorLook.message),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                  'Search it, play it, keep it. Songs you play stay on '
                  'this phone, for when there is no internet.',
                  style: NoorLook.small
                      .copyWith(fontSize: 13.5, height: 19 / 13.5)),
            ),
            const SizedBox(height: 26),
            NoorPill('Get started', filled: true, onTap: onStart),
          ]),
    );
    return Stack(children: [
      Column(children: [Expanded(child: pictures), words]),
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: NoorTopRow(
          action: NoorTap(
            onTap: onSkip,
            radius: 24,
            child: const SizedBox(
              height: 48,
              child: Padding(
                padding: EdgeInsets.only(left: 18),
                child: Center(
                    widthFactor: 1, child: Text('Skip', style: NoorLook.body)),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

// ── The frame of the others ─────────────────────────────────────────────────

class _Page extends StatelessWidget {
  const _Page({
    required this.title,
    required this.heading,
    required this.onBack,
    required this.body,
    required this.footer,
    this.onSkip,
    this.step,
  });

  final String title, heading;

  /// Which of the three this is; null outside of the Welcome.
  final int? step;
  final VoidCallback onBack;
  final VoidCallback? onSkip;
  final Widget body, footer;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        NoorPageHeader(
          title: title,
          onBack: onBack,
          action: onSkip == null
              ? null
              : NoorCircleButton(
                  icon: NoorGlyph.close,
                  iconSize: 18,
                  label: 'Skip',
                  onTap: onSkip!),
        ),
        if (step case final step?)
          Padding(
            padding: const EdgeInsets.only(top: 26),
            child: Semantics(
              label: 'Step ${step + 1} of 3',
              child: Row(children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(width: 6.5),
                  Expanded(
                    child: Container(
                      height: 3,
                      decoration: BoxDecoration(
                          color: i == step ? NoorLook.ink : NoorLook.line,
                          borderRadius: BorderRadius.circular(1.5)),
                    ),
                  ),
                ],
              ]),
            ),
          ),
        Expanded(
          child: Stack(children: [
            SingleChildScrollView(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 27, 20, 0),
                      child: NoorHeading(heading,
                          style: NoorLook.message
                              .copyWith(fontSize: 32, height: 38 / 32)),
                    ),
                    body,
                    const SizedBox(height: 40),
                  ]),
            ),
            // More of it goes on under the button.
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 44,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00DFDDD8), NoorLook.page],
                    ),
                  ),
                ),
              ),
            ),
          ]),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16,
              math.max(32, MediaQuery.viewPaddingOf(context).bottom + 12)),
          child: footer,
        ),
      ]);
}

class _Footer extends StatelessWidget {
  const _Footer(
      {required this.count,
      required this.line,
      required this.onTap,
      this.button = 'Continue'});
  final int count;
  final String line, button;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Row(children: [
        const SizedBox(width: 4),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$count picked', style: NoorLook.row),
                  Text(line, style: NoorLook.small),
                ]),
          ),
        ),
        const SizedBox(width: 12),
        // It waits for a pick, and looks like it.
        Opacity(
          opacity: onTap == null ? .4 : 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(
                minWidth: MediaQuery.sizeOf(context).width < 340 ? 120 : 160),
            child: NoorPill(button, filled: true, onTap: onTap),
          ),
        ),
      ]);
}

// ── Singers ─────────────────────────────────────────────────────────────────

class _Singers extends StatelessWidget {
  const _Singers({required this.picked, required this.onTap});
  final List<ArtistRef> picked;
  final ValueChanged<ArtistRef> onTap;

  /// The middle and size of ten of them, on a screen 393 wide. The next ten
  /// stand the same way, [_period] further down.
  static const _places = [
    (66.0, 68.0, 104.0),
    (196.0, 64.0, 104.0),
    (330.0, 68.0, 104.0),
    (130.0, 204.0, 76.0),
    (262.0, 204.0, 76.0),
    (46.0, 278.0, 80.0),
    (346.0, 278.0, 80.0),
    (196.0, 330.0, 139.0),
    (66.0, 398.0, 80.0),
    (328.0, 398.0, 80.0),
  ];
  static const _period = 452.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final s = box.maxWidth / 393;
          // Long names take two lines on a narrow phone or with large text.
          // Then everything stands further apart, so no name lies under the
          // next picture.
          final scaler = MediaQuery.textScalerOf(context);
          final lines = scaler.scale(13) / 13 / s > 1.1 ? 2 : 1;
          final name = scaler.scale(13 * 1.35) * lines + 9;
          final down = [
            s,
            (80 * s + name) / 120,
            if (lines > 1) (108 * s + name) / 126,
          ].reduce(math.max);
          final all = <Widget>[];
          for (final (i, singer) in kWelcomeSingers.indexed) {
            final (x, y, size) = _places[i % 10];
            final on = picked.contains(singer);
            final width = math.max(
                size * s,
                // As far as the edge of the screen.
                math.min(128.0, 2 * math.min(x, 393 - x) - 4) * s);
            all.add(Positioned(
              left: x * s - width / 2,
              top: (y + i ~/ 10 * _period) * down - size * s / 2,
              width: width,
              child: NoorTap(
                key: ValueKey(singer.id),
                onTap: () => onTap(singer),
                radius: 24,
                selected: on,
                child: Column(children: [
                  AnimatedScale(
                    scale: on ? 1.08 : 1,
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : NoorLook.quick,
                    curve: NoorLook.ease,
                    child: Stack(alignment: Alignment.center, children: [
                      NoorPicture(
                          shape: NoorShape.wave,
                          size: size * s,
                          icon: NoorGlyph.person,
                          url: sizedImage(singer.photoUrl, 300)),
                      if (on)
                        Positioned(
                          bottom: size * s * .18,
                          child: Container(
                            width: 26,
                            height: 26,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                                color: NoorLook.onInk, shape: BoxShape.circle),
                            child: const NoorIcon(NoorGlyph.check,
                                size: 14, color: NoorLook.ink),
                          ),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 7),
                  Text(singer.name,
                      maxLines: lines,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: NoorLook.small.copyWith(
                          color: NoorLook.ink,
                          fontWeight: on ? FontWeight.w500 : FontWeight.w400)),
                ]),
              ),
            ));
          }
          return SizedBox(
              height: (_period + 470) * down, child: Stack(children: all));
        },
      );
}

// ── Languages ───────────────────────────────────────────────────────────────

class _Languages extends StatelessWidget {
  const _Languages({required this.picked, required this.onTap});
  final List<NoorLanguage> picked;
  final ValueChanged<NoorLanguage> onTap;

  static const _places = {
    NoorLanguage.hindi: (112.0, 116.0, 164.0, NoorShape.round, 22.0),
    NoorLanguage.punjabi: (290.0, 92.0, 138.0, NoorShape.wave, 18.0),
    NoorLanguage.english: (286.0, 250.0, 152.0, NoorShape.star, 20.0),
    NoorLanguage.tamil: (88.0, 272.0, 109.0, NoorShape.wave, 14.0),
    NoorLanguage.telugu: (170.0, 378.0, 100.0, NoorShape.round, 14.0),
    NoorLanguage.bengali: (318.0, 398.0, 105.0, NoorShape.wave, 14.0),
    NoorLanguage.urdu: (52.0, 414.0, 78.0, NoorShape.star, 14.0),
  };

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final s = box.maxWidth / 393;
          return SizedBox(
            height: 462 * s,
            child: Stack(children: [
              for (final MapEntry(key: l, value: (x, y, size, shape, letters))
                  in _places.entries)
                Positioned(
                  left: (x - size / 2) * s,
                  top: (y - size / 2) * s,
                  child: NoorTap(
                    onTap: () => onTap(l),
                    radius: size * s / 2,
                    selected: picked.contains(l),
                    child: _shape(l, size * s, shape, letters * s),
                  ),
                ),
            ]),
          );
        },
      );

  Widget _shape(NoorLanguage l, double size, NoorShape shape, double letters) {
    final on = picked.contains(l);
    final name = SizedBox(
      width: size * .72,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(l.label,
              style: NoorLook.body.copyWith(
                  fontSize: letters,
                  fontWeight: on ? FontWeight.w500 : FontWeight.w400,
                  color: on ? NoorLook.onInk : NoorLook.ink)),
          if (on)
            Padding(
              padding: EdgeInsets.only(top: letters * .3),
              child: NoorIcon(NoorGlyph.check,
                  size: letters * .8, color: NoorLook.onInk),
            ),
        ]),
      ),
    );
    return SizedBox.square(
      dimension: size,
      child: on
          ? ClipPath(
              clipper: NoorShapeClipper(shape),
              child:
                  ColoredBox(color: NoorLook.ink, child: Center(child: name)))
          : CustomPaint(
              painter: NoorRingPainter(shape: shape, line: NoorLook.line),
              child: Center(child: name)),
    );
  }
}

// ── Ready ───────────────────────────────────────────────────────────────────

/// "Arijit Singh, Shreya Ghoshal and 3 more".
String _names(List<String> all, {int most = 4}) {
  if (all.length < 2) return all.join();
  final shown = all.length > most ? all.take(most - 1).toList() : [...all];
  final last = all.length > most
      ? '${all.length - shown.length} more'
      : shown.removeLast();
  return '${shown.join(', ')} and $last';
}

class _Ready extends ConsumerWidget {
  const _Ready(
      {required this.singers,
      required this.languages,
      required this.onBack,
      required this.onStart});
  final List<ArtistRef> singers;
  final List<NoorLanguage> languages;
  final VoidCallback onBack, onStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(dailyProvider);
    final songs = today.message?.songs ?? const [];
    final offline = ref.watch(connectionProvider) == Connection.offline;
    final waits = songs.isEmpty && !today.ready && !offline;
    final from = _names(
        [for (final s in singers) s.name, for (final l in languages) l.label]);
    // The middle and size of the four small ones around the big one.
    const small = [
      (56.0, 62.0, 68.0, NoorShape.round),
      (342.0, 68.0, 82.0, NoorShape.star),
      (50.0, 272.0, 80.0, NoorShape.wave),
      (344.0, 268.0, 68.0, NoorShape.round),
    ];
    return _Page(
      title: 'All set',
      step: 2,
      heading: waits
          ? '**Finding** your\nfirst **songs**'
          : songs.isEmpty
              ? '**Your** singers\nare **kept**'
              : '**Your** first songs\nare **ready**',
      onBack: onBack,
      body: Column(children: [
        LayoutBuilder(builder: (context, box) {
          final s = box.maxWidth / 393;
          return ExcludeSemantics(
            child: SizedBox(
              width: box.maxWidth,
              height: 320 * s,
              child: Stack(children: [
                Positioned(
                  left: 56 * s,
                  top: 24 * s,
                  child: NoorPicture(
                    shape: NoorShape.wave,
                    size: 281 * s,
                    gap: 23 * s,
                    line: waits ? NoorLook.line : NoorLook.ink,
                    url: songs.isEmpty ? '' : songs.first.thumbnailUrl,
                    child: waits
                        ? const NoorSpinner(size: 30, color: NoorLook.ink)
                        : null,
                  ),
                ),
                for (final (i, (x, y, size, shape)) in small.indexed)
                  if (songs.length > i + 1)
                    Positioned(
                      left: (x - size / 2) * s,
                      top: (y - size / 2) * s,
                      child: NoorPicture(
                          shape: shape,
                          size: size * s,
                          url: songs[i + 1].thumbnailUrl),
                    ),
              ]),
            ),
          );
        }),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Semantics(
            liveRegion: true,
            child: Text(
                waits
                    ? 'From $from.'
                    : songs.isNotEmpty
                        ? 'Chosen from $from. The more you play, the closer it '
                            'gets.'
                        : offline
                            ? "You're offline. Songs show on Home when you are "
                                'back online.'
                            : 'Songs could not be found just now. Noor tries '
                                'again when you open it.',
                textAlign: TextAlign.center,
                style: NoorLook.body.copyWith(
                    fontSize: 14.5, height: 21 / 14.5, color: NoorLook.soft)),
          ),
        ),
      ]),
      footer: Row(children: [
        Expanded(
            child: NoorPill('Start listening', filled: true, onTap: onStart)),
      ]),
    );
  }
}
