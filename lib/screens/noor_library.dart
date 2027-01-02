import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import '../providers/home_order_provider.dart';
import '../providers/library_provider.dart';
import '../providers/now_playing_provider.dart';
import '../services/daily_message.dart' show shortTitle;
import '../providers/list_song_provider.dart';
import '../providers/library_shows_provider.dart';
import '../providers/local_music_provider.dart';
import '../providers/queue_rules.dart';
import '../providers/singer_provider.dart';
import '../providers/song_actions_provider.dart';
import '../providers/suggestions_provider.dart';
import '../services/suggestions.dart';
import '../services/ytmusic_service.dart';
import '../theme/noor_artwork.dart';
import '../theme/noor_icons.dart';
import '../theme/noor_look.dart';
import '../theme/noor_page_route.dart';
import '../theme/noor_shapes.dart';
import '../widgets/noor3/list_parts.dart';
import '../widgets/noor3/noor_buttons.dart';
import '../widgets/noor3/noor_empty.dart';
import '../widgets/noor3/noor_morph.dart';
import '../widgets/noor3/noor_top.dart';
import '../widgets/noor3/card_slider.dart';
import '../widgets/noor3/playlist_sheets.dart';
import '../widgets/noor3/song_row.dart';
import '../widgets/noor_toast.dart';
import 'noor_stage_scope.dart';

/// The lists that are always there; every playlist and album has its own id.
abstract final class NoorList {
  static const history = 'hist', liked = 'fav', local = 'music';
}

/// The list that is open, by id; the same one again when the Library is opened
/// again. Null: the first one there is.
final libraryOpenProvider = StateProvider<String?>((ref) => null);

/// "2022", "Single, 2023".
String albumLine(AlbumRef a) => [
      if (a.kind != 'Album') a.kind,
      if (a.year.isNotEmpty) a.year,
    ].join(', ');

/// What is kept, as large cards: Liked songs, then every playlist and album, each
/// once there is something in it. Settings says which of them show, and can
/// add History and the music on the phone. The songs of the open one stand
/// under them, and its picture faintly behind the top right.
class NoorLibrary extends ConsumerStatefulWidget {
  const NoorLibrary({super.key});

  @override
  ConsumerState<NoorLibrary> createState() => _NoorLibraryState();
}

class _NoorLibraryState extends ConsumerState<NoorLibrary> {
  final _scroll = ScrollController();

  /// The card a finger holds, when it can be deleted.
  NoorCardItem? _held;

  /// It was dropped there: where it passed on its way is no new order.
  bool _binned = false;

