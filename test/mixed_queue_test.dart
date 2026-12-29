import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/services/mixed_queue.dart';

/// Shuffle: what is announced is what plays.

Song s(int n) => Song(
    videoId: 'song_${'$n'.padLeft(4, '0')}',
    title: '$n',
    artist: '',
    thumbnailUrl: '');
List<Song> list(int n) => [for (var i = 1; i <= n; i++) s(i)];
Set<String> ids(Iterable<Song> l) => {for (final x in l) x.videoId};

void main() {
  test(
      'starts with the song that plays, then what was queued, then the rest '
      'mixed', () {
    final q = MixedQueue(list(20), s(7),
        front: {s(12).videoId, s(3).videoId}, random: Random(1));
    expect(q.songs.take(3), [s(7), s(3), s(12)]);
    expect(ids(q.songs), ids(list(20)));
    expect(
        q.songs.sublist(3),
        isNot(orderedEquals(
            list(20).where((x) => ![s(7), s(3), s(12)].contains(x)))));
  });

  for (var seed = 0; seed < 25; seed++) {
    test(
        'the next song is always the one announced, nobody is left out '
        '($seed)', () {
      final n = 2 + seed % 7;
      final q = MixedQueue(list(n), s(1), random: Random(seed));
      final played = <Song>[q.current];
      for (var i = 0; i < n * 6; i++) {
        final announced = [...q.songs.skip(1)];
        q.go(1);
        expect(q.current, announced.first);
        // The others keep the order they were announced in.
        expect(q.songs.skip(1).where((x) => x != played.last),
            announced.skip(1).where((x) => x != played.last));
        expect(q.current, isNot(played.last), reason: 'never twice in a row');
        expect(ids(q.songs), hasLength(n));
        played.add(q.current);
      }
      // Round by round everything plays once.
      for (var r = 0; r + n <= played.length; r += n) {
        expect(ids(played.sublist(r, r + n)), hasLength(n));
      }
    });
  }

  test('previous goes back the way it came, next goes on again', () {
    final q = MixedQueue(list(9), s(4), random: Random(3));
    final way = [q.current];
    for (var i = 0; i < 4; i++) {
      q.go(1);
      way.add(q.current);
    }
    for (final before in way.reversed.skip(1)) {
      q.back();
      expect(q.current, before);
    }
    for (final after in way.skip(1)) {
      q.go(1);
      expect(q.current, after);
    }
  });

  test('a song further down: the ones passed over come at the end', () {
    final q = MixedQueue(list(8), s(1), random: Random(5));
    final before = [...q.songs];
    q.go(3);
    expect(q.current, before[3]);
    expect(q.songs[1], before[4]);
    expect(q.songs, containsAllInOrder([before[1], before[2]]));
    expect(q.songs, hasLength(8));
  });

  test(
      'the list changes: added songs come somewhere, removed ones leave, '
      'the rest stays as it was', () {
    final q = MixedQueue(list(6), s(1), random: Random(8));
    final before = [...q.songs];
    q.follow([...list(6).where((x) => x != s(4)), s(50)]);
    expect(q.songs.where((x) => x != s(50)), before.where((x) => x != s(4)));
    expect(q.songs.indexOf(s(50)), greaterThan(0));
    expect(q.ordered.last, s(50));
  });

  test('queued songs come next, behind the ones queued before', () {
    final q = MixedQueue(list(6), s(1), random: Random(8));
    q.follow([...list(6), s(50)], queued: [s(50).videoId]);
    expect(q.songs[1], s(50));
    q.follow([...list(6), s(50), s(51)],
        queued: [s(51).videoId], waiting: {s(50).videoId, s(51).videoId});
    expect(q.songs.sublist(1, 3), [s(50), s(51)]);
    // One that was in the list already moves to the front.
    final last = q.songs.last;
    q.follow([
      ...q.ordered
    ], queued: [
      last.videoId
    ], waiting: {
      for (final x in [s(50), s(51), last]) x.videoId
    });
    expect(q.songs.sublist(1, 4), [s(50), s(51), last]);
  });

  test('one song, and a song that is not in the list', () {
    final one = MixedQueue([s(1)], s(1));
    one.go(1);
    one.back();
    expect(one.songs, [s(1)]);
    expect(ids(MixedQueue(list(3), s(9)).songs), hasLength(4));
  });

  test('5,000 songs are no work', () {
    final all = list(5000);
    final w = Stopwatch()..start();
    final q = MixedQueue(all, s(2500));
    for (var i = 0; i < 100; i++) {
      q.go(1);
    }
    q.follow(all.skip(10).toList());
    expect(w.elapsedMilliseconds, lessThan(400));
  });
}
