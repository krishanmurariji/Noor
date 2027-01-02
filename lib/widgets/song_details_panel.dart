import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import '../providers/connection_provider.dart';
import '../providers/singer_provider.dart';
import '../screens/singer_screen.dart' show AlbumChip, SingerChip;
import '../services/ytmusic_service.dart';
import '../services/song_details.dart';
import '../theme/noor_artwork.dart';
import '../theme/noor_palette.dart';
import '../theme/noor_play_pause.dart';
import '../theme/noor_song_card.dart';

/// The part a search result shows when it is expanded: the thumbnail in
/// full with the play button in its middle, how popular it is along its
/// bottom (views, likes, date) and its length at the right; the whole title
/// and who uploaded it; then who made it as pills that open their pages
/// (the singers, the lyricist and the album, when YouTube Music has them);
/// and the rest of the credits as small text, two to a line when short.
/// The record label is left out when it is the channel that uploaded it.
///
/// Tap anywhere but the play button or a pill to fold it away again.
class SongDetailsPanel extends ConsumerWidget {
  const SongDetailsPanel({
    super.key,
    required this.song,
    required this.onPlayPause,
    required this.onCollapse,
    this.artist,
    this.official = false,
    this.current = false,
    this.playing = false,
    this.loading = false,
  });

  final Song song;
  final String? artist;
  final bool official;
  final bool current;
  final bool playing;
  final bool loading;
  final VoidCallback onPlayPause;
  final VoidCallback onCollapse;

  static const _icons = <String, IconData>{
    'Singer': Icons.mic_none_rounded,
    'Lyrics': Icons.edit_note_rounded,
    'Music': Icons.piano_rounded,
    'Starring': Icons.people_outline_rounded,
    'Album': Icons.album_outlined,
    'Label': Icons.sell_outlined,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NoorTheme.of(context);
    final details = ref.watch(songDetailsProvider(song.videoId));
    final d = details.valueOrNull;
    final offline = ref.watch(connectionProvider) == Connection.offline;

    // On the thumbnail's dark bottom edge.
    Widget stat(IconData icon, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: Colors.white.withOpacity(0.85)),
            const SizedBox(width: 4),
            Text(text,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
          ],
        );

