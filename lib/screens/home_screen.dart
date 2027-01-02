import 'dart:async';
import 'dart:math';
import 'dart:math' as math;
import '../providers/gesture_settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/song.dart';
import '../providers/player_provider.dart';
import '../providers/library_provider.dart';
import '../providers/queue_rules.dart';
import '../providers/last_played_provider.dart';
import '../providers/local_music_provider.dart';
import '../providers/home_order_provider.dart';
import '../providers/theme_provider.dart';
import 'mini_player.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import '../widgets/search_filter_menu.dart';
import '../providers/search_provider.dart';
import '../theme/noor_palette.dart';
import '../theme/noor_artwork.dart';
import '../providers/singer_provider.dart';
import '../services/ytmusic_service.dart';
import 'noor_stage_scope.dart';
import 'singer_screen.dart';
import '../theme/noor_song_card.dart';
import '../theme/ripple_ring_clipper.dart';
import '../widgets/song_row.dart';
import '../widgets/noor_toast.dart';
import '../theme/noor_watermark.dart';
import '../theme/noor_gooey_notch.dart';
import '../theme/noor_search_button.dart';

/// Bumped by other pages (e.g. the player's Search button) to open search
/// on Home.
final homeSearchRequestProvider = StateProvider<int>((ref) => 0);

/// The three groups Home's switch picks between. Each has its own slider.
enum HomeTab {
  /// My History, My Favorites, My Music.
  library('Library'),

  /// The saved albums and the user's own playlists.
  albums('Albums'),

  /// The saved singers.
  singers('Singers');

  const HomeTab(this.label);
  final String label;
}

/// One card of the Home slider.
class HomeCategory {
  const HomeCategory(this.id, this.title, this.songs,
      {this.tab = HomeTab.library, this.album, this.singer});
  final String id;
  final String title;
  final List<Song> songs;

  /// Which slider the card belongs to.
  final HomeTab tab;

  /// A saved album's card: its songs are read from the album when it opens.
  final AlbumRef? album;

  /// A saved singer's card: the singer's top songs are read when it opens.
  final ArtistRef? singer;

  bool get isEmpty => songs.isEmpty && album == null && singer == null;
}

/// Every card of Home, all three sliders in one list. Library: My History,
/// My Favorites and My Music (always there, even when empty). Albums: each
/// saved album, then each playlist. Singers: each saved singer. [order] is
/// the user's own arrangement (hold a card and drag), if any; it applies
/// inside each slider.
List<HomeCategory> homeCategories({
  required List<Song> liked,
  required List<Song> history,
  required List<Song> onDevice,
  required List<Playlist> playlists,
  List<AlbumRef> savedAlbums = const [],
  List<ArtistRef> savedSingers = const [],
  List<String> order = const [],
}) {
  final seen = <String>{};
  final distinctHistory = history.where((s) => seen.add(s.videoId)).toList();
  return applyHomeOrder<HomeCategory>([
    HomeCategory('hist', 'My History', distinctHistory),
    HomeCategory('fav', 'My Favorites', liked),
    HomeCategory('music', 'My Music', onDevice),
    for (final a in savedAlbums)
      HomeCategory(albumCardId(a.id), a.title, const [],
          tab: HomeTab.albums, album: a),
    for (final p in playlists)
      HomeCategory(p.id, p.name, p.songs, tab: HomeTab.albums),
    for (final a in savedSingers)
      HomeCategory(singerCardId(a.id), a.name, const [],
          tab: HomeTab.singers, singer: a),
  ], (c) => c.id, order);
}

/// The id of a saved album's card / a saved singer's card.
String albumCardId(String albumId) => 'album:$albumId';
String singerCardId(String singerId) => 'singer:$singerId';

/// The cards that cannot be deleted (History, Favorites, My Music). Playlists,
/// saved albums and saved singers can be dragged up to the delete drop.
const kFixedHomeCards = {'hist', 'fav', 'music'};

/// The slider's cards for one switch position, in order.
List<HomeCategory> homeTabCards(List<HomeCategory> all, HomeTab tab) => [
      for (final c in all)
        if (c.tab == tab) c
    ];

