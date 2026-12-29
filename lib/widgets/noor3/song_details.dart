import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/connection_provider.dart';
import '../../providers/singer_provider.dart';
import '../../screens/noor_library.dart' show openAlbumPage;
import '../../screens/noor_singers.dart' show openSingerPage;
import '../../services/song_details.dart';
import '../../services/ytmusic_service.dart';
import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import 'noor_picture.dart';
import 'noor_spinner.dart';
import 'noor_tap.dart';

/// What is known of the song that plays, in the player: the numbers beside
/// the small cover, and under it the singers, the album and the label.
class NoorSongDetails extends ConsumerWidget {
  const NoorSongDetails(this.song, {super.key, required this.corner});
  final Song song;

  /// The small cover stands in the corner, this large.
  final double corner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final details = song.isLocal
        ? const AsyncData<SongDetails?>(null)
        : ref.watch(songDetailsProvider(song.videoId));
    final d = details.valueOrNull;

    final names = singerNamesFor(song, d);
    final found = names.isEmpty || song.isLocal || details.isLoading
        ? const <ArtistRef>[]
        : ref.watch(singersNamedProvider(names.join('\n'))).valueOrNull ??
            const <ArtistRef>[];
    // Nobody found by that: the singer the song came with.
    final first = firstSingerOf(song);
    final albumName = albumNameFor(d);
    final album = albumName == null
        ? null
        : ref
            .watch(albumNamedProvider('$albumName\n${names.join('|')}'))
            .valueOrNull;
    final label = d?.credits.where((c) => c.$1 == 'Label').firstOrNull?.$2;
    final numbers = [
      if (d?.views case final v?) (SongDetails.compactCount(v), 'views'),
      if (d?.likes case final v?) (SongDetails.compactCount(v), 'likes'),
      if (d?.published case final v?) (SongDetails.monthYear(v), 'released'),
    ];

    return Column(children: [
      Container(
        height: corner,
        padding: EdgeInsets.only(left: 20 + corner + 18, right: 20),
        alignment: Alignment.centerLeft,
        child: details.isLoading
            ? const NoorSpinner(size: 24, color: NoorLook.ink)
            : numbers.isNotEmpty
                ? FittedBox(
                    // Large text: smaller, but all of it.
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final (value, what) in numbers)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Text.rich(TextSpan(
                                  text: value,
                                  style: NoorLook.section.copyWith(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w500),
                                  children: [
                                    TextSpan(
                                        text: ' $what',
                                        style: NoorLook.small
                                            .copyWith(fontSize: 13)),
                                  ])),
                            ),
                        ]),
                  )
                : Text(
                    song.isLocal
                        ? 'A song on this phone.'
                        : d != null
                            ? 'YouTube gives no numbers for this one.'
                            : ref.watch(connectionProvider) ==
                                    Connection.offline
                                ? "You're offline. The details need internet."
                                : 'The details could not be loaded right now.',
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: NoorLook.body
                        .copyWith(fontSize: 14, color: NoorLook.soft)),
      ),
      const SizedBox(height: 14),
      Expanded(
        child: ListView(padding: const EdgeInsets.only(bottom: 16), children: [
          if (found.isNotEmpty)
            for (final a in found)
              _Row(
                  shape: NoorShape.wave,
                  url: a.photoUrl,
                  name: a.name,
                  line: 'Singer',
                  onTap: () => openSingerPage(context, artist: a))
          else if (first != null)
            _Row(
                shape: NoorShape.wave,
                url: song.isLocal
                    ? ''
                    : ref.watch(songSingerProvider(first))?.photoUrl ?? '',
                name: first,
                line: 'Singer',
                onTap: song.isLocal
                    ? null
                    : () => openSingerPage(context, name: first)),
          if (albumName != null)
            _Row(
                shape: NoorShape.round,
                url: album?.coverUrl ?? '',
                name: album?.title ?? albumName,
                line: 'Album',
                onTap:
                    album == null ? null : () => openAlbumPage(context, album)),
          if (label != null)
            MergeSemantics(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 20),
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: NoorLook.line))),
                child: Row(children: [
                  Text('Label',
                      style: NoorLook.body
                          .copyWith(fontSize: 14, color: NoorLook.soft)),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Text(label,
                        textAlign: TextAlign.end,
                        style: NoorLook.row.copyWith(fontSize: 14)),
                  ),
                ]),
              ),
            ),
        ]),
      ),
    ]);
  }
}

/// A singer or the album: a tap opens their page.
class _Row extends StatelessWidget {
  const _Row(
      {required this.shape,
      required this.url,
      required this.name,
      required this.line,
      required this.onTap});
  final NoorShape shape;
  final String url, name, line;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => NoorTap(
        onTap: onTap,
        radius: 18,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 20),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: NoorLook.line))),
          child: Row(children: [
            NoorPicture(
                shape: shape,
                size: 50,
                icon: shape == NoorShape.wave ? NoorGlyph.person : null,
                url: url.isEmpty ? '' : sizedImage(url, 160)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NoorLook.row),
                    Text(line, style: NoorLook.small),
                  ]),
            ),
            if (onTap != null)
              const NoorIcon(NoorGlyph.forward, size: 18, color: NoorLook.ink),
          ]),
        ),
      );
}