    // One credit, small: icon, what, who. Short ones sit two to a line.
    Widget credit(String label, String value) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(_icons[label] ?? Icons.info_outline_rounded,
                  size: 16, color: t.mute),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text: '$label  ',
                      style: TextStyle(
                          color: t.mute,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3)),
                  TextSpan(
                      text: value,
                      style: TextStyle(
                          color: t.ac,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ],
        );

    final note = TextStyle(color: t.mute, fontSize: 13, height: 1.3);
    final List<Widget> body;
    if (details.isLoading) {
      body = [
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
              minHeight: 2,
              color: t.ac,
              backgroundColor: t.ac.withOpacity(0.12)),
        ),
        const SizedBox(height: 8),
        Text('Getting the details from the music server…', style: note),
      ];
    } else if (d == null) {
      body = [
        const SizedBox(height: 10),
        Text(
            offline
                ? "You're offline. The details need internet."
                : 'The details could not be loaded right now.',
            style: note),
        if (!offline)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                  foregroundColor: t.ac, padding: EdgeInsets.zero),
              onPressed: () =>
                  ref.invalidate(songDetailsProvider(song.videoId)),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Try again'),
            ),
          ),
      ];
    } else {
      // Who made it, as pills that open their pages: the singers, the
      // lyricist (if YouTube Music has a page for them) and the album (if
      // it has that very album).
      final singerNames = singerNamesFor(song, d);
      final singers = singerNames.isEmpty
          ? const <ArtistRef>[]
          : ref
                  .watch(singersNamedProvider(singerNames.join('\n')))
                  .valueOrNull ??
              const <ArtistRef>[];
      final lyricNames = lyricistNamesFor(d);
      final lyricists = lyricNames.isEmpty
          ? const <ArtistRef>[]
          : ref
                  .watch(singersNamedProvider(lyricNames.join('\n')))
                  .valueOrNull ??
              const <ArtistRef>[];
      final albumName = albumNameFor(d);
      final album = albumName == null
          ? null
          : ref
              .watch(albumNamedProvider('$albumName\n${singerNames.join('|')}'))
              .valueOrNull;
      final singerIds = {for (final a in singers) a.id};
      final pills = <Widget>[
        for (final a in singers)
          SingerChip(
              key: ValueKey('song-singer-${a.id}'),
              artist: a,
              role: lyricists.any((l) => l.id == a.id)
                  ? 'Singer · Lyrics'
                  : 'Singer'),
        for (final a in lyricists)
          if (!singerIds.contains(a.id))
            SingerChip(
                key: ValueKey('song-lyricist-${a.id}'),
                artist: a,
                role: 'Lyrics'),
        if (album != null)
          AlbumChip(key: ValueKey('song-album-${album.id}'), album: album),
      ];
      // The rest stays as small text: what has no pill, and the label only
      // when it is not the channel that put the video up.
      String plain(String v) =>
          v.toLowerCase().replaceAll(' - topic', '').trim();
      final credits = [
        for (final c in d.credits)
          if (!(c.$1 == 'Singer' && singers.isNotEmpty) &&
              !(c.$1 == 'Lyrics' && lyricists.isNotEmpty) &&
              !(c.$1 == 'Album' && album != null) &&
              !(c.$1 == 'Label' && plain(c.$2) == plain(d.channel)))
            c
      ];
      body = [
        if (pills.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: pills),
        ],
        if (credits.isNotEmpty) ...[
          const SizedBox(height: 12),
          LayoutBuilder(builder: (context, box) {
            final half = (box.maxWidth - 12) / 2;
            return Wrap(spacing: 12, runSpacing: 8, children: [
              for (final (label, value) in credits)
                SizedBox(
                    width:
                        label.length + value.length <= 24 ? half : box.maxWidth,
                    child: credit(label, value)),
            ]);
          }),
        ] else if (pills.isEmpty) ...[
          const SizedBox(height: 10),
          Text('The upload does not say who sang or wrote it.', style: note),
        ],
      ];
    }

    final duration = d?.duration;
    return Semantics(
      container: true,
      label: 'Song details',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onCollapse,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: t.bg,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: t.ac, width: 0.8),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The thumbnail, whole and sharp.
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      NoorArtwork(url: song.thumbnailUrl),
                      // Play, in the middle of the picture.
                      Center(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: t.bg.withOpacity(0.88),
                            boxShadow: [
                              BoxShadow(
                                  color: Colors.black.withOpacity(0.25),
                                  blurRadius: 12),
                            ],
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: NoorPlayPauseButton(
                              playing: current && playing,
                              loading: loading,
                              onTap: onPlayPause,
                            ),
                          ),
                        ),
                      ),
                      // Views, likes and date from the left, the
                      // length at the right, along the bottom.
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(10, 18, 8, 8),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withOpacity(0),
                                Colors.black.withOpacity(0.72),
                              ],
                            ),
                          ),
                          child: Row(children: [
                            Expanded(
                              child: Wrap(
                                spacing: 12,
                                runSpacing: 2,
                                children: [
                                  if (d?.views != null)
                                    stat(Icons.visibility_outlined,
                                        '${SongDetails.compactCount(d!.views!)} views'),
                                  if (d?.likes != null)
                                    stat(Icons.thumb_up_outlined,
                                        '${SongDetails.compactCount(d!.likes!)} likes'),
                                  if (d?.published != null)
                                    stat(Icons.calendar_today_outlined,
                                        SongDetails.monthYear(d!.published!)),
                                ],
                              ),
                            ),
                            if (duration != null && duration > Duration.zero)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.black.withOpacity(0.7),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(SongDetails.clock(duration),
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600)),
                              ),
                          ]),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(song.title,
                  textAlign: TextAlign.center,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: noorSongTitleStyle(t.ac, size: 22)),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.smart_display_outlined, size: 16, color: t.mute),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(d?.channel ?? artist ?? song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: t.ac,
                            fontSize: 14,
                            fontWeight: FontWeight.w600)),
                  ),
                  if (official) ...[
                    const SizedBox(width: 6),
                    Icon(Icons.verified_rounded, size: 15, color: t.ac),
                    const SizedBox(width: 2),
                    Text('Official',
                        style: TextStyle(color: t.mute, fontSize: 12)),
                  ],
                ],
              ),
              ...body,
            ],
          ),
        ),
      ),
    );
  }
}
