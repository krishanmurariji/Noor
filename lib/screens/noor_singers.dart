import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import '../providers/connection_provider.dart';
import '../providers/listening_provider.dart';
import '../providers/queue_rules.dart';
import '../providers/singer_provider.dart';
import '../providers/song_actions_provider.dart';
import '../providers/suggestions_provider.dart';
import '../services/ytmusic_service.dart';
import '../theme/noor_icons.dart';
import '../theme/noor_look.dart';
import '../theme/noor_page_route.dart';
import '../theme/noor_shapes.dart';
import '../widgets/noor3/list_parts.dart';
import '../widgets/noor3/noor_buttons.dart';
import '../widgets/noor3/noor_empty.dart';
import '../widgets/noor3/noor_heading.dart';
import '../widgets/noor3/noor_morph.dart';
import '../widgets/noor3/noor_picture.dart';
import '../widgets/noor3/noor_strip.dart';
import '../widgets/noor3/noor_tap.dart';
import '../widgets/noor3/noor_top.dart';
import '../widgets/noor3/song_row.dart';
import '../widgets/noor_toast.dart';
import 'noor_library.dart' show openAlbumPage;
import 'noor_search.dart' show openSearchFor;
import 'noor_stage_scope.dart';

/// The singers that are kept, the one played most first; the others stay in
/// the order they were kept.
final keptSingersProvider =
    Provider.autoDispose<({List<ArtistRef> singers, bool played})>((ref) {
  final kept = ref.watch(savedSingersProvider);
  final plays = <String, int>{};
  for (final l in ref.watch(listeningProvider).listens) {
    for (final name in splitNames([l.song.artist])) {
      plays.update(name.toLowerCase(), (n) => n + 1, ifAbsent: () => 1);
    }
  }
  int of(ArtistRef a) => plays[a.name.toLowerCase()] ?? 0;
  ArtistRef? most;
  for (final a in kept) {
    if (of(a) > (most == null ? 0 : of(most))) most = a;
  }
  return (
    singers: [
      if (most != null) most,
      ...kept.where((a) => a.id != most?.id),
    ],
    played: most != null
  );
});

/// Artists like the ones that are kept. Looking at them is what asks for them.
final similarArtistsProvider = Provider.autoDispose<List<ArtistRef>>((ref) {
  if (!ref.watch(
      suggestSwitchesProvider.select((s) => s.contains(Suggest.artists)))) {
    return const [];
  }
  final kept = ref.watch(keptSingersProvider).singers;
  if (kept.isEmpty) return const [];
  // Again when the internet is back.
  ref.watch(connectionProvider);
  final finder = ref.read(suggestedProvider.notifier);
  Future.microtask(() => finder.findArtists(kept));
  final (artists, refused) =
      ref.watch(suggestedProvider.select((s) => (s.artists, s.refused)));
  final have = {
    for (final a in kept) ...[a.id, a.name.toLowerCase()]
  };
  return [
    for (final a in artists)
      if (!have.contains(a.id) &&
          !have.contains(a.name.toLowerCase()) &&
          !refused.contains(SuggestedNotifier.artistRefusal(a.id)))
        a
  ].take(kSimilarArtists).toList();
});

/// The singers you keep, scattered around the one you play most, then a few
/// like them, each in a coloured ring with a plus to keep them. Holding one
/// puts an × on each: a tap on it takes them away, a tap anywhere else or Back
/// ends that.
class NoorSingers extends ConsumerStatefulWidget {
  const NoorSingers({super.key});

  @override
  ConsumerState<NoorSingers> createState() => _NoorSingersState();
}

class _NoorSingersState extends ConsumerState<NoorSingers> {
  bool _editing = false;

  void _edit(bool on) {
    if (on) HapticFeedback.mediumImpact();
    setState(() => _editing = on);
  }

