import 'package:flutter/widgets.dart';

import '../theme/noor_look.dart';

/// The page the app opens with. Every other page lies over it, so Back always
/// ends here.
const kNoorFirstPage = NoorPage.singers;

/// The pages inside the frame. [dock]: the bar and the song card show on it.
enum NoorPage {
  /// Set aside until the owner takes it up again: no button leads there.
  home(dock: true),
  library(dock: true),

  /// An album or a playlist.
  list(dock: true),
  singers(dock: true),
  singer(dock: true),

  /// All songs of a singer.
  songs(dock: true),
  search(dock: true),
  settings(dock: false),

  /// Listen together.
  room(dock: false),

  /// Singers to begin with, from an empty Singers.
  pick(dock: false);

  const NoorPage({required this.dock});
  final bool dock;

  /// Give this to the route of a page, so the frame knows what is open.
  RouteSettings get route => RouteSettings(name: name);
}

/// What pages, player and dock can ask of the frame. Null outside of it
/// (a page shown alone in a test).
abstract interface class NoorStageControl {
  /// The pages of the app.
  NavigatorState? get pages;

  /// Opens a main page (the first one: goes back to it). The player closes.
  void open(NoorPage page, {Offset? from});

  /// 0: the page, 1: the player, 2: the queue. The player needs a song.
  void moveTo(int place);

  /// Which of the three it is now.
  int get place;

  /// The details of the song that plays, inside the player.
  bool get details;
  void showDetails(bool on);

  /// A finger pulls the sheets. [least] and [most] say how far this part of
  /// the screen can bring them.
  void pullStart(int least, int most);
  void pull(double dy);
  void pullEnd(double dy, {required bool fast});

  /// A small sheet from the bottom.
  void showSheet(String title, WidgetBuilder body);
  bool get hasSheet;
  void closeSheet();
}

class NoorStageScope extends InheritedWidget {
  const NoorStageScope(
      {super.key, required this.control, required super.child});

  final NoorStageControl control;

  static NoorStageControl? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<NoorStageScope>()?.control;

  /// The frame that is on the screen, for the old sheets that open above it.
  static NoorStageControl? showing;

  /// Where a page opens. From a sheet above the frame (a song's details), the
  /// sheet closes and the page opens in the frame, with the bar under it.
  static NavigatorState pages(BuildContext context) {
    final inside = showing?.pages;
    final near = Navigator.of(context);
    if (inside == null || near == inside) return near;
    near.popUntil((r) => r.isFirst);
    showing?.closeSheet();
    return inside;
  }

  @override
  bool updateShouldNotify(NoorStageScope old) => old.control != control;
}

/// A page of the old look inside the frame. Its lists leave 120 px free at the
/// bottom for the old song card; the new dock is higher, so they end sooner.
class NoorOldPage extends StatelessWidget {
  const NoorOldPage({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => NoorStageScope.of(context) == null
      ? child
      : Padding(
          padding: EdgeInsets.only(
              bottom:
                  NoorLook.barHeight(MediaQuery.viewPaddingOf(context).bottom) +
                      NoorLook.cardPeek -
                      112),
          child: child);
}

/// Lets a finger pull the player and the queue up and down on [child].
class NoorPull extends StatefulWidget {
  const NoorPull({
    super.key,
    required this.least,
    required this.most,
    required this.child,
    this.enabled = true,
    this.onDown,
  });

  final int least, most;
  final bool enabled;

  /// A pull down where there is nothing left to pull down (Home: search).
  final VoidCallback? onDown;
  final Widget child;

  @override
  State<NoorPull> createState() => _NoorPullState();
}

class _NoorPullState extends State<NoorPull> {
  double _down = 0, _start = 0, _last = 0;
  Duration? _began, _moved;

  @override
  Widget build(BuildContext context) {
    final stage = NoorStageScope.of(context);
    final onDown = widget.onDown;
    if (stage == null || (!widget.enabled && onDown == null)) {
      return widget.child;
    }
    final most = widget.enabled ? widget.most : widget.least;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onVerticalDragDown: (d) => _down = _last = d.globalPosition.dy,
      onVerticalDragStart: (d) {
        _start = _last = d.globalPosition.dy;
        _began = _moved = d.sourceTimeStamp;
        stage.pullStart(widget.least, most);
      },
      onVerticalDragUpdate: (d) {
        _last = d.globalPosition.dy;
        _moved = d.sourceTimeStamp;
        stage.pull(_last - _start); // from here on it follows the finger
      },
      onVerticalDragEnd: (d) {
        final began = _began, moved = _moved;
        final dy = _last - _down;
        // Quick, and still moving when it was let go.
        final fast = began != null &&
            moved != null &&
            moved - began < NoorLook.flickTime &&
            (d.primaryVelocity ?? 0) * dy > 0;
        stage.pullEnd(dy, fast: fast);
        if (dy > NoorLook.dragFar) onDown?.call();
      },
      child: widget.child,
    );
  }
}
