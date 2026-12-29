import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noor/services/app_log.dart';

/// Noor calls its servers by what they do, never by a brand.
void main() {
  test('no text in the app names it', () {
    final text = RegExp(r'''['"].*\bYou\s?Tube\b''');
    // Names the servers are asked with, never shown.
    const told = ['services/youtube_clients', 'services/app_log.dart'];
    final found = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart'))
          for (final (i, line) in f.readAsLinesSync().indexed)
            if (!line.trim().startsWith('//') &&
                text.hasMatch(line) &&
                !told.any(f.path.replaceAll(r'\', '/').contains))
              '${f.path}:${i + 1} ${line.trim()}'
    ];
    expect(found, isEmpty);
  });

  test('neither does the log, and a problem can still be found in it', () {
    for (final (was, says) in [
      (
        'GET https://rr3---sn-x.googlevideo.com/videoplayback 403',
        'GET https://audio-server/videoplayback 403'
      ),
      ('DNS www.youtube.com ok', 'DNS music-server ok'),
      ('DNS youtubei.googleapis.com ok', 'DNS player-server ok'),
      ('DNS redirector.googlevideo.com ok', 'DNS audio-server ok'),
      ('YouTube Music answered 500', 'music server answered 500'),
      ('i.ytimg.com', 'picture-server'),
      ('DNS www.google.com ok', 'DNS www.google.com ok'),
    ]) {
      expect(plainServers(was), says);
    }
    for (final host in ['music.youtube.com', 'youtu.be', 'YOUTUBE']) {
      expect(plainServers(host).toLowerCase(), isNot(contains('youtu')));
    }
  });
}
