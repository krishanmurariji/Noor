import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import '../providers/player_provider.dart';
import '../providers/queue_rules.dart';
import '../providers/search_provider.dart';
import '../providers/singer_provider.dart';
import '../services/song_details.dart';
import '../services/ytmusic_service.dart';
import '../theme/noor_artwork.dart';
import '../theme/noor_palette.dart';
import '../theme/noor_play_pause.dart';
import '../theme/noor_search_button.dart';
import '../theme/noor_song_card.dart';
import '../widgets/album_sleeve.dart';
import '../widgets/song_row.dart';
import 'mini_player.dart';
import 'noor_library.dart' show openAlbumPage;
import 'noor_singers.dart' show openSingerPage;
import 'noor_stage_scope.dart';
import 'search_screen.dart';

/// The album being played (its record turns in lists).
final playingAlbumProvider = Provider<String?>((ref) {
  final id = ref.watch(playingListProvider)?.id;
  return id != null && AlbumRef.isAlbumId(id) ? id : null;
});

/// The singer whose songs are being played.
final playingSingerProvider = Provider<String?>((ref) {
  final id = ref.watch(playingListProvider)?.id;
  return id != null && isArtistId(id) ? id : null;
});

/// Where songs are played from: an album or a singer, which then becomes
/// their list in Up next.
typedef _From = ({String id, String title});
_From _ofAlbum(AlbumRef a) => (id: a.id, title: a.title);
_From _ofSinger(String id, String name) => (id: id, title: name);

/// Opens a singer's page. With only a [name] (the player's artist line), the
/// page finds the singer first.
void openSinger(BuildContext context, {ArtistRef? artist, String? name}) {
  if (NoorStageScope.showing != null) {
    return openSingerPage(context, artist: artist, name: name);
  }
  HapticFeedback.selectionClick();
  NoorStageScope.pages(context).push(MaterialPageRoute(
      settings: NoorPage.singer.route,
      builder: (_) => SingerScreen(artist: artist, name: name)));
}

void openAlbum(BuildContext context, AlbumRef album) {
  if (NoorStageScope.showing != null) return openAlbumPage(context, album);
  HapticFeedback.selectionClick();
  NoorStageScope.pages(context).push(MaterialPageRoute(
      settings: NoorPage.list.route,
      builder: (_) => AlbumScreen(album: album)));
}

final _singerByNameProvider =
    FutureProvider.autoDispose.family<ArtistRef?, String>((ref, name) async {
  final a = await findSinger(ref.read(ytMusicProvider), name);
  ref.keepAlive();
  return a;
});

/// The frame every singer page shares: a back button (plus [action]) on
/// top, the page, and the mini player at the bottom. Only vertical
/// scrolling, so a swipe from the screen's edge is always Back.
class _Frame extends StatelessWidget {
  const _Frame({required this.child, this.title});
  final Widget child;
  final Widget? title;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return NoorOldPage(
        child: Scaffold(
      backgroundColor: t.bg,
      body: Column(children: [
        SizedBox(height: MediaQuery.paddingOf(context).top + 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(children: [
            NoorCircleIconButton(
                icon: Icons.arrow_back_rounded,
                label: 'Back',
                onTap: () => Navigator.of(context).maybePop()),
            const SizedBox(width: 14),
            Expanded(child: title ?? const SizedBox()),
          ]),
        ),
        Expanded(
          child: Stack(children: [
            Positioned.fill(child: child),
            const Positioned(left: 0, right: 0, bottom: 0, child: MiniPlayer()),
          ]),
        ),
      ]),
    ));
  }
}

Widget _loading(NoorTheme t) =>
    Center(child: CircularProgressIndicator(color: t.ac, strokeWidth: 1.6));

