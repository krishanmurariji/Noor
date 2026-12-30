import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/connection_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/singer_provider.dart';
import '../../providers/song_actions_provider.dart';
import '../../providers/suggestions_provider.dart';
import '../../screens/noor_library.dart' show openAlbumPage;
import '../../screens/noor_singers.dart' show openSingerPage;
import '../../services/daily_message.dart' show shortTitle;
import '../../services/song_details.dart';
import '../../services/suggestions.dart';
import '../../services/ytmusic_service.dart';
import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import 'noor_buttons.dart';
import 'noor_picture.dart';
import 'noor_spinner.dart';
import 'noor_tap.dart';
import 'playlist_ring.dart';
import 'song_row.dart' show sayDone;

/// What is known of the song that plays, in the player itself: no card comes
/// up. The cover goes to its corner, the name stands beside it, and under them
/// tiles share the room that is left, so a song with one singer fills it as
/// well as one with six.
class NoorSongDetails extends ConsumerStatefulWidget {
  const NoorSongDetails(this.song,
      {super.key, required this.corner, required this.open});
  final Song song;

  /// The small cover stands in the corner, this large.
  final double corner;

  /// 0 to 1 while it opens.
  final double open;

  @override
  ConsumerState<NoorSongDetails> createState() => _NoorSongDetailsState();
}

class _NoorSongDetailsState extends ConsumerState<NoorSongDetails>
    with _AllAtOnce<NoorSongDetails> {
  Song get song => widget.song;
  double get corner => widget.corner;
  double get open => widget.open;

  @override
  void initState() {
    super.initState();
    _askAgain(ref, song);
  }

  @override
  void didUpdateWidget(NoorSongDetails old) {
    super.didUpdateWidget(old);
    if (old.song.videoId != song.videoId) {
      waitAgain();
      _askAgain(ref, song);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(connectionProvider, (was, now) {
      if (was != now && now == Connection.online) _askAgain(ref, song);
    });
    final (d, singers) = allKnown(song);
    final rows = singers == null
        ? const <Widget Function(double)>[]
        : noorSongTiles(context, ref, song, d, singers);

    final text = MediaQuery.textScalerOf(context).scale(100) / 100;
    return Opacity(
      opacity: open,
      child: LayoutBuilder(builder: (context, box) {
        // The tiles share what is left under the cover. Where that is too
        // little the page scrolls.
        final n = math.max(1, rows.length);
        final room = box.maxHeight - corner - 14 - _gap * (n - 1);
        final height =
            (room / n).clamp(58 * math.max(1, text), 104 * math.max(1, text));
        return SingleChildScrollView(
          child: Column(children: [
            Container(
              height: corner,
              padding: EdgeInsets.only(left: corner + 18),
              alignment: Alignment.centerLeft,
              child: Row(children: [
                Expanded(child: _name(context, d)),
                if (_wide) ...[const SizedBox(width: 10), _buttons()],
              ]),
            ),
            const SizedBox(height: 14),
            if (singers == null)
              const SizedBox(height: 90, child: _Waits())
            else
              _FadesIn(
                waited: waited,
                child: Column(children: [
                  for (final (i, row) in rows.indexed) ...[
                    if (i > 0) const SizedBox(height: _gap),
                    SizedBox(
                      height: height.toDouble(),
                      // They grow into their places, one after the other.
                      child: Transform.scale(
                          scale: 1 - (1 - open) * (.04 + .03 * i),
                          child: row(height.toDouble())),
                    ),
                  ],
                ]),
              ),
          ]),
        );
      }),
    );
  }

  Widget _name(BuildContext context, SongDetails? d) => FittedBox(
        // Large text: smaller, but all of it.
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width -
                  40 -
                  corner -
                  18 -
                  (_wide ? 58 : 0)),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(shortTitle(song),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: NoorLook.section.copyWith(
                        fontSize: 25, height: 1.15, letterSpacing: -.6)),
                if (d?.published case final v?) ...[
                  const SizedBox(height: 6),
                  Text('Released ${SongDetails.monthYear(v)}',
                      style: NoorLook.small),
                ],
              ]),
        ),
      );

  /// Room for the two buttons beside the name. A small phone has not.
  bool get _wide => corner >= 98;

  /// Across from the cover: like the song, and put it into a playlist.
  Widget _buttons() {
    final liked = ref.watch(isSongLikedProvider(song));
    return Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      NoorCircleButton(
          icon: NoorGlyph.heart,
          iconFilled: liked,
          toggled: liked,
          label: 'Like',
          onTap: () {
            HapticFeedback.mediumImpact();
            sayDone(Overlay.maybeOf(context, rootOverlay: true),
                ref.read(songActionsProvider).toggleLike(song));
          }),
      Builder(
        builder: (context) => NoorCircleButton(
            icon: NoorGlyph.playlist,
            label: 'Add to a playlist',
            onTap: () {
              HapticFeedback.selectionClick();
              final box = context.findRenderObject()! as RenderBox;
              showPlaylistRing(context, song,
                  from: box.localToGlobal(box.size.center(Offset.zero)));
            }),
      ),
    ]);
  }
}

