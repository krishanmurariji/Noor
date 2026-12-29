import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import '../providers/home_order_provider.dart';
import '../providers/library_provider.dart';
import '../providers/local_music_provider.dart';
import '../providers/queue_rules.dart';
import '../providers/singer_provider.dart';
import '../providers/song_actions_provider.dart';
import '../services/ytmusic_service.dart';
import '../theme/noor_icons.dart';
import '../theme/noor_look.dart';
import '../theme/noor_shapes.dart';
import '../widgets/noor3/list_parts.dart';
import '../widgets/noor3/noor_buttons.dart';
import '../widgets/noor3/noor_empty.dart';
import '../widgets/noor3/noor_grid.dart';
import '../widgets/noor3/noor_tap.dart';
import '../widgets/noor3/noor_top.dart';
import '../widgets/noor3/playlist_sheets.dart';
import '../widgets/noor3/song_row.dart';
import '../widgets/noor_toast.dart';
import 'noor_stage_scope.dart';

/// The five lists of the Library.
enum NoorTab {
  albums('Albums'),
  playlists('Playlists'),
  history('History'),
  liked('Liked songs'),
  local('Local songs');

  const NoorTab(this.title);
  final String title;
}

/// The list that is open; the same one again when the Library is opened again.
final libraryTabProvider = StateProvider<NoorTab>((ref) => NoorTab.albums);

/// "2022", "Single, 2023".
String albumLine(AlbumRef a) => [
      if (a.kind != 'Album') a.kind,
      if (a.year.isNotEmpty) a.year,
    ].join(', ');

/// Everything that is kept, in five lists. A swipe goes to the next one.
class NoorLibrary extends ConsumerStatefulWidget {
  const NoorLibrary({super.key});

  @override
  ConsumerState<NoorLibrary> createState() => _NoorLibraryState();
}

