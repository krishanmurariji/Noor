import 'package:flutter/widgets.dart' show StringCharacters;

import '../models/song.dart';
import '../providers/library_provider.dart' show Playlist, dedupeSongs;
import '../providers/singer_provider.dart' show splitNames;
import 'listening_log.dart';
import 'ytmusic_service.dart';

/// What Home says today, and the seven songs that go with it.
class DailyMessage {
  const DailyMessage({
    required this.kind,
    required this.message,
    required this.why,
    required this.songs,
  });

  /// 0 to 6: [DailyPicker.build]. Without any of them [liked], [picked] or
  /// [started].
  final int kind;

  /// The liked songs, the longest not heard first.
  static const liked = 7;

  /// Songs of the singers that are kept, nothing played yet.
  static const picked = 8;

  /// A few songs played, too few to say anything about them.
  static const started = 9;

  /// With the bold words between two stars: "Songs that match **your taste**".
  final String message;
  final String why;
  final List<Song> songs;

  Map<String, dynamic> toMap() => {
        'kind': kind,
        'message': message,
        'why': why,
        'songs': [for (final s in songs) s.toMap()],
      };

  /// Null for anything that is not a message (saved data can be broken).
  static DailyMessage? fromMap(Object? m) {
    if (m is! Map) return null;
    final kind = m['kind'], message = m['message'], why = m['why'];
    final list = m['songs'];
    if (kind is! int || message is! String || why is! String || list is! List) {
      return null;
    }
    final songs = [
      for (final s in list)
        if (s is Map)
          if (Song.fromMap(s) case final song when song.videoId.isNotEmpty) song
    ];
    if (songs.isEmpty || message.isEmpty) return null;
    return DailyMessage(kind: kind, message: message, why: why, songs: songs);
  }
}

/// How many songs Home shows.
const kDailySongs = 7;

/// Works out the message of the day from what was listened to. It asks nobody:
/// what singers' pages returned is handed to [build], and [singersFor] and
/// [releasesFor] say which pages would help.
class DailyPicker {
  DailyPicker({
    required this.now,
    required List<Listen> listens,
    this.playlists = const [],
    this.savedSingers = const [],
    this.before,
  }) : listens = [...listens]..sort((a, b) => a.at.compareTo(b.at));

  final DateTime now;

  /// Oldest first.
  final List<Listen> listens;
  final List<Playlist> playlists;
  final List<ArtistRef> savedSingers;

  /// The message of the day before.
  final DailyMessage? before;

  /// The kinds in the order they are tried: another one starts every day, and
  /// yesterday's comes last.
  List<int> get order {
    final day = DateTime.utc(now.year, now.month, now.day)
            .difference(DateTime.utc(now.year))
            .inDays +
        1;
    final all = [for (var i = 0; i < 7; i++) (day + i) % 7];
    final last = before?.kind;
    return all.remove(last) ? [...all, last!] : all;
  }

  // ── Counting ──────────────────────────────────────────────────────────────

  /// Different uploads of one song are one song. The same upload is one song
  /// too when its singers are written differently in two places.
  String _id(Song s) => _known[s.videoId] ?? _keyOf(s);

  static String _keyOf(Song s) => s.songKey.isEmpty ? s.videoId : s.songKey;

  late final Map<String, String> _known = {
    for (final l in listens) l.song.videoId: _keyOf(l.song)
  };

  Iterable<Listen> _since(int days) {
    final from = now.subtract(Duration(days: days));
    return listens.where((l) => l.at.isAfter(from));
  }

  List<Listen> get _last30 =>
      listens.length > 30 ? listens.sublist(listens.length - 30) : listens;

  /// The songs of [some], the most listened to first; at a tie the one heard
  /// last.
  List<(Song, int)> _bySong(Iterable<Listen> some) {
    final count = <String, int>{};
    final song = <String, Song>{};
    final last = <String, int>{};
    for (final (i, l) in some.indexed) {
      final id = _id(l.song);
      count[id] = (count[id] ?? 0) + 1;
      song[id] = l.song;
      last[id] = i;
    }
    final ids = [...count.keys]..sort((a, b) {
        final by = count[b]!.compareTo(count[a]!);
        return by != 0 ? by : last[b]!.compareTo(last[a]!);
      });
    return [for (final id in ids) (song[id]!, count[id]!)];
  }

