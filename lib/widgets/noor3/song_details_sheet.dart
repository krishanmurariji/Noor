import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/connection_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/singer_provider.dart';
import '../../providers/song_actions_provider.dart';
import '../../screens/noor_stage_scope.dart';
import '../../screens/singer_screen.dart' show openAlbum, openSinger;
import '../../services/audio_handler.dart'
    show SongVersion, audioHandlerProvider;
import '../../services/song_details.dart';
import '../../services/ytmusic_service.dart';
import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import 'noor_buttons.dart';
import 'noor_picture.dart';
import 'noor_spinner.dart';
import 'noor_tap.dart';
import 'playlist_sheets.dart';
import 'song_row.dart' show sayDone;

/// Everything there is to know about a song, in a small sheet. Opens when the
/// cover in the player is held.
void showSongDetails(BuildContext context, Song song) {
  HapticFeedback.selectionClick();
  (NoorStageScope.of(context) ?? NoorStageScope.showing)?.showSheet(
      '**${song.title.replaceAll('**', '')}**', (_) => SongDetailsSheet(song));
}

/// How the song that plays sounds ("High, 160 kbps"), or null.
final _soundProvider = Provider<ValueNotifier<SongVersion?>?>((ref) {
  try {
    return ref.watch(audioHandlerProvider).version;
  } catch (_) {
    return null; // no handler in tests
  }
});

class SongDetailsSheet extends ConsumerWidget {
  const SongDetailsSheet(this.song, {super.key});
  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final details = song.isLocal
        ? const AsyncData<SongDetails?>(null)
        : ref.watch(songDetailsProvider(song.videoId));
    final d = details.valueOrNull;
    final liked = ref.watch(isSongLikedProvider(song));
    final plays = ref.watch(
        playerProvider.select((p) => p.displaySong?.videoId == song.videoId));

    final names = singerNamesFor(song, d);
    final singers = names.isEmpty || song.isLocal || details.isLoading
        ? const <ArtistRef>[]
        : ref.watch(singersNamedProvider(names.join('\n'))).valueOrNull ??
            const <ArtistRef>[];
    final albumName = albumNameFor(d);
    final album = albumName == null
        ? null
        : ref
            .watch(albumNamedProvider('$albumName\n${names.join('|')}'))
            .valueOrNull;
    final credits = d == null
        ? const <String, String>{}
        : {for (final (what, who) in d.credits) what: who};
    final numbers = [
      if (d?.views case final v?) (SongDetails.compactCount(v), 'views'),
      if (d?.likes case final v?) (SongDetails.compactCount(v), 'likes'),
      if (d?.published case final v?) (SongDetails.monthYear(v), 'released'),
      if (d?.duration case final v? when v > Duration.zero)
        (SongDetails.clock(v), 'length'),
    ];
    final sound = plays ? ref.watch(_soundProvider) : null;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (details.isLoading)
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 14, 20, 34),
          child: Center(child: NoorSpinner(size: 26, color: NoorLook.ink)),
        )
      else if (numbers.isNotEmpty)
        _Numbers(numbers)
      else
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 20),
          child: Text(
              song.isLocal
                  ? '${song.artist.isEmpty ? 'Unknown singer' : song.artist}. '
                      'A song on this phone.'
                  : d != null
                      ? 'YouTube gives no numbers for this one.'
                      : ref.watch(connectionProvider) == Connection.offline
                          ? "You're offline. The details need internet."
                          : 'The details could not be loaded right now.',
              style: NoorLook.body.copyWith(color: NoorLook.soft)),
        ),
      if (albumName != null)
        _Fact('Album', album?.title ?? albumName,
            onTap: album == null ? null : () => openAlbum(context, album)),
      if (credits['Label'] case final v?) _Fact('Label', v),
      if (credits['Lyrics'] case final v?) _Fact('Lyrics', v),
      if (sound != null)
        ValueListenableBuilder<SongVersion?>(
          valueListenable: sound,
          builder: (_, v, __) => v == null
              ? const SizedBox.shrink()
              : _Fact('Sound', v.label.replaceAll(' · ', ', ')),
        ),
      for (final a in singers)
        _Singer(a, onTap: () => openSinger(context, artist: a)),
      if (singers.isEmpty) const _Line(),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
        child: SizedBox(
          width: double.infinity,
          child: NoorPill('Add to a playlist',
              icon: NoorGlyph.playlist,
              iconSize: 18,
              onTap: () => showAddToPlaylist(context, ref, song)),
        ),
      ),
      // Two taps on the cover do this. TalkBack cannot tap twice there.
      if (MediaQuery.accessibleNavigationOf(context))
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: SizedBox(
            width: double.infinity,
            child: NoorPill(liked ? 'Unlike' : 'Like',
                icon: NoorGlyph.heart,
                onTap: () => sayDone(
                    Overlay.maybeOf(context, rootOverlay: true),
                    ref.read(songActionsProvider).toggleLike(song))),
          ),
        ),
    ]);
  }
}

class _Line extends StatelessWidget {
  const _Line();
  @override
  Widget build(BuildContext context) => Container(
      height: 1,
      margin: const EdgeInsets.symmetric(horizontal: 20),
      color: NoorLook.line);
}

/// Two next to each other.
class _Numbers extends StatelessWidget {
  const _Numbers(this.numbers);
  final List<(String, String)> numbers;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
        child: LayoutBuilder(
          builder: (context, box) => Wrap(runSpacing: 16, children: [
            for (final (value, what) in numbers)
              SizedBox(
                width: box.maxWidth / 2,
                child: MergeSemantics(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(value,
                              style: NoorLook.message.copyWith(
                                  fontSize: 29,
                                  height: 35 / 29,
                                  letterSpacing: -.5)),
                        ),
                        Text(what,
                            style: NoorLook.small
                                .copyWith(fontSize: 13, color: NoorLook.ink)),
                      ]),
                ),
              ),
          ]),
        ),
      );
}

/// "Album      Kesariya".
class _Fact extends StatelessWidget {
  const _Fact(this.what, this.value, {this.onTap});
  final String what, value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      padding: const EdgeInsets.symmetric(vertical: 15),
      decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: NoorLook.line))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(what,
            style: NoorLook.body.copyWith(fontSize: 14, color: NoorLook.soft)),
        const SizedBox(width: 20),
        Expanded(
          child: Text(value,
              textAlign: TextAlign.end,
              style: NoorLook.row.copyWith(fontSize: 14)),
        ),
        if (onTap != null) ...[
          const SizedBox(width: 10),
          const NoorIcon(NoorGlyph.forward, size: 18, color: NoorLook.ink),
        ],
      ]),
    );
    return onTap == null
        ? MergeSemantics(child: row)
        : NoorTap(onTap: onTap, radius: 14, child: row);
  }
}

class _Singer extends StatelessWidget {
  const _Singer(this.singer, {required this.onTap});
  final ArtistRef singer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => NoorTap(
        onTap: onTap,
        radius: 20,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 20),
          padding: const EdgeInsets.only(top: 16),
          decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: NoorLook.line))),
          child: Row(children: [
            NoorPicture(
                shape: NoorShape.wave,
                size: 62,
                icon: NoorGlyph.person,
                url: singer.photoUrl.isEmpty
                    ? ''
                    : sizedImage(singer.photoUrl, 190)),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(singer.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: NoorLook.row
                            .copyWith(fontSize: 17, height: 22 / 17)),
                    Text('Singer',
                        style: NoorLook.small.copyWith(fontSize: 13)),
                  ]),
            ),
            const NoorIcon(NoorGlyph.forward, size: 18, color: NoorLook.ink),
          ]),
        ),
      );
}
