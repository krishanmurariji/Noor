import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/now_playing_provider.dart';
import '../providers/player_provider.dart';
import '../providers/search_provider.dart';
import '../theme/noor_look.dart';
import '../widgets/noor3/noor_small_sheet.dart';
import '../widgets/noor_toast.dart';
import 'noor_dock.dart';
import 'noor_home.dart';
import 'noor_library.dart';
import 'noor_player_sheet.dart';
import 'noor_queue_sheet.dart';
import 'noor_room.dart';
import 'noor_search.dart';
import 'noor_settings.dart';
import 'noor_singers.dart';
import 'noor_stage_scope.dart';
import 'noor_welcome.dart';

/// The home of the app. From back to front: the pages, a veil, the player,
/// the queue, the dock and one small sheet. (Messages lie above all of it,
/// see [NoorToast].)
///
/// One number moves the sheets, [_p]: at 0 there is the page, at 1 the player
/// covers most of it, at 2 the player fills the screen and the queue covers
/// most of that. A finger moves it directly; letting go runs it to the next
/// whole number or back.
class NoorStage extends ConsumerStatefulWidget {
  const NoorStage({super.key, this.pageFor});

  /// Other pages than the app's own, for tests and pictures.
  final Widget Function(NoorPage page)? pageFor;

  @override
  ConsumerState<NoorStage> createState() => _NoorStageState();
}