/// YouTube Music did not answer: say so, offer to try again or to search
/// the name the ordinary way.
class _Failed extends ConsumerWidget {
  const _Failed({required this.message, required this.retry, this.name});
  final String message;
  final VoidCallback retry;
  final String? name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NoorTheme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.person_search_outlined, size: 44, color: t.ac),
          const SizedBox(height: 14),
          Text(message,
              textAlign: TextAlign.center, style: TextStyle(color: t.mute)),
          const SizedBox(height: 18),
          Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                _Pill('Try again', onTap: retry),
                if (name != null && name!.trim().isNotEmpty)
                  _Pill('Search "${name!.trim()}"', filled: true, onTap: () {
                    ref.read(searchProvider.notifier).search(name!);
                    Navigator.of(context).pushReplacement(MaterialPageRoute(
                        settings: NoorPage.search.route,
                        builder: (_) => NoorOldPage(
                            child: SearchPage(initialQuery: name))));
                  }),
              ]),
        ]),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text,
      {super.key, required this.onTap, this.filled = false, this.icon});
  final String text;
  final VoidCallback? onTap;
  final bool filled;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    final fg = filled ? t.bg : t.ac;
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 50),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color: filled ? t.ac : Colors.transparent,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: t.ac, width: 1),
          ),
          child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 20, color: fg),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: fg,
                          fontSize: 15,
                          fontWeight: FontWeight.w600)),
                ),
              ]),
        ),
      ),
    );
  }
}

/// Play [songs] from [start] (or shuffled), as one queue.
/// Plays [songs]. With [from] (an album or singer), that becomes the songs'
/// list: Up next shows it and it plays on through it (see
/// [playingListProvider]). Without it, any album or singer being played ends.
void _play(WidgetRef ref, List<Song> songs,
    {Song? start, bool shuffle = false, _From? from}) {
  if (songs.isEmpty) return;
  HapticFeedback.lightImpact();
  final queue = [...songs];
  if (shuffle) queue.shuffle(Random());
  ref.read(playingListProvider.notifier).state = from == null
      ? null
      : PlayingList(id: from.id, title: from.title, songs: queue);
  ref
      .read(playerProvider.notifier)
      .playSong(start ?? queue.first, queue: queue);
}

/// Play all / Shuffle (and whatever else goes in the row).
Widget _playRow(WidgetRef ref, List<Song> songs,
        {String playLabel = 'Play all', Widget? extra, _From? from}) =>
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(children: [
        Expanded(
          child: _Pill(playLabel,
              filled: true,
              icon: Icons.play_arrow_rounded,
              onTap:
                  songs.isEmpty ? null : () => _play(ref, songs, from: from)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _Pill('Shuffle',
              icon: Icons.shuffle_rounded,
              onTap: songs.isEmpty
                  ? null
                  : () => _play(ref, songs, shuffle: true, from: from)),
        ),
        if (extra != null) ...[const SizedBox(width: 12), extra],
      ]),
    );

/// One song card, played within [list].
class _SongCard extends ConsumerWidget {
  const _SongCard({required this.song, required this.list, this.from});
  final Song song;
  final List<Song> list;
  final _From? from;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ps = ref.watch(playerProvider);
    final target = ps.pendingSong?.videoId ?? ps.song?.videoId;
    final current = song.videoId == target;
    void tap() {
      if (ps.song?.videoId == song.videoId) {
        ref.read(playerProvider.notifier).togglePlay();
      } else {
        _play(ref, list, start: song, from: from);
      }
    }

    return NoorSongRow(
      key: ValueKey('singer_${song.videoId}'),
      song: song,
      artist: song.artist,
      current: current,
      playing: current && ps.status == NebulaPlayerStatus.playing,
      loading: current && ps.status == NebulaPlayerStatus.loading,
      onTap: tap,
      onPlayPause: tap,
    );
  }
}

// ── The singer ────────────────────────────────────────────────────────────

class SingerScreen extends ConsumerWidget {
  const SingerScreen({super.key, this.artist, this.name})
      : assert(artist != null || name != null);
  final ArtistRef? artist;
  final String? name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NoorTheme.of(context);
    final known = artist;
    if (known != null) return _SingerBody(ref: known, fallbackName: known.name);
    final found = ref.watch(_singerByNameProvider(name!));
    return found.when(
      loading: () => _Frame(child: _loading(t)),
      error: (e, _) => _Frame(
          child: _Failed(
              message: 'Could not reach the music server.',
              retry: () => ref.invalidate(_singerByNameProvider(name!)),
              name: name)),
      data: (a) => a == null
          ? _Frame(
              child: _Failed(
                  message: 'No singer page found for "$name".',
                  retry: () => ref.invalidate(_singerByNameProvider(name!)),
                  name: name))
          : _SingerBody(ref: a, fallbackName: a.name),
    );
  }
}

class _SingerBody extends ConsumerWidget {
  const _SingerBody({required this.ref, required this.fallbackName});
  final ArtistRef ref;
  final String fallbackName;