  @override
  void initState() {
    super.initState();
    _askAgain();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Access to the phone's music may have been given meanwhile.
  void _askAgain() => Future.microtask(() {
        if (mounted &&
            ref.read(libraryShowsProvider).contains(LibraryPart.phone)) {
          ref.read(localMusicProvider.notifier).checkAgain();
        }
      });

  /// The list on the screen.
  String? _shown;

  void _open(String id, String? now) {
    if (id == now) return;
    HapticFeedback.selectionClick();
    ref.read(libraryOpenProvider.notifier).state = id;
    if (_scroll.hasClients && _scroll.offset > 0) _scroll.jumpTo(0);
    if (id == NoorList.local) _askAgain();
  }

  void _order(List<String> ids) {
    final mine = ids.toSet();
    ref.read(homeOrderProvider.notifier).set([
      ...ids,
      ...ref.read(homeOrderProvider).where((id) => !mine.contains(id))
    ]);
  }

  /// The card beside the one that goes opens; its place is kept for Undo.
  void _leave(List<NoorCardItem> cards, String id) {
    HapticFeedback.mediumImpact();
    _order([for (final p in cards) p.id]);
    if (ref.read(libraryOpenProvider) != id) return;
    final at = cards.indexWhere((p) => p.id == id);
    ref.read(libraryOpenProvider.notifier).state =
        cards.length < 2 ? null : cards[at > 0 ? at - 1 : 1].id;
  }

  void _removeAlbum(List<NoorCardItem> cards, AlbumRef album) {
    final saved = ref.read(savedAlbumsProvider.notifier);
    _leave(cards, album.id);
    saved.toggle(album);
    NoorToast.show(context, '${album.title} removed', action: 'Undo',
        onAction: () {
      if (!saved.isSaved(album.id)) saved.toggle(album);
    });
  }

  void _removePlaylist(List<NoorCardItem> cards, Playlist playlist) {
    final lists = ref.read(playlistProvider.notifier);
    final overlay = Overlay.of(context, rootOverlay: true);
    final at =
        ref.read(playlistProvider).indexWhere((p) => p.id == playlist.id);
    _leave(cards, playlist.id);
    lists.delete(playlist.id);
    NoorToast.show(context, '${playlist.name} deleted', action: 'Undo',
        onAction: () async {
      if (await lists.restore(playlist, at) || !overlay.mounted) return;
      NoorToast.showIn(overlay, '10 is the most');
    });
  }

  /// "Album, 2022".
  static String _albumSays(AlbumRef a) => [
        if (a.kind == 'Album') a.kind,
        if (albumLine(a).isNotEmpty) albumLine(a),
      ].join(', ');

  /// Every list there is, in the order they were put.
  List<NoorCardItem> _cards() {
    final shows = ref.watch(libraryShowsProvider);
    final history = shows.contains(LibraryPart.history)
        ? ref.watch(historyProvider)
        : const <Song>[];
    final liked = shows.contains(LibraryPart.liked)
        ? ref.watch(likedSongsProvider)
        : const <Song>[];
    final phone = shows.contains(LibraryPart.phone)
        ? ref.watch(myMusicProvider)
        : const <Song>[];
    final last = ref.watch(listSongsProvider);
    final played = ref.watch(historyProvider);
    // The song that plays from the list, or did the last time.
    String picture(String list, List<Song> songs) =>
        listPicture(songs, last: last[list], history: played);
    late final List<NoorCardItem> cards;
    cards = applyHomeOrder([
      if (history.isNotEmpty)
        NoorCardItem(
            id: NoorList.history,
            name: 'History',
            icon: NoorGlyph.history,
            line: songCount(history.length),
            url: listPicture(history)),
      if (liked.isNotEmpty)
        NoorCardItem(
            id: NoorList.liked,
            name: 'Liked songs',
            icon: NoorGlyph.heart,
            line: songCount(liked.length),
            url: picture(PlayingList.liked, liked)),
      if (shows.contains(LibraryPart.phone))
        NoorCardItem(
            line: phone.isEmpty ? '' : songCount(phone.length),
            plays: phone.isNotEmpty,
            id: NoorList.local,
            name: 'Local music',
            icon: NoorGlyph.phone,
            url: picture(PlayingList.local, phone)),
      if (shows.contains(LibraryPart.playlists))
        for (final p in ref.watch(filledPlaylistsProvider))
          NoorCardItem(
              id: p.id,
              name: p.name,
              icon: NoorGlyph.playlist,
              line: 'Playlist, ${songCount(p.songs.length)}',
              url: picture(p.id, p.songs),
              onRemove: () => _removePlaylist(cards, p)),
      if (shows.contains(LibraryPart.albums))
        for (final a in ref.watch(savedAlbumsProvider))
          NoorCardItem(
              id: a.id,
              name: a.title,
              icon: NoorGlyph.album,
              line: _albumSays(a),
              url: a.coverUrl,
              onRemove: () => _removeAlbum(cards, a)),
    ], (p) => p.id, ref.watch(homeOrderProvider));
    return cards;
  }

  @override
  Widget build(BuildContext context) {
    final ready = (ref.watch(libraryReadyProvider).valueOrNull ?? false) &&
        (ref.watch(libraryShowsReadyProvider).valueOrNull ?? false);
    // The phone's music was just switched on in Settings.
    ref.listen(
        libraryShowsProvider.select((s) => s.contains(LibraryPart.phone)),
        (_, on) => on ? _askAgain() : null);
    final cards = _cards();
    final wanted = ref.watch(libraryOpenProvider);
    var at = cards.indexWhere((p) => p.id == wanted);
    // Nobody chose one yet: the one on the screen stays, also when a first
    // like puts Liked songs in front of it.
    if (at < 0) at = cards.indexWhere((p) => p.id == _shown);
    at = math.max(0, at);
    final open = cards.isEmpty ? null : cards[at];
    if (ready) _shown = open?.id;
    final body =
        open == null || !ready ? null : _body(open, alone: cards.length == 1);
    final list = body?.list;
    final actions = ref.read(songActionsProvider);

    final cardsRow = open == null || body == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 18),
            child: NoorCardSlider(
              items: cards,
              open: at,
              onPlay: list == null ? null : () => actions.playList(list),
              onOpen: (id) => _open(id, open.id),
              onOrder: (ids) {
                if (!_binned) _order(ids);
                _binned = false;
              },
              onHeld: (p) =>
                  setState(() => _held = p?.onRemove == null ? null : p),
            ),
          );