  void _remove(ArtistRef singer) {
    HapticFeedback.mediumImpact();
    final kept = ref.read(savedSingersProvider.notifier);
    final at =
        ref.read(savedSingersProvider).indexWhere((a) => a.id == singer.id);
    // Not back at once as a suggestion.
    final suggested = ref.read(suggestedProvider.notifier);
    final no = SuggestedNotifier.artistRefusal(singer.id);
    suggested.refuse(no);
    if (at < 0) {
      NoorToast.show(context, 'Not suggested again',
          action: 'Undo', onAction: () => suggested.refuse(no, no: false));
      return;
    }
    kept.toggle(singer);
    NoorToast.show(context, 'Removed', action: 'Undo', onAction: () {
      suggested.refuse(no, no: false);
      kept.restore(singer, at);
    });
  }

  void _keep(ArtistRef singer) {
    HapticFeedback.mediumImpact();
    final kept = ref.read(savedSingersProvider.notifier);
    if (kept.isSaved(singer.id)) return;
    kept.toggle(singer);
    NoorToast.show(context, 'Kept in Artists', action: 'Undo', onAction: () {
      if (kept.isSaved(singer.id)) kept.toggle(singer);
    });
  }

  @override
  Widget build(BuildContext context) {
    final (:singers, :played) = ref.watch(keptSingersProvider);
    final editing = _editing && singers.isNotEmpty;
    final page = Material(
      color: NoorLook.page,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NoorTopRow(
              name: 'Artists',
              action: NoorCircleButton(
                  icon: NoorGlyph.settings,
                  label: 'Settings',
                  onTap: () =>
                      NoorStageScope.of(context)?.open(NoorPage.settings)),
            ),
            const SizedBox(height: 6),
            if (singers.isEmpty)
              NoorEmpty(
                  shape: NoorShape.wave,
                  icon: NoorGlyph.singers,
                  title: 'No artists yet',
                  line: 'Pick a few, or open one from any song and tap the '
                      'heart.',
                  action: NoorPill('Pick artists',
                      filled: true,
                      onTap: () =>
                          NoorStageScope.of(context)?.open(NoorPage.pick)))
            else ...[
              _Scatter(
                singers: singers,
                similar: ref.watch(similarArtistsProvider),
                onKeep: _keep,
                onTap: (a, at) => editing
                    ? _edit(false)
                    : openSingerPage(context, artist: a, from: at),
                onHold: () => _edit(true),
                onRemove: _remove,
                editing: editing,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: SizedBox(
                  width: double.infinity,
                  child: Text(
                      editing
                          ? 'Tap × to remove, anywhere else to go back.'
                          : [
                              if (played && singers.length > 1)
                                'The biggest is who you play most.',
                              'Hold one to remove artists.',
                            ].join(' '),
                      textAlign: TextAlign.center,
                      style: NoorLook.small.copyWith(fontSize: 13.5)),
                ),
              ),
            ],
            SizedBox(height: noorPageEnd(context)),
          ],
        ),
      ),
    );
    return PopScope(
      canPop: !editing,
      onPopInvokedWithResult: (gone, _) {
        if (!gone) _edit(false);
      },
      child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true, // a tap on a singer or Back does it too
          onTap: editing ? () => _edit(false) : null,
          child: page),
    );
  }
}

/// Where the first eleven stand on a screen of 393: middle and width.
const _places = [
  (196.5, 229.0, 164.0),
  (196.5, 58.0, 112.0),
  (62.0, 62.0, 108.0),
  (331.0, 62.0, 108.0),
  (56.0, 200.0, 92.0),
  (337.0, 200.0, 92.0),
  (66.0, 333.0, 104.0),
  (327.0, 333.0, 104.0),
  (196.5, 394.0, 104.0),
  (74.0, 476.0, 112.0),
  (319.0, 476.0, 112.0),
];

class _Scatter extends StatelessWidget {
  const _Scatter(
      {required this.singers,
      required this.similar,
      required this.onKeep,
      required this.onTap,
      required this.onHold,
      required this.onRemove,
      required this.editing});
  final List<ArtistRef> singers;

  /// Suggested ones, after them.
  final List<ArtistRef> similar;
  final void Function(ArtistRef) onRemove, onKeep;

  /// With the middle of the picture on the screen.
  final void Function(ArtistRef, Offset) onTap;
  final VoidCallback onHold;