/// What is known of [song], as rows of tiles: views and likes, who sings it,
/// album and label. A row is only there with something in it.
List<Widget Function(double height)> noorSongTiles(BuildContext context,
    WidgetRef ref, Song song, SongDetails? d, List<String> singers) {
  final (albumName, album, label) = _madeFor(ref, song, d);
  final numbers = [
    if (d?.views case final v?) (SongDetails.compactCount(v), 'views'),
    if (d?.likes case final v?) (SongDetails.compactCount(v), 'likes'),
  ];
  final facts = [
    if (albumName != null)
      _Fact('Album', album?.title ?? albumName,
          onTap: album == null ? null : () => openAlbumPage(context, album)),
    if (label != null) _Fact('Label', label),
  ];
  return [
    if (numbers.isNotEmpty)
      (_) => _side([
            for (final (value, what) in numbers) _Number(value, what),
          ]),
    if (singers.isNotEmpty) (height) => _singers(song, singers, height),
    for (var i = 0; i < facts.length; i += 2)
      (_) => _side(facts.skip(i).take(2).toList()),
  ];
}

/// The album by name, its page once that is found, and the label.
(String?, AlbumRef?, String?) _madeFor(
    WidgetRef ref, Song song, SongDetails? d) {
  final name = albumNameFor(d);
  return (
    name,
    name == null
        ? null
        : ref
            .watch(albumNamedProvider(
                '$name\n${singerNamesFor(song, d).join('|')}'))
            .valueOrNull,
    d?.credits.where((c) => c.$1 == 'Label').firstOrNull?.$2,
  );
}

const _gap = 8.0;

Widget _side(List<Widget> tiles) => Row(children: [
      for (final (i, t) in tiles.indexed) ...[
        if (i > 0) const SizedBox(width: _gap),
        Expanded(child: t),
      ],
    ]);

Widget _singers(Song song, List<String> singers, double height) => _shared([
      for (final n in singers)
        _Singer(n,
            key: ValueKey(n),
            photo: height - (singers.length == 1 ? 16 : 20),
            alone: singers.length == 1,
            opens: !song.isLocal),
    ]);

/// One takes the whole width, two share it, more go on to the right: the
/// third is cut, so it shows that there are more.
Widget _shared(List<Widget> tiles) {
  if (tiles.length < 3) return _side(tiles);
  return LayoutBuilder(
    builder: (_, box) => ListView.separated(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      itemCount: tiles.length,
      separatorBuilder: (_, __) => const SizedBox(width: _gap),
      itemBuilder: (_, i) =>
          SizedBox(width: box.maxWidth * .44, child: tiles[i]),
    ),
  );
}

