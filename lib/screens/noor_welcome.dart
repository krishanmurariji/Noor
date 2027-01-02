import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import '../providers/account_provider.dart';
import '../providers/connection_provider.dart';
import '../providers/daily_provider.dart';
import '../providers/player_provider.dart';
import '../providers/singer_provider.dart';
import '../providers/welcome_provider.dart';
import '../services/ytmusic_service.dart';
import '../theme/noor_icons.dart';
import '../theme/noor_look.dart';
import '../theme/noor_page_route.dart';
import '../theme/noor_shapes.dart';
import '../widgets/noor3/google_button.dart';
import '../widgets/noor3/noor_buttons.dart';
import '../widgets/noor3/noor_heading.dart';
import '../widgets/noor3/noor_picture.dart';
import '../widgets/noor3/noor_spinner.dart';
import '../widgets/noor3/noor_tap.dart';
import '../widgets/noor3/noor_top.dart';
import 'noor_singers.dart';
import 'noor_stage_scope.dart';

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

/// The screens of the Welcome, in their order.
enum _At { hello, account, singers, languages, ready }

/// Welcome, Google account, singers, languages, ready.
///
/// A build that cannot sign anybody in leaves the account out and does not
/// speak of one. Signing in brings a library back? Then there is nothing left
/// to ask, and the app opens.
///
/// From Settings ([again]) it starts with the singers, knows what was picked
/// before, and closes at the end.
class NoorWelcome extends ConsumerStatefulWidget {
  const NoorWelcome({super.key, this.again = false});
  final bool again;

  @override
  ConsumerState<NoorWelcome> createState() => _NoorWelcomeState();
}

class _NoorWelcomeState extends ConsumerState<NoorWelcome>
    with _FindsMore<NoorWelcome> {
  late final _At _first = widget.again ? _At.singers : _At.hello;
  late _At _step = _first;

  /// Whether there is an account screen; it does not change on the way.
  late final bool _accounts = !widget.again && ref.read(accountsProvider);

  _At get _before => switch (_step) {
        _At.ready => _At.languages,
        _At.languages => _At.singers,
        _At.singers when _accounts => _At.account,
        _ => _At.hello,
      };

  void _signedIn(SignedIn how) {
    if (!mounted) return;
    how == SignedIn.withMusic
        ? ref.read(welcomeProvider.notifier).done()
        : _to(_At.singers);
  }

  @override
  late final List<ArtistRef> picked = widget.again ? _keptBefore() : [];
  late final _languages = <NoorLanguage>[
    if (widget.again) ...ref.read(languagesProvider)
  ];

  void _close() {
    if (widget.again) {
      Navigator.pop(context); // Back would only go one step
    } else {
      ref.read(welcomeProvider.notifier).done();
    }
  }

  /// "Start listening": the page of whoever sings the song in the middle, with
  /// their songs to play. Nobody there (offline): only the app.
  void _start(Song? middle) {
    HapticFeedback.mediumImpact();
    _close();
    if (middle == null) return;
    final names = allSingersOf(middle, null);
    if (names.isEmpty) return;
    // Of two who sing it, the one they picked.
    final known = [...picked, ...singersOf(_languages), ...kWelcomeSingers]
        .where((a) => names.any((n) => n.toLowerCase() == a.name.toLowerCase()))
        .firstOrNull;
    // The frame of the app comes with the next picture.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pages = NoorStageScope.showing?.pages;
      if (pages == null) return;
      pages.push(NoorPageRoute(
          settings: NoorPage.singer.route,
          builder: (_) => NoorSingerPage(
              artist: known, name: known == null ? names.first : null)));
    });
  }

  /// The last screen has no step of its own.
  int get _steps => _accounts ? 4 : 3;

  /// What the first songs were last made from.
  String? _madeFrom;

  void _to(_At step) {
    HapticFeedback.selectionClick();
    setState(() => _step = step);
  }

  void _toggle(NoorLanguage one) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_languages.remove(one)) _languages.add(one);
    });
  }

  Future<void> _keepSingers() =>
      ref.read(savedSingersProvider.notifier).choose(picked, among: shown);

  /// Everything is kept first, so the first songs are made from it.
  Future<void> _ready() async {
    final from = [
      for (final s in picked) s.id,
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
    _to(_At.ready);
  }

  /// "Skip" keeps what the screens before this one were told.
  Future<void> _skip() async {
    HapticFeedback.selectionClick();
    final welcome = ref.read(welcomeProvider.notifier);
    if (_step.index > _At.singers.index) await _keepSingers();
    await welcome.done();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _step == _first,
        onPopInvokedWithResult: (gone, _) {
          if (!gone) _to(_before);
        },
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : NoorLook.pageIn,
          child: KeyedSubtree(
            key: ValueKey(_step),
            child: switch (_step) {
              _At.hello => _Hello(
                  accounts: _accounts,
                  onStart: () => _to(_accounts ? _At.account : _At.singers),
                  onSkip: _skip),
              _At.account => _Page(
                  title: 'Your account',
                  step: 0,
                  steps: _steps,
                  heading: '**Keep** everything,\non **every phone**',
                  onBack: () => _to(_At.hello),
                  onSkip: _skip,
                  body: const _Kept(),
                  footer: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        NoorGoogleButton(onDone: _signedIn),
                        const SizedBox(height: 12),
                        NoorPill('Use Noor without an account',
                            onTap: () => _to(_At.singers)),
                      ]),
                ),
              _At.singers => _Page(
                  title: 'Your artists',
                  step: _steps - 3,
                  steps: _steps,
                  heading: '**Choose** your favorite **artists**',
                  onBack: widget.again ? _close : () => _to(_before),
                  onSkip: widget.again ? null : _skip,
                  body: singersToPick(),
                  footer: _Footer(
                      count: picked.length,
                      line: picked.isEmpty && !widget.again
                          ? 'Pick at least one'
                          : 'Each one brings more like them',
                      onTap: picked.isEmpty && !widget.again
                          ? null
                          : () => _to(_At.languages)),
                ),
              _At.languages => _Page(
                  title: 'Your music',
                  step: _steps - 2,
                  steps: _steps,
                  heading: '**What** do you\n**listen** to?',
                  onBack: () => _to(_At.singers),
                  onSkip: widget.again ? null : _skip,
                  body: _Languages(picked: _languages, onTap: _toggle),
                  footer: _Footer(
                      count: _languages.length,
                      line: 'Any or none',
                      onTap: _ready),
                ),
              _At.ready => _Ready(
                  singers: picked,
                  languages: _languages,
                  onBack: () => _to(_At.languages),
                  onStart: _start),
            },
          ),
        ),
      );
}