  @override
  Widget build(BuildContext context, WidgetRef wref) {
    final t = NoorTheme.of(context);
    final page = wref.watch(singerPageProvider(ref.id));
    return _Frame(
      child: page.when(
        loading: () => _loading(t),
        error: (e, _) => _Failed(
            message: e is YtMusicException
                ? e.message
                : 'Could not read this singer\'s page.',
            retry: () => wref.invalidate(singerPageProvider(ref.id)),
            name: fallbackName),
        data: (p) => _SingerPage(page: p),
      ),
    );
  }
}

class _SingerPage extends ConsumerWidget {
  const _SingerPage({required this.page});
  final ArtistPage page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NoorTheme.of(context);
    final saved = ref.watch(savedAlbumsProvider);
    Widget albumCard(AlbumRef a) => AlbumSleeveCard(
          key: ValueKey('album_${a.id}'),
          album: a,
          onTap: () => openAlbum(context, a),
          trailing: SaveAlbumButton(
              saved: saved.any((s) => s.id == a.id),
              onTap: () {
                HapticFeedback.selectionClick();
                ref.read(savedAlbumsProvider.notifier).toggle(a);
              }),
        );
    return ListView(
      key: const ValueKey('singer-page'),
      padding: const EdgeInsets.only(bottom: 130),
      children: [
        const SizedBox(height: 4),
        Center(
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
                shape: BoxShape.circle, border: Border.all(color: t.faint)),
            child: Container(
              width: 176,
              height: 176,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: t.tint(0.2),
                  border: Border.all(color: t.ac, width: 1.2)),
              child: ClipOval(
                child: page.photoUrl.isEmpty
                    ? Icon(Icons.person_rounded, size: 80, color: t.ac)
                    : Semantics(
                        image: true,
                        label: page.name,
                        child: NoorArtwork(url: page.photoUrl)),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(page.name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: noorSongTitleStyle(t.ac, size: 38)),
        ),
        const SizedBox(height: 4),
        Text(
            [
              'Singer',
              if (page.albums.isNotEmpty)
                '${page.albums.length}${page.albums.length >= 10 ? '+' : ''} albums',
              if (page.singles.isNotEmpty)
                '${page.singles.length}${page.singles.length >= 10 ? '+' : ''} singles',
            ].join(' · '),
            textAlign: TextAlign.center,
            style: TextStyle(color: t.mute, fontSize: 14)),
        if (page.bio.isNotEmpty) _Bio(page.bio),
        const SizedBox(height: 18),
        _playRow(ref, page.topSongs,
            from: _ofSinger(page.id, page.name),
            extra: SaveSingerButton(
                saved: ref.watch(savedSingersProvider
                    .select((l) => l.any((a) => a.id == page.id))),
                onTap: () {
                  HapticFeedback.selectionClick();
                  ref.read(savedSingersProvider.notifier).toggle(ArtistRef(
                      id: page.id, name: page.name, photoUrl: page.photoUrl));
                },
                size: 50)),
        if (page.topSongs.isNotEmpty) ...[
          const SizedBox(height: 20),
          const NoorLinedLabel('Top Songs'),
          const SizedBox(height: 6),
          for (final s in page.topSongs)
            _SongCard(
                song: s,
                list: page.topSongs,
                from: _ofSinger(page.id, page.name)),
        ],
        if (page.songsListId.isNotEmpty) ...[
          const SizedBox(height: 6),
          Center(
            child: _Pill('See all songs',
                key: const ValueKey('see-all-songs'),
                icon: Icons.queue_music_rounded,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    settings: NoorPage.songs.route,
                    builder: (_) => SingerSongsScreen(page: page)))),
          ),
        ],
        if (page.albums.isNotEmpty) ...[
          const SizedBox(height: 22),
          const NoorLinedLabel('Albums'),
          const SizedBox(height: 4),
          for (final a in page.albums) albumCard(a),
        ],
        if (page.singles.isNotEmpty) ...[
          const SizedBox(height: 22),
          const NoorLinedLabel('Singles & EPs'),
          const SizedBox(height: 4),
          for (final a in page.singles) albumCard(a),
        ],
        if (page.similar.isNotEmpty) ...[
          const SizedBox(height: 22),
          const NoorLinedLabel('Fans Also Like'),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            // A grid, not a sideways row: sideways is the Back swipe.
            child: Wrap(
              alignment: WrapAlignment.center,
              runSpacing: 14,
              children: [
                for (final a in page.similar.take(8)) _SimilarSinger(artist: a),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Bio extends StatefulWidget {
  const _Bio(this.text);
  final String text;
  @override
  State<_Bio> createState() => _BioState();
}

class _BioState extends State<_Bio> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _open = !_open),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 10, 28, 0),
        child: Text(widget.text,
            textAlign: TextAlign.center,
            maxLines: _open ? 30 : 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: t.mute, fontSize: 14, height: 1.45)),
      ),
    );
  }
}

