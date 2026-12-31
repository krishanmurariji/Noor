import 'dart:math' as math;

import '../models/song.dart';
import '../providers/library_provider.dart' show Playlist;
import 'daily_message.dart' show DailyPicker;
import 'listening_log.dart';
import 'ytmusic_service.dart' show ArtistRef;

/// The playlist a song would fit better in. [moves]: it is in another one now,
/// else it is in none.
class PlaylistHint {
  const PlaylistHint(this.playlist, {required this.moves});
  final Playlist playlist;
  final bool moves;
}

/// What Noor suggests, worked out from the library and the listening log. It
/// asks nobody: what the music server answered is handed in.
abstract final class Suggestions {
  static final _names = Expando<List<String>>();

  /// Who sings it, in small letters, without the labels that upload songs.
  static List<String> singersOf(Song s) =>
      _names[s] ??= [for (final n in DailyPicker.namesOn(s)) n.toLowerCase()];

  /// The song as one name for all its uploads.
  static String keyOf(Song s) => s.songKey.isEmpty ? s.videoId : s.songKey;

  /// Suggested songs stand behind this many of the list's own.
  static const place = 2;

  /// The list as it stands on the screen.
  static List<Song> among(List<Song> own, List<Song> similar) =>
      [...own.take(place), ...similar, ...own.skip(place)];

  // ── Similar songs ─────────────────────────────────────────────────────────

  /// How many songs of a list are asked about in a day. Two let one odd song
  /// decide; with six, what does not fit the list falls behind.
  static const seedsADay = 6;

  /// The songs of a list to ask for similar ones: of the eighteen played most,
  /// lately more than long ago, the next six every day. Songs of the phone
  /// itself are known to nobody else.
  static List<Song> seeds(
      List<Song> songs, List<Listen> listens, DateTime now) {
    final played = <String, double>{};
    for (final l in listens) {
      final days = math.max(0, now.difference(l.at).inDays);
      final worth = 1 / (1 + days / 14);
      played.update(keyOf(l.song), (n) => n + worth, ifAbsent: () => worth);
    }
    final seen = <String>{};
    var known = [
      for (final s in songs)
        if (!s.isLocal && s.isPlayable && seen.add(keyOf(s))) s
    ];
    // What is like a one hour jukebox is another jukebox.
    final real = [
      for (final s in known)
        if (!_odd.any((k) => k.hasMatch(s.title))) s
    ];
    if (real.isNotEmpty) known = real;
    final at = {for (final (i, s) in known.indexed) s: i};
    known.sort((a, b) {
      final by = (played[keyOf(b)] ?? 0).compareTo(played[keyOf(a)] ?? 0);
      return by != 0 ? by : at[a]!.compareTo(at[b]!);
    });
    final top = known.take(18).toList();
    if (top.length <= seedsADay) return top;
    final day =
        DateTime.utc(now.year, now.month, now.day).millisecondsSinceEpoch ~/
            Duration.millisecondsPerDay;
    return [
      for (var i = 0; i < seedsADay; i++)
        top[(day * seedsADay + i) % top.length]
    ];
  }

  /// Uploads that are not simply the song. They are suggested only in a list
  /// that has some of the same kind.
  static final _odd = [
    for (final words in const [
      r'juke\s?box|non\s?-?stop|full album|back to back|mash\s?-?up|medley|\btop \d+',
      r'karaoke|instrumental|ringtone|\bbgm\b|\b(piano|flute|guitar) (version|cover)',
      r'slowed|reverb|\b8d\b|sped up|nightcore|bass boosted|\blo-?fi\b',
      r'\bcover\b|\bremix\b|\bdj\b',
      r'trailer|teaser|dialogue|\bskit\b|voice ?over|interview|making of|whatsapp|behind the scenes',
    ])
      RegExp(words, caseSensitive: false)
  ];

  /// The title alone, for a song that somebody else uploaded too. Very short
  /// ones say nothing.
  static String? _titleOf(Song s) {
    final title = s.songKey.split('|').first;
    return title.length > 3 ? title : null;
  }