class _NoorLibraryState extends ConsumerState<NoorLibrary> {
  final _scroll = ScrollController();
  bool _editing = false;
  double _swiped = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _open(NoorTab tab) {
    if (tab == ref.read(libraryTabProvider)) return;
    HapticFeedback.selectionClick();
    ref.read(libraryTabProvider.notifier).state = tab;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _editing = false);
    // Access to the phone's music may have been given meanwhile.
    if (tab == NoorTab.local) {
      ref.read(localMusicProvider.notifier).checkAgain();
    }
  }

  void _swipeEnd() {
    if (_swiped.abs() <= 45) return;
    final to = ref.read(libraryTabProvider).index + (_swiped < 0 ? 1 : -1);
    if (to >= 0 && to < NoorTab.values.length) _open(NoorTab.values[to]);
  }

  void _order(List<String> ids) {
    final all = ref.read(homeOrderProvider);
    final mine = ids.toSet();
    ref
        .read(homeOrderProvider.notifier)
        .set([...ids, ...all.where((id) => !mine.contains(id))]);
  }

  void _removeAlbum(AlbumRef album) {
    HapticFeedback.mediumImpact();
    final saved = ref.read(savedAlbumsProvider.notifier);
    // Its place, so Undo puts it back there and not in front.
    _keepOrder([for (final a in _albums()) a.id]);
    saved.toggle(album);
    NoorToast.show(context, 'Removed', action: 'Undo', onAction: () {
      if (!saved.isSaved(album.id)) saved.toggle(album);
    });
  }

  void _removePlaylist(Playlist playlist) {
    HapticFeedback.mediumImpact();
    final lists = ref.read(playlistProvider.notifier);
    final overlay = Overlay.of(context, rootOverlay: true);
    final at =
        ref.read(playlistProvider).indexWhere((p) => p.id == playlist.id);
    _keepOrder([for (final p in _playlists()) p.id]);
    lists.delete(playlist.id);
    NoorToast.show(context, 'Removed', action: 'Undo', onAction: () async {
      if (await lists.restore(playlist, at) || !overlay.mounted) return;
      NoorToast.showIn(overlay, '10 is the most');
    });
  }

  void _keepOrder(List<String> ids) => _order(ids);

  List<AlbumRef> _albums() => applyHomeOrder(
      ref.read(savedAlbumsProvider), (a) => a.id, ref.read(homeOrderProvider));
  List<Playlist> _playlists() => applyHomeOrder(
      ref.read(playlistProvider), (p) => p.id, ref.read(homeOrderProvider));

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(libraryTabProvider);
    final some = switch (tab) {
      NoorTab.albums =>
        ref.watch(savedAlbumsProvider.select((l) => l.isNotEmpty)),
      NoorTab.playlists =>
        ref.watch(playlistProvider.select((l) => l.isNotEmpty)),
      _ => false,
    };
    final editing = _editing && some;
    return Material(
      color: NoorLook.page,
      child: GestureDetector(
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => _swiped = 0,
        onHorizontalDragUpdate: (d) => _swiped += d.delta.dx,
        onHorizontalDragEnd: (_) => _swipeEnd(),
        child: CustomScrollView(controller: _scroll, slivers: [
          SliverToBoxAdapter(
            child: NoorTopRow(
              action: some
                  ? NoorCircleButton(
                      icon: editing ? NoorGlyph.check : NoorGlyph.edit,
                      iconSize: 19,
                      filled: editing,
                      label: editing ? 'Done' : 'Edit',
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _editing = !editing);
                      },
                    )
                  : null,
            ),
          ),
          SliverToBoxAdapter(child: _Titles(tab: tab, onTap: _open)),
          ..._body(tab, editing),
          SliverToBoxAdapter(child: SizedBox(height: noorPageEnd(context))),
        ]),
      ),
    );
  }

  static Widget _none(
          NoorShape shape, NoorGlyph icon, String title, String line,
          [Widget? action]) =>
      SliverToBoxAdapter(
          child: NoorEmpty(
              shape: shape,
              icon: icon,
              title: title,
              line: line,
              action: action));

  List<Widget> _body(NoorTab tab, bool editing) {
    switch (tab) {
      case NoorTab.albums:
        ref.watch(homeOrderProvider);
        if (ref.watch(savedAlbumsProvider).isEmpty) {
          return [
            _none(NoorShape.round, NoorGlyph.album, 'No albums yet',
                'Save an album and it stays here.')
          ];
        }
        return [
          NoorGrid(
            key: const ValueKey('albums'),
            shape: NoorShape.round,
            gap: 11,
            editing: editing,
            onOrder: _order,
            items: [
              for (final a in _albums())
                NoorGridItem(
                    id: a.id,
                    name: a.title,
                    line: albumLine(a),
                    url: a.coverUrl,
                    onTap: () => openAlbumPage(context, a),
                    onRemove: () => _removeAlbum(a)),
            ],
          )
        ];
      case NoorTab.playlists:
        ref.watch(homeOrderProvider);
        final full = ref.watch(playlistProvider).length >= kMaxPlaylists;
        final none = ref.watch(playlistProvider).isEmpty;
        final add = NoorGridItem(
            id: 'new',
            name: 'New playlist',
            line: '',
            url: '',
            icon: NoorGlyph.plus,
            fill: Colors.transparent,
            onTap: () => showNewPlaylist(context));
        if (none) {
          return [
            _none(
                NoorShape.star,
                NoorGlyph.playlist,
                'No playlists yet',
                'Swipe any song left to start one.',
                NoorPill('New playlist', onTap: add.onTap))
          ];
        }
        return [
          NoorGrid(
            key: const ValueKey('playlists'),
            shape: NoorShape.star,
            gap: 13,
            editing: editing,
            onOrder: _order,
            items: [
              for (final p in _playlists())
                NoorGridItem(
                    id: p.id,
                    name: p.name,
                    line: songCount(p.songs.length),
                    url: p.songs.firstOrNull?.thumbnailUrl ?? '',
                    onTap: () => openPlaylistPage(context, p.id),
                    onRemove: () => _removePlaylist(p)),
              if (!editing && !full) add,
            ],
          )
        ];
      case NoorTab.history:
        final songs = ref.watch(historyProvider);
        if (songs.isEmpty) {
          return [
            _none(NoorShape.wave, NoorGlyph.history, 'No history yet',
                'Every song you play is kept here.')
          ];
        }
        return _songs(NoorSongList.history, PlayingList.history, songs,
            onMove: (from, to) => ref
                .read(historyProvider.notifier)
                .move(songs[from].videoId, to));
      case NoorTab.liked:
        final songs = ref.watch(likedSongsProvider);
        if (songs.isEmpty) {
          return [
            _none(NoorShape.wave, NoorGlyph.heart, 'No liked songs yet',
                'Double tap the cover in the player.')
          ];
        }
        return _songs(NoorSongList.liked, PlayingList.liked, songs,
            onMove: (from, to) =>
                ref.read(likedProvider.notifier).move(songs[from].videoId, to));
      case NoorTab.local:
        final access = ref.watch(localMusicProvider.select((l) => l.access));
        final songs = ref.watch(myMusicProvider);
        if (access != LocalAccess.granted &&
            access != LocalAccess.unsupported) {
          return [
            _none(
                NoorShape.wave,
                NoorGlyph.phone,
                'Play the music on this phone',
                'Noor needs your permission to see your music files.',
                NoorPill(
                    access == LocalAccess.blocked
                        ? 'Open settings'
                        : 'Allow access',
                    filled: true,
                    onTap: () =>
                        ref.read(localMusicProvider.notifier).requestAccess()))
          ];
        }
        if (songs.isEmpty) {
          return [
            _none(NoorShape.wave, NoorGlyph.phone, 'Nothing here yet',
                'Songs saved on this phone show here.')
          ];
        }
        return _songs(NoorSongList.other, PlayingList.local, songs,
            count: '${songCount(songs.length)} on this phone');
    }
  }

  List<Widget> _songs(NoorSongList list, String id, List<Song> songs,
      {String? count, void Function(int, int)? onMove}) {
    final actions = ref.read(songActionsProvider);
    final all = PlayingList(id: id, title: id, songs: songs);
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 18, 6),
          child: Row(children: [
            Expanded(
                child: Text(count ?? songCount(songs.length),
                    style: NoorLook.small.copyWith(fontSize: 13.5))),
            NoorCircleButton(
                icon: NoorGlyph.shuffle,
                iconSize: 18,
                size: 44,
                label: 'Shuffle',
                onTap: () => actions.playList(all, shuffle: true)),
            const SizedBox(width: 6),
            NoorCircleButton(
                icon: NoorGlyph.play,
                iconSize: 16,
                size: 44,
                filled: true,
                label: 'Play',
                onTap: () => actions.playList(all)),
          ]),
        ),
      ),
      NoorSongSliver(
        key: ValueKey(id),
        songs: songs,
        list: list,
        onTap: (song) => actions.playFrom(id, song),
        onMove: onMove,
      ),
    ];
  }
}