  /// The channels that upload other people's songs: nobody's favourite singer.
  static final _label = RegExp(
      r'^(t-?series|zee music|sony music|saregama|tips\b|yrf|speed records|'
      r'shemaroo|eros now|aditya music|lahari music|venus|desi music factory|'
      r'white hill|geet mp3|universal music|warner)|'
      r'\b(records|music company|music india|entertainment|official channel)$',
      caseSensitive: false);

  /// The singer to show under a song: the first of its names.
  static String firstSinger(Song s) => namesOn(s).firstOrNull ?? s.artist;

  /// The names on a song, without "- Topic" and "VEVO".
  static List<String> namesOn(Song s) => [
        for (final n in splitNames([
          s.artist.replaceAll(
              RegExp(r'\s*-\s*topic$|\s*vevo$', caseSensitive: false), '')
        ]))
          if (!_label.hasMatch(n)) n
      ];

  /// The singer a song counts for: the first one that is kept in Singers, else
  /// the first. Null when it only names a label.
  String? singerOf(Song s) {
    final names = namesOn(s);
    for (final n in names) {
      for (final kept in savedSingers) {
        if (kept.name.toLowerCase() == n.toLowerCase()) return kept.name;
      }
    }
    return names.firstOrNull;
  }

  /// The singers of [some], the most listened to first.
  List<(String, int)> _bySinger(Iterable<Listen> some) {
    final count = <String, int>{};
    final name = <String, String>{};
    for (final l in some) {
      final n = singerOf(l.song);
      if (n == null) continue;
      final id = n.toLowerCase();
      count[id] = (count[id] ?? 0) + 1;
      name.putIfAbsent(id, () => n);
    }
    // A stable order: at a tie the one heard first.
    final ids = [...count.keys];
    final at = {for (final (i, id) in ids.indexed) id: i};
    ids.sort((a, b) {
      final by = count[b]!.compareTo(count[a]!);
      return by != 0 ? by : at[a]!.compareTo(at[b]!);
    });
    return [for (final id in ids) (name[id]!, count[id]!)];
  }

  /// The song listened to most this week, if that is a lot.
  late final (Song, int)? _loved = () {
    final top = _bySong(_since(7)).firstOrNull;
    return top != null && top.$2 >= 4 ? top : null;
  }();

  /// The singer listened to most this month, if that is a lot.
  late final String? _favourite = () {
    final top = _bySinger(_since(30)).firstOrNull;
    return top != null && top.$2 >= 6 ? top.$1 : null;
  }();

  // ── What would help ───────────────────────────────────────────────────────

  /// The singers whose pages message [kind] is made of, the first the most
  /// important. Empty: it does not need any, or does not hold.
  List<String> singersFor(int kind) {
    switch (kind) {
      case 0:
        final lately = _since(14).toList();
        if (lately.length < 10) return const [];
        return [for (final (n, _) in _bySinger(lately).take(4)) n];
      case 1:
        final played = [
          for (final (n, times) in _bySinger(_since(30)))
            if (times >= 3) n
        ];
        final seen = {for (final n in played) n.toLowerCase()};
        return [
          ...played,
          for (final s in savedSingers)
            if (seen.add(s.name.toLowerCase())) s.name
        ];
      case 2:
        return _loved == null ? const [] : namesOn(_loved!.$1);
      case 4:
        return [if (_favourite != null) _favourite!];
      default:
        return const [];
    }
  }

  /// The singles and albums of this year on [pages] (in the first three months
  /// of last year too), newest first, one singer after the other.
  List<AlbumRef> releasesFor(Iterable<ArtistPage> pages) {
    int? year(AlbumRef a) => int.tryParse(a.year);
    bool fresh(AlbumRef a) =>
        year(a) == now.year || (now.month <= 3 && year(a) == now.year - 1);
    final out = _inTurn([
      for (final p in pages)
        [
          ...p.singles.where(fresh),
          ...p.albums.where(fresh),
        ]
    ]);
    final at = {for (final (i, a) in out.indexed) a: i};
    return at.keys.toList()
      ..sort((a, b) {
        final by = year(b)!.compareTo(year(a)!);
        return by != 0 ? by : at[a]!.compareTo(at[b]!);
      });
  }

