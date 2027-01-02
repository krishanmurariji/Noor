import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'app_log.dart';
import 'native_ready.dart';

/// Keeps Noor protected while music plays.
///
/// The music notification tells Android that Noor plays and must stay alive.
/// It is asked for when a paused song starts to play. Android can take that
/// away later while the music goes on, and nobody asked again: songs changed
/// without the internet, and after a while Android closed Noor for using too
/// much battery. So it is asked for again whenever Noor comes to the front or
/// leaves it, and once a minute in the background while it is missing.
/// Asking when it is still there changes nothing.
class MusicGuard {
  MusicGuard._();
  static final instance = MusicGuard._();

  static const _channel = MethodChannel('noor/exits');

  /// Whether music is playing (set by the app).
  bool Function()? playing;

  AppLifecycleListener? _listener;
  String? _said;

  Future<void> start() async {
    if (_listener != null || !await nativeReady() || _listener != null) return;
    _listener = AppLifecycleListener(
      onResume: renew,
      // Still on the screen: after this Android may refuse.
      onInactive: renew,
    );
  }

  @visibleForTesting
  void stop() {
    _listener?.dispose();
    _listener = null;
    _said = null;
  }

  /// Asks for the protection again, only while music plays: a paused Noor must
  /// not be kept alive.
  Future<void> renew() async {
    if (!(playing?.call() ?? false)) return;
    String? problem;
    try {
      problem = await _channel.invokeMethod<String>('protect');
    } catch (e) {
      problem = '$e';
    }
    if (problem == _said) return;
    _said = problem;
    nlog(problem == null
        ? '[N] music protection can be asked for again'
        : '[N] music protection refused: $problem');
  }
}
