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

  /// The songs of a list to ask for similar ones: of the six played most the
  /// next two every day. Songs of the phone itself are known to nobody else.
  static List<Song> seeds(List<Song> songs, List<Listen> listens, int day) {
    final times = <String, int>{};
    for (final l in listens) {
      times.update(keyOf(l.song), (n) => n + 1, ifAbsent: () => 1);
    }
    final known = [
      for (final s in songs)
        if (!s.isLocal && s.isPlayable) s
    ];
    final at = {for (final (i, s) in known.indexed) s: i};
    known.sort((a, b) {
      final by = (times[keyOf(b)] ?? 0).compareTo(times[keyOf(a)] ?? 0);
      return by != 0 ? by : at[a]!.compareTo(at[b]!);
    });
    final top = known.take(6).toList();
    if (top.length <= 2) return top;
    final first = day * 2 % top.length;
    return [top[first], top[(first + 1) % top.length]];
  }

  /// The best of [answers], the server's lists for the seeds: what is in both
  /// comes first, and one artist does not take all the places. Nothing out of
  /// [known] (the library, what was just heard); what was shown [before] only
  /// at the end.
  static List<Song> similar(List<List<Song>> answers,
      {required Iterable<Song> known,
      Iterable<Song> before = const [],
      int most = 12}) {
    final have = <String>{
      for (final s in known) ...[s.videoId, keyOf(s)]
    };
    final old = {for (final s in before) keyOf(s)};
    final found = <String, ({Song song, double worth})>{};
    for (final list in answers) {
      for (final (i, s) in list.indexed) {
        final key = keyOf(s);
        if (have.contains(s.videoId) || have.contains(key)) continue;
        final was = found[key];
        // A place in a second list is worth more than any place in one.
        final worth = 1 - i / 100 + (was == null ? 0 : was.worth + 1);
        found[key] = (song: was?.song ?? s, worth: worth);
      }
    }
    final keys = found.keys.toList();
    final at = {for (final (i, k) in keys.indexed) k: i};
    double worth(String k) => found[k]!.worth - (old.contains(k) ? 10 : 0);
    keys.sort((a, b) {
      final by = worth(b).compareTo(worth(a));
      return by != 0 ? by : at[a]!.compareTo(at[b]!);
    });
    // Another artist each time, as long as there are others.
    final out = <Song>[];
    final left = [for (final k in keys) found[k]!.song];
    while (out.length < most && left.isNotEmpty) {
      final near = {for (final s in out.reversed.take(2)) ...singersOf(s)};
      final i = left
          .take(12)
          .toList()
          .indexWhere((s) => !singersOf(s).any(near.contains));
      out.add(left.removeAt(i < 0 ? 0 : i));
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