  /// Each has its ×.
  final bool editing;

  static final _name = NoorLook.small.copyWith(color: NoorLook.ink);
  static final _first = NoorLook.row.copyWith(fontSize: 15);

  /// The first eleven have their place. Then it goes on in the same way: one
  /// in the middle, and one on each side a little lower.
  static (double, double, double) _placeOf(int i) {
    if (i < _places.length) return _places[i];
    final n = i - _places.length;
    final down = 135.0 * (n ~/ 3);
    return switch (n % 3) {
      0 => (196.5, 533 + down, 104),
      1 => (70, 617 + down, 100),
      _ => (323, 617 + down, 100),
    };
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        // On a tablet the group stays together, in the middle.
        final k = math.min(box.maxWidth / 393, 1.5);
        final left = (box.maxWidth - 393 * k) / 2;
        final scaler = MediaQuery.textScalerOf(context);
        final line = scaler.scale(_name.fontSize!) * _name.height! + 2;
        // Large names need more room between the rows than the covers do.
        final tall = math.max(1.0, 1 + (line - 19) / 95);
        double y(int i) => _placeOf(i).$2 * k * tall;
        var height = 0.0;
        for (var i = 0; i < singers.length + similar.length; i++) {
          height = math.max(height, y(i) + _placeOf(i).$3 * k / 2 + line + 8);
        }
        final still = MediaQuery.disableAnimationsOf(context);
        return SizedBox(
          height: height + 24,
          child: Stack(clipBehavior: Clip.none, children: [
            for (final (i, a) in [...singers, ...similar].indexed)
              _placed(context, i, a, k, left, y(i), line, still),
          ]),
        );
      });

  Widget _placed(BuildContext context, int i, ArtistRef a, double k,
      double left, double y, double line, bool still) {
    final (px, _, pw) = _placeOf(i);
    final suggested = i >= singers.length;
    final x = left + px * k;
    final size = pw * k;
    final side = math.min(x - left, 393 * k - (x - left));
    final room = math.min(i == 0 ? 150 * k : 118 * k, 2 * side - 6);
    final wide = math.max(size, room);
    final photo =
        a.photoUrl.isEmpty ? '' : sizedImage(a.photoUrl, i == 0 ? 480 : 320);
    return AnimatedPositioned(
      key: ValueKey(a.id),
      duration: still ? Duration.zero : NoorLook.sheet,
      curve: NoorLook.ease,
      left: x - wide / 2,
      top: y - size / 2,
      width: wide,
      child: Stack(clipBehavior: Clip.none, children: [
        GestureDetector(
            excludeFromSemantics: true,
            onLongPress: editing ? null : onHold,
            child: Semantics(
                hint: suggested ? 'Suggested' : null,
                customSemanticsActions: {
                  CustomSemanticsAction(
                      label: suggested
                          ? 'Do not suggest ${a.name}'
                          : 'Remove ${a.name}'): () => onRemove(a),
                },
                child: Builder(
                    builder: (context) => NoorTap(
                          onTap: () {
                            final box =
                                context.findRenderObject()! as RenderBox;
                            onTap(a,
                                box.localToGlobal(Offset(wide / 2, size / 2)));
                          },
                          radius: 24,
                          child: Column(children: [
                            NoorPicture(
                                shape: NoorShape.wave,
                                size: size,
                                gap: suggested
                                    ? 8
                                    : i == 0
                                        ? 10
                                        : null,
                                line: suggested ? NoorLook.hint : NoorLook.line,
                                lineWidth: suggested ? 2.2 : 1,
                                icon: NoorGlyph.person,
                                url: photo),
                            SizedBox(height: i == 0 ? 2 : 6),
                            SizedBox(
                              width: room,
                              child: Text(a.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: i == 0 ? _first : _name),
                            ),
                          ]),
                        )))),
        if (suggested && !editing)
          Positioned(
            right: (wide - size) / 2 - 8,
            top: size - 40,
            child: NoorTap(
              onTap: () => onKeep(a),
              label: 'Keep ${a.name}',
              radius: 24,
              around: const EdgeInsets.all(9),
              child: Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                    shape: BoxShape.circle, color: NoorLook.ink),
                child: const NoorIcon(NoorGlyph.plus,
                    size: 15, color: NoorLook.onInk),
              ),
            ),
          ),
        if (editing)
          Positioned(
            right: (wide - size) / 2 - 8,
            top: -8,
            child: NoorTap(
              onTap: () => onRemove(a),
              label:
                  suggested ? 'Do not suggest ${a.name}' : 'Remove ${a.name}',
              radius: 16,
              around: const EdgeInsets.all(8),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: still ? 1 : 0, end: 1),
                duration: NoorLook.quick,
                curve: Curves.easeOutBack,
                builder: (_, v, child) =>
                    Transform.scale(scale: v, child: child),
                child: Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                      shape: BoxShape.circle, color: NoorLook.ink),
                  child: const NoorIcon(NoorGlyph.close,
                      size: 16, color: NoorLook.onInk),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

// ── One singer ──────────────────────────────────────────────────────────────

/// Opens a singer's page, out of the picture at [from]. With only a [name] the
/// page finds them first.
void openSingerPage(BuildContext context,
    {ArtistRef? artist, String? name, Offset? from}) {
  HapticFeedback.selectionClick();
  NoorStageScope.pages(context).push(NoorPageRoute(
      from: from,
      settings: NoorPage.singer.route,
      builder: (_) => NoorSingerPage(artist: artist, name: name)));
}

class NoorSingerPage extends ConsumerWidget {
  const NoorSingerPage({super.key, this.artist, this.name})
      : assert(artist != null || name != null);
  final ArtistRef? artist;
  final String? name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final found = artist == null
        ? ref.watch(singerByNameProvider(name!))
        : AsyncData<ArtistRef?>(artist);
    final singer = found.valueOrNull;
    final page = singer == null
        ? const AsyncLoading<ArtistPage>()
        : ref.watch(singerPageProvider(singer.id));
    final p = page.valueOrNull;
    final wanted = singer?.name ?? name!;
    void again() => singer == null
        ? ref.invalidate(singerByNameProvider(name!))
        : ref.invalidate(singerPageProvider(singer.id));
    // The photo that was tapped is on the phone already.
    final known = singer?.photoUrl ??
        (name == null ? null : ref.watch(songSingerProvider(name!)))
            ?.photoUrl ??
        '';
    final failed = p == null &&
        (found.hasError || page.hasError || (found.hasValue && singer == null));
    final search = NoorPill('Search $wanted',
        icon: NoorGlyph.search, onTap: () => openSearchFor(context, wanted));

    return Material(
      color: NoorLook.page,
      child: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: NoorPageHeader(
            title: 'Artist',
            action: p == null ? null : _Keep(p),
          ),
        ),
        if (failed)
          SliverToBoxAdapter(
            child: Column(children: [
              const SizedBox(height: 6),
              const NoorPicture(
                  shape: NoorShape.wave,
                  size: 200,
                  gap: 18,
                  icon: NoorGlyph.person,
                  iconSize: 26),
              if (found.hasError || page.hasError)
                NoorFailed('Could not reach the music server.',
                    onRetry: again, more: search)
              else
                NoorFailed('No artist page found for $wanted.', more: search),
            ]),
          )
        else ...[
          // The same before and after: the picture melts into its shape, and
          // the rest comes in under it.
          SliverToBoxAdapter(child: _head(ref, p, wanted, known)),
          if (p == null)
            const SliverToBoxAdapter(child: NoorComingSongs())
          else
            NoorFadeIn(slivers: _page(context, ref, p)),
        ],
        SliverToBoxAdapter(child: SizedBox(height: noorPageEnd(context))),
      ]),
    );
  }

  static String _count(int n, String what) =>
      '$n${n >= 10 ? '+' : ''} $what${n == 1 ? '' : 's'}';

  Widget _head(WidgetRef ref, ArtistPage? p, String wanted, String known) {
    final actions = ref.read(songActionsProvider);
    final top = p?.topSongs ?? const <Song>[];
    final list =
        p == null ? null : PlayingList(id: p.id, title: p.name, songs: top);
    return NoorListHead(
      shape: NoorShape.wave,
      size: 268,
      gap: 18,
      icon: NoorGlyph.person,
      url: p?.photoUrl ?? '',
      first: known.isEmpty ? '' : sizedImage(known, 320),
      loading: p == null,
      name: p?.name ?? wanted,
      line: p == null
          ? 'Getting their songs…'
          : [
              if (p.albums.isNotEmpty) _count(p.albums.length, 'album'),
              if (p.singles.isNotEmpty) _count(p.singles.length, 'single'),
            ].join(', '),
      play: 'Play all',
      under: p == null || p.bio.isEmpty ? null : _Bio(p.bio),
      onPlay: list == null || top.isEmpty ? null : () => actions.playList(list),
      onShuffle: list == null || top.isEmpty
          ? null
          : () => actions.playList(list, shuffle: true),
    );
  }

  List<Widget> _page(BuildContext context, WidgetRef ref, ArtistPage p) {
    final actions = ref.read(songActionsProvider);
    final top = p.topSongs;
    final list = PlayingList(id: p.id, title: p.name, songs: top);
    Widget one(Widget child) => SliverToBoxAdapter(child: child);
    Widget heading(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
        child: NoorHeading(text));
    Widget albums(List<AlbumRef> l) =>
        NoorStrip(shape: NoorShape.round, items: [
          for (final a in l)
            NoorStripItem(
                name: a.title,
                url: a.coverUrl,
                onTap: () => openAlbumPage(context, a)),
        ]);
    return [
      if (top.isNotEmpty) ...[
        one(Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
          child: Row(children: [
            const Expanded(child: NoorHeading('**Top** songs')),
            if (top.length > 4 || p.songsListId.isNotEmpty)
              NoorTap(
                radius: 14,
                label: 'See all songs',
                onTap: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(context).push(MaterialPageRoute(
                      settings: NoorPage.songs.route,
                      builder: (_) => NoorSingerSongs(p)));
                },
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  child: ExcludeSemantics(
                      child: Text('See all',
                          style: NoorLook.body.copyWith(fontSize: 14))),
                ),
              ),
          ]),
        )),
        NoorSongSliver(
          songs: top.take(4).toList(),
          list: NoorSongList.other,
          onPlay: (song) => actions.playList(list, start: song),
        ),
      ],
      if (p.albums.isNotEmpty) ...[
        one(heading('**Albums**')),
        one(albums(p.albums)),
      ],
      if (p.singles.isNotEmpty) ...[
        one(heading('**Singles**')),
        one(albums(p.singles)),
      ],
      if (p.similar.isNotEmpty) ...[
        one(heading('**Fans** also like')),
        one(NoorStrip(shape: NoorShape.wave, items: [
          for (final a in p.similar)
            NoorStripItem(
                name: a.name,
                url: a.photoUrl,
                icon: NoorGlyph.person,
                onTap: () => openSingerPage(context, artist: a)),
        ])),
      ],
    ];
  }
}

