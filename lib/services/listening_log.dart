import 'dart:convert';

import '../models/song.dart';

/// One time a song was really listened to.
class Listen {
  const Listen(this.song, this.at);
  final Song song;

  /// To the minute.
  final DateTime at;
}

/// What was listened to and when: the message of the day comes from it.
/// History cannot say that, it keeps 30 songs without their times. It never
/// leaves the phone.
class ListeningLog {
  const ListeningLog([this.listens = const []]);

  /// Oldest first.
  final List<Listen> listens;

  bool get isEmpty => listens.isEmpty;

  static const most = 2000;
  static const kept = Duration(days: 90);

  /// With one more listen; the ones that are too old or too many fall out.
  ListeningLog add(Song song, DateTime now) {
    final oldest = now.subtract(kept);
    final all = [
      for (final l in listens)
        if (l.at.isAfter(oldest)) l,
      Listen(song, _minute(now)),
    ];
    return ListeningLog(
        all.length > most ? all.sublist(all.length - most) : all);
  }

  static DateTime _minute(DateTime t) => DateTime.fromMillisecondsSinceEpoch(
      t.millisecondsSinceEpoch ~/ 60000 * 60000);

  /// Each song once, then the pairs of song number and minute.
  String encode() {
    final numbers = <String, int>{};
    final songs = <Map<String, dynamic>>[];
    final pairs = <int>[];
    for (final l in listens) {
      final n = numbers.putIfAbsent(l.song.videoId, () {
        songs.add(l.song.toMap());
        return songs.length - 1;
      });
      pairs
        ..add(n)
        ..add(l.at.millisecondsSinceEpoch ~/ 60000);
    }
    return jsonEncode({'songs': songs, 'listens': pairs});
  }

  /// Reads what [encode] wrote. A bad entry costs only itself; text that is
  /// not a log at all throws a [FormatException].
  static ListeningLog decode(String raw) {
    final d = jsonDecode(raw);
    if (d is! Map || d['songs'] is! List || d['listens'] is! List) {
      throw const FormatException('not a listening log');
    }
    final songs = [
      for (final s in d['songs'] as List) s is Map ? Song.fromMap(s) : null
    ];
    final pairs = d['listens'] as List;
    final out = <Listen>[];
    for (var i = 0; i + 1 < pairs.length; i += 2) {
      final n = pairs[i], minute = pairs[i + 1];
      if (n is! int || minute is! int || n < 0 || n >= songs.length) continue;
      // Years a phone cannot mean are too big for a date.
      if (minute < 0 || minute > 100000000) continue;
      final song = songs[n];
      if (song == null || song.videoId.isEmpty) continue;
      out.add(
          Listen(song, DateTime.fromMillisecondsSinceEpoch(minute * 60000)));
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return ListeningLog(
        out.length > most ? out.sublist(out.length - most) : out);
  }
}