/// [tabIds] (one slider, as arranged) written into the saved [order], leaving
/// the other sliders' places in it alone.
List<String> mergeHomeOrder(List<String> saved, List<String> tabIds) {
  final mine = tabIds.toSet();
  return [...tabIds, ...saved.where((id) => !mine.contains(id))];
}

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, this.tab = HomeTab.library});

  /// The slider it starts on.
  final HomeTab tab;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with TickerProviderStateMixin {
  String? _selectedId;

  /// Which slider the switch on top shows, and the card each one was last
  /// left on (so switching back lands where you were).
  late HomeTab _tab = widget.tab;
  final Map<HomeTab, String> _lastCard = {};

  /// Picks which song's artwork fills each slider card; new every launch.
  final int _artSeed = Random().nextInt(1 << 30);

  bool _searching = false;
  final _query = TextEditingController();
  final _queryFocus = FocusNode();

  @override
  void dispose() {
    _binNear.dispose();
    _edgeTimer?.cancel();
    _sliderScroll.dispose();
    _binDrop.dispose();
    _notchTick.dispose();
    _query.dispose();
    _queryFocus.dispose();
    super.dispose();
  }

  void _openSearch() {
    // In the new frame search is a page of its own.
    if (NoorStageScope.of(context) case final stage?) {
      return stage.open(NoorPage.search);
    }
    HapticFeedback.selectionClick();
    setState(() => _searching = true);
    Future.delayed(const Duration(milliseconds: 280), () {
      if (mounted && _searching) _queryFocus.requestFocus();
    });
  }

  void _openSettings() {
    HapticFeedback.selectionClick();
    if (NoorStageScope.of(context) case final stage?) {
      return stage.open(NoorPage.settings);
    }
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
  }

  void _closeSearch() {
    HapticFeedback.selectionClick();
    _queryFocus.unfocus();
    _query.clear();
    ref.read(searchProvider.notifier).clear();
    setState(() => _searching = false);
  }

  void _runSearch() {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    ref.read(searchProvider.notifier).search(q);
    _queryFocus.unfocus();
  }

  String _artFor(HomeCategory c) {
    if (c.singer != null) return c.singer!.photoUrl;
    if (c.album != null) return c.album!.coverUrl;
    if (c.songs.isEmpty) return '';
    final withArt = c.songs.where((s) => s.thumbnailUrl.isNotEmpty).toList();
    if (withArt.isEmpty) return '';
    return withArt[(_artSeed + c.id.hashCode).abs() % withArt.length]
        .thumbnailUrl;
  }

  void _select(String id) {
    if (_selectedId == id) return;
    HapticFeedback.selectionClick();
    setState(() {
      _selectedId = id;
      _lastCard[_tab] = id;
    });
    // Access to the phone's music may have been given meanwhile.
    if (id == 'music') ref.read(localMusicProvider.notifier).checkAgain();
  }

  /// Switches the slider to [tab]'s cards, on the card it was last left on.
  void _setTab(HomeTab tab) {
    if (tab == _tab || _arranging) return;
    HapticFeedback.selectionClick();
    setState(() {
      _tab = tab;
      _selectedId = _lastCard[tab];
    });
  }

  bool _pullFired = false;

  /// My Music can also list the phone's own music once access is given.
  bool get _needsPhoneAccess {
    final a = ref.watch(localMusicProvider).access;
    return a != LocalAccess.granted && a != LocalAccess.unsupported;
  }

  /// Swipe down on the (non-scrolling) top of Home opens search. (The
  /// player opens from the bottom card: tap it or swipe it up.)
  void _onTopVerticalSwipe(DragEndDetails d) {
    if (!_swipeSearchOn) return;
    if ((d.primaryVelocity ?? 0) > 300) _openSearch();
  }

  /// "Swipe down on Home opens search" (Settings → Gestures).
  bool get _swipeSearchOn =>
      ref.read(gestureOnProvider(NoorGesture.homeSwipeDownSearch));

  /// Pulling the song list down past its top opens search.
  bool _onListScroll(ScrollNotification n) {
    if (n is ScrollUpdateNotification &&
        n.dragDetails != null &&
        n.metrics.pixels < -80 &&
        _swipeSearchOn &&
        !_pullFired &&
        !_searching) {
      _pullFired = true;
      _openSearch();
    } else if (n is ScrollEndNotification) {
      _pullFired = false;
    }
    return false;
  }

  // ── Arranging the slider ───────────────────────────────────────────────

  /// True while the cards are laid out side by side to be dragged.
  bool _arranging = false;

  /// The order being arranged (ids), saved when a drag ends.
  List<String> _arrangeOrder = const [];

  /// The card being dragged, if any.
  String? _draggingId;

  /// Where the finger last touched a slider card (global x), and where the
  /// held card's place in the row was when arranging began: the row is
  /// laid out so that place stays under the finger.
  double _pointerX = 0;
  double _anchorX = 0;
  int _heldIndex = 0;

  void _startArranging(List<HomeCategory> cats, String heldId) {
    HapticFeedback.mediumImpact();
    setState(() {
      _arranging = true;
      _arrangeOrder = [for (final c in cats) c.id];
      _anchorX = _pointerX;
      _heldIndex = _arrangeOrder.indexOf(heldId).clamp(0, cats.length);
    });
  }

  void _stopArranging() {
    setState(() {
      _arranging = false;
      _draggingId = null;
    });
  }

  /// Moves [id] to where [target] is, as the dragged card passes over it.
  void _moveCard(String id, String target) {
    final from = _arrangeOrder.indexOf(id);
    final to = _arrangeOrder.indexOf(target);
    if (from < 0 || to < 0 || from == to) return;
    HapticFeedback.selectionClick();
    setState(() {
      _arrangeOrder = [..._arrangeOrder]
        ..removeAt(from)
        ..insert(to, id);
    });
  }

  // ── Scrolling the slider while a card is held ──────────────────────────
  // Held near either edge of the slider, the row scrolls on by itself (faster
  // the closer to the edge) until its end, and the held card keeps taking the
  // place under the finger.
  final ScrollController _sliderScroll = ScrollController();
  final GlobalKey _sliderKey = GlobalKey();
  final Map<String, GlobalKey> _cardKeys = {};
  Offset? _dragAt;
  Timer? _edgeTimer;

  /// How close the held playlist is to the delete notch (0 far, 1 at it).
  final ValueNotifier<double> _binNear = ValueNotifier(0);

  void _dragMoved(Offset global) {
    _dragAt = global;
    // 0 while the card is in its row, rising to 1 as it reaches the
    // delete notch's drop at the top.
    final top = MediaQuery.paddingOf(context).top;
    final eye = top + _notchReach;
    final row = _sliderKey.currentContext?.findRenderObject() as RenderBox?;
    final home = row == null || !row.hasSize
        ? eye + 140
        : row.localToGlobal(row.size.center(Offset.zero)).dy;
    _binNear.value = home <= eye
        ? 0
        : ((home - global.dy) / (home - eye)).clamp(0.0, 1.0).toDouble();
    _edgeTimer ??=
        Timer.periodic(const Duration(milliseconds: 16), (_) => _edgeTick());
  }

  void _edgeTick() {
    // A drag can end without word (the card rebuilt away, Noor sent to the
    // background): never keep ticking 60 times a second for nothing.
    // (Holding still at the edge is fine: it keeps scrolling.)
    final life = WidgetsBinding.instance.lifecycleState;
    if (_draggingId == null ||
        (life != null && life != AppLifecycleState.resumed)) {
      _stopEdgeScroll();
      return;
    }
    final at = _dragAt;
    final box = _sliderKey.currentContext?.findRenderObject() as RenderBox?;
    if (at == null || box == null || !_sliderScroll.hasClients) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    // Only while the finger is on the slider (not up at the notch).
    if (at.dy < rect.top - 30 || at.dy > rect.bottom + 30) return;
    const edge = 64.0, fastest = 14.0;
    var step = 0.0;
    if (at.dx < rect.left + edge) {
      step = -fastest * (1 - ((at.dx - rect.left) / edge).clamp(0.0, 1.0));
    } else if (at.dx > rect.right - edge) {
      step = fastest * (1 - ((rect.right - at.dx) / edge).clamp(0.0, 1.0));
    }
    if (step == 0) return;
    final pos = _sliderScroll.position;
    final next =
        (pos.pixels + step).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    if (next == pos.pixels) return;
    _sliderScroll.jumpTo(next);
    // The cards moved under a still finger: take the place under it.
    final held = _draggingId;
    if (held == null) return;
    for (final e in _cardKeys.entries) {
      if (e.key == held) continue;
      final b = e.value.currentContext?.findRenderObject() as RenderBox?;
      if (b == null || !b.hasSize) continue;
      final r = b.localToGlobal(Offset.zero) & b.size;
      if (at.dx >= r.left && at.dx <= r.right) {
        _moveCard(held, e.key);
        break;
      }
    }
  }

  void _stopEdgeScroll() {
    _binNear.value = 0;
    _edgeTimer?.cancel();
    _edgeTimer = null;
    _dragAt = null;
  }

  /// Letting go ends arranging (no Done button): the order is kept.
  void _dragEnded() {
    _stopEdgeScroll();
    ref
        .read(homeOrderProvider.notifier)
        .set(mergeHomeOrder(ref.read(homeOrderProvider), _arrangeOrder));
    if (_falling != null) {
      setState(() => _draggingId = null); // the notch finishes first
      return;
    }
    _stopArranging();
  }

  // ── The delete notch at the top of the screen ─────────────────────────

  /// Drop animation: the card is drawn up into the drop, which swallows it
  /// and pulls back up into the top edge.
  late final AnimationController _binDrop = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900));

  /// Ticks every frame while the notch moves (it drives the springs).
  late final AnimationController _notchTick =
      AnimationController(vsync: this, duration: const Duration(seconds: 1));
  Duration _notchLast = Duration.zero;

  /// The drop's round end (screen coordinates) and how red it is; springs,
  /// so it moves like liquid.
  final NoorSpring _orbX = NoorSpring(0);
  final NoorSpring _orbY = NoorSpring(0);
  final NoorSpring _armed = NoorSpring(0);
  bool _wasHot = false;

  /// How far below the status bar the drop can reach.
  static const double _notchReach = 64;
  static const double _notchPeek = 24;

  HomeCategory? _falling; // the playlist card dropping into the notch
  Offset _fallFrom = Offset.zero; // where it was let go (global)

  /// Where the drop is (global), for the falling card to aim at.
  Offset _binCentre(BuildContext context) => Offset(_orbX.value, _orbY.value);

  /// The part of [_binDrop] in which the card goes in; after it the drop
  /// pulls back up.
  static const double _swallowed = 0.55;

  Future<void> _dropOnBin(HomeCategory c, Offset from) async {
    HapticFeedback.mediumImpact();
    setState(() {
      _draggingId = null;
      _falling = c;
      _fallFrom = from;
    });
    await _binDrop.forward(from: 0);
    if (!mounted) return;
    final orderBefore = _arrangeOrder;
    final savedBefore = ref.read(homeOrderProvider);
    // What deleting means for each kind of card, and how to bring it back.
    Future<bool> Function()? undo;
    final album = c.album, singer = c.singer;
    if (album != null) {
      await ref.read(savedAlbumsProvider.notifier).toggle(album);
      undo = () async {
        await ref.read(savedAlbumsProvider.notifier).toggle(album);
        return true;
      };
    } else if (singer != null) {
      await ref.read(savedSingersProvider.notifier).toggle(singer);
      undo = () async {
        await ref.read(savedSingersProvider.notifier).toggle(singer);
        return true;
      };
    } else {
      final playlists = ref.read(playlistProvider);
      final at = playlists.indexWhere((p) => p.id == c.id);
      final removed = at < 0 ? null : playlists[at];
      await ref.read(playlistProvider.notifier).delete(c.id);
      if (removed != null) {
        undo = () => ref.read(playlistProvider.notifier).restore(removed, at);
      }
    }
    final left = _arrangeOrder.where((id) => id != c.id).toList();
    if (!mounted) return;
    setState(() {
      _falling = null;
      _arrangeOrder = left;
      _arranging = false;
      if (_selectedId == c.id) _selectedId = null;
      if (_lastCard[_tab] == c.id) _lastCard.remove(_tab);
    });
    _binDrop.value = 0;
    ref.read(homeOrderProvider.notifier).set(mergeHomeOrder(savedBefore, left));
    final what = singer != null ? 'removed' : 'deleted';
    NoorToast.show(
      context,
      '"${c.title}" $what',
      action: undo == null ? null : 'Undo',
      onAction: undo == null
          ? null
          : () async {
              final back = await undo!();
              if (!mounted) return;
              if (!back) {
                NoorToast.show(context,
                    'You can have up to $kMaxPlaylists playlists. Delete one to bring this back.');
                return;
              }
              setState(() => _arrangeOrder = orderBefore);
              ref
                  .read(homeOrderProvider.notifier)
                  .set(mergeHomeOrder(savedBefore, orderBefore));
            },
    );
  }

  /// Moves the drop's springs on by one frame, towards where it should be:
  /// hidden in the top edge, peeking while a playlist is held, reaching
  /// down (and leaning towards the finger) as the card comes near, red
  /// when it is over it.
  void _stepNotch(
      {required bool show, required bool hot, required double width}) {
    final top = MediaQuery.paddingOf(context).top;
    final cx = width / 2;
    final near = hot ? 1.0 : _binNear.value;
    final ease = near * near * (3 - 2 * near);
    final falling = _falling != null;
    final v = _binDrop.value;

    double ty, tx = cx, ta = hot ? 1 : 0;
    if (falling) {
      ty = v < _swallowed ? top + _notchReach : 0;
      ta = v < _swallowed ? 1 : 0;
    } else if (show) {
      ty = top + _notchPeek + (_notchReach - _notchPeek) * ease;
      final at = _dragAt;
      if (at != null && near > 0) {
        tx = cx + (at.dx - cx).clamp(-42.0, 42.0) * (0.35 + 0.45 * near);
      }
    } else {
      ty = 0;
    }

    if (hot && !_wasHot) HapticFeedback.mediumImpact();
    _wasHot = hot;

    final now = _notchTick.lastElapsedDuration ?? Duration.zero;
    // A restarted ticker counts from zero again.
    final dt = now < _notchLast ? 0.0 : (now - _notchLast).inMicroseconds / 1e6;
    _notchLast = now;
    if (MediaQuery.disableAnimationsOf(context) || _orbX.value == 0) {
      // Reduced motion (or the first frame): no bouncing, straight there.
      if (MediaQuery.disableAnimationsOf(context)) {
        _orbX.snap(tx);
        _orbY.snap(ty);
        _armed.snap(ta);
        return;
      }
      _orbX.snap(cx);
    }
    _orbX.step(tx, dt, stiffness: 200, ratio: 0.5);
    _orbY.step(ty, dt,
        stiffness: show || falling ? 400 : 1500, ratio: show ? 0.68 : 0.5);
    _armed.step(ta, dt, stiffness: 1500, ratio: 1);
  }

  /// The delete notch across the top of the screen, shown while a playlist
  /// is held: a drop of liquid hanging from the top edge, with the delete
  /// icon in it. It stretches towards the card and turns red when the card
  /// is over it; let go there and it swallows the card.
  Widget _binZone(NoorTheme t, Map<String, HomeCategory> byId) {
    final show =
        (_draggingId != null && !kFixedHomeCards.contains(_draggingId)) ||
            _falling != null;
    if ((show || _orbY.value > 1) && !_notchTick.isAnimating) {
      _notchLast = Duration.zero;
      _notchTick.repeat();
    }
    const red = Color(0xFFD64545);
    final top = MediaQuery.paddingOf(context).top;
    final width = MediaQuery.sizeOf(context).width;
    return IgnorePointer(
      ignoring: !show,
      child: DragTarget<String>(
        onWillAcceptWithDetails: (d) => !kFixedHomeCards.contains(d.data),
        onAcceptWithDetails: (d) {
          final c = byId[d.data];
          if (c != null) _dropOnBin(c, d.offset + const Offset(25, 80));
        },
        builder: (context, hovering, _) {
          final hot = hovering.isNotEmpty || _falling != null;
          return SizedBox(
            height: top + 120,
            child: AnimatedBuilder(
              animation: Listenable.merge([_notchTick, _binDrop, _binNear]),
              builder: (context, __) {
                _stepNotch(show: show, hot: hot, width: width);
                // Pulled all the way back up: stop ticking.
                if (!show && _orbY.value <= 1 && _notchTick.isAnimating) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted || _draggingId != null || _falling != null) {
                      return;
                    }
                    _notchTick.stop();
                    _orbY.snap(0);
                  });
                }
                final v = _binDrop.value;
                final gulp = _falling == null
                    ? 0.0
                    : math.sin(math.pi *
                        ((v - 0.3) / (_swallowed + 0.15 - 0.3))
                            .clamp(0.0, 1.0));
                final armed = _armed.value.clamp(0.0, 1.0);
                final orb = Offset(_orbX.value, _orbY.value);
                final r = NoorGooeyNotchPainter.radiusFor(armed, gulp);
                // The icon shows once the drop is out far enough to hold it.
                final iconIn = ((orb.dy - top - 8) / 20).clamp(0.0, 1.0);
                return Stack(clipBehavior: Clip.none, children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: NoorGooeyNotchPainter(
                        orb: orb,
                        reach: top + _notchReach,
                        armed: armed,
                        gulp: gulp,
                        liquid: t.ac,
                        hot: red,
                      ),
                    ),
                  ),
                  if (iconIn > 0)
                    Positioned(
                      left: orb.dx - r,
                      top: orb.dy - r,
                      width: r * 2,
                      height: r * 2,
                      child: Opacity(
                        opacity: iconIn,
                        child: Transform.rotate(
                          // The bin tips towards the card when it is ready.
                          angle: -0.22 * armed,
                          child: Icon(
                            armed > 0.5
                                ? Icons.delete_rounded
                                : Icons.delete_outline_rounded,
                            // Dark on the light copper at night, white on red.
                            color: Color.lerp(t.isDark ? t.bg : Colors.white,
                                Colors.white, armed),
                            size: 19 + 5 * armed,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: top + _notchReach + 34, // under the drop at its lowest
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 200),
                      opacity: show && _falling == null ? 1 : 0,
                      child: Text(
                          hot ? 'Let go to delete' : 'Drag here to delete',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: Color.lerp(t.mute, red, armed),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600)),
                    ),
                  ),
                ]);
              },
            ),
          );
        },
      ),
    );
  }

  /// The card being swallowed: drawn up into the drop, narrowing and
  /// fading as it goes in.
  Widget _fallingCard() {
    final c = _falling;
    if (c == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _binDrop,
        builder: (_, __) {
          final f = Curves.easeInCubic
              .transform((_binDrop.value / _swallowed).clamp(0.0, 1.0));
          if (f >= 1) return const SizedBox.shrink();
          final pos = Offset.lerp(_fallFrom, _binCentre(context), f)!;
          // Stretched a little as it is pulled up, like the liquid.
          final scale = (1 - f).clamp(0.06, 1.0);
          return Stack(children: [
            Positioned(
              left: pos.dx - 24,
              top: pos.dy - 76,
              child: Opacity(
                opacity: (1 - f * f).clamp(0.0, 1.0),
                child: Transform(
                  alignment: Alignment.topCenter,
                  transform: Matrix4.diagonal3Values(
                      scale * (1 - 0.25 * f), scale * (1 + 0.2 * f), 1),
                  child: SizedBox(
                    width: 48,
                    height: 152,
                    child: _CategoryCard(
                        icon: _iconFor(c.id),
                        artUrl: _artFor(c),
                        active: false),
                  ),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }

  // ── The slider ──────────────────────────────────────────────────────────

  /// One row of cards for both modes, so a hold flows straight into a
  /// drag. Normally: the open card wide, its neighbours as narrow strips.
  /// Arranging: every card a narrow strip, centred, in the order being
  /// arranged.
  Widget _slider(List<HomeCategory> cats, int index, double activeWidth,
      HomeCategory current, NoorTheme t) {
    final byId = {for (final c in cats) c.id: c};
    final n = cats.length;
    // The slider loops: after the last card comes the first. With three or
    // more cards the neighbour across the seam sits on the other side of the
    // open card (the last card before the first, the first after the last).
    final looped = [...cats];
    if (n >= 3 && index == 0) looped.insert(0, looped.removeLast());
    if (n >= 3 && index == n - 1) looped.add(looped.removeAt(0));
    final shown = !_arranging
        ? looped
        : [
            for (final id in _arrangeOrder)
              if (byId.containsKey(id)) byId[id]!,
            for (final c in cats)
              if (!_arrangeOrder.contains(c.id)) c,
          ];
    final indexOf = {for (var i = 0; i < cats.length; i++) cats[i].id: i};

    Widget card(HomeCategory c) {
      final i = indexOf[c.id]!;
      final active = !_arranging && i == index;
      final gap = (i - index + n) % n;
      final adjacent = !_arranging && n > 1 && (gap == 1 || gap == n - 1);
      final visible = _arranging || active || adjacent;
      final box = AnimatedContainer(
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        width: _arranging ? 48 : (active ? activeWidth : (adjacent ? 48 : 0)),
        margin: EdgeInsets.symmetric(horizontal: visible ? 6 : 0, vertical: 8),
        child: visible
            ? AnimatedOpacity(
                duration: const Duration(milliseconds: 150),
                opacity: _draggingId == c.id ? 0.25 : 1,
                child: _CategoryCard(
                    icon: _iconFor(c.id), artUrl: _artFor(c), active: active),
              )
            : const SizedBox.shrink(),
      );
      return DragTarget<String>(
        key: _cardKeys.putIfAbsent(c.id, () => GlobalKey()),
        onWillAcceptWithDetails: (d) {
          if (!_arranging || d.data == c.id) return false;
          _moveCard(d.data, c.id);
          return true;
        },
        builder: (context, _, __) => LongPressDraggable<String>(
          data: c.id,
          maxSimultaneousDrags: visible ? 1 : 0,
          delay: const Duration(milliseconds: 380),
          hapticFeedbackOnStart: true,
          // The lifted card sits centred under the finger.
          dragAnchorStrategy: (_, __, ___) => const Offset(25.4, 80.6),
          onDragStarted: () {
            if (!_arranging) _startArranging(cats, c.id);
            setState(() => _draggingId = c.id);
          },
          onDragUpdate: (d) => _dragMoved(d.globalPosition),
          onDragEnd: (_) => _dragEnded(),
          onDraggableCanceled: (_, __) => _dragEnded(),
          feedback: Material(
            type: MaterialType.transparency,
            child: Transform.scale(
              scale: 1.06,
              child: SizedBox(
                width: 48,
                height: 152,
                child: _CategoryCard(
                    icon: _iconFor(c.id), artUrl: _artFor(c), active: false),
              ),
            ),
          ),
          child: Listener(
            onPointerDown: (e) => _pointerX = e.position.dx,
            child: Semantics(
              button: true,
              selected: active,
              label: c.title,
              hint: active ? null : 'Show ${c.title}',
              child: GestureDetector(
                onTap: _arranging ? null : () => _select(c.id),
                child: box,
              ),
            ),
          ),
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragEnd: _arranging ? null : _onTopVerticalSwipe,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            key: _sliderKey,
            height: 168,
            child: GestureDetector(
              onHorizontalDragEnd: _arranging
                  ? null
                  : (d) {
                      final v = d.primaryVelocity ?? 0;
                      if (v < -200) {
                        if (n > 1) _select(cats[(index + 1) % n].id);
                      } else if (v > 200) {
                        if (n > 1) {
                          _select(cats[(index - 1 + n) % n].id);
                        } else if (_swipeSearchOn) {
                          _openSearch(); // a slider of one card has no before
                        }
                      }
                    },
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  controller: _sliderScroll,
                  scrollDirection: Axis.horizontal,
                  physics: _arranging
                      ? const BouncingScrollPhysics()
                      : const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: box.maxWidth - 24),
                    child: Row(
                      children: [
                        // Arranging: the narrow cards gather round the held
                        // one, whose place stays under the finger.
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 450),
                          curve: Curves.easeOutCubic,
                          width: !_arranging
                              ? 0
                              : (_anchorX - 12 - _heldIndex * 60 - 30).clamp(
                                  0.0,
                                  math.max(0.0,
                                      box.maxWidth - 24 - shown.length * 60.0)),
                        ),
                        for (final c in shown) card(c),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: SizedBox(
              key: ValueKey(_arranging),
              height: 30,
              child: Center(
                child: _arranging
                    ? Text('Drag to a new place, let go to finish',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: t.mute, fontSize: 12.5))
                    : NoorLinedLabel(current.title),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  /// The songs of the card in front. Hold a song and drag to move it
  /// (My History, My Favorites and playlists); swipe left for its actions.
  Widget _songList(BuildContext context, NoorTheme t, NebulaPlayerState ps,
      HomeCategory current, bool askPhone) {
    final movable = current.id != 'music'; // the phone's own order
    final lead = askPhone ? 1 : 0;
    return ReorderableListView.builder(
      // Room for the keyboard, so a card being named can scroll above it.
      padding: EdgeInsets.fromLTRB(
          0, 4, 0, 120 + MediaQuery.viewInsetsOf(context).bottom),
      // Always pullable, even when the list is short.
      physics:
          const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      buildDefaultDragHandles: false,
      itemCount: current.songs.length + lead,
      onReorder: (from, to) =>
          _moveSong(current, from - lead, (to - lead).clamp(0, 1 << 30)),
      proxyDecorator: (child, _, anim) => AnimatedBuilder(
        animation: anim,
        child: child, // the held song itself
        builder: (_, c) => Transform.scale(
          scale: 1 + 0.04 * Curves.easeOut.transform(anim.value),
          child: Material(
            color: Colors.transparent,
            elevation: 6 * anim.value,
            shadowColor: t.ac.withOpacity(0.35),
            borderRadius: BorderRadius.circular(kNoorCardRadius),
            child: c,
          ),
        ),
      ),
      itemBuilder: (context, i) {
        if (askPhone && i == 0) {
          return const KeyedSubtree(
              key: ValueKey('phone-access'), child: _PhoneAccessPill());
        }
        final index = i - lead;
        final song = current.songs[index];
        final targetId = ps.pendingSong?.videoId ?? ps.song?.videoId;
        final isCurrent = song.videoId == targetId;
        final loading = isCurrent &&
            (ps.status == NebulaPlayerStatus.loading ||
                (ps.pendingSong != null &&
                    ps.status != NebulaPlayerStatus.playing &&
                    ps.status != NebulaPlayerStatus.paused));
        final row = NoorSongRow(
          song: song,
          current: isCurrent,
          playing: isCurrent && ps.status == NebulaPlayerStatus.playing,
          loading: loading,
          holdForActions: !movable,
          onTap: () => _play(song, current.songs),
          onPlayPause: () => _play(song, current.songs),
        );
        final key = ValueKey('${current.id}_${song.videoId}');
        if (!movable) return KeyedSubtree(key: key, child: row);
        return ReorderableDelayedDragStartListener(
            key: key, index: i, child: row);
      },
    );
  }

  /// Moves a song within the card's list, and keeps the playing queue in
  /// step when it is that list.
  Future<void> _moveSong(HomeCategory c, int from, int to) async {
    if (to > from) to -= 1;
    if (from == to || from < 0 || from >= c.songs.length) return;
    HapticFeedback.selectionClick();
    final id = c.songs[from].videoId;
    switch (c.id) {
      case 'hist':
        await ref.read(historyProvider.notifier).move(id, to);
      case 'fav':
        await ref.read(likedProvider.notifier).move(id, to);
      case 'music':
        return;
      default:
        await ref.read(playlistProvider.notifier).moveSong(c.id, id, to);
    }
    final queue = ref.read(playerProvider).queue;
    final ids = {for (final s in c.songs) s.videoId};
    if (queue.length == c.songs.length &&
        queue.every((s) => ids.contains(s.videoId))) {
      await ref
          .read(playerProvider.notifier)
          .setQueueOrder(moveSongInList(c.songs, id, to));
    }
  }

  void _play(Song song, List<Song> queue) {
    HapticFeedback.lightImpact();
    final ps = ref.read(playerProvider);
    if (ps.song?.videoId == song.videoId) {
      ref.read(playerProvider.notifier).togglePlay();
    } else {
      // It plays on through its own list (its playlist, else My Favorites,
      // else My History), whichever card it was tapped in.
      ref
          .read(playerProvider.notifier)
          .playSong(song, queue: ref.read(playQueueProvider)(song));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(homeSearchRequestProvider, (_, __) {
      if (!_searching) _openSearch();
    });
    final playlists = ref.watch(playlistProvider);
    final history = ref.watch(historyProvider);
    final liked = ref.watch(likedSongsProvider);
    final onDevice = ref.watch(myMusicProvider);
    final ps = ref.watch(playerProvider);
    final libraryReady = ref.watch(libraryReadyProvider).valueOrNull ?? false;
    final isDark = ref.watch(themeProvider) == ThemeMode.dark;
    final t = NoorTheme.byMode(isDark);
    final topPad = MediaQuery.of(context).padding.top;
    final screenWidth = MediaQuery.of(context).size.width;

    final allCats = homeCategories(
        liked: liked,
        history: history,
        onDevice: onDevice,
        playlists: playlists,
        savedAlbums: ref.watch(savedAlbumsProvider),
        savedSingers: ref.watch(savedSingersProvider),
        order: ref.watch(homeOrderProvider));

    // The slider shows only the cards of the tab picked on top.
    final cats = homeTabCards(allCats, _tab);

    // Start on the card the tab was left on, else the first card that has
    // songs; keep the user's own choice.
    var index = cats.indexWhere((c) => c.id == _selectedId);
    if (index < 0 && cats.isNotEmpty) {
      index = cats.indexWhere((c) => c.id == _lastCard[_tab]);
      if (index < 0) index = max(0, cats.indexWhere((c) => !c.isEmpty));
      if (libraryReady) _selectedId = cats[index].id;
    }
    if (index < 0) index = 0;
    // A slider with no cards yet (no saved albums or playlists, no singers).
    final current = cats.isEmpty
        ? HomeCategory(
            'none:${_tab.name}',
            _tab == HomeTab.albums
                ? 'No albums or playlists yet'
                : 'No singers yet',
            const [],
            tab: _tab)
        : cats[index];
    final askPhone = current.id == 'music' && _needsPhoneAccess;

    // The open card, and the narrow strips either side of it (the slider
    // loops, so with three or more cards there are always two).
    final visible = cats.length >= 3 ? 3 : max(1, cats.length);
    final activeWidth =
        screenWidth - 24 - visible * 12.0 - (visible - 1) * 48.0 - 1;

    return PopScope(
      // Back (button or gesture) closes search first.
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        // A song row with its actions open handles back itself.
        if (!didPop && _searching && ref.read(openSongRowProvider) == null) {
          // Suggestions over earlier results: back shows the results first.
          if (_queryFocus.hasFocus &&
              ref.read(searchProvider).status != SearchStatus.idle) {
            _queryFocus.unfocus();
          } else {
            _closeSearch();
          }
        }
      },
      child: Scaffold(
        backgroundColor: t.bg,
        resizeToAvoidBottomInset: false,
        body: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(height: topPad + 14),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 14, 0),
                  child: SizedBox(
                    height: 44,
                    child: Row(
                      children: [
                        const NoorLogo(),
                        const SizedBox(width: 10),
                        Expanded(child: _searchField(t)),
                        const SizedBox(width: 8),
                        NoorSearchButton(
                            open: _searching,
                            onTap: _searching ? _closeSearch : _openSearch),
                        const SizedBox(width: 8),
                        // Home: Settings. While searching: the result filters.
                        Builder(
                            builder: (b) => NoorSettingsButton(
                                label:
                                    _searching ? 'Search filters' : 'Settings',
                                onTap: () => _searching
                                    ? (() {
                                        _queryFocus.unfocus();
                                        showSearchFilters(context, anchor: b);
                                      })()
                                    : _openSettings())),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                // Swipe down / pull down: Home sinks away and search drops in
                // from the top; closing search plays it in reverse.
                Expanded(
                  child: ClipRect(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 480),
                      reverseDuration: const Duration(milliseconds: 300),
                      // One after the other: the leaving page is gone in the
                      // first half of its time, the new one starts after it.
                      switchInCurve:
                          const Interval(0.3, 1, curve: Curves.easeOutCubic),
                      switchOutCurve:
                          const Interval(0.45, 1, curve: Curves.easeIn),
                      layoutBuilder: (cur, prev) => Stack(
                        alignment: Alignment.topCenter,
                        children: [...prev, if (cur != null) cur],
                      ),
                      transitionBuilder: (child, animation) {
                        final search = child.key == const ValueKey('search');
                        return FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                                    begin: search
                                        ? const Offset(0, -0.06)
                                        : const Offset(0, 0.12),
                                    end: Offset.zero)
                                .animate(animation),
                            child: search
                                ? child
                                : ScaleTransition(
                                    scale: Tween<double>(begin: 0.96, end: 1)
                                        .animate(animation),
                                    alignment: Alignment.topCenter,
                                    child: child),
                          ),
                        );
                      },
                      child: _searching
                          ? KeyedSubtree(
                              key: const ValueKey('search'),
                              child: SearchPanel(
                                  onRetry: _runSearch,
                                  query: _query,
                                  queryFocus: _queryFocus,
                                  onPick: (q) {
                                    _query.text = q;
                                    _runSearch();
                                  }))
                          : KeyedSubtree(
                              key: const ValueKey('home'),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // ── Slider ────────────────────────────────────────────────
                                  // The top of Home does not scroll, so it takes the swipe
                                  // down that opens search.
                                  // One wrapper in both modes, so starting to
                                  // arrange never rebuilds the card being held.
                                  _HomeTabSwitch(
                                      tab: _tab,
                                      enabled: !_arranging,
                                      onPick: _setTab),
                                  PopScope(
                                    canPop: !_arranging,
                                    onPopInvokedWithResult: (didPop, _) {
                                      if (!didPop && _arranging) {
                                        _stopArranging();
                                      }
                                    },
                                    child: _slider(
                                        cats, index, activeWidth, current, t),
                                  ),

                                  // ── Songs (ring-wipe reveal when the card changes) ─────────
                                  Expanded(
                                    child: AnimatedSwitcher(
                                      duration:
                                          const Duration(milliseconds: 1100),
                                      layoutBuilder: (cur, prev) => Stack(
                                        alignment: Alignment.topCenter,
                                        children: [
                                          ...prev,
                                          if (cur != null) cur
                                        ],
                                      ),
                                      transitionBuilder: (child, animation) {
                                        if (child.key != ValueKey(current.id))
                                          return child;
                                        return AnimatedBuilder(
                                          animation: animation,
                                          builder: (context, _) => ClipPath(
                                            clipper: RippleRingClipper(
                                                animation.value),
                                            child: child,
                                          ),
                                        );
                                      },
                                      child: Container(
                                        key: ValueKey(current.id),
                                        color: t.bg,
                                        child: !libraryReady
                                            ? const SizedBox.expand()
                                            : current.isEmpty
                                                ? GestureDetector(
                                                    behavior: HitTestBehavior
                                                        .translucent,
                                                    onVerticalDragEnd:
                                                        _onTopVerticalSwipe,
                                                    child: current.id ==
                                                                'music' &&
                                                            _needsPhoneAccess
                                                        ? const _PhoneAccess()
                                                        : _EmptyList(
                                                            message: switch (
                                                                current.tab) {
                                                            HomeTab.albums =>
                                                              'No albums or playlists yet',
                                                            HomeTab.singers =>
                                                              'No singers yet',
                                                            _ =>
                                                              'No song available',
                                                          }),
                                                  )
                                                : NotificationListener<
                                                    ScrollNotification>(
                                                    onNotification:
                                                        _onListScroll,
                                                    child: current.singer !=
                                                            null
                                                        ? SavedSingerSongs(
                                                            singer:
                                                                current.singer!)
                                                        : current.album != null
                                                            ? SavedAlbumSongs(
                                                                album: current
                                                                    .album!)
                                                            : _songList(
                                                                context,
                                                                t,
                                                                ps,
                                                                current,
                                                                askPhone),
                                                  ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                    ),
                  ),
                ),
              ],
            ),
            // A soft fade under the bottom card, so it reads as floating
            // above the list.
            if (NoorStageScope.of(context) == null &&
                (ps.displaySong != null ||
                    ref.watch(lastPlayedProvider) != null))
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 150,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          t.bg.withOpacity(0),
                          t.bg.withOpacity(0.92),
                          t.bg
                        ],
                        stops: const [0, 0.55, 1],
                      ),
                    ),
                  ),
                ),
              ),
            const Positioned(left: 0, right: 0, bottom: 0, child: MiniPlayer()),
            // While a playlist is held: the delete area across the top.
            Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: _binZone(t, {for (final c in cats) c.id: c})),
            Positioned.fill(child: _fallingCard()),
          ],
        ),
      ),
    );
  }

  IconData _iconFor(String id) => switch (id) {
        'fav' => Icons.favorite_rounded,
        'hist' => Icons.history_rounded,
        'music' => Icons.download_done_rounded,
        _ when id.startsWith('album:') => Icons.album_rounded,
        _ when id.startsWith('singer:') => Icons.mic_external_on_rounded,
        _ => Icons.queue_music_rounded,
      };

  /// The search input grows out from the search icon to fill the space
  /// between "Noor" and the icon.
  Widget _searchField(NoorTheme t) => LayoutBuilder(
        builder: (context, box) => Align(
          alignment: Alignment.centerRight,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            width: _searching ? box.maxWidth : 0,
            height: 40,
            decoration: BoxDecoration(
              color: t.bg,
              borderRadius: BorderRadius.circular(20),
              border: _searching ? Border.all(color: t.ac, width: 0.8) : null,
            ),
            alignment: Alignment.centerLeft,
            child: _searching
                ? TextField(
                    controller: _query,
                    focusNode: _queryFocus,
                    onSubmitted: (_) => _runSearch(),
                    textInputAction: TextInputAction.search,
                    textAlignVertical: TextAlignVertical.center,
                    cursorColor: t.ac,
                    style: TextStyle(
                        color: t.ac,
                        fontSize: 14,
                        height: 1.2,
                        fontWeight: FontWeight.w600),
                    decoration: InputDecoration(
                      isCollapsed: true,
                      hintText: 'Songs, artists…',
                      hintStyle:
                          TextStyle(color: t.mute, fontSize: 14, height: 1.2),
                      border: InputBorder.none,
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 16),
                    ),
                  )
                : null,
          ),
        ),
      );
}