  /// The first of each list, then the second of each…
  static List<T> _inTurn<T>(List<List<T>> lists) => [
        for (var i = 0; lists.any((l) => i < l.length); i++)
          for (final l in lists)
            if (i < l.length) l[i]
      ];

  // ── The messages ──────────────────────────────────────────────────────────

  /// Seven different songs of [songs] in their order, or null when there are
  /// not that many. The ones of the day before only when it needs them.
  List<Song>? _seven(Iterable<Song> songs) {
    final all = dedupeSongs([...songs]);
    if (all.length < kDailySongs) return null;
    final shown = {for (final s in before?.songs ?? const <Song>[]) _id(s)};
    final old = [
      for (final s in all)
        if (shown.contains(_id(s))) s
    ];
    final fresh = [
      for (final s in all)
        if (!shown.contains(_id(s))) s
    ];
    return [...fresh, ...old].take(kDailySongs).toList();
  }

  DailyMessage? _message(
      int kind, String message, String why, Iterable<Song> songs) {
    final seven = _seven(songs);
    return seven == null
        ? null
        : DailyMessage(kind: kind, message: message, why: why, songs: seven);
  }

  /// A name between the stars of a message must not have stars itself, and a
  /// very long one leaves room for the rest of the sentence.
  static String _bold(String name) {
    final clean = name.replaceAll('*', '').trim();
    final letters = clean.characters;
    return letters.length <= 28
        ? '**$clean**'
        : '**${letters.take(27).toString().trim()}…**';
  }