/// Everything that is known of a song shows at the same moment. The answers
/// come one after the other, and a tile that came late pushed the others
/// away under the finger.
mixin _AllAtOnce<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// A singer's page that takes longer than this is not waited for.
  static const _patience = Duration(seconds: 4);

  Timer? _late;
  bool _shown = false, _enough = false;

  /// Something had to be waited for: the tiles fade in.
  bool waited = false;
  SongDetails? _of;
  List<String> _singers = const [];

  void waitAgain() {
    _late?.cancel();
    _late = null;
    _shown = _enough = waited = false;
  }

  @override
  void dispose() {
    _late?.cancel();
    super.dispose();
  }

  /// The details and who sings; no singers at all (null) while it waits.
  (SongDetails?, List<String>?) allKnown(Song song) {
    if (song.isLocal) return (null, allSingersOf(song, null));
    final details = ref.watch(songDetailsProvider(song.videoId));
    final d = details.valueOrNull;
    final named = allSingersOf(song, d);
    final singers = ref.watch(singersWithPageProvider(named.join('\n')));
    // Once shown they stay as they are, unless the song has more to say.
    if (_shown && identical(d, _of)) return (d, _singers);
    final asks = d == null && details.isLoading;
    if (!_shown) {
      final looks = !_enough &&
          named.any((n) =>
              ref.watch(songSingerProvider(n)) == null &&
              ref.watch(singerByNameProvider(n)).isLoading);
      if (!asks && looks) {
        _late ??= Timer(_patience, () {
          if (mounted) setState(() => _enough = true);
        });
      }
      if (asks || looks) {
        waited = true;
        return (d, null);
      }
    }
    _late?.cancel();
    _shown = true;
    _of = d;
    return (d, _singers = singers);
  }
}

class _Waits extends StatelessWidget {
  const _Waits();

  @override
  Widget build(BuildContext context) => Semantics(
      label: 'Loading',
      child: const Center(child: NoorSpinner(size: 20, color: NoorLook.ink)));
}

class _FadesIn extends StatelessWidget {
  const _FadesIn({required this.waited, required this.child});
  final bool waited;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: waited ? 0 : 1, end: 1),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : NoorLook.quick,
        builder: (_, v, child) => Opacity(opacity: v, child: child),
        child: child,
      );
}

/// The same in a list, under the row of a song that was tapped. Icons say what
/// each thing is, TalkBack says it in words. Numbers and the date stand free;
/// what can be opened is a pill.
class NoorSongFacts extends ConsumerStatefulWidget {
  const NoorSongFacts(this.song,
      {super.key, required this.onHeight, this.hint});
  final Song song;

  /// A playlist it would fit better in.
  final PlaylistHint? hint;

  /// How much room it takes, also when more is known.
  final void Function(double height) onHeight;

  static double _text(BuildContext context) =>
      math.max(1, MediaQuery.textScalerOf(context).scale(100) / 100);

  /// How high the line of numbers is, and a pill.
  static double _line(BuildContext context) => 40 * _text(context);
  static double _pill(BuildContext context) => 50 * _text(context);
  static const _end = 8.0;

  /// The room while it loads.
  static double heightOf(BuildContext context) => _pill(context) + _gap + _end;

  @override
  ConsumerState<NoorSongFacts> createState() => _NoorSongFactsState();
}