class _SimilarSinger extends StatelessWidget {
  const _SimilarSinger({super.key, required this.artist});
  final ArtistRef artist;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return Semantics(
      button: true,
      label: artist.name,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openSinger(context, artist: artist),
        child: SizedBox(
          width: 92,
          child: Column(children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: t.tint(0.2),
                  border: Border.all(color: t.ac, width: 1)),
              child: ClipOval(
                  child: artist.photoUrl.isEmpty
                      ? Icon(Icons.person_rounded, color: t.ac)
                      : NoorArtwork(url: artist.photoUrl)),
            ),
            const SizedBox(height: 6),
            ExcludeSemantics(
              child: Text(artist.name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: t.ac, fontSize: 13)),
            ),
          ]),
        ),
      ),
    );
  }
}

// ── Who sang a song ────────────────────────────────────────────────────────

/// The singers of [song] that YouTube Music has pages for: as round photos
/// with their names under them ([pills] false, the search card), or as
/// small photo pills (the player's details). Tap one to open their page.
/// Shows nothing until they are found, and nothing if none are.
class SongSingers extends ConsumerWidget {
  const SongSingers(
      {super.key, required this.song, this.details, this.pills = false});
  final Song song;
  final SongDetails? details;
  final bool pills;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = singerNamesFor(song, details);
    if (names.isEmpty || song.isLocal) return const SizedBox.shrink();
    final singers =
        ref.watch(singersNamedProvider(names.join('\n'))).valueOrNull ??
            const <ArtistRef>[];
    if (singers.isEmpty) return const SizedBox.shrink();
    return Semantics(
      container: true,
      label: singers.length == 1 ? 'Singer' : 'Singers',
      child: Wrap(
        alignment: pills ? WrapAlignment.start : WrapAlignment.center,
        spacing: pills ? 8 : 4,
        runSpacing: pills ? 8 : 10,
        children: [
          for (final a in singers)
            pills
                ? SingerChip(key: ValueKey('song-singer-${a.id}'), artist: a)
                : _SimilarSinger(
                    key: ValueKey('song-singer-${a.id}'), artist: a),
        ],
      ),
    );
  }
}

/// A singer (or lyricist) as a small pill: photo, name and what they did
/// ([role]: "Singer", "Lyrics", "Singer · Lyrics"). Opens their page.
class SingerChip extends StatelessWidget {
  const SingerChip({super.key, required this.artist, this.role = 'Singer'});
  final ArtistRef artist;
  final String role;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return _Chip2(
      label: '${artist.name}, $role. Open their page',
      onTap: () => openSinger(context, artist: artist),
      picture: ClipOval(
          child: artist.photoUrl.isEmpty
              ? Icon(Icons.person_rounded, size: 20, color: t.ac)
              : NoorArtwork(url: sizedImage(artist.photoUrl, 120))),
      round: true,
      title: artist.name,
      role: role,
    );
  }
}

/// An album as a small pill: cover, title and "Album". Opens the album.
class AlbumChip extends StatelessWidget {
  const AlbumChip({super.key, required this.album});
  final AlbumRef album;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return _Chip2(
      label: '${album.title}, ${album.kind.toLowerCase()}. Open it',
      onTap: () => openAlbum(context, album),
      picture: album.coverUrl.isEmpty
          ? Icon(Icons.album_rounded, size: 20, color: t.ac)
          : NoorArtwork(url: sizedImage(album.coverUrl, 120)),
      round: false,
      title: album.title,
      role: album.kind,
    );
  }
}