/// Five thin lines that show which list is open, and the titles, which slide
/// so that the open one stands in front.
class _Titles extends StatelessWidget {
  const _Titles({required this.tab, required this.onTap});
  final NoorTab tab;
  final void Function(NoorTab) onTap;

  static final _light = NoorLook.slider.copyWith(color: NoorLook.soft);
  static final _bold = NoorLook.slider
      .copyWith(color: NoorLook.ink, fontWeight: NoorLook.strong);

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    // Where the open title begins: behind the light ones before it.
    var at = 0.0;
    final painter = TextPainter(
        textDirection: Directionality.of(context), textScaler: scaler);
    for (final t in NoorTab.values.take(tab.index)) {
      painter
        ..text = TextSpan(text: t.title, style: _light)
        ..layout();
      at += painter.width + 16;
    }
    painter.dispose();
    final height = scaler.scale(NoorLook.slider.fontSize!) * 1.25 + 8;
    return Column(children: [
      ExcludeSemantics(
        // The titles say the same.
        child: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(children: [
            for (final t in NoorTab.values) ...[
              if (t.index > 0) const SizedBox(width: 4),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTap(t),
                  child: SizedBox(
                    height: 28,
                    child: Center(
                      child: Container(
                        height: 2.5,
                        decoration: BoxDecoration(
                            color: t == tab ? NoorLook.ink : NoorLook.line,
                            borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ClipRect(
          child: SizedBox(
            height: height < 48 ? 48 : height,
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              minWidth: 0,
              maxWidth: double.infinity,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: NoorLook.gutter - at),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 350),
                curve: NoorLook.ease,
                builder: (_, x, child) =>
                    Transform.translate(offset: Offset(x, 0), child: child),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final t in NoorTab.values) ...[
                    if (t.index > 0) const SizedBox(width: 16),
                    NoorTap(
                      onTap: () => onTap(t),
                      selected: t == tab,
                      radius: 12,
                      child: SizedBox(
                        height: height < 48 ? 48 : height,
                        child: Center(
                            widthFactor: 1,
                            child: Text(t.title,
                                maxLines: 1,
                                softWrap: false,
                                style: t == tab ? _bold : _light)),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

// ── One album, one playlist ─────────────────────────────────────────────────

void openAlbumPage(BuildContext context, AlbumRef album) {
  HapticFeedback.selectionClick();
  NoorStageScope.pages(context).push(MaterialPageRoute(
      settings: NoorPage.list.route, builder: (_) => NoorAlbumPage(album)));
}

void openPlaylistPage(BuildContext context, String id) {
  HapticFeedback.selectionClick();
  NoorStageScope.pages(context).push(MaterialPageRoute(
      settings: NoorPage.list.route, builder: (_) => NoorPlaylistPage(id)));
}

class NoorAlbumPage extends ConsumerWidget {
  const NoorAlbumPage(this.album, {super.key});
  final AlbumRef album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(albumPageProvider(album));
    final info = page.valueOrNull?.album ?? album;
    final songs = page.valueOrNull?.tracks ?? const <Song>[];
    final saved = ref.watch(
        savedAlbumsProvider.select((l) => l.any((a) => a.id == info.id)));
    final actions = ref.read(songActionsProvider);
    final list = PlayingList(id: info.id, title: info.title, songs: songs);
    return Material(
      color: NoorLook.page,
      child: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: NoorPageHeader(
            title: 'Album',
            action: NoorCircleButton(
              icon: NoorGlyph.heart,
              iconSize: 19,
              iconFilled: saved,
              toggled: saved,
              label: 'Keep in Albums',
              onTap: () {
                HapticFeedback.mediumImpact();
                ref.read(savedAlbumsProvider.notifier).toggle(info);
                NoorToast.show(
                    context, saved ? 'Removed from Albums' : 'Saved to Albums');
              },
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: NoorListHead(
            shape: NoorShape.round,
            url: info.coverUrl,
            name: info.title,
            line: [
              if (albumLine(info).isNotEmpty) albumLine(info),
              if (songs.isNotEmpty) songCount(songs.length),
            ].join(', '),
            onPlay: songs.isEmpty ? null : () => actions.playList(list),
            onShuffle: songs.isEmpty
                ? null
                : () => actions.playList(list, shuffle: true),
          ),
        ),
        if (page.isLoading && songs.isEmpty)
          const SliverToBoxAdapter(
              child: Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: NoorBreathing(shape: NoorShape.wave, size: 62)))
        else if (page.hasError && songs.isEmpty)
          SliverToBoxAdapter(
              child: NoorFailed('Could not reach YouTube Music.',
                  onRetry: () => ref.invalidate(albumPageProvider(album))))
        else
          NoorSongSliver(
              songs: songs,
              list: NoorSongList.other,
              onTap: (song) => actions.playList(list, start: song)),
        SliverToBoxAdapter(child: SizedBox(height: noorPageEnd(context))),
      ]),
    );
  }
}

class NoorPlaylistPage extends ConsumerWidget {
  const NoorPlaylistPage(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlist = ref.watch(
        playlistProvider.select((l) => l.where((p) => p.id == id).firstOrNull));
    final songs = playlist?.songs ?? const <Song>[];
    final actions = ref.read(songActionsProvider);
    final list = PlayingList(
        id: PlayingList.playlist, title: playlist?.name ?? '', songs: songs);
    return Material(
      color: NoorLook.page,
      child: CustomScrollView(slivers: [
        const SliverToBoxAdapter(child: NoorPageHeader(title: 'Playlist')),
        SliverToBoxAdapter(
          child: NoorListHead(
            shape: NoorShape.star,
            url: songs.firstOrNull?.thumbnailUrl ?? '',
            name: playlist?.name ?? 'Playlist',
            line: songCount(songs.length),
            onPlay: songs.isEmpty ? null : () => actions.playList(list),
            onShuffle: songs.isEmpty
                ? null
                : () => actions.playList(list, shuffle: true),
          ),
        ),
        if (songs.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text('Swipe any song left to add it here.',
                  textAlign: TextAlign.center,
                  style: NoorLook.small.copyWith(fontSize: 13.5)),
            ),
          )
        else
          NoorSongSliver(
            songs: songs,
            list: NoorSongList.playlist,
            onTap: (song) => actions.playFrom(PlayingList.playlist, song),
            onMove: (from, to) => ref
                .read(playlistProvider.notifier)
                .moveSong(id, songs[from].videoId, to),
          ),
        SliverToBoxAdapter(child: SizedBox(height: noorPageEnd(context))),
      ]),
    );
  }
}