/// The switch above the slider: Library, Albums and Singers. The pill slides
/// to the one picked.
class _HomeTabSwitch extends StatelessWidget {
  const _HomeTabSwitch(
      {required this.tab, required this.onPick, this.enabled = true});
  final HomeTab tab;
  final ValueChanged<HomeTab> onPick;
  final bool enabled;

  /// Fades out while a card is held, so the delete drop's hint is not
  /// written over it.
  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: !enabled,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: enabled ? 1 : 0,
          child: _drawn(context),
        ),
      );

  Widget _drawn(BuildContext context) {
    final t = NoorTheme.of(context);
    const tabs = HomeTab.values;
    // The drawn switch is 38 high; each tab's tap area is the full 48.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: SizedBox(
        height: 48,
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth / tabs.length;
            return Stack(
              children: [
                Positioned.fill(
                  top: 5,
                  bottom: 5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(19),
                      border:
                          Border.all(color: t.ac.withOpacity(0.5), width: 1),
                    ),
                  ),
                ),
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  left: tabs.indexOf(tab) * w + 3,
                  width: w - 6,
                  top: 8,
                  bottom: 8,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                        color: t.ac, borderRadius: BorderRadius.circular(16)),
                  ),
                ),
                Row(children: [
                  for (final x in tabs)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: x == tab,
                        label: x.label,
                        excludeSemantics: true,
                        onTap: enabled ? () => onPick(x) : null,
                        child: GestureDetector(
                          key: ValueKey('home-tab-${x.name}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: enabled ? () => onPick(x) : null,
                          child: Center(
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 250),
                              style: DefaultTextStyle.of(context)
                                  .style
                                  .copyWith(
                                      color: x == tab ? t.bg : t.mute,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700),
                              child: Text(x.label),
                            ),
                          ),
                        ),
                      ),
                    ),
                ]),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A slider card: one song's artwork filling a rounded card with a thin
