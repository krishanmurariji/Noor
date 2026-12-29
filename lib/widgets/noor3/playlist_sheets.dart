import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/library_provider.dart';
import '../../screens/noor_stage_scope.dart';
import '../../services/daily_message.dart' show shortTitle;
import '../noor_toast.dart';
import 'noor_buttons.dart';
import 'noor_field.dart';

/// "1 song", "6 songs".
String songCount(int n) => n == 1 ? '1 song' : '$n songs';

NoorStageControl? _stage(BuildContext context) =>
    NoorStageScope.of(context) ?? NoorStageScope.showing;

/// "**Name** your playlist". With [song] it goes in at once.
void showNewPlaylist(BuildContext context, {Song? song}) => _stage(context)
    ?.showSheet('**Name** your playlist', (_) => _NewPlaylist(song: song));

/// Where messages go. A sheet that closes takes its own context with it.
OverlayState? _messages(BuildContext context) =>
    Overlay.maybeOf(context, rootOverlay: true);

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
