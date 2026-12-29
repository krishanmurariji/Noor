import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'noor_morph.dart';
import 'noor_picture.dart';
import 'noor_small_sheet.dart' show NoorHandle;
import 'noor_tap.dart';

/// What is known of the song that plays, in the player. The numbers stand
/// beside the small cover; the singers, the album and the label on a card that
/// comes up from below. Like every card in Noor it goes away with a pull down,
/// or a tap on its handle.
class NoorSongDetails extends ConsumerWidget {
  const NoorSongDetails(this.song,
      {super.key,
      required this.corner,
      required this.open,
      required this.onClose});
  final Song song;

  /// The small cover stands in the corner, this large.
  final double corner;

  /// 0 to 1 while it opens.
  final double open;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final details = song.isLocal
        ? const AsyncData<SongDetails?>(null)
        : ref.watch(songDetailsProvider(song.videoId));
    final d = details.valueOrNull;

    final names = allSingersOf(song, d);
    final searched = singerNamesFor(song, d);
    final albumName = albumNameFor(d);
    final album = albumName == null
        ? null
        : ref
            .watch(albumNamedProvider('$albumName\n${searched.join('|')}'))
            .valueOrNull;
    final label = d?.credits.where((c) => c.$1 == 'Label').firstOrNull?.$2;

    return Stack(children: [
      Positioned(
        left: 20 + corner + 18,
        right: 20,
        top: 0,
        height: corner,
        child: Opacity(
          opacity: open,
          child: Align(
              alignment: Alignment.centerLeft,
              child: _numbers(ref, d, details.isLoading)),
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        top: corner + 16,
        bottom: 0,
        child: Opacity(
          opacity: open,
          child: FractionalTranslation(
            translation: Offset(0, .5 * (1 - open)),
            child: DecoratedBox(
              decoration: const BoxDecoration(
                  color: NoorLook.raised,
                  borderRadius:
                      BorderRadius.vertical(top: Radius.circular(28))),
              child: Column(children: [
                NoorTap(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onClose();
                  },
                  label: 'Close the details',
                  radius: 14,
                  child: const SizedBox(
                      width: 120,
                      height: 30,
                      child: Center(child: NoorHandle())),
                ),
                Expanded(
                  child: ListView(
                      padding: const EdgeInsets.only(bottom: 46),
                      children: [
                        if (names.isNotEmpty) _singers(context, names),
                        if (albumName != null || label != null)
                          _facts(context, albumName, album, label),
                      ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _numbers(WidgetRef ref, SongDetails? d, bool loading) {
    final numbers = [
      if (d?.views case final v?) (SongDetails.compactCount(v), 'views'),
      if (d?.likes case final v?) (SongDetails.compactCount(v), 'likes'),
      if (d?.published case final v?) (SongDetails.monthYear(v), 'released'),
    ];
    if (loading) return const NoorMorph(shape: NoorShape.wave, size: 34);
    if (numbers.isEmpty) {
      return Text(
          song.isLocal
              ? 'A song on this phone.'
              : d != null
                  ? 'There are no numbers for this one.'
                  : ref.watch(connectionProvider) == Connection.offline
                      ? "You're offline. The details need internet."
                      : 'The details could not be loaded right now.',
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: NoorLook.body.copyWith(fontSize: 14, color: NoorLook.soft));
    }
    // The first one is large, the others share a line under it.
    final (big, what) = numbers.first;
    return FittedBox(
      // Large text: smaller, but all of it.
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MergeSemantics(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(big,
                        style: NoorLook.section.copyWith(
                            fontSize: 34, height: 1.1, letterSpacing: -1)),
                    Text(what, style: NoorLook.small),
                  ]),
            ),
            if (numbers.length > 1) const SizedBox(height: 10),
            Row(children: [
              for (final (i, (value, what)) in numbers.skip(1).indexed) ...[
                if (i > 0) const SizedBox(width: 22),
                MergeSemantics(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(value, style: NoorLook.row),
                        Text(what, style: NoorLook.small),
                      ]),
                ),
              ],
            ]),
          ]),
    );
  }

  /// Side by side; a tap opens their page.
  Widget _singers(BuildContext context, List<String> names) =>
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final n in names)
            _Singer(n, key: ValueKey(n), opens: !song.isLocal),
        ]),
      );

  Widget _facts(BuildContext context, String? albumName, AlbumRef? album,
          String? label) =>
      Container(
        margin: const EdgeInsets.fromLTRB(20, 12, 20, 0),
        decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: NoorLook.line))),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (albumName != null)
              Expanded(
                child: album == null
                    ? _fact('Album', albumName)
                    : NoorTap(
                        onTap: () => openAlbumPage(context, album),
                        radius: 14,
                        child: _fact('Album', album.title, true)),
              ),
            if (albumName != null && label != null)
              Container(
                  width: 1,
                  margin: const EdgeInsets.fromLTRB(0, 12, 16, 12),
                  color: NoorLook.line),
            if (label != null) Expanded(child: _fact('Label', label)),
          ]),
        ),
      );

  static Widget _fact(String what, String value, [bool opens = false]) =>
      MergeSemantics(
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.fromLTRB(0, 10, 10, 10),
          child: Row(children: [
            Expanded(
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(what, style: NoorLook.small),
                    const SizedBox(height: 1),
                    Text(value,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: NoorLook.row.copyWith(fontSize: 14)),
                  ]),
            ),
            if (opens)
              const NoorIcon(NoorGlyph.forward, size: 16, color: NoorLook.ink),
          ]),
        ),
      );
}

class _Singer extends ConsumerWidget {
  const _Singer(this.name, {super.key, required this.opens});
  final String name;
  final bool opens;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final singer = opens ? ref.watch(songSingerProvider(name)) : null;
    final photo = singer?.photoUrl ?? '';
    return NoorTap(
      onTap: opens
          ? () => openSingerPage(context, artist: singer, name: name)
          : null,
      label: opens ? 'Open $name' : name,
      radius: 18,
      child: ExcludeSemantics(
        child: SizedBox(
          width: 92,
          child: Column(children: [
            NoorPicture(
                shape: NoorShape.wave,
                size: 64,
                fill: NoorLook.panel,
                icon: NoorGlyph.person,
                url: photo.isEmpty ? '' : sizedImage(photo, 200)),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NoorLook.small.copyWith(color: NoorLook.ink)),
            ),
          ]),
        ),
      ),
    );
  }
}