    // The name and the cards stay; only the songs scroll. On a screen too low
    // for that, such as a tablet's lying down with a keyboard, all of it does.
    final screen = MediaQuery.sizeOf(context);
    final stays = cardsRow != null &&
        screen.height - _topHeight(context) - noorPageEnd(context) >=
            2 * NoorSongRow.heightOf(context);
    final Widget page;
    if (stays) {
      page = Column(children: [
        // There is nothing to scroll in it. It tells TalkBack that the next
        // card is only partly on the screen.
        SingleChildScrollView(
            child: Column(children: [const NoorTopRow(), cardsRow])),
        Expanded(
          child: Stack(children: [
            CustomScrollView(controller: _scroll, slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 10)),
              ...body!.slivers,
              SliverToBoxAdapter(child: SizedBox(height: noorPageEnd(context))),
            ]),
            // The songs go under the cards softly, without an edge.
            const Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 14,
              child: IgnorePointer(
                  child:
                      _Fades(Alignment.topCenter, Alignment.bottomCenter, 1)),
            ),
          ]),
        ),
      ]);
    } else {
      page = CustomScrollView(controller: _scroll, slivers: [
        const SliverToBoxAdapter(child: NoorTopRow()),
        // Not before the saved lists are read: they would jump in one
        // after the other.
        if (ready && open == null)
          SliverToBoxAdapter(
            child: NoorEmpty(
                shape: NoorShape.wave,
                icon: NoorGlyph.heart,
                title: 'Nothing here yet',
                line: 'Songs you like, your playlists and the albums you '
                    'keep show here. Search for a song to begin.'),
          ),
        if (cardsRow != null) ...[
          SliverToBoxAdapter(child: cardsRow),
          const SliverToBoxAdapter(child: SizedBox(height: 10)),
          ...body!.slivers,
        ],
        SliverToBoxAdapter(child: SizedBox(height: noorPageEnd(context))),
      ]);
    }

    return Material(
      color: NoorLook.page,
      child: Stack(children: [
        if (ready && open != null) _behind(open.url, stays: stays),
        page,
        _bin(),
      ]),
    );
  }

  /// From the top of the screen to the first song.
  static double _topHeight(BuildContext context) =>
      MediaQuery.paddingOf(context).top +
      86 +
      NoorCardSlider.heightFor(MediaQuery.sizeOf(context).width) +
      10;

  /// The picture of the open list behind the top right of the page: large,
  /// grey and faint. It goes up with the page, when the cards do.
  Widget _behind(String url, {required bool stays}) {
    final screen = MediaQuery.sizeOf(context).width;
    final width = math.min(screen * .92, 520.0);
    // To the end of the cards: the songs have the colour of the page. A whole
    // number, else its edge shows as a thin line.
    final height = _topHeight(context).ceilToDouble();
    final sharp = sizedImage(url, 640);
    return Positioned(
      right: 0,
      top: 0,
      width: width,
      height: height,
      child: AnimatedBuilder(
        animation: _scroll,
        builder: (_, child) => Transform.translate(
            offset: Offset(
                0,
                !stays && _scroll.hasClients
                    ? -_scroll.offset.clamp(0.0, height).toDouble()
                    : 0),
            child: child),
        child: RepaintBoundary(
          child: ExcludeSemantics(
            child: Stack(fit: StackFit.expand, children: [
              AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 600),
                child: SizedBox.expand(
                  key: ValueKey(url),
                  child: ColorFiltered(
                      colorFilter: _faint,
                      child: NoorArtwork(url: sharp.isEmpty ? url : sharp)),
                ),
              ),
              // It fades into the page to the left and downwards.
              const _Fades(Alignment.centerLeft, Alignment.centerRight, .55),
              const _Fades(Alignment.bottomCenter, Alignment.topCenter, .6),
            ]),
          ),
        ),
      ),
    );
  }

  /// Black and white, and a quarter of it.
  static const _faint = ColorFilter.matrix([
    .2126, .7152, .0722, 0, 0, //
    .2126, .7152, .0722, 0, 0,
    .2126, .7152, .0722, 0, 0,
    0, 0, 0, .28, 0,
  ]);

  /// Over the top row while a playlist or an album is held.
  Widget _bin() {
    final shows = _held != null;
    return Positioned(
      left: 20,
      right: 20,
      top: MediaQuery.paddingOf(context).top + 14,
      child: IgnorePointer(
        ignoring: !shows,
        child: AnimatedSlide(
          offset: Offset(0, shows ? 0 : -2.4),
          duration: NoorLook.quick,
          curve: NoorLook.ease,
          child: ExcludeSemantics(
            child: DragTarget<String>(
              onWillAcceptWithDetails: (d) {
                final yes = d.data == _held?.id;
                if (yes) HapticFeedback.selectionClick();
                return yes;
              },
              onAcceptWithDetails: (_) {
                _binned = true;
                _held?.onRemove?.call();
              },
              builder: (_, over, __) {
                final hot = over.isNotEmpty;
                final color = hot ? NoorLook.onInk : NoorLook.ink;
                return AnimatedContainer(
                  duration: NoorLook.switchTime,
                  height: 58,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: hot ? NoorLook.ink : NoorLook.bar,
                      borderRadius: BorderRadius.circular(29),
                      border: Border.all(
                          color: hot ? NoorLook.ink : NoorLook.line)),
                  child: FittedBox(
                    child: Row(children: [
                      NoorIcon(NoorGlyph.trash, size: 19, color: color),
                      const SizedBox(width: 10),
                      Text(hot ? 'Let go to delete' : 'Drag here to delete',
                          style: NoorLook.button.copyWith(color: color)),
                    ]),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  static Widget _none(NoorCardItem card, String title, String line,
          [Widget? action]) =>
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(40, 44, 40, 0),
          child: Column(children: [
            Semantics(
              header: true,
              child: Text(title,
                  textAlign: TextAlign.center, style: NoorLook.emptyTitle),
            ),
            const SizedBox(height: 8),
            Text(line, textAlign: TextAlign.center, style: NoorLook.small),
            if (action != null) ...[const SizedBox(height: 24), action],
          ]),
        ),
      );

  /// What stands under the cards, and what Play on the open card plays.
  ({List<Widget> slivers, PlayingList? list}) _body(NoorCardItem card,
      {required bool alone}) {
    final actions = ref.read(songActionsProvider);
    switch (card.id) {
      case NoorList.history:
        final songs = ref.watch(historyProvider);
        return _songs(card, NoorSongList.history, PlayingList.history, songs,
            onMove: (from, to) => ref
                .read(historyProvider.notifier)
                .move(songs[from].videoId, to));
      case NoorList.liked:
        final songs = ref.watch(likedSongsProvider);
        return _songs(card, NoorSongList.liked, PlayingList.liked, songs,
            onMove: (from, to) =>
                ref.read(likedProvider.notifier).move(songs[from].videoId, to));
      case NoorList.local:
        final access = ref.watch(localMusicProvider.select((l) => l.access));
        final songs = ref.watch(myMusicProvider);
        if (access != LocalAccess.granted &&
            access != LocalAccess.unsupported) {
          return (
            list: null,
            slivers: [
              _none(
                  card,
                  'Nothing here yet',
                  (alone ? 'Songs you play show here too. ' : '') +
                      'To show the music on this phone, Noor needs your '
                          'permission.',
                  NoorPill(
                      access == LocalAccess.blocked
                          ? 'Open settings'
                          : 'Allow access',
                      filled: true,
                      onTap: () => ref
                          .read(localMusicProvider.notifier)
                          .requestAccess()))
            ]
          );
        }
        if (songs.isEmpty) {
          return (
            list: null,
            slivers: [
              _none(
                  card,
                  'Nothing here yet',
                  'There is no music on this phone.'
                      '${alone ? ' Search for a song to begin.' : ''}')
            ]
          );
        }
        return _songs(card, NoorSongList.other, PlayingList.local, songs);
    }

    final playlist =
        ref.watch(playlistProvider).where((p) => p.id == card.id).firstOrNull;
    if (playlist != null) {
      final songs = playlist.songs;
      return _songs(card, NoorSongList.playlist, PlayingList.playlist, songs,
          list: PlayingList(
              id: PlayingList.playlist, title: playlist.name, songs: songs),
          into: playlist,
          onMove: (from, to) => ref
              .read(playlistProvider.notifier)
              .moveSong(playlist.id, songs[from].videoId, to));
    }

    final album = ref
        .watch(savedAlbumsProvider)
        .where((a) => a.id == card.id)
        .firstOrNull;
    if (album == null) return (list: null, slivers: const []);
    final page = ref.watch(albumPageProvider(album));
    final songs = page.valueOrNull?.tracks ?? const <Song>[];
    final list = PlayingList(id: album.id, title: album.title, songs: songs);
    return (
      list: songs.isEmpty ? null : list,
      slivers: [
        ..._songs(card, NoorSongList.other, album.id, songs,
            list: list,
            onTap: (song) => actions.playList(list, start: song)).slivers,
        if (songs.isEmpty && page.isLoading)
          const SliverToBoxAdapter(
              child: Padding(
                  padding: EdgeInsets.only(top: 12), child: NoorComingSongs()))
        else if (songs.isEmpty)
          SliverToBoxAdapter(
              child: NoorFailed('Could not reach the music server.',
                  onRetry: () => ref.invalidate(albumPageProvider(album)))),
      ]
    );
  }

  ({List<Widget> slivers, PlayingList? list}) _songs(
      NoorCardItem card, NoorSongList kind, String id, List<Song> songs,
      {PlayingList? list,
      Playlist? into,
      void Function(Song)? onTap,
      void Function(int, int)? onMove}) {
    if (songs.isEmpty) return (list: null, slivers: const []);
    final actions = ref.read(songActionsProvider);
    final all = list ?? PlayingList(id: id, title: id, songs: songs);
    final suggests = kind == NoorSongList.liked || into != null;
    final similar = suggests
        ? ref.watch(similarSongsProvider(into?.id ?? PlayingList.liked))
        : const <Song>[];
    return (
      list: all,
      slivers: [
        NoorSongSliver(
          key: ValueKey(card.id),
          songs: songs,
          list: kind,
          onPlay: onTap ?? (song) => actions.playFrom(all, song),
          onMove: onMove,
          similar: similar,
          similarTo: card.name,
          onPlaySimilar: (song) =>
              _playSimilar(ref, card.name, songs, similar, song),
          onAddSimilar: (song) => _addSimilar(context, ref, into, song),
          onRefuseSimilar: (song) => _refuseSimilar(context, ref, song),
          hints: suggests ? ref.watch(playlistCheckProvider) : const {},
        ),
      ]
    );
  }
}

/// Plays a suggested song in the list it stands in: the queue is the whole
/// list as it is on the screen, with all its suggested songs.
void _playSimilar(WidgetRef ref, String name, List<Song> songs,
        List<Song> similar, Song song) =>
    ref.read(songActionsProvider).playList(
        PlayingList(
            id: PlayingList.similar,
            title: name,
            songs: Suggestions.among(songs, similar)),
        start: song);

/// Puts a suggested song into the playlist, or into Liked songs.
Future<void> _addSimilar(
    BuildContext context, WidgetRef ref, Playlist? into, Song song) async {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  final actions = ref.read(songActionsProvider);
  if (into != null) {
    return sayDone(overlay, await actions.toggleInPlaylist(into, song));
  }
  final done = actions.toggleLike(song);
  sayDone(overlay, (
    said: done.said,
    undo: () => ref.read(likedProvider.notifier).remove(song.videoId)
  ));
}

/// Takes a suggested song away, and it is not suggested again. The next one
/// takes its place.
void _refuseSimilar(BuildContext context, WidgetRef ref, Song song) {
  final suggested = ref.read(suggestedProvider.notifier);
  final no = SuggestedNotifier.songRefusal(song);
  suggested.refuse(no);
  // While the list plays with its suggested songs it does not come later on either. When it
  // is the one that plays, it plays to its end.
  final playing = ref.read(playingListProvider);
  if (playing?.id == PlayingList.similar &&
      ref.read(nowPlayingProvider).song?.videoId != song.videoId) {
    ref.read(playingListProvider.notifier).state =
        playing!.without((s) => s.videoId == song.videoId);
  }
  sayDone(Overlay.maybeOf(context, rootOverlay: true), (
    said: '${shortTitle(song)} is not suggested again',
    undo: () => suggested.refuse(no, no: false)
  ));
}

/// The colour of the page at [from], gone after [part] of the way to [to].
class _Fades extends StatelessWidget {
  const _Fades(this.from, this.to, this.part);
  final Alignment from, to;
  final double part;

  @override
  Widget build(BuildContext context) => DecoratedBox(
          decoration: BoxDecoration(
              gradient: LinearGradient(begin: from, end: to, stops: [
        // The very edge is all page, so no line shows there.
        .04,
        part
      ], colors: [
        NoorLook.page,
        NoorLook.page.withValues(alpha: 0),
      ])));
}

// ── One album, one playlist ─────────────────────────────────────────────────

void openAlbumPage(BuildContext context, AlbumRef album) {
  HapticFeedback.selectionClick();
  NoorStageScope.pages(context).push(NoorPageRoute(
      settings: NoorPage.list.route, builder: (_) => NoorAlbumPage(album)));
}

void openPlaylistPage(BuildContext context, String id) {
  HapticFeedback.selectionClick();
  NoorStageScope.pages(context).push(NoorPageRoute(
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
            icon: NoorGlyph.album,
            url: info.coverUrl,
            loading: page.isLoading && songs.isEmpty,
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
                  padding: EdgeInsets.only(top: 4), child: NoorComingSongs()))
        else if (page.hasError && songs.isEmpty)
          SliverToBoxAdapter(
              child: NoorFailed('Could not reach the music server.',
                  onRetry: () => ref.invalidate(albumPageProvider(album))))
        else
          NoorSongSliver(
              songs: songs,
              list: NoorSongList.other,
              onPlay: (song) => actions.playList(list, start: song)),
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
    final similar =
        songs.isEmpty ? const <Song>[] : ref.watch(similarSongsProvider(id));
    return Material(
      color: NoorLook.page,
      child: CustomScrollView(slivers: [
        const SliverToBoxAdapter(child: NoorPageHeader(title: 'Playlist')),
        SliverToBoxAdapter(
          child: NoorListHead(
            shape: NoorShape.star,
            icon: NoorGlyph.playlist,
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
            onPlay: (song) => actions.playFrom(list, song),
            onMove: (from, to) => ref
                .read(playlistProvider.notifier)
                .moveSong(id, songs[from].videoId, to),
            similar: similar,
            similarTo: playlist!.name,
            onPlaySimilar: (song) =>
                _playSimilar(ref, playlist.name, songs, similar, song),
            onAddSimilar: (song) => _addSimilar(context, ref, playlist, song),
            onRefuseSimilar: (song) => _refuseSimilar(context, ref, song),
            hints: ref.watch(playlistCheckProvider),
          ),
        SliverToBoxAdapter(child: SizedBox(height: noorPageEnd(context))),
      ]),
    );
  }
}