class _NoorStageState extends ConsumerState<NoorStage>
    with TickerProviderStateMixin
    implements NoorStageControl {
  late final AnimationController _p =
      AnimationController(vsync: this, upperBound: 2)..addListener(_moved);

  /// Where the sheets rest, or where they are going.
  int _place = 0;

  /// The sheets that have to be there: 0 none, 1 the player, 2 the queue too.
  int _layers = 0;

  final _navigator = GlobalKey<NavigatorState>();
  late final _watcher = _PageWatcher(this);
  late final _guard = _BackGuard(_stepBack);

  /// The open pages, the one on the screen last. A page that does not say
  /// what it is counts as the one under it.
  final _open = <(Route<dynamic>, NoorPage)>[];

  /// Where the sheets were when another page opened over this one, to bring
  /// them back with it.
  final _leftAt = <Route<dynamic>, int>{};
  NoorPage _page = NoorPage.home;

  /// The pages are built once: nothing the frame does draws them again.
  late final Widget _pages = NoorStageScope(
    control: this,
    child: HeroControllerScope.none(
      child: Navigator(
        key: _navigator,
        observers: [_watcher],
        onGenerateRoute: (_) => _routeOf(NoorPage.home),
      ),
    ),
  );

  late final AnimationController _sheetOpen =
      AnimationController(vsync: this, duration: NoorLook.sheet);
  (String, WidgetBuilder)? _sheet;

  NoorPlayMode? _choosing;
  Timer? _chosen;
  final _sincePage = Stopwatch();
  NoorFrameSize? _size;

  @override
  NavigatorState? get pages => _navigator.currentState;

  @override
  void initState() {
    super.initState();
    NoorStageScope.showing = this;
    // Asked when the first song plays: then it is clear what for.
    _asks = ref.listenManual(
        playerProvider.select((p) => p.status == NebulaPlayerStatus.playing),
        (_, plays) {
      if (!plays) return;
      _asks?.close();
      _asks = null;
      unawaited(_askNotificationPermission());
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    if (identical(NoorStageScope.showing, this)) NoorStageScope.showing = null;
    _chosen?.cancel();
    _p.dispose();
    _sheetOpen.dispose();
    super.dispose();
  }

  ProviderSubscription<bool>? _asks;

  /// Android 13+ hides the media notification and lock-screen controls unless
  /// the user allows notifications. Ask once, politely, and never block on it.
  Future<void> _askNotificationPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('asked_notification_permission') ?? false) return;
      final status = await Permission.notification.status;
      if (status.isDenied) await Permission.notification.request();
      await prefs.setBool('asked_notification_permission', true);
    } catch (_) {/* playback works without it */}
  }

  // ── The sheets ────────────────────────────────────────────────────────────

  void _moved() {
    final layers = _p.value.ceil();
    if (layers != _layers) setState(() => _layers = layers);
  }

  bool get _hasSong => ref.read(nowPlayingProvider).song != null;

  @override
  void moveTo(int place) {
    final to = _hasSong ? place.clamp(0, 2) : 0;
    if (to < 1 && _choosing != null) _saveMode();
    if (to != _place) {
      NoorToast.hide();
      setState(() => _place = to);
      _settled();
    }
    if (_p.value == to) return;
    _p.animateTo(to.toDouble(), duration: NoorLook.sheet, curve: NoorLook.ease);
  }

  /// How many px of finger bring the sheets from 0 to [p], and back.
  double _pxAt(double p) =>
      math.min(p, 1) * _size!.sheet + math.max(0, p - 1) * _wayUp;
  double _pAt(double px) =>
      px <= _size!.sheet ? px / _size!.sheet : 1 + (px - _size!.sheet) / _wayUp;

  /// The finger's way from the player to the queue.
  static const _wayUp = 380.0;

  double _pullFrom = 0;
  int _pullLeast = 0, _pullMost = 0;

  @override
  void pullStart(int least, int most) {
    // One step at a time, and only as far as this part of the screen goes.
    _pullLeast = math.max(least, _place - 1);
    _pullMost = _hasSong ? math.min(most, _place + 1) : 0;
    _p.stop();
    _pullFrom = _pxAt(_p.value);
  }

  @override
  void pull(double dy) => _p.value = _pAt(_pullFrom - dy)
      .clamp(_pullLeast, math.max(_pullLeast, _pullMost))
      .toDouble();

  @override
  void pullEnd(double dy, {required bool fast}) {
    final far =
        dy.abs() > NoorLook.dragFar || (fast && dy.abs() > NoorLook.flickFar);
    final to = far ? _place + (dy < 0 ? 1 : -1) : _place;
    moveTo(to.clamp(_pullLeast, math.max(_pullLeast, _pullMost)));
  }

  // ── The black button ──────────────────────────────────────────────────────

  void _centre() {
    // The second half of a double tap must not reach the page it opened.
    if (_sincePage.isRunning &&
        _sincePage.elapsed < const Duration(milliseconds: 350)) {
      return;
    }
    if (_place < 1) {
      HapticFeedback.selectionClick();
      if (_page != NoorPage.search) return open(NoorPage.search);
      ref.read(voiceSearchRequestProvider.notifier).state++;
      return;
    }
    if (_choosing != null) {
      HapticFeedback.selectionClick();
      return _choose(_choosing!.next);
    }
    HapticFeedback.lightImpact();
    ref.read(playingActionsProvider).playPause();
  }

  void _centreTwice() {
    if (_place < 1) return;
    HapticFeedback.mediumImpact();
    _choosing != null ? _saveMode() : _choose(ref.read(playModeProvider));
  }

  void _centreHeld() {
    if (_place < 1) return;
    open(NoorPage.search);
  }

  void _choose(NoorPlayMode mode) {
    setState(() => _choosing = mode);
    _chosen?.cancel();
    _chosen = Timer(const Duration(seconds: 6), _saveMode);
  }

  void _saveMode() {
    _chosen?.cancel();
    final mode = _choosing;
    if (mode == null || !mounted) return;
    setState(() => _choosing = null);
    _settled();
    if (mode == ref.read(playModeProvider)) return;
    ref.read(playModeProvider.notifier).set(mode);
    NoorToast.show(context, mode.said);
  }

  // ── The small sheet ───────────────────────────────────────────────────────

  @override
  void showSheet(String title, WidgetBuilder body) {
    NoorToast.hide();
    setState(() => _sheet = (title, body));
    _settled();
    _sheetOpen.animateTo(1, curve: NoorLook.ease);
  }

  @override
  bool get hasSheet => _sheet != null;

  @override
  void closeSheet() {
    final closing = _sheet;
    if (closing == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _sheetOpen.animateBack(0, curve: NoorLook.ease).whenComplete(() {
      if (!mounted || _sheet != closing || _sheetOpen.value > 0) return;
      setState(() => _sheet = null);
      _settled();
    });
  }

  // ── Pages ─────────────────────────────────────────────────────────────────

  Route<void> _routeOf(NoorPage page) => MaterialPageRoute<void>(
      settings: page.route,
      builder: (_) => widget.pageFor?.call(page) ?? _pageOf(page));

  static Widget _pageOf(NoorPage page) => switch (page) {
        NoorPage.settings => const NoorSettings(),
        NoorPage.room => const NoorRoom(),
        NoorPage.pick => const NoorPickSingers(),
        NoorPage.search => const NoorSearch(),
        NoorPage.library => const NoorLibrary(),
        NoorPage.singers => const NoorSingers(),
        _ => const NoorHome(),
      };

  @override
  int get place => _place;

  @override
  void open(NoorPage page) {
    final nav = _navigator.currentState;
    if (nav == null) return;
    closeSheet();
    if (page == _open.last.$2) return moveTo(0);
    if (page == NoorPage.home) {
      _leftAt.clear();
      nav.popUntil((r) => r.isFirst);
      return moveTo(0);
    }
    if (page == NoorPage.search) ref.read(searchProvider.notifier).clear();
    // The same page further down goes, so going to and fro between Library
    // and Singers does not pile up pages.
    final before = _open.where((o) => o.$2 == page).firstOrNull?.$1;
    nav.push(_routeOf(page));
    if (before != null) nav.removeRoute(before);
  }

  void _pageOpened(Route<dynamic> route, Route<dynamic>? below) {
    final name = route.settings.name;
    final page = NoorPage.values.where((p) => p.name == name).firstOrNull ??
        _open.lastOrNull?.$2 ??
        NoorPage.home;
    _open.add((route, page));
    if (route is ModalRoute) route.registerPopEntry(_guard);
    if (below == null) return; // Home, as the app starts
    _leftAt[below] = _place;
    _sincePage
      ..reset()
      ..start();
    _pageChanged(0);
  }

  void _pageLeft(Route<dynamic> route) {
    final wasOpen = _open.last.$1 == route;
    _open.removeWhere((o) => o.$1 == route);
    _leftAt.remove(route);
    if (route is ModalRoute) route.unregisterPopEntry(_guard);
    // Back from a page that was opened in the player: the player again.
    if (wasOpen) _pageChanged(_leftAt.remove(_open.last.$1) ?? 0);
  }

  void _pageReplaced(Route<dynamic>? old, Route<dynamic>? route) {
    if (old == null || route == null) return;
    final at = _open.indexWhere((o) => o.$1 == old);
    if (at < 0) return;
    final page =
        NoorPage.values.where((p) => p.name == route.settings.name).firstOrNull;
    _open[at] = (route, page ?? _open[at].$2);
    if (old is ModalRoute) old.unregisterPopEntry(_guard);
    if (route is ModalRoute) route.registerPopEntry(_guard);
    _leftAt.remove(old);
    _pageChanged(0);
  }

  void _pageChanged(int place) {
    NoorToast.hide();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _page = _open.last.$2);
    moveTo(place);
    _settled();
  }

  // ── Back ──────────────────────────────────────────────────────────────────

  /// What Back closes before it leaves a page: the small sheet, choosing a
  /// play mode, the queue, the player.
  void _stepBack() {
    if (_sheet != null) {
      closeSheet();
    } else if (_choosing != null) {
      _saveMode();
    } else if (_place > 0) {
      moveTo(_place - 1);
    }
  }

  /// After a change: what Back does now, and where messages stand.
  void _settled() {
    if (!mounted) return;
    _guard.canPopNotifier.value =
        _onTop && _sheet == null && _choosing == null && _place == 0;
    final size = _size;
    if (size == null) return;
    NoorToast.below.value = _place == 1
        ? size.sheet
        : !_page.dock
            ? 0
            : _hasSong
                ? size.dock
                : size.dock - NoorLook.cardPeek + NoorLook.blackButton / 2;
  }

  /// Nothing of the old look (a menu, a question) lies over the frame. While
  /// it does, a Back swipe is for that and not for the page under it.
  bool _onTop = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onTop = ModalRoute.isCurrentOf(context) ?? true;
    _later();
  }

  /// [_settled], but not while the screen is being built.
  void _later() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _settled());

  @override
  Widget build(BuildContext context) {
    // From the start on, so the chosen mode holds before the player opens.
    ref.listen(playModeProvider, (_, __) {});
    ref.listen<bool>(nowPlayingProvider.select((n) => n.song != null),
        (_, has) => has ? _settled() : moveTo(0));

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: NoorLook.bar,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: NavigatorPopHandler<Object?>(
        onPopWithResult: (_) => _navigator.currentState?.maybePop(),
        child: Material(
          color: NoorLook.page,
          child: DefaultTextStyle(
            style: NoorLook.body,
            child: NoorStageScope(
              control: this,
              child: LayoutBuilder(builder: (context, box) {
                final size = NoorFrameSize(context, box.biggest);
                final old = _size;
                _size = size;
                if (old == null ||
                    old.screen != size.screen ||
                    old.dock != size.dock) {
                  _later();
                }
                return _layersOf(size);
              }),
            ),
          ),
        ),
      ),
    );
  }

  Widget _layersOf(NoorFrameSize size) {
    final covered = _layers > 0;
    final under = _sheet != null;
    return Stack(clipBehavior: Clip.hardEdge, children: [
      Positioned.fill(
        key: const ValueKey('pages'),
        child: ExcludeFocus(
          excluding: covered || under,
          child: ExcludeSemantics(
            excluding: covered,
            child: IgnorePointer(ignoring: covered, child: _pages),
          ),
        ),
      ),
      if (covered) ...[
        Positioned.fill(
          key: const ValueKey('veil'),
          child: NoorPull(
            least: 0,
            most: 1,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true, // the player's Back says it better
              onTap: () => moveTo(0),
              child: FadeTransition(
                opacity: _p.drive(_firstHalf),
                child: const ColoredBox(color: NoorLook.veil),
              ),
            ),
          ),
        ),
        _sliding(
          key: const ValueKey('player'),
          height: size.screen.height,
          top: (p) => p <= 1
              ? size.sheetTop + (size.sheet + 8) * (1 - p)
              : size.sheetTop * (2 - p),
          child: ExcludeFocus(
            excluding: under,
            child: NoorPlayerSheet(
                p: _p, size: size, onBack: () => moveTo(_place - 1)),
          ),
        ),
      ],
      if (_layers > 1)
        _sliding(
          key: const ValueKey('queue'),
          height: size.screen.height - size.queueTop,
          top: (p) =>
              size.queueTop +
              (size.screen.height - size.queueTop + 8) * (2 - p),
          child: ExcludeFocus(
            excluding: under,
            child: NoorQueueSheet(bottom: size.dock - NoorLook.cardPeek),
          ),
        ),
      Positioned(
        key: const ValueKey('dock'),
        left: 0,
        right: 0,
        bottom: 0,
        child: ExcludeFocus(
          excluding: !_page.dock || under,
          child: ExcludeSemantics(
            excluding: !_page.dock,
            child: IgnorePointer(
              ignoring: !_page.dock,
              child: AnimatedSlide(
                offset: Offset(0, _page.dock ? 0 : 1.25),
                duration: const Duration(milliseconds: 350),
                curve: NoorLook.ease,
                child: NoorDock(
                  p: _p,
                  place: _place,
                  page: _page,
                  choosing: _choosing,
                  onCentre: _centre,
                  onCentreTwice: _centreTwice,
                  onCentreHeld: _centreHeld,
                ),
              ),
            ),
          ),
        ),
      ),
      if (_sheet case (final title, final body))
        Positioned.fill(
          key: const ValueKey('sheet'),
          child: NoorSmallSheet(
            open: _sheetOpen,
            title: title,
            onClose: closeSheet,
            child: Builder(builder: body),
          ),
        ),
    ]);
  }

  static final _firstHalf =
      Animatable<double>.fromCallback((p) => math.min(p, 1));

  /// A sheet whose top edge is [top] px from the top of the screen.
  Widget _sliding({
    required Key key,
    required double height,
    required double Function(double p) top,
    required Widget child,
  }) =>
      Positioned(
        key: key,
        left: 0,
        right: 0,
        top: 0,
        height: height,
        child: AnimatedBuilder(
          animation: _p,
          child: RepaintBoundary(child: child),
          builder: (_, child) => Transform.translate(
              offset: Offset(0, top(_p.value)), child: child),
        ),
      );
}

/// Tells the frame which page is open.
class _PageWatcher extends NavigatorObserver {
  _PageWatcher(this._stage);
  final _NoorStageState _stage;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _stage._pageOpened(route, previousRoute);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _stage._pageLeft(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _stage._pageLeft(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _stage._pageReplaced(oldRoute, newRoute);
}

/// Keeps every page from closing while something of the frame has to close
/// first. Android's Back swipe asks the page on top, so it is put on each.
class _BackGuard extends PopEntry<Object?> {
  _BackGuard(this._stepBack);
  final VoidCallback _stepBack;

  @override
  final ValueNotifier<bool> canPopNotifier = ValueNotifier(true);

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (!didPop) _stepBack();
  }
}