/// Opened by "Pick singers" on Singers: the same page, any time later.
class NoorPickSingers extends ConsumerStatefulWidget {
  const NoorPickSingers({super.key});

  @override
  ConsumerState<NoorPickSingers> createState() => _NoorPickSingersState();
}

class _NoorPickSingersState extends ConsumerState<NoorPickSingers>
    with _FindsMore<NoorPickSingers> {
  @override
  late final List<ArtistRef> picked = _keptBefore();

  @override
  Widget build(BuildContext context) => _Page(
        title: 'Your artists',
        heading: '**Choose** your favorite **artists**',
        onBack: () => Navigator.maybePop(context),
        body: singersToPick(),
        footer: _Footer(
            count: picked.length,
            line: picked.isEmpty
                ? 'Change it any time'
                : 'Each one brings more like them',
            button: 'Done',
            onTap: () {
              HapticFeedback.mediumImpact();
              ref
                  .read(savedSingersProvider.notifier)
                  .choose(picked, among: shown);
              Navigator.maybePop(context);
            }),
      );
}

/// Picking singers: each one that is picked brings a few who are like them,
/// right behind, and those bring more in turn.
mixin _FindsMore<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// How many come with one pick, and how many there are at most.
  static const _few = 3, _most = 90;

  /// In the order they were picked.
  List<ArtistRef> get picked;

  /// Everyone who can be picked now.
  late final List<ArtistRef> shown = [...kWelcomeSingers];

  /// Those who came with a pick: they grow into their place.
  final _came = <String>{};
  final _asked = <String>{};

  List<ArtistRef> _keptBefore() => [
        for (final s in ref.read(savedSingersProvider))
          if (kWelcomeSingers.contains(s)) s
      ];

  Widget singersToPick() =>
      _Singers(all: shown, came: _came, picked: picked, onTap: _pick);

  void _pick(ArtistRef singer) {
    HapticFeedback.selectionClick();
    final on = !picked.contains(singer);
    setState(() => on ? picked.add(singer) : picked.remove(singer));
    if (on) unawaited(_more(singer));
  }

  Future<void> _more(ArtistRef singer) async {
    if (shown.length >= _most ||
        ref.read(connectionProvider) == Connection.offline ||
        !_asked.add(singer.id)) {
      return;
    }
    final List<ArtistRef> like;
    try {
      like = (await ref.read(singerPageProvider(singer.id).future)).similar;
    } catch (_) {
      _asked.remove(singer.id); // offline: the next pick asks again
      return;
    }
    if (!mounted) return;
    final kept = ref.read(savedSingersProvider);
    final fresh = like
        .where((a) =>
            !kept.contains(a) &&
            // The same singer may come with another id.
            !shown.any(
                (s) => s == a || s.name.toLowerCase() == a.name.toLowerCase()))
        .take(_few)
        .toList();
    if (fresh.isEmpty) return;
    setState(() {
      _came.addAll(fresh.map((a) => a.id));
      shown.insertAll(shown.indexOf(singer) + 1, fresh);
    });
  }
}