class _NoorSongFactsState extends ConsumerState<NoorSongFacts>
    with _AllAtOnce<NoorSongFacts> {
  double? _said;

  @override
  void initState() {
    super.initState();
    _askAgain(ref, widget.song);
  }

  /// The rows, each with its height.
  List<(double, Widget)> _rows(SongDetails? d, List<String> singers) {
    final song = widget.song;
    final line = NoorSongFacts._line(context);
    final pill = NoorSongFacts._pill(context);
    final (albumName, album, label) = _madeFor(ref, song, d);
    final numbers = [
      if (d?.views case final v?)
        (NoorGlyph.eye, SongDetails.compactCount(v), 'views'),
      if (d?.likes case final v?)
        (NoorGlyph.heart, SongDetails.compactCount(v), 'likes'),
      if (d?.published case final v?)
        (NoorGlyph.calendar, SongDetails.monthYear(v), 'released'),
    ];
    final apart = MediaQuery.sizeOf(context).width < 340 ||
        NoorSongFacts._text(context) > 1.2;
    final made = [
      if (albumName != null)
        _Made(NoorGlyph.album, 'Album', album?.title ?? albumName,
            alone: apart || label == null,
            onTap: album == null ? null : () => openAlbumPage(context, album)),
      if (label != null) _Made(NoorGlyph.label, 'Label', label),
    ];
    final alone = singers.length == 1;
    final people = [
      for (final n in singers)
        _Person(n,
            key: ValueKey(n), high: pill, alone: alone, opens: !song.isLocal),
    ];
    final fits = [
      if (widget.hint case final hint?) (pill, _Fits(song, hint)),
    ];
    return [
      // On a small phone the end of the card is off the screen.
      if (apart) ...fits,
      if (numbers.isNotEmpty) (line, _Numbers(numbers)),
      if (people.isNotEmpty) (pill, _shared(people)),
      // Side by side, or one under the other where words would be cut.
      if (apart)
        for (final m in made) (pill, m)
      else if (made.isNotEmpty)
        (pill, _side(made)),
      // Nothing at all is known: at least the whole name.
      if (numbers.isEmpty && people.isEmpty && made.isEmpty)
        (pill, _Made(NoorGlyph.music, 'Song', song.title)),
      if (!apart) ...fits,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    ref.listen(connectionProvider, (was, now) {
      if (was != now && now == Connection.online) _askAgain(ref, song);
    });
    final (d, singers) = allKnown(song);
    final rows =
        singers == null ? const <(double, Widget)>[] : _rows(d, singers);
    final height = singers == null
        ? NoorSongFacts.heightOf(context)
        : rows.fold(NoorSongFacts._end, (h, r) => h + r.$1 + _gap);
    if (height != _said) {
      _said = height;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onHeight(height);
      });
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: singers == null
          ? SizedBox(
              height: NoorSongFacts._pill(context), child: const _Waits())
          : _FadesIn(
              waited: waited,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (high, row) in rows) ...[
                      SizedBox(height: high, child: row),
                      const SizedBox(height: _gap),
                    ],
                  ]),
            ),
    );
  }
}

/// Views, likes and the date in one line, each after its icon.
class _Numbers extends StatelessWidget {
  const _Numbers(this.all);
  final List<(NoorGlyph, String, String)> all;

  @override
  Widget build(BuildContext context) => FittedBox(
        // A small phone: smaller, but all of it.
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(children: [
          const SizedBox(width: 6),
          for (final (i, (icon, value, what)) in all.indexed) ...[
            if (i > 0) const SizedBox(width: 26),
            Semantics(
              label: what == 'released' ? 'Released $value' : '$value $what',
              child: ExcludeSemantics(
                child: Row(children: [
                  NoorIcon(icon, size: 18, color: NoorLook.soft),
                  const SizedBox(width: 8),
                  Text(value,
                      style: NoorLook.section
                          .copyWith(height: 1.2, letterSpacing: -.5)),
                ]),
              ),
            ),
          ],
          const SizedBox(width: 6),
        ]),
      );
}

BoxDecoration _pillOf(double high) => BoxDecoration(
    color: NoorLook.raised, borderRadius: BorderRadius.circular(high / 2));