/// The heart that keeps a singer.
class _Keep extends ConsumerWidget {
  const _Keep(this.page);
  final ArtistPage page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kept = ref.watch(
        savedSingersProvider.select((l) => l.any((a) => a.id == page.id)));
    return NoorCircleButton(
      icon: NoorGlyph.heart,
      iconSize: 19,
      iconFilled: kept,
      toggled: kept,
      label: 'Keep in Artists',
      onTap: () {
        HapticFeedback.mediumImpact();
        ref.read(savedSingersProvider.notifier).toggle(
            ArtistRef(id: page.id, name: page.name, photoUrl: page.photoUrl));
        NoorToast.show(
            context, kept ? 'Removed from Artists' : 'Kept in Artists');
      },
    );
  }
}

/// About the singer: three lines, then all of it.
class _Bio extends StatefulWidget {
  const _Bio(this.text);
  final String text;

  @override
  State<_Bio> createState() => _BioState();
}

class _BioState extends State<_Bio> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(28, 12, 28, 0),
        child: Column(children: [
          Text(widget.text,
              textAlign: TextAlign.center,
              maxLines: _open ? null : 3,
              overflow: _open ? null : TextOverflow.ellipsis,
              style:
                  NoorLook.body.copyWith(fontSize: 14, color: NoorLook.soft)),
          NoorTap(
            onTap: () => setState(() => _open = !_open),
            radius: 14,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 72),
              alignment: Alignment.center,
              child: Text(_open ? 'Less' : 'More',
                  style: NoorLook.row.copyWith(fontSize: 14)),
            ),
          ),
        ]),
      );
}

