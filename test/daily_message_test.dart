import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/services/daily_message.dart';
import 'package:noor/services/listening_log.dart';
import 'package:noor/services/ytmusic_service.dart';

/// The message of the day: each kind, ties, too little to go on, the same day
/// twice, the day after.

Song song(String title, [String by = 'Someone']) => Song(
    videoId: title.replaceAll(' ', '').padRight(11, 'x'),
    title: title,
    artist: by,
    thumbnailUrl: '');
List<Song> many(String name, int n, [String by = 'Someone']) =>
    [for (var i = 1; i <= n; i++) song('$name $i', by)];

final now = DateTime(2026, 6, 15, 12);
Listen ago(Song s, {int days = 0, int minutes = 0, int? hour}) {
  final t = now.subtract(Duration(days: days, minutes: minutes));
  return Listen(s, hour == null ? t : DateTime(t.year, t.month, t.day, hour));
}

ArtistPage page(String name, List<Song> top,
        {List<AlbumRef> albums = const [],
        List<AlbumRef> singles = const []}) =>
    ArtistPage(
        id: 'UC$name',
        name: name,
        topSongs: top,
        albums: albums,
        singles: singles);
AlbumRef album(String id, String year) =>
    AlbumRef(id: id, title: id, year: year);

DailyPicker picker(List<Listen> listens,
        {DateTime? at,
        List<Playlist> playlists = const [],
        List<String> kept = const [],
        DailyMessage? before}) =>
    DailyPicker(
        now: at ?? now,
        listens: listens,
        playlists: playlists,
        savedSingers: [for (final n in kept) ArtistRef(id: 'UC$n', name: n)],
        before: before);

List<String> titles(DailyMessage? m) => [for (final s in m!.songs) s.title];

