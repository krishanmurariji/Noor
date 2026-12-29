import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/player_provider.dart';
import '../../screens/noor_stage_scope.dart';
import '../../services/audio_devices.dart';
import '../../theme/noor_look.dart';
import '../../theme/noor_shapes.dart';
import '../noor_toast.dart';
import 'noor_picture.dart';

/// Earbuds came or went: a small sheet that closes by itself. While another
/// sheet is open (a name being typed, a choice) or before the first page, a
/// line at the edge says it instead.
void showBuds(AudioDeviceEvent event, {OverlayState? overlay}) {
  final name = event.name.isEmpty
      ? (event.wired ? 'Headphones' : 'Earbuds')
      : event.name.replaceAll('**', '');
  final stage = NoorStageScope.showing;
  if (stage == null || stage.hasSheet) {
    if (overlay != null) {
      NoorToast.showIn(
          overlay, '$name ${event.connected ? 'connected' : 'disconnected'}');
    }
    return;
  }
  HapticFeedback.lightImpact();
  stage.showSheet('**$name**', (_) => BudsSheet(event));
}

class BudsSheet extends ConsumerStatefulWidget {
  const BudsSheet(this.event, {super.key});
  final AudioDeviceEvent event;

  @override
  ConsumerState<BudsSheet> createState() => _BudsSheetState();
}

class _BudsSheetState extends ConsumerState<BudsSheet> {
  /// As long as the film.
  late final Timer _close =
      Timer(Duration(milliseconds: widget.event.connected ? 5400 : 3600), () {
    if (mounted) NoorStageScope.of(context)?.closeSheet();
  });

  /// A new one each time, so the film starts at the beginning.
  MemoryImage? _film;

  @override
  void initState() {
    super.initState();
    _close;
    final name = widget.event.connected ? 'connect' : 'disconnect';
    rootBundle.load('assets/images/buds_${name}_light.webp').then((data) {
      if (mounted) {
        setState(() => _film = MemoryImage(data.buffer.asUint8List()));
      }
    }).catchError((Object _) {});
  }

  @override
  void dispose() {
    _close.cancel();
    if (_film case final film?) PaintingBinding.instance.imageCache.evict(film);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final song = ref.watch(playerProvider.select((p) => p.song != null));
    return Column(children: [
      const SizedBox(height: 4),
      NoorPicture(
        shape: NoorShape.wave,
        size: 240,
        gap: 20,
        child: _film == null
            ? const SizedBox.shrink()
            : Image(
                image: _film!,
                width: 200,
                height: 200,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                excludeFromSemantics: true),
      ),
      const SizedBox(height: 18),
      Semantics(
        liveRegion: true,
        child: Text(
            widget.event.connected
                ? 'Connected'
                : song
                    ? 'Disconnected. The song is paused.'
                    : 'Disconnected',
            textAlign: TextAlign.center,
            style: NoorLook.small.copyWith(fontSize: 13.5)),
      ),
    ]);
  }
}