/// Who sings it: the photo and the name. Opens the page.
class _Person extends ConsumerWidget {
  const _Person(this.name,
      {super.key,
      required this.high,
      required this.alone,
      required this.opens});
  final String name;
  final double high;
  final bool alone, opens;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final singer = opens ? ref.watch(songSingerProvider(name)) : null;
    final url = singer?.photoUrl ?? '';
    return NoorTap(
      onTap: opens
          ? () => openSingerPage(context, artist: singer, name: name)
          : null,
      label: opens ? 'Open $name' : name,
      radius: high / 2,
      child: ExcludeSemantics(
        child: Container(
          height: high,
          padding: const EdgeInsets.only(left: 5, right: 16),
          decoration: _pillOf(high),
          child: Row(children: [
            NoorPicture(
                shape: NoorShape.wave,
                size: high - 10,
                fill: NoorLook.panel,
                icon: NoorGlyph.person,
                iconSize: 18,
                url: url.isEmpty ? '' : sizedImage(url, 160)),
            const SizedBox(width: 11),
            Expanded(
              child: Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NoorLook.row),
            ),
            if (alone && opens)
              const NoorIcon(NoorGlyph.forward, size: 17, color: NoorLook.ink),
          ]),
        ),
      ),
    );
  }
}

/// The album or the label after its icon. Only an album that opens is a pill.
class _Made extends StatelessWidget {
  const _Made(this.icon, this.what, this.value,
      {this.onTap, this.alone = false});
  final NoorGlyph icon;
  final String what, value;
  final VoidCallback? onTap;

  /// It has the whole line, so there is room for the arrow.
  final bool alone;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        final high = box.maxHeight;
        final row = Container(
          height: high,
          padding: EdgeInsets.only(left: onTap == null ? 6 : 16, right: 14),
          decoration: onTap == null ? null : _pillOf(high),
          child: Row(children: [
            NoorIcon(icon,
                size: 18, color: onTap == null ? NoorLook.soft : NoorLook.ink),
            const SizedBox(width: 10),
            Expanded(
              child: Text(value,
                  maxLines: onTap == null ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: NoorLook.row.copyWith(fontSize: 14, height: 1.2)),
            ),
            if (alone && onTap != null)
              const NoorIcon(NoorGlyph.forward, size: 17, color: NoorLook.ink),
          ]),
        );
        final said = '$what $value';
        return onTap == null
            ? Semantics(label: said, child: ExcludeSemantics(child: row))
            : NoorTap(
                onTap: onTap,
                label: said,
                radius: high / 2,
                child: ExcludeSemantics(child: row));
      });
}

/// "Fits better in Punjabi": one tap moves it there, the × says no for good.
class _Fits extends ConsumerWidget {
  const _Fits(this.song, this.hint);
  final Song song;
  final PlaylistHint hint;

  Future<void> _move(BuildContext context, WidgetRef ref) async {
    HapticFeedback.mediumImpact();
    // The row may be gone by the time there is something to say.
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    sayDone(
        overlay,
        await ref
            .read(songActionsProvider)
            .toggleInPlaylist(hint.playlist, song));
  }

  void _no(BuildContext context, WidgetRef ref) {
    HapticFeedback.selectionClick();
    final suggested = ref.read(suggestedProvider.notifier);
    final what = Suggestions.refusal(song, hint.playlist.id);
    suggested.refuse(what);
    sayDone(Overlay.maybeOf(context, rootOverlay: true), (
      said: hint.moves ? 'It stays where it is' : 'Not suggested again',
      undo: () => suggested.refuse(what, no: false)
    ));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      LayoutBuilder(builder: (context, box) {
        final high = box.maxHeight;
        final word = hint.moves ? 'Move' : 'Add';
        final name = hint.playlist.name;
        return Container(
          height: high,
          padding: const EdgeInsets.only(left: 14),
          decoration: BoxDecoration(
              border: Border.all(color: NoorLook.hint, width: 2),
              borderRadius: BorderRadius.circular(high / 2)),
          child: Row(children: [
            if (box.maxWidth > 300) ...[
              const NoorIcon(NoorGlyph.playlist, size: 18, color: NoorLook.ink),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text('Fits ${hint.moves ? 'better ' : ''}in $name',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NoorLook.row.copyWith(fontSize: 14, height: 1.15)),
            ),
            NoorTap(
              onTap: () => _no(context, ref),
              label: 'Do not suggest $name',
              radius: 20,
              child: const SizedBox(
                width: 40,
                height: double.infinity,
                child: Center(
                    child: NoorIcon(NoorGlyph.close,
                        size: 15, color: NoorLook.soft)),
              ),
            ),
            NoorTap(
              onTap: () => _move(context, ref),
              label: '$word to $name',
              radius: high / 2,
              child: ExcludeSemantics(
                child: Container(
                  margin: const EdgeInsets.all(4),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: NoorLook.ink,
                      borderRadius: BorderRadius.circular(high / 2)),
                  child: Text(word,
                      style: NoorLook.chip.copyWith(
                          color: NoorLook.onInk, fontWeight: FontWeight.w500)),
                ),
              ),
            ),
          ]),
        );
      });
}

