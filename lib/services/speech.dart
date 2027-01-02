import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_log.dart';

/// What came out of the phone's speech window. [text] is null when nothing
/// was said; [available] is false on a phone without one.
typedef Heard = ({String? text, bool available});

const _channel = MethodChannel('noor/speech');

/// Opens Android's own speech window and waits for the words. The window
/// listens, not Noor, so Noor needs no permission for the microphone.
Future<Heard> _listen() async {
  try {
    final text = await _channel.invokeMethod<String>(
        'listen', {'prompt': 'Say a song, an artist or an album'});
    final said = (text ?? '').trim();
    return (text: said.isEmpty ? null : said, available: true);
  } catch (e) {
    nlog('[N] voice search: $e');
    return (text: null, available: false);
  }
}

/// A seam, so tests can speak.
final speechProvider = Provider<Future<Heard> Function()>((ref) => _listen);