/// accent border, and the card's icon in a small ring in the middle.
/// (The name is shown under the slider, between two thin lines.)
class _CategoryCard extends StatelessWidget {
  const _CategoryCard(
      {required this.icon, required this.artUrl, required this.active});
  final IconData icon;
  final String artUrl;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    final hasArt = artUrl.isNotEmpty;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: t.bg,
        borderRadius: BorderRadius.circular(kNoorCardRadius),
        border: Border.all(color: t.ac, width: 1),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasArt) NoorArtwork(url: artUrl),
          if (hasArt)
            AnimatedContainer(
              duration: const Duration(milliseconds: 400),
              color: Colors.black.withOpacity(active ? 0.10 : 0.30),
            ),
          Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 400),
              curve: Curves.easeOutCubic,
              width: active ? 48 : 34,
              height: active ? 48 : 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: t.bg.withOpacity(hasArt ? 0.92 : 1),
                border: Border.all(color: t.ac, width: 0.8),
              ),
              child: Icon(icon, color: t.ac, size: active ? 22 : 16),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown in the list area when the open card has no songs: a "no song"
/// icon and one line of text over the faded Noor girl.
class _EmptyList extends StatelessWidget {
  const _EmptyList({this.message = 'No song available'});
  final String message;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        const NoorGirlWatermark(),
        Padding(
          padding: const EdgeInsets.only(bottom: 90),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.music_off_rounded, size: 40, color: t.ac),
                const SizedBox(height: 12),
                Text(message,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: t.ac,
                        fontSize: 17,
                        fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// My Music with nothing in it yet and no access to the phone's music: the
/// faded girl, a short line, and the button that asks for access.
class _PhoneAccess extends ConsumerWidget {
  const _PhoneAccess();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NoorTheme.of(context);
    final blocked = ref.watch(localMusicProvider).access == LocalAccess.blocked;
    return Stack(
      fit: StackFit.expand,
      children: [
        const NoorGirlWatermark(),
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, 90),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.library_music_outlined, size: 40, color: t.ac),
                const SizedBox(height: 12),
                Text('Play the music on this phone',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: t.ac,
                        fontSize: 17,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text(
                    blocked
                        ? 'Access was turned off. Allow "Music and audio" for Noor in settings.'
                        : 'Noor needs your permission to see your music files.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: t.mute, fontSize: 13)),
                const SizedBox(height: 18),
                const _PhoneAccessPill(big: true),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The thin-bordered button that asks for access to the phone's music (or
/// opens the app's settings once Android no longer shows the question).
class _PhoneAccessPill extends ConsumerWidget {
  const _PhoneAccessPill({this.big = false});
  final bool big;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NoorTheme.of(context);
    final blocked = ref.watch(localMusicProvider).access == LocalAccess.blocked;
    final label = blocked
        ? 'Open settings'
        : (big ? 'Allow access' : 'Show music from this phone');
    return Padding(
      padding: big ? EdgeInsets.zero : const EdgeInsets.fromLTRB(14, 2, 14, 8),
      child: Center(
        child: Semantics(
          container: true,
          button: true,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              ref.read(localMusicProvider.notifier).requestAccess();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(kNoorCardRadius),
                border: Border.all(color: t.ac, width: 0.8),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.library_music_outlined, size: 16, color: t.ac),
                const SizedBox(width: 8),
                Text(label,
                    style: TextStyle(
                        color: t.ac,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// A wormhole: spiral arms turning round a dark centre, in [color].
/// [strength] 0..1 is how vivid it is; [gulp] flares it while swallowing.