/// What could not be loaded before is asked for once more. Nothing is said
/// when it fails again: a tile only shows with something in it.
void _askAgain(WidgetRef ref, Song song) =>
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!ref.context.mounted || song.isLocal) return;
      final known = songDetailsProvider(song.videoId);
      final now = ref.read(known);
      if (!now.isLoading && now.valueOrNull == null) ref.invalidate(known);
    });

class _Tile extends StatelessWidget {
  const _Tile(
      {required this.child,
      this.padding = const EdgeInsets.symmetric(horizontal: 16)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        height: double.infinity,
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
            color: NoorLook.raised, borderRadius: BorderRadius.circular(22)),
        child: child,
      );
}

/// "42.8M views", the number large.
class _Number extends StatelessWidget {
  const _Number(this.value, this.what);
  final String value, what;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: _Tile(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(value,
                      style: NoorLook.section.copyWith(
                          fontSize: 30, height: 1.1, letterSpacing: -1)),
                  const SizedBox(width: 7),
                  Text(what, style: NoorLook.small),
                ]),
          ),
        ),
      );
}

class _Fact extends StatelessWidget {
  const _Fact(this.what, this.value, {this.onTap});
  final String what, value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tile = _Tile(
      padding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
      child: Row(children: [
        Expanded(
          child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(what, maxLines: 1, style: NoorLook.small),
                Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NoorLook.row.copyWith(fontSize: 14)),
              ]),
        ),
        if (onTap != null)
          const NoorIcon(NoorGlyph.forward, size: 16, color: NoorLook.ink),
      ]),
    );
    return MergeSemantics(
        child: onTap == null
            ? tile
            : NoorTap(onTap: onTap, radius: 22, child: tile));
  }
}

class _Singer extends ConsumerWidget {
  const _Singer(this.name,
      {super.key,
      required this.photo,
      required this.alone,
      required this.opens});
  final String name;
  final double photo;
  final bool alone, opens;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final singer = opens ? ref.watch(songSingerProvider(name)) : null;
    final url = singer?.photoUrl ?? '';
    return NoorTap(
      onTap: opens
          ? () => openSingerPage(context, artist: singer, name: name)
          : null,
      label: opens ? 'Open $name' : name,
      radius: 22,
      child: ExcludeSemantics(
        child: _Tile(
          padding: EdgeInsets.fromLTRB(alone ? 8 : 10, 0, alone ? 16 : 10, 0),
          child: Row(children: [
            NoorPicture(
                shape: NoorShape.wave,
                size: math.min(photo, 84),
                fill: NoorLook.panel,
                icon: NoorGlyph.person,
                url: url.isEmpty ? '' : sizedImage(url, 240)),
            SizedBox(width: alone ? 14 : 9),
            Expanded(
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (alone)
                      Text('Artist', maxLines: 1, style: NoorLook.small),
                    Text(name,
                        maxLines: alone ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: NoorLook.row.copyWith(
                            fontSize: alone ? 17 : 13.5, height: 1.2)),
                  ]),
            ),
            if (alone && opens)
              const NoorIcon(NoorGlyph.forward, size: 18, color: NoorLook.ink),
          ]),
        ),
      ),
    );
  }
}
