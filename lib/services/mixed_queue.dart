import 'dart:math';

import '../models/song.dart';

/// A shuffled queue that tells the truth: the order is decided when shuffle
/// starts, so the song shown as next is the one that plays.
///
/// [songs] starts with the song that plays; behind it come the songs that
/// have not had their turn, then the ones that have, already mixed for the
/// next round. A song that was played goes somewhere among those, so the list
/// never ends and nothing that was announced changes its place.
class MixedQueue {
  /// [front]: songs the listener queued. They keep their place right behind
  /// [current].
  MixedQueue(List<Song> list, Song current,
      {Set<String> front = const {}, Random? random})
      : _random = random ?? Random(),
        ordered = [
          if (!list.contains(current)) current,
          ...list,
        ] {
    final others = ordered.where((s) => s != current);
    songs = [
      current,
      ...others.where((s) => front.contains(s.videoId)),
      ...others.where((s) => !front.contains(s.videoId)).toList()
        ..shuffle(_random),
    ];
  }

  final Random _random;

  /// The list as it is without shuffle.
  List<Song> ordered;

  /// The order it plays in, the current song first.
  late final List<Song> songs;

  /// Had their turn in this round.
  final _heard = <String>{};

  /// What played before, the latest last: for "previous".
  final _past = <Song>[];

  Song get current => songs.first;

  /// The same songs, in whatever order.
  static bool same(List<Song> a, List<Song> b) {
    if (a.length != b.length) return false;
    final ids = {for (final s in a) s.videoId};
    return b.every((s) => ids.contains(s.videoId));
  }

  /// Goes on to the song at [index]. Songs passed over go to the end.
  void go(int index) {
    if (index <= 0 || index >= songs.length) return;
    final left = songs.first;
    // The last one of a round: from here on everything has its turn again.
    final over = songs.skip(1).every((s) => _heard.contains(s.videoId));
    _past.add(left);
    if (_past.length > 100) _past.removeAt(0);
    final passed = songs.sublist(1, index);
    songs
      ..removeRange(0, index)
      ..addAll(passed);
    if (over) {
      _heard.clear();
    } else {
      _heard
        ..remove(songs.first.videoId)
        ..add(left.videoId);
    }
    // Among the ones that had their turn (in a new round: anywhere), but not
    // right behind the song that comes now, unless there is no other.
    final fresh =
        over ? 0 : songs.lastIndexWhere((s) => !_heard.contains(s.videoId));
    final from = fresh == 0 && songs.length > 1 ? 2 : fresh + 1;
    songs.insert(from + _random.nextInt(songs.length - from + 1), left);
  }

  /// Back to the song before; the current one comes right after it again.
  void back() {
    if (songs.length < 2) return;
    Song? before;
    while (before == null && _past.isNotEmpty) {
      final s = _past.removeLast();
      if (s != songs.first && songs.contains(s)) before = s;
    }
    before ??= songs.last;
    _heard
      ..remove(before.videoId)
      ..remove(songs.first.videoId);
    songs
      ..remove(before)
      ..insert(0, before);
  }

  /// The listener moved songs: [after] is what comes now, in this order.
  /// Songs it does not name stay at the end.
  void arrange(List<Song> after) {
    final ids = {for (final s in songs) s.videoId};
    final next =
        after.where((s) => s != songs.first && ids.remove(s.videoId)).toList();
    final left = songs.skip(1).where((s) => ids.contains(s.videoId)).toList();
    songs
      ..removeRange(1, songs.length)
      ..addAll(next)
      ..addAll(left);
  }

  /// The list behind it is now [list]: songs that left it go, new ones come in
  /// anywhere among those still to play. [queued] were just put in the queue
  /// by the listener: they come right behind the ones [waiting] there.
  void follow(List<Song> list,
      {Iterable<String> queued = const [], Set<String> waiting = const {}}) {
    final current = songs.first;
    ordered = [if (!list.contains(current)) current, ...list];
    final ids = {for (final s in ordered) s.videoId};
    songs.removeWhere((s) => !ids.contains(s.videoId));
    final here = {for (final s in songs) s.videoId};
    for (final s in ordered) {
      if (here.contains(s.videoId) || queued.contains(s.videoId)) continue;
      final last = songs.lastIndexWhere((x) => !_heard.contains(x.videoId));
      songs.insert(1 + _random.nextInt(last + 1), s);
    }
    for (final id in queued) {
      final s = ordered.where((x) => x.videoId == id).firstOrNull;
      if (s == null || s == current) continue;
      songs.remove(s);
      _heard.remove(id);
      var at = 1;
      while (at < songs.length &&
          waiting.contains(songs[at].videoId) &&
          songs[at].videoId != id) {
        at++;
      }
      songs.insert(at, s);
    }
  }
}