class _Chip2 extends StatelessWidget {
  const _Chip2({
    required this.label,
    required this.onTap,
    required this.picture,
    required this.round,
    required this.title,
    required this.role,
  });
  final String label, title, role;
  final VoidCallback onTap;
  final Widget picture;
  final bool round;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.fromLTRB(5, 5, 12, 5),
          decoration: BoxDecoration(
            color: t.bg.withOpacity(0.6),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: t.ac, width: 0.9),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 38,
              height: 38,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                  shape: round ? BoxShape.circle : BoxShape.rectangle,
                  borderRadius: round ? null : BorderRadius.circular(8),
                  color: t.tint(0.2),
                  border: Border.all(color: t.ac, width: 0.8)),
              child: picture,
            ),
            const SizedBox(width: 8),
            // Shrinks (the name shortened) where the screen is narrow.
            Flexible(
                child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 170),
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.4,
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: t.ac,
                                fontSize: 14,
                                fontWeight: FontWeight.w600)),
                        Text(role,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: t.mute,
                                fontSize: 11,
                                letterSpacing: 0.3,
                                fontWeight: FontWeight.w600)),
                      ]),
                ),
              ),
            )),
            const SizedBox(width: 2),
            Icon(Icons.chevron_right_rounded, size: 18, color: t.mute),
          ]),
        ),
      ),
    );
  }
}

// ── All of a singer's songs ───────────────────────────────────────────────

/// The singer's whole song list, a page at a time as you scroll. When the
/// list ends, songs from their albums and singles that were not in it are
/// added too.
class SingerSongsScreen extends ConsumerStatefulWidget {
  const SingerSongsScreen({super.key, required this.page});
  final ArtistPage page;

  @override
  ConsumerState<SingerSongsScreen> createState() => _SingerSongsScreenState();
}

class _SingerSongsScreenState extends ConsumerState<SingerSongsScreen> {
  final _songs = <Song>[];
  final _seen = <String>{};
  String? _next;
  bool _listDone = false;
  int _albumAt = 0;
  bool _busy = false;
  String? _error;
  bool _az = false;

  late final List<AlbumRef> _albums = [
    ...widget.page.albums,
    ...widget.page.singles
  ];

  @override
  void initState() {
    super.initState();
    _add(widget.page.topSongs);
    _more();
  }

  void _add(Iterable<Song> list) {
    for (final s in list) {
      if (_seen.add(s.videoId)) _songs.add(s);
    }
  }

  bool get _done => _listDone && _albumAt >= _albums.length;

  Future<void> _more() async {
    if (_busy || _done) return;
    setState(() {
      _busy = true;
      _error = null;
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
    } on YtMusicException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not load more songs.';
    }
    if (!mounted) return;
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    final shown = _az
        ? ([..._songs]..sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase())))
        : _songs;
    return _Frame(
      title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.page.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: noorSongTitleStyle(t.ac, size: 26)),
            Text('All songs · ${_songs.length}${_done ? '' : '+'}',
                style: TextStyle(color: t.mute, fontSize: 13)),
          ]),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 600) _more();
          return false;
        },
        child: ListView.builder(
          padding: const EdgeInsets.only(bottom: 130, top: 10),
          itemCount: shown.length + 2,
          itemBuilder: (context, i) {
            if (i == 0) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: Row(children: [
                  _Chip('Most played',
                      on: !_az, onTap: () => setState(() => _az = false)),
                  const SizedBox(width: 8),
                  _Chip('A–Z',
                      on: _az, onTap: () => setState(() => _az = true)),
                  const Spacer(),
                  NoorCircleIconButton(
                      icon: Icons.shuffle_rounded,
                      label: 'Shuffle all',
                      onTap: () => _play(ref, shown,
                          shuffle: true,
                          from: _ofSinger(widget.page.id, widget.page.name))),
                ]),
              );
            }
            if (i == shown.length + 1) {
              if (_error != null) {
                return Center(child: _Pill('Try again', onTap: _more));
              }
              if (_done) return const SizedBox(height: 12);
              return Padding(
                padding: const EdgeInsets.all(18),
                child: Center(
                    child: Text('Loading more songs…',
                        style: TextStyle(color: t.mute, fontSize: 13))),
              );
            }
            final s = shown[i - 1];
            return _SongCard(
                song: s,
                list: shown,
                from: _ofSinger(widget.page.id, widget.page.name));
          },
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, {required this.on, required this.onTap});
  final String text;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 48,
          alignment: Alignment.center,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: BoxDecoration(
              color: on ? t.ac : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: on ? t.ac : t.soft),
            ),
            child: Text(text,
                style: TextStyle(
                    color: on ? t.bg : t.ac,
                    fontSize: 14,
                    fontWeight: FontWeight.w500)),
          ),
        ),
      ),
    );
  }
}