void main() {
  group('0: your taste', () {
    final played = [
      for (var i = 0; i < 6; i++) ago(song('A 1', 'Anu'), days: 1, minutes: i),
      for (var i = 0; i < 4; i++) ago(song('B 1', 'Bela'), days: 2, minutes: i),
    ];

    test('top songs of the singers played most, none of the last 30 listens',
        () {
      final p = picker(played);
      expect(p.singersFor(0), ['Anu', 'Bela']);
      final m = p.build(0, pages: {
        'anu': page('Anu', many('A', 5, 'Anu')),
        'bela': page('Bela', many('B', 5, 'Bela')),
      });
      expect(m!.message, 'Songs that match **your taste**');
      expect(m.why, 'From your last two weeks of listening');
      expect(titles(m), ['A 2', 'B 2', 'A 3', 'B 3', 'A 4', 'B 4', 'A 5']);
    });

    test('the big one is a song they have not played', () {
      final m = picker([
        ago(song('A 2', 'Anu'), days: 20),
        for (var i = 0; i < 30; i++)
          ago(song('A 1', 'Anu'), days: 1, minutes: i),
      ]).build(0, pages: {'anu': page('Anu', many('A', 9, 'Anu'))});
      expect(titles(m).first, 'A 3');
      expect(titles(m), contains('A 2'));
    });

    test('not with fewer than ten listens in two weeks', () {
      expect(picker(played.sublist(1)).singersFor(0), isEmpty);
      expect(
          picker([
            for (var i = 0; i < 20; i++) ago(song('A 1', 'Anu'), days: 15)
          ]).singersFor(0),
          isEmpty);
    });
  });

  group('1: new arrivals', () {
    List<Listen> days(String who, int n) =>
        [for (var i = 0; i < n; i++) ago(song('$who x', who), days: i + 1)];

    test('of singers played or kept, newest first, a few of each', () {
      final p = picker([...days('Anu', 5), ...days('Bela', 3), ...days('C', 2)],
          kept: ['Dev', 'anu']);
      expect(p.singersFor(1), ['anu', 'Bela', 'Dev']);
      final pages = [
        page('anu', const [],
            singles: [album('single', '2026')], albums: [album('old', '2025')]),
        page('Bela', const [], albums: [album('long', '2026')]),
      ];
      expect([for (final a in p.releasesFor(pages)) a.id], ['single', 'long']);
      final m = p.build(1, pages: {
        'anu': pages[0],
        'bela': pages[1],
      }, tracks: {
        'single': many('S', 1),
        'long': many('L', 8),
      });
      expect(m!.message, '**New arrivals** from singers you play');
      expect(m.why, 'You play anu and Bela most days');
      expect(titles(m), ['S 1', 'L 1', 'L 2', 'L 3', 'L 4', 'L 5', 'L 6']);
    });

    test('in January to March last year is new too', () {
      final pages = [
        page('A', const [],
            albums: [album('a', '2025'), album('b', '2026'), album('c', '')])
      ];
      List<String> on(DateTime t) =>
          [for (final a in picker(const [], at: t).releasesFor(pages)) a.id];
      expect(on(DateTime(2026, 3, 31)), ['b', 'a']);
      expect(on(DateTime(2026, 4)), ['b']);
    });
  });

  group('2: because you played it a lot', () {
    final loved = song('Satranga - Animal | 4K', 'Arijit Singh');
    final around = many('N', 4);
    List<Listen> week(int times) => [
          for (var i = 0; i < times; i++) ago(loved, days: 1, minutes: i * 200),
          for (final (i, s) in around.indexed) ago(s, days: 1, minutes: 10 + i),
          ago(song('Another day'), days: 5),
        ];

    test('what was played around it, then its singer, never itself', () {
      final p = picker(week(9));
      expect(p.singersFor(2), ['Arijit Singh']);
      final m = p.build(2, pages: {
        'arijit singh': page(
            'Arijit Singh', [song('Satranga', 'Arijit Singh'), ...many('T', 5)])
      });
      expect(m!.message, 'Because you played **Satranga** a lot');
      expect(m.why, '9 times this week');
      expect(titles(m).take(4).toSet(), {'N 1', 'N 2', 'N 3', 'N 4'});
      expect(titles(m).skip(4), ['T 1', 'T 2', 'T 3']);
    });

    test('not with three listens, and not from last week', () {
      expect(picker(week(3)).build(2), isNull);
      expect(picker([for (var i = 0; i < 9; i++) ago(loved, days: 8)]).build(2),
          isNull);
    });

    test('a very long name leaves room for the sentence', () {
      final long = song('Aaaaaaaaaa Bbbbbbbbbb Cccccccccc Dddddddd *x*');
      final m = picker([
        for (var i = 0; i < 4; i++) ago(long, minutes: i),
        for (final s in many('N', 7)) ago(s),
      ]).build(2);
      expect(m!.message,
          'Because you played **Aaaaaaaaaa Bbbbbbbbbb Ccccc…** a lot');
    });
  });

  group('3: not heard in a while', () {
    test('two listens a month ago and none since, most played first', () {
      final old = many('O', 8);
      final m = picker([
        for (final s in old)
          for (var i = 0; i < 2; i++) ago(s, days: 30),
        ago(old[4], days: 31),
        ago(old[0], days: 3), // heard again
        ago(song('Once'), days: 30),
        for (var i = 0; i < 5; i++) ago(song('Ages ago'), days: 70),
      ]).build(3);
      expect(m!.message, 'You have **not heard** these in a while');
      expect(m.why, 'You played them a lot last month');
      expect(titles(m).first, 'O 5');
      expect(
          titles(m).toSet(), {'O 2', 'O 3', 'O 4', 'O 5', 'O 6', 'O 7', 'O 8'});
    });

    test('not with six', () {
      expect(
          picker([
            for (final s in many('O', 6))
              for (var i = 0; i < 2; i++) ago(s, days: 30)
          ]).build(3),
          isNull);
    });
  });

  group('4: more of a singer', () {
    test('their songs, least played first', () {
      final p = picker([
        for (var i = 0; i < 5; i++)
          ago(song('T 1', 'T-Series, Arijit Singh - Topic'), days: i),
        ago(song('T 2', 'Arijit Singh'), days: 20),
      ]);
      expect(p.singersFor(4), ['Arijit Singh']);
      final m = p.build(4, pages: {
        'arijit singh': page('Arijit Singh', many('T', 8, 'Arijit Singh'))
      });
      expect(m!.message, 'More of **Arijit Singh** for you');
      expect(m.why, 'Your most played singer this month');
      expect(titles(m), ['T 3', 'T 4', 'T 5', 'T 6', 'T 7', 'T 8', 'T 2']);
    });

    test('a kept singer wins over the first name; five listens are too few',
        () {
      final both = song('X', 'Pritam, Arijit Singh');
      expect(picker([], kept: ['Arijit Singh']).singerOf(both), 'Arijit Singh');
      expect(picker([]).singerOf(both), 'Pritam');
      expect(picker([]).singerOf(song('X', 'T-Series')), isNull);
      expect(picker([for (var i = 0; i < 5; i++) ago(both)]).singersFor(4),
          isEmpty);
    });
  });

  group('5: late at night', () {
    test('songs played from 22:00 to 04:00, most played first', () {
      final night = many('N', 7);
      final m = picker([
        for (final (i, s) in night.indexed)
          ago(s, days: 3, hour: i.isEven ? 22 : 3),
        ago(night[3], days: 4, hour: 23),
        ago(song('Morning'), days: 2, hour: 4),
        ago(song('Evening'), days: 2, hour: 21),
      ]).build(5);
      expect(m!.message, 'What you play **late at night**');
      expect(m.why, 'From songs you played after 10 pm');
      expect(titles(m).first, 'N 4');
      expect(titles(m).toSet(), {for (final s in night) s.title});
    });

    test('not with six songs', () {
      expect(
          picker([for (final s in many('N', 6)) ago(s, days: 1, hour: 23)])
              .build(5),
          isNull);
    });
  });

  group('6: a playlist', () {
    final trip = Playlist(id: 'p', name: 'Road Trip', songs: many('R', 9));

    test('its songs, least recently played first, with the real numbers', () {
      final m = picker([
        for (final (i, s) in trip.songs.take(8).indexed)
          ago(s, days: 1, minutes: i),
        for (final s in many('Z', 4)) ago(s, days: 2),
      ], playlists: [
        trip
      ]).build(6);
      expect(m!.message, '**Road Trip** is what you play lately');
      expect(m.why, '8 of your last 12 songs are in it');
      expect(titles(m), ['R 9', 'R 8', 'R 7', 'R 6', 'R 5', 'R 4', 'R 3']);
    });

    test('not with seven of the last thirty', () {
      expect(
          picker([for (final s in trip.songs.take(7)) ago(s)],
              playlists: [trip]).build(6),
          isNull);
    });
  });

  group('which one', () {
    // 5 and 6 both hold.
    final both = Playlist(id: 'p', name: 'Mix', songs: many('R', 16));
    final listens = [
      for (final s in both.songs.take(12)) ago(s, days: 1, hour: 23)
    ];
    DailyPicker on(DateTime day, [DailyMessage? before]) =>
        picker(listens, at: day, playlists: [both], before: before);

    test('starts with the number of the day', () {
      expect(on(DateTime(2026, 1, 1)).order.first, 1);
      expect(on(DateTime(2026, 1, 7)).order, [0, 1, 2, 3, 4, 5, 6]);
      expect(on(DateTime(2026, 6, 16)).order.first,
          (31 + 28 + 31 + 30 + 31 + 16) % 7);
    });

    test('the same day twice gives the same', () {
      final a = on(now).pick()!,
          b = on(now.add(const Duration(hours: 9))).pick()!;
      expect(b.toMap(), a.toMap());
    });

    test('the day after another kind, with other songs', () {
      final a = on(now).pick()!;
      final b = on(now.add(const Duration(days: 1)), a).pick()!;
      expect(b.kind, isNot(a.kind));
      expect(b.songs.toSet().intersection(a.songs.toSet()).length,
          lessThan(kDailySongs));
    });

    test('the same kind again when it is the only one', () {
      final only =
          picker([for (final s in many('N', 8)) ago(s, days: 1, hour: 23)]);
      final a = only.pick()!;
      final b = picker(only.listens, before: a).pick()!;
      expect((a.kind, b.kind), (5, 5));
      // The one that was not shown yet comes first.
      expect(a.songs, isNot(contains(b.songs.first)));
    });

    test('nothing to go on: no message', () {
      expect(picker(const []).pick(), isNull);
      expect(picker([ago(song('One'))]).pick(), isNull);
    });

    test('two uploads of one song are one song', () {
      final six = [for (final s in many('N', 6)) ago(s, days: 1, hour: 23)];
      const other = Song(
          videoId: 'other_upload',
          title: 'N 1 (Lyric Video)',
          artist: 'Someone',
          thumbnailUrl: '');
      expect(picker([...six, ago(other, days: 1, hour: 23)]).build(5), isNull);
    });
  });

  test('liked songs: the longest not heard first', () {
    final l = many('L', 4);
    final p = picker([ago(l[0], days: 1), ago(l[1], days: 9)]);
    expect([for (final s in p.longestNotHeard(l)) s.title],
        ['L 3', 'L 4', 'L 2', 'L 1']);
  });

  test('saved and read back; broken data is no message', () {
    final m = DailyMessage(
        kind: 3, message: '**a** b', why: 'c', songs: many('S', 7));
    expect(DailyMessage.fromMap(m.toMap())!.toMap(), m.toMap());
    for (final bad in [
      null,
      4,
      <String, Object>{},
      {...m.toMap(), 'kind': 'x'},
      {
        ...m.toMap(),
        'songs': [1, 'x']
      },
    ]) {
      expect(DailyMessage.fromMap(bad), isNull);
    }
  });
}