  /// The best of [answers], the server's lists for the seeds, for the list
  /// [own]:
  ///
  /// * a song counts more the more answers it is in and the further up;
  /// * an answer counts more when it has other songs of [own] in it too;
  /// * artists that [own] has many songs of come first, but none of them takes
  ///   all the places, and every third song is by somebody new;
  /// * nothing out of [own] or [known] (the library, what was heard), and no
  ///   other upload of it;
  /// * what was shown [before] (by [keyOf]) only at the end, and artists of
  ///   songs that were [refused] (by [keyOf]) further back.
  ///
  /// Measured on 48 playlists people made, with half of their songs hidden:
  /// of the first three, 22 to 27 in 100 are hidden ones; with two seeds in the
  /// server's order it was 11.
  static List<Song> similar(List<List<Song>> answers,
      {Iterable<Song> own = const [],
      Iterable<Song> known = const [],
      Set<String> before = const {},
      Iterable<String> refused = const [],
      int most = 12}) {
    final have = <String>{}, titles = <String>{}, mine = <String>{};
    for (final s in own) {
      mine.addAll([s.videoId, keyOf(s)]);
    }
    for (final s in own.followedBy(known)) {
      have.addAll([s.videoId, keyOf(s)]);
      if (_titleOf(s) case final title?) titles.add(title);
    }
    final count = math.max(1, own.length);
    final sings = <String, int>{};
    for (final s in own) {
      for (final n in singersOf(s).toSet()) {
        sings.update(n, (c) => c + 1, ifAbsent: () => 1);
      }
    }
    final odd = [
      for (final k in _odd)
        if (own.where((s) => k.hasMatch(s.title)).length < count * .1) k
    ];
    // The lead artist stands behind the title in a song's name.
    final no = <String, int>{};
    for (final key in refused) {
      final i = key.indexOf('|');
      if (i > 0) {
        no.update(key.substring(i + 1), (c) => c + 1, ifAbsent: () => 1);
      }
    }

    final found = <String, ({Song song, double worth})>{};
    var all = 0.0;
    for (final list in answers) {
      final shared = list
          .where((s) => mine.contains(s.videoId) || mine.contains(keyOf(s)))
          .length;
      // The song that was asked about is one of them.
      final weight = 1 + .5 * (shared - 1).clamp(0, 8);
      all += weight;
      final seen = <String>{};
      for (final (i, s) in list.indexed) {
        final key = keyOf(s);
        if (!seen.add(key) ||
            have.contains(s.videoId) ||
            have.contains(key) ||
            titles.contains(_titleOf(s)) ||
            odd.any((k) => k.hasMatch(s.title))) {
          continue;
        }
        final was = found[key];
        found[key] = (
          song: was?.song ?? s,
          worth: (was?.worth ?? 0) + weight / (1 + i / 20)
        );
      }
    }

    final left = <({Song song, double worth, bool old, bool fresh})>[];
    for (final MapEntry(:key, value: (:song, :worth)) in found.entries) {
      final share =
          singersOf(song).fold(0, (most, n) => math.max(most, sings[n] ?? 0)) /
              count;
      final lead = key.substring(key.indexOf('|') + 1);
      left.add((
        song: song,
        worth: (worth / all + math.sqrt(math.min(.3, share))) *
            math.pow(.5, no[lead] ?? 0),
        old: before.contains(key),
        fresh: share == 0,
      ));
    }

    final out = <Song>[];
    final times = <String, int>{}, taken = <String>{};
    while (out.length < most && left.isNotEmpty) {
      double now(({Song song, double worth, bool old, bool fresh}) c) {
        final again = singersOf(c.song)
            .fold(0, (most, n) => math.max(most, times[n] ?? 0));
        return c.worth * math.pow(.7, again) - (c.old ? 10 : 0);
      }

      final third = out.length % 3 == 2 && left.any((c) => c.fresh && !c.old);
      var best = -1;
      for (final (i, c) in left.indexed) {
        if (third && !c.fresh) continue;
        if (best < 0 || now(c) > now(left[best])) best = i;
      }
      final song = left.removeAt(best).song;
      final title = _titleOf(song);
      // The same song by two uploaders stands there once.
      if (title != null && !taken.add(title)) continue;
      out.add(song);
      for (final n in singersOf(song)) {
        times.update(n, (c) => c + 1, ifAbsent: () => 1);
      }
    }
    return out;
  }

  // ── Similar artists ───────────────────────────────────────────────────────

