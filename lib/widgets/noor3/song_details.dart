import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/connection_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/singer_provider.dart';
import '../../providers/song_actions_provider.dart';
import '../../screens/noor_library.dart' show openAlbumPage;
import '../../screens/noor_singers.dart' show openSingerPage;
import '../../services/daily_message.dart' show shortTitle;
import '../../services/song_details.dart';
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
      {super.key,
      required this.singers,
      required this.corner,
      required this.open});
  final Song song;
  final List<String> singers;

  /// The small cover stands in the corner, this large.
  final double corner;

  /// 0 to 1 while it opens.
  final double open;

  @override
  ConsumerState<NoorSongDetails> createState() => _NoorSongDetailsState();
}

class _NoorSongDetailsState extends ConsumerState<NoorSongDetails> {
  Song get song => widget.song;
  List<String> get singers => widget.singers;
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
    if (old.song.videoId != song.videoId) _askAgain(ref, song);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(connectionProvider, (was, now) {
      if (was != now && now == Connection.online) _askAgain(ref, song);
    });
    final details = song.isLocal
        ? const AsyncData<SongDetails?>(null)
        : ref.watch(songDetailsProvider(song.videoId));
    final d = details.valueOrNull;
    final rows = noorSongTiles(context, ref, song, d, singers);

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
/// album and label. A row is only there with something in it. [released]: with
/// when it came out, where that does not stand beside the name.
List<Widget Function(double height)> noorSongTiles(BuildContext context,
    WidgetRef ref, Song song, SongDetails? d, List<String> singers,
    {bool released = false}) {
  final albumName = albumNameFor(d);
  final album = albumName == null
      ? null
      : ref
          .watch(albumNamedProvider(
              '$albumName\n${singerNamesFor(song, d).join('|')}'))
          .valueOrNull;
  final label = d?.credits.where((c) => c.$1 == 'Label').firstOrNull?.$2;
  final numbers = [
    if (d?.views case final v?) (SongDetails.compactCount(v), 'views'),
    if (d?.likes case final v?) (SongDetails.compactCount(v), 'likes'),
  ];
  final facts = [
    if (albumName != null)
      _Fact('Album', album?.title ?? albumName,
          onTap: album == null ? null : () => openAlbumPage(context, album)),
    if (label != null) _Fact('Label', label),
    if (released)
      if (d?.published case final v?)
        _Fact('Released', SongDetails.monthYear(v)),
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

const _gap = 8.0;

Widget _side(List<Widget> tiles) => Row(children: [
      for (final (i, t) in tiles.indexed) ...[
        if (i > 0) const SizedBox(width: _gap),
        Expanded(child: t),
      ],
    ]);

/// One takes the whole width, two share it, more go on to the right: the
/// third is cut, so it shows that there are more.
Widget _singers(Song song, List<String> singers, double height) {
  final tiles = [
    for (final n in singers)
      _Singer(n,
          key: ValueKey(n),
          photo: height - (singers.length == 1 ? 16 : 20),
          alone: singers.length == 1,
          opens: !song.isLocal),
  ];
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

/// The same in a list, under the row of a song that was tapped.
class NoorSongFacts extends ConsumerStatefulWidget {
  const NoorSongFacts(this.song, {super.key, required this.onHeight});
  final Song song;

  /// How much room it takes, also when more is known.
  final void Function(double height) onHeight;

  static double tileOf(BuildContext context) =>
      58 * math.max(1, MediaQuery.textScalerOf(context).scale(100) / 100);

  @override
  ConsumerState<NoorSongFacts> createState() => _NoorSongFactsState();
}

class _NoorSongFactsState extends ConsumerState<NoorSongFacts> {
  double? _said;

  @override
  void initState() {
    super.initState();
    _askAgain(ref, widget.song);
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    ref.listen(connectionProvider, (was, now) {
      if (was != now && now == Connection.online) _askAgain(ref, song);
    });
    final details = song.isLocal
        ? const AsyncData<SongDetails?>(null)
        : ref.watch(songDetailsProvider(song.videoId));
    final d = details.valueOrNull;
    final named = allSingersOf(song, d);
    final singers = song.isLocal
        ? named
        : ref.watch(singersWithPageProvider(named.join('\n')));
    var rows = noorSongTiles(context, ref, song, d, singers, released: true);
    // Nothing at all is known: at least the whole name.
    if (rows.isEmpty && !details.isLoading) {
      rows = [(_) => _Fact('Song', song.title)];
    }
    final tile = NoorSongFacts.tileOf(context);
    final height = math.max(1, rows.length) * (tile + _gap) + 6;
    if (height != _said) {
      _said = height;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onHeight(height);
      });
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(children: [
        if (rows.isEmpty)
          SizedBox(
              height: tile,
              child: const Center(
                  child: NoorSpinner(size: 20, color: NoorLook.ink))),
        for (final row in rows) ...[
          SizedBox(height: tile, child: row(tile)),
          const SizedBox(height: _gap),
        ],
      ]),
    );
  }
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
                      Text('Singer', maxLines: 1, style: NoorLook.small),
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