// ── The first screen ────────────────────────────────────────────────────────

class _Hello extends StatelessWidget {
  const _Hello(
      {required this.onStart, required this.onSkip, required this.accounts});
  final bool accounts;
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
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, math.max(accounts ? 16 : 52, inset.bottom)),
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // With very large text the words scroll, the buttons stay.
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const NoorHeading(
                          '**Every** song you\nlove, in **one place**',
                          style: NoorLook.message),
                      const SizedBox(height: 10),
                      Text(
                          'Search it, play it, keep it. Songs you play stay on '
                          'this phone, for when there is no internet.',
                          style: NoorLook.small
                              .copyWith(fontSize: 13.5, height: 19 / 13.5)),
                    ]),
              ),
            ),
            const SizedBox(height: 26),
            NoorPill(accounts ? 'Sign up' : 'Get started',
                filled: true, onTap: onStart),
            if (accounts)
              NoorTap(
                onTap: onStart,
                radius: 24,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  alignment: Alignment.center,
                  child: Text.rich(
                      TextSpan(children: [
                        const TextSpan(text: 'Already have an account? '),
                        TextSpan(
                            text: 'Log in',
                            style: TextStyle(fontWeight: NoorLook.strong)),
                      ]),
                      textAlign: TextAlign.center,
                      style: NoorLook.small.copyWith(color: NoorLook.ink)),
                ),
              ),
          ]),
    );
    return Stack(children: [
      LayoutBuilder(
          builder: (context, box) => Column(children: [
                Expanded(child: pictures),
                ConstrainedBox(
                    constraints: BoxConstraints(
                        maxHeight: math.max(0, box.maxHeight - under)),
                    child: words),
              ])),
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

// ── The account ─────────────────────────────────────────────────────────────

/// The picture of the account screen, and what an account keeps.
class _Kept extends StatelessWidget {
  const _Kept();

  static Widget _at(double x, double y, double size, NoorShape shape,
          NoorGlyph icon, double k,
          {String singer = '', bool main = false}) =>
      Positioned(
        left: (x - size / 2) * k,
        top: (y - size / 2) * k,
        child: NoorPicture(
            shape: shape,
            size: size * k,
            icon: icon,
            iconSize: main ? 44 * k : null,
            fill: main ? NoorLook.ink : NoorLook.raised,
            url: singer.isEmpty
                ? ''
                : sizedImage(
                    kWelcomeSingers
                        .firstWhere((s) => s.name == singer)
                        .photoUrl,
                    400)),
      );

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: LayoutBuilder(builder: (context, box) {
          final k = math.min(box.maxWidth / 393, 1.3);
          return Column(children: [
            SizedBox(
              width: 393 * k,
              height: 290 * k,
              child: ExcludeSemantics(
                child: Stack(children: [
                  Positioned(
                    left: (196.5 - 140) * k,
                    top: 5 * k,
                    child: CustomPaint(
                        size: Size.square(280 * k),
                        painter: const NoorRingPainter(
                            shape: NoorShape.star, line: NoorLook.line)),
                  ),
                  _at(196.5, 145, 200, NoorShape.wave, NoorGlyph.heart, k,
                      main: true),
                  _at(66, 80, 72, NoorShape.round, NoorGlyph.album, k),
                  _at(332, 76, 80, NoorShape.wave, NoorGlyph.person, k,
                      singer: 'Shreya Ghoshal'),
                  _at(72, 230, 76, NoorShape.wave, NoorGlyph.person, k,
                      singer: 'Arijit Singh'),
                  _at(326, 228, 70, NoorShape.star, NoorGlyph.playlist, k),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 16, 32, 0),
              child: Text(
                  'Your liked songs, playlists, albums and artists are kept '
                  'with your account.',
                  textAlign: TextAlign.center,
                  style: NoorLook.small
                      .copyWith(fontSize: 14.5, height: 21 / 14.5)),
            ),
          ]);
        }),
      );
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
    this.steps = 3,
  });

  final String title, heading;

  /// Which of the [steps] this is; null outside of the Welcome.
  final int? step;
  final int steps;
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
              label: 'Step ${step + 1} of $steps',
              child: Row(children: [
                for (var i = 0; i < steps; i++) ...[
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
  const _Singers(
      {required this.all,
      required this.came,
      required this.picked,
      required this.onTap});
  final List<ArtistRef> all, picked;

  /// The ids of those who came later.
  final Set<String> came;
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
          final still = MediaQuery.disableAnimationsOf(context);
          final time = still ? Duration.zero : NoorLook.morph;
          final placed = <Widget>[];
          var end = 0.0;
          for (final (i, singer) in all.indexed) {
            final (x, y, size) = _places[i % 10];
            final on = picked.contains(singer);
            final width = math.max(
                size * s,
                // As far as the edge of the screen.
                math.min(128.0, 2 * math.min(x, 393 - x) - 4) * s);
            final top = (y + i ~/ 10 * _period) * down - size * s / 2;
            end = math.max(end, top + size * s + name + 24);
            placed.add(AnimatedPositioned(
              // The others move on when somebody new comes in between.
              key: ValueKey('at ${singer.id}'),
              duration: time,
              curve: NoorLook.ease,
              left: x * s - width / 2,
              top: top,
              width: width,
              child: _GrowsIn(
                  grows: came.contains(singer.id) && !still,
                  child: NoorTap(
                    key: ValueKey(singer.id),
                    onTap: () => onTap(singer),
                    radius: 24,
                    selected: on,
                    child: Column(children: [
                      AnimatedScale(
                        scale: on ? 1.08 : 1,
                        duration: still ? Duration.zero : NoorLook.quick,
                        curve: NoorLook.ease,
                        child: Stack(alignment: Alignment.center, children: [
                          TweenAnimationBuilder<double>(
                            tween: Tween(end: size * s),
                            duration: time,
                            curve: NoorLook.ease,
                            builder: (_, wide, __) => NoorPicture(
                                shape: NoorShape.wave,
                                size: wide,
                                icon: NoorGlyph.person,
                                url: sizedImage(singer.photoUrl, 300)),
                          ),
                          if (on)
                            Positioned(
                              bottom: size * s * .18,
                              child: Container(
                                width: 26,
                                height: 26,
                                alignment: Alignment.center,
                                decoration: const BoxDecoration(
                                    color: NoorLook.onInk,
                                    shape: BoxShape.circle),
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
                              fontWeight:
                                  on ? FontWeight.w500 : FontWeight.w400)),
                    ]),
                  )),
            ));
          }
          return SizedBox(height: end, child: Stack(children: placed));
        },
      );
}

/// Somebody who came with a pick: they grow into their place, once.
class _GrowsIn extends StatefulWidget {
  const _GrowsIn({required this.grows, required this.child});
  final bool grows;
  final Widget child;

  @override
  State<_GrowsIn> createState() => _GrowsInState();
}

class _GrowsInState extends State<_GrowsIn>
    with SingleTickerProviderStateMixin {
  late final _in = AnimationController(
      vsync: this,
      value: widget.grows ? 0 : 1,
      duration: const Duration(milliseconds: 520));

  @override
  void initState() {
    super.initState();
    if (widget.grows) _in.forward();
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _in,
        child: ScaleTransition(
            scale: _in.drive(CurveTween(curve: Curves.easeOutBack)),
            child: widget.child),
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
  final VoidCallback onBack;
  final void Function(Song? middle) onStart;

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
              ? '**Your** artists\nare **kept**'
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
                            ? "You're offline. Search finds songs when you are "
                                'back online.'
                            : 'Songs could not be found just now. Search for one '
                                'to begin.',
                textAlign: TextAlign.center,
                style: NoorLook.body.copyWith(
                    fontSize: 14.5, height: 21 / 14.5, color: NoorLook.soft)),
          ),
        ),
      ]),
      footer: Row(children: [
        Expanded(
            child: NoorPill('Start listening',
                filled: true, onTap: () => onStart(songs.firstOrNull))),
      ]),
    );
  }
}