  /// Out of the lists of similar artists on the pages of the kept ones: who is
  /// on most of them first.
  static List<ArtistRef> artists(List<List<ArtistRef>> lists, {int most = 15}) {
    final worth = <String, double>{};
    final who = <String, ArtistRef>{};
    for (final list in lists) {
      for (final (i, a) in list.indexed) {
        worth.update(a.id, (w) => w + 2 - i / 100, ifAbsent: () => 1 - i / 100);
        who.putIfAbsent(a.id, () => a);
      }
    }
    final ids = who.keys.toList();
    final at = {for (final (i, id) in ids.indexed) id: i};
    ids.sort((a, b) {
      final by = worth[b]!.compareTo(worth[a]!);
      return by != 0 ? by : at[a]!.compareTo(at[b]!);
    });
    return [for (final id in ids.take(most)) who[id]!];
  }

  // ── The right playlist ────────────────────────────────────────────────────

  /// What a song and a playlist are kept as when the listener said no.
  static String refusal(Song s, String playlistId) =>
      'playlist/$playlistId/${keyOf(s)}';

  /// The songs that would fit better in another playlist, by video id: the
  /// ones in a playlist, and the [liked] ones that are in none.
  ///
  /// It rather says nothing than something wrong. A playlist fits when many of
  /// its songs are by the same artists, or when the song is nearly always
  /// played together with songs of it, and no other playlist comes near.
  static Map<String, PlaylistHint> misplaced({
    required List<Playlist> playlists,
    required List<Song> liked,
    required List<Listen> listens,
    Set<String> refused = const {},
  }) {
    if (playlists.every((p) => p.songs.isEmpty)) return const {};
    final home = <String, int>{};
    // How many songs of each playlist an artist sings.
    final sings = [for (final _ in playlists) <String, int>{}];
    for (final (i, p) in playlists.indexed) {
      for (final s in p.songs) {
        home[keyOf(s)] = i;
        for (final n in singersOf(s)) {
          sings[i].update(n, (c) => c + 1, ifAbsent: () => 1);
        }
      }
    }
    final company = _company(listens, home);

    PlaylistHint? of(Song s) {
      final key = keyOf(s);
      final now = home[key];
      final names = singersOf(s);
      // How many of the other songs in it are by one of its artists.
      final count = [
        for (final (i, by) in sings.indexed)
          names.fold(0, (most, n) {
            final c = (by[n] ?? 0) - (i == now ? 1 : 0);
            return c > most ? c : most;
          })
      ];
      double share(int i) {
        final others = playlists[i].songs.length - (i == now ? 1 : 0);
        return others < 1 ? 0 : count[i] / others;
      }

      final together = company[key];
      final all = together?.values.fold(0, (a, b) => a + b.length) ?? 0;
      int? best;
      for (var i = 0; i < playlists.length; i++) {
        if (i == now || refused.contains(refusal(s, playlists[i].id))) continue;
        final byArtist = count[i] >= 3 &&
            share(i) >= .4 &&
            [
              for (var j = 0; j < playlists.length; j++)
                if (j != i) share(j)
            ].every((other) => other * 2.5 <= share(i));
        final mates = together?[i]?.length ?? 0;
        final byCompany = mates >= 5 && mates >= all * .75;
        if (!byArtist && !byCompany) continue;
        // Two reasons for two playlists: nobody knows.
        if (best != null) return null;
        best = i;
      }
      return best == null
          ? null
          : PlaylistHint(playlists[best], moves: now != null);
    }

    final out = <String, PlaylistHint>{};
    for (final p in playlists) {
      for (final s in p.songs) {
        if (of(s) case final hint?) out[s.videoId] = hint;
      }
    }
    for (final s in liked) {
      if (of(s) case final hint?) out[s.videoId] = hint;
    }
    return out;
  }

  /// For each song the songs heard within half an hour of it, by the playlist
  /// they are in.
  static Map<String, Map<int, Set<String>>> _company(
      List<Listen> listens, Map<String, int> home) {
    const near = Duration(minutes: 30);
    final out = <String, Map<int, Set<String>>>{};
    void met(String a, String b) {
      if (home[b] case final i?) ((out[a] ??= {})[i] ??= {}).add(b);
    }

    for (var i = 0; i < listens.length; i++) {
      final a = keyOf(listens[i].song);
      for (var j = i - 1;
          j >= 0 && listens[i].at.difference(listens[j].at) <= near;
          j--) {
        final b = keyOf(listens[j].song);
        if (a == b) continue;
        met(a, b);
        met(b, a);
      }
    }
    return out;
  }
}