// ── An album ──────────────────────────────────────────────────────────────

class AlbumScreen extends ConsumerWidget {
  const AlbumScreen({super.key, required this.album});
  final AlbumRef album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NoorTheme.of(context);
    final page = ref.watch(albumPageProvider(album));
    final saved = ref.watch(savedAlbumsProvider).any((a) => a.id == album.id);
    final ps = ref.watch(playerProvider);
    final tracks = page.valueOrNull?.tracks ?? const <Song>[];
    final playingHere = ps.status == NebulaPlayerStatus.playing &&
        tracks.any((s) => s.videoId == ps.song?.videoId);
    final info = page.valueOrNull?.album ?? album;
    void toggleSave() {
      HapticFeedback.selectionClick();
      ref.read(savedAlbumsProvider.notifier).toggle(info);
    }

    return _Frame(
      child: ListView(
        padding: const EdgeInsets.only(bottom: 130),
        children: [
          const SizedBox(height: 6),
          Center(
              child: AlbumSleeve(
                  coverUrl: info.coverUrl, size: 196, spinning: playingHere)),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(info.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: noorSongTitleStyle(t.ac, size: 32)),
          ),
          if (info.artist.isNotEmpty)
            Center(
              child: Semantics(
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    final id = page.valueOrNull?.artistId ?? '';
                    isArtistId(id)
                        ? openSinger(context,
                            artist: ArtistRef(id: id, name: info.artist))
                        : openSinger(context, name: info.artist);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        vertical: 12, horizontal: 16),
                    child: Text(info.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: t.ac,
                            fontSize: 15,
                            fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
            ),
          Text(
              [
                info.line,
                if ((page.valueOrNull?.info ?? '').isNotEmpty)
                  page.valueOrNull!.info,
              ].join(' · '),
              textAlign: TextAlign.center,
              style: TextStyle(color: t.mute, fontSize: 13)),
          const SizedBox(height: 16),
          _playRow(ref, tracks,
              playLabel: 'Play',
              from: _ofAlbum(info),
              extra:
                  SaveAlbumButton(saved: saved, onTap: toggleSave, size: 50)),
          const SizedBox(height: 14),
          ...page.when(
            loading: () => [SizedBox(height: 160, child: _loading(t))],
            error: (e, _) => [
              SizedBox(
                height: 260,
                child: _Failed(
                    message: e is YtMusicException
                        ? e.message
                        : 'Could not read this album.',
                    retry: () => ref.invalidate(albumPageProvider(album)),
                    name: '${album.title} ${album.artist}'),
              )
            ],
            data: (p) => [
              for (final s in p.tracks)
                _SongCard(song: s, list: p.tracks, from: _ofAlbum(p.album)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Search's singer card: shown above the songs when the search clearly
/// names a singer. Tapping the card opens their page; the play ring plays
/// their top songs.
class SingerSearchCard extends ConsumerWidget {
  const SingerSearchCard({super.key, required this.query}) : singer = null;

  /// The card for a singer already found.
  const SingerSearchCard.of(ArtistRef this.singer, {super.key}) : query = '';
  final String query;
  final ArtistRef? singer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = singer ?? ref.watch(singerForQueryProvider(query)).valueOrNull;
    if (a == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
      child: SingerPill(
          key: const ValueKey('singer-card'),
          singer: a,
          subtitle: 'Singer · songs, albums and more'),
    );
  }
}

/// A singer as a round photo pill: tap it to open their page; the play
/// ring plays their top songs (and pauses them again).
class SingerPill extends ConsumerStatefulWidget {
  const SingerPill({super.key, required this.singer, required this.subtitle});
  final ArtistRef singer;
  final String subtitle;

  @override
  ConsumerState<SingerPill> createState() => _SingerPillState();
}

class _SingerPillState extends ConsumerState<SingerPill> {
  bool _loading = false;

  bool _isCurrent(NebulaPlayerState ps) {
    final list = ref.read(playingListProvider);
    final song = ps.song;
    return song != null && list?.id == widget.singer.id && list!.has(song);
  }

  Future<void> _playTop() async {
    final ps = ref.read(playerProvider);
    if (_isCurrent(ps)) {
      ref.read(playerProvider.notifier).togglePlay();
      return;
    }
    setState(() => _loading = true);
    try {
      final page = await ref.read(singerPageProvider(widget.singer.id).future);
      if (!mounted) return;
      if (page.topSongs.isEmpty) throw const YtMusicException('No songs.');
      _play(ref, page.topSongs, from: _ofSinger(page.id, page.name));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Could not play this singer. Try again.')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    final a = widget.singer;
    final ps = ref.watch(playerProvider);
    ref.watch(playingListProvider);
    final playing = ps.status == NebulaPlayerStatus.playing && _isCurrent(ps);
    return Container(
      height: 96,
      padding: const EdgeInsets.fromLTRB(10, 0, 14, 0),
      decoration: BoxDecoration(
        color: playing ? t.wash.withOpacity(0.12) : t.wash.withOpacity(0.06),
        borderRadius: BorderRadius.circular(48),
        border: Border.all(color: t.ac, width: 1),
      ),
      child: Row(children: [
        Expanded(
          child: Semantics(
            button: true,
            label: '${a.name}, singer. Open their page',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => openSinger(context, artist: a),
              child: Row(children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: t.faint)),
                  child: Container(
                    width: 70,
                    height: 70,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: t.tint(0.2),
                        border: Border.all(color: t.ac, width: 1.2)),
                    child: ClipOval(
                        child: a.photoUrl.isEmpty
                            ? Icon(Icons.person_rounded, color: t.ac)
                            : NoorArtwork(url: sizedImage(a.photoUrl, 226))),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: ExcludeSemantics(
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.5,
                      child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(a.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: noorSongTitleStyle(t.ac, size: 26)),
                            const SizedBox(height: 2),
                            Text(widget.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: noorArtistStyle(t.mute, size: 13)),
                          ]),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
        NoorPlayPauseButton(
            key: ValueKey('singer-play-${a.id}'),
            playing: playing,
            loading: _loading,
            onTap: _playTop),
      ]),
    );
  }
}

/// The songs of a saved album's card on Home: the album's tracks, played
/// through the album (Up next shows it). The first row opens the album.
class SavedAlbumSongs extends ConsumerWidget {
  const SavedAlbumSongs({super.key, required this.album});
  final AlbumRef album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NoorTheme.of(context);
    final page = ref.watch(albumPageProvider(album));
    return page.when(
      loading: () => _loading(t),
      error: (e, _) => _Failed(
          message: e is YtMusicException
              ? e.message
              : 'Could not open this album. Try again.',
          retry: () => ref.invalidate(albumPageProvider(album)),
          name: '${album.title} ${album.artist}'),
      data: (p) => _savedSongs(
        context,
        songs: p.tracks,
        from: _ofAlbum(p.album),
        openLabel: 'Open album',
        onOpen: () => openAlbum(context, album),
        keyPrefix: 'saved_album',
      ),
    );
  }
}

/// The songs of a saved singer's card on Home: the singer's top songs,
/// played through the singer. The first row opens the singer's page.
class SavedSingerSongs extends ConsumerWidget {
  const SavedSingerSongs({super.key, required this.singer});
  final ArtistRef singer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NoorTheme.of(context);
    final page = ref.watch(singerPageProvider(singer.id));
    return page.when(
      loading: () => _loading(t),
      error: (e, _) => _Failed(
          message: e is YtMusicException
              ? e.message
              : 'Could not reach the music server.',
          retry: () => ref.invalidate(singerPageProvider(singer.id)),
          name: singer.name),
      data: (p) => _savedSongs(
        context,
        songs: p.topSongs,
        from: _ofSinger(p.id, p.name),
        openLabel: 'Open singer',
        onOpen: () => openSinger(context, artist: singer),
        keyPrefix: 'saved_singer',
      ),
    );
  }
}

Widget _savedSongs(BuildContext context,
        {required List<Song> songs,
        required _From from,
        required String openLabel,
        required VoidCallback onOpen,
        required String keyPrefix}) =>
    ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 130),
      physics:
          const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      children: [
        Center(
          child: _Pill(openLabel,
              key: ValueKey('${keyPrefix}_open'),
              icon: Icons.open_in_new_rounded,
              onTap: onOpen),
        ),
        const SizedBox(height: 6),
        for (final s in songs) _SongCard(song: s, list: songs, from: from),
      ],
    );