  /// Message [kind], or null when it does not hold today. [pages] are singers'
  /// pages by their name in small letters, [tracks] the songs of albums by the
  /// album's id.
  DailyMessage? build(
    int kind, {
    Map<String, ArtistPage> pages = const {},
    Map<String, List<Song>> tracks = const {},
  }) {
    List<ArtistPage> pagesOf(List<String> names) => [
          for (final n in names)
            if (pages[n.toLowerCase()] case final page?) page
        ];
    final counts = {for (final (s, n) in _bySong(listens)) _id(s): n};

    switch (kind) {
      case 0:
        final heard = {for (final l in _last30) _id(l.song)};
        final songs = [
          for (final s
              in _inTurn([for (final p in pagesOf(singersFor(0))) p.topSongs]))
            if (!heard.contains(_id(s))) s
        ];
        final seven = _seven(songs);
        if (seven == null) return null;
        // The big one in the middle is a song they do not know yet.
        final first = seven.indexWhere((s) => !counts.containsKey(_id(s)));
        if (first > 0) seven.insert(0, seven.removeAt(first));
        return DailyMessage(
            kind: 0,
            message: 'Songs that match **your taste**',
            why: 'From your last two weeks of listening',
            songs: seven);

      case 1:
        final names = singersFor(1);
        final lists = [
          for (final a in releasesFor(pagesOf(names)))
            if (tracks[a.id] case final t?) t
        ];
        // A few of every album first, so one long album is not all of it.
        const few = 3;
        final played = [
          for (final (n, times) in _bySinger(_since(30)))
            if (times >= 3) n
        ];
        return _message(
            1,
            '**New arrivals** from artists you play',
            switch (played.length) {
              0 => 'From the artists you keep',
              1 => 'You play ${played[0]} most days',
              _ => 'You play ${played[0]} and ${played[1]} most days',
            },
            [
              for (final l in lists) ...l.take(few),
              for (final l in lists) ...l.skip(few),
            ]);

      case 2:
        final loved = _loved;
        if (loved == null) return null;
        final (song, times) = loved;
        final id = _id(song);
        final when = [
          for (final l in listens)
            if (_id(l.song) == id) l.at
        ];
        final around = listens.where((l) =>
            _id(l.song) != id &&
            when.any((t) => l.at.difference(t).inMinutes.abs() <= 60));
        return _message(
            2,
            'Because you played ${_bold(shortTitle(song))} a lot',
            '$times times this week', [
          for (final (s, _) in _bySong(around)) s,
          for (final s
              in _inTurn([for (final p in pagesOf(singersFor(2))) p.topSongs]))
            if (_id(s) != id) s,
        ]);

      case 3:
        final since = {for (final l in _since(15)) _id(l.song)};
        final from = now.subtract(const Duration(days: 60));
        final then = listens
            .where((l) => l.at.isAfter(from) && !since.contains(_id(l.song)));
        return _message(3, 'You have **not heard** these in a while',
            'You played them a lot last month', [
          for (final (s, n) in _bySong(then))
            if (n >= 2) s
        ]);

      case 4:
        final name = _favourite;
        if (name == null) return null;
        final songs = [
          for (final p in pagesOf([name])) ...p.topSongs
        ];
        final at = {for (final (i, s) in songs.indexed) s: i};
        final sorted = at.keys.toList()
          ..sort((a, b) {
            final by = (counts[_id(a)] ?? 0).compareTo(counts[_id(b)] ?? 0);
            return by != 0 ? by : at[a]!.compareTo(at[b]!);
          });
        return _message(4, 'More of ${_bold(name)} for you',
            'Your most played artist this month', sorted);

      case 5:
        return _message(5, 'What you play **late at night**',
            'From songs you played after 10 pm', [
          for (final (s, _) in _bySong(
              listens.where((l) => l.at.hour >= 22 || l.at.hour < 4)))
            s
        ]);

      case 6:
        final last = _last30;
        Playlist? most;
        var in_ = 0;
        for (final p in playlists) {
          final ids = {for (final s in p.songs) _id(s)};
          final n = last.where((l) => ids.contains(_id(l.song))).length;
          if (n > in_) (most, in_) = (p, n);
        }
        if (most == null || in_ < 8) return null;
        final heard = {for (final (i, l) in listens.indexed) _id(l.song): i};
        final at = {for (final (i, s) in most.songs.indexed) s: i};
        final sorted = at.keys.toList()
          ..sort((a, b) {
            final by = (heard[_id(a)] ?? -1).compareTo(heard[_id(b)] ?? -1);
            return by != 0 ? by : at[a]!.compareTo(at[b]!);
          });
        return _message(6, '${_bold(most.name)} is what you play lately',
            '$in_ of your last ${last.length} songs are in it', sorted);
    }
    return null;
  }

  /// The message with what is known: the first kind that holds.
  DailyMessage? pick({
    Map<String, ArtistPage> pages = const {},
    Map<String, List<Song>> tracks = const {},
  }) {
    for (final kind in order) {
      final m = build(kind, pages: pages, tracks: tracks);
      if (m != null) return m;
    }
    return null;
  }

  /// [songs], the ones not played for the longest first (never played: at the
  /// very front).
  List<Song> longestNotHeard(List<Song> songs) {
    final heard = {for (final (i, l) in listens.indexed) _id(l.song): i};
    final all = dedupeSongs(songs);
    final at = {for (final (i, s) in all.indexed) s: i};
    return [...all]..sort((a, b) {
        final by = (heard[_id(a)] ?? -1).compareTo(heard[_id(b)] ?? -1);
        return by != 0 ? by : at[a]!.compareTo(at[b]!);
      });
  }

  /// The top songs of [pages], one of each singer in turn.
  static List<Song> topSongs(Iterable<ArtistPage> pages) =>
      dedupeSongs(_inTurn([for (final p in pages) p.topSongs]))
          .take(kDailySongs)
          .toList();
}

/// The name of a song without the decoration of its upload: "Kesariya", not
/// "Kesariya - Brahmāstra | 4K".
String shortTitle(Song s) {
  final t = s.title.split(RegExp(r'\s[-–—|｜]\s|[|｜(\[]')).first.trim();
  return t.isEmpty ? s.title : t;
}