// ── All songs ───────────────────────────────────────────────────────────────

/// Every song of a singer, a page at a time while you scroll. When the server's
/// list ends, songs of their albums and singles that were not in it follow.
class NoorSingerSongs extends ConsumerStatefulWidget {
  const NoorSingerSongs(this.page, {super.key});
  final ArtistPage page;

  @override
  ConsumerState<NoorSingerSongs> createState() => _NoorSingerSongsState();
}

class _NoorSingerSongsState extends ConsumerState<NoorSingerSongs> {
  final _songs = <Song>[];
  final _seen = <String>{};
  String? _next;
  late bool _listDone = widget.page.songsListId.isEmpty;
  int _albumAt = 0;
  bool _busy = false, _failed = false, _az = false;

  /// What is shown, kept so scrolling does not sort again and again.
  List<Song> _shown = const [];

  late final List<AlbumRef> _albums = [
    ...widget.page.albums,
    ...widget.page.singles
  ];
  bool get _done => _listDone && _albumAt >= _albums.length;

  @override
  void initState() {
    super.initState();
    _add(widget.page.topSongs);
    _more();
  }

  void _add(Iterable<Song> list) {
    _songs.addAll(list.where((s) => _seen.add(s.videoId)));
    _sort();
  }

  void _sort() => _shown = _az
      ? ([..._songs]..sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase())))
      : [..._songs];

  Future<void> _more() async {
    if (_busy || _done) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    final yt = ref.read(ytMusicProvider);
    try {
      if (!_listDone) {
        final p = await yt.songs(widget.page.songsListId, next: _next);
        _add(p.songs);
        _next = p.next;
        _listDone = p.next == null || p.songs.isEmpty;
      } else {
        final a = await yt.album(_albums[_albumAt]);
        _albumAt++;
        _add(a.tracks);
      }
    } catch (_) {
      _failed = true;
    }
    if (mounted) setState(() => _busy = false);
  }

  void _order(bool az) {
    if (az == _az) return;
    HapticFeedback.selectionClick();
    setState(() {
      _az = az;
      _sort();
    });
  }

  @override
  Widget build(BuildContext context) {
    final list =
        PlayingList(id: widget.page.id, title: widget.page.name, songs: _shown);
    return Material(
      color: NoorLook.page,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          // After a failure only "Try again" asks again.
          if (n.metrics.axis == Axis.vertical &&
              n.metrics.extentAfter < 700 &&
              !_failed) {
            _more();
          }
          return false;
        },
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(child: NoorPageHeader(title: widget.page.name)),
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 0),
              child: NoorHeading('**All** songs', style: NoorLook.message),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Wrap(spacing: 8, runSpacing: 4, children: [
                NoorChip('Most played',
                    chosen: !_az, onTap: () => _order(false)),
                NoorChip('A to Z', chosen: _az, onTap: () => _order(true)),
              ]),
            ),
          ),
          NoorSongSliver(
            songs: _shown,
            list: NoorSongList.other,
            onPlay: (song) =>
                ref.read(songActionsProvider).playList(list, start: song),
          ),
          SliverToBoxAdapter(
            child: _failed
                ? NoorFailed('Could not load more songs.', onRetry: _more)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                    child: Text(
                        _done
                            ? 'These are all ${_songs.length} songs.'
                            : 'Loading more songs…',
                        textAlign: TextAlign.center,
                        style: NoorLook.small.copyWith(fontSize: 13.5)),
                  ),
          ),
          SliverToBoxAdapter(child: SizedBox(height: noorPageEnd(context))),
        ]),
      ),
    );
  }
}
