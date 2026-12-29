import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/library_provider.dart';
import '../../providers/song_actions_provider.dart';
import '../../screens/noor_stage_scope.dart';
import '../../services/daily_message.dart' show shortTitle;
import '../../theme/noor_icons.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import '../noor_toast.dart';
import 'noor_buttons.dart';
import 'noor_field.dart';
import 'noor_picture.dart';
import 'noor_tap.dart';
import 'song_row.dart' show sayDone;

/// "1 song", "6 songs".
String songCount(int n) => n == 1 ? '1 song' : '$n songs';

NoorStageControl? _stage(BuildContext context) =>
    NoorStageScope.of(context) ?? NoorStageScope.showing;

/// "Add **Tum Hi Ho**": the playlists as stars.
void showAddToPlaylist(BuildContext context, WidgetRef ref, Song song) =>
    _stage(context)?.showSheet(
        'Add **${shortTitle(song)}**', (_) => _AddToPlaylist(song: song));

/// "**Name** your playlist". With [song] it goes in at once.
void showNewPlaylist(BuildContext context, {Song? song}) => _stage(context)
    ?.showSheet('**Name** your playlist', (_) => _NewPlaylist(song: song));

/// Where messages go. A sheet that closes takes its own context with it.
OverlayState? _messages(BuildContext context) =>
    Overlay.maybeOf(context, rootOverlay: true);

class _AddToPlaylist extends ConsumerWidget {
  const _AddToPlaylist({required this.song});
  final Song song;

  Future<void> _pick(
      BuildContext context, WidgetRef ref, Playlist playlist) async {
    HapticFeedback.mediumImpact();
    final overlay = _messages(context);
    final actions = ref.read(songActionsProvider);
    _stage(context)?.closeSheet();
    sayDone(overlay, await actions.toggleInPlaylist(playlist, song));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = ref.watch(playlistProvider);
    final full = lists.length >= kMaxPlaylists;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
      child: LayoutBuilder(builder: (context, box) {
        // Three in a row, also on a small phone.
        final wide = (box.maxWidth - 12) / 3;
        final star = wide < 100 ? wide - 4 : 96.0;
        return Column(children: [
          Wrap(spacing: 6, runSpacing: 18, children: [
            for (final p in lists)
              _Star(
                wide: wide,
                name: p.name,
                line: p.songs.any((s) => s.isSameSongAs(song))
                    ? 'Tap to take out'
                    : songCount(p.songs.length),
                chosen: p.songs.any((s) => s.isSameSongAs(song)),
                picture: NoorPicture(
                    shape: NoorShape.star,
                    size: star,
                    url: p.songs.firstOrNull?.thumbnailUrl ?? ''),
                onTap: () => _pick(context, ref, p),
              ),
            if (!full)
              _Star(
                wide: wide,
                name: 'New playlist',
                picture: NoorPicture(
                    shape: NoorShape.star,
                    size: star,
                    gap: 8,
                    fill: Colors.transparent,
                    icon: NoorGlyph.plus,
                    iconSize: 24),
                onTap: () => showNewPlaylist(context, song: song),
              ),
          ]),
          if (full)
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: Text('10 is the most',
                  style: NoorLook.small.copyWith(fontSize: 13.5)),
            ),
        ]);
      }),
    );
  }
}

class _Star extends StatelessWidget {
  const _Star({
    required this.wide,
    required this.name,
    required this.picture,
    required this.onTap,
    this.line,
    this.chosen = false,
  });
  final double wide;
  final String name;
  final String? line;
  final bool chosen;
  final Widget picture;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: wide,
        child: NoorTap(
          onTap: onTap,
          radius: 20,
          selected: chosen ? true : null,
          child: Column(children: [
            Stack(alignment: Alignment.center, children: [
              picture,
              if (chosen)
                Container(
                  width: 33,
                  height: 33,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                      shape: BoxShape.circle, color: NoorLook.ink),
                  child: const NoorIcon(NoorGlyph.check,
                      size: 17, color: NoorLook.onInk),
                ),
            ]),
            const SizedBox(height: 8),
            Text(name,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NoorLook.body.copyWith(fontSize: 13)),
            if (line != null)
              Text(line!,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NoorLook.small),
          ]),
        ),
      );
}

class _NewPlaylist extends ConsumerStatefulWidget {
  const _NewPlaylist({this.song});
  final Song? song;

  @override
  ConsumerState<_NewPlaylist> createState() => _NewPlaylistState();
}

class _NewPlaylistState extends ConsumerState<_NewPlaylist> {
  final _name = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy) return;
    final lists = ref.read(playlistProvider.notifier);
    final name = _name.text.trim();
    final error = name.isEmpty
        ? 'Enter a name'
        : lists.nameTaken(name)
            ? 'You already have one with this name'
            : lists.isFull
                ? '10 is the most'
                : null;
    if (error != null) {
      HapticFeedback.selectionClick();
      setState(() => _error = error);
      return;
    }
    _busy = true;
    HapticFeedback.mediumImpact();
    final overlay = _messages(context);
    final stage = _stage(context);
    final song = widget.song;
    final made = await lists.create(name);
    if (song != null) await lists.addSong(made.id, song);
    stage?.closeSheet();
    if (overlay != null && overlay.mounted) {
      NoorToast.showIn(overlay, '${made.name} created');
    }
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
        child: NoorField(
          label: 'Playlist name',
          hint: 'Monday morning',
          controller: _name,
          autofocus: true,
          most: 60,
          capitals: TextCapitalization.sentences,
          error: _error,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onDone: (_) => _create(),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
        child: SizedBox(
          width: double.infinity,
          child: NoorPill(
              song == null
                  ? 'Create playlist'
                  : 'Create and add ${shortTitle(song)}',
              filled: true,
              onTap: _create),
        ),
      ),
    ]);
  }
}
