import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/song.dart';

/// A singer as YouTube Music lists them.
class ArtistRef {
  const ArtistRef({required this.id, required this.name, this.photoUrl = ''});
  final String id; // UC…
  final String name;
  final String photoUrl;

  Map<String, dynamic> toMap() => {'id': id, 'name': name, 'photo': photoUrl};

  /// A saved singer read back; null for anything that is not one.
  static ArtistRef? fromMap(Map<dynamic, dynamic> m) {
    String s(String k) => m[k] is String ? m[k] as String : '';
    final id = s('id');
    final name = _short(s('name'));
    if (!isArtistId(id) || name.isEmpty) return null;
    return ArtistRef(id: id, name: name, photoUrl: safeImage(s('photo')));
  }

  @override
  bool operator ==(Object other) => other is ArtistRef && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

/// An album, single or EP.
class AlbumRef {
  const AlbumRef({
    required this.id,
    required this.title,
    this.kind = 'Album',
    this.year = '',
    this.coverUrl = '',
    this.artist = '',
  });
  final String id; // MPREb…
  final String title;

  /// "Album", "Single" or "EP".
  final String kind;
  final String year;
  final String coverUrl;
  final String artist;

  /// "Album · 2024" (whatever of it is known).
  String get line => [kind, if (year.isNotEmpty) year].join(' · ');

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'kind': kind,
        'year': year,
        'cover': coverUrl,
        'artist': artist,
      };

  /// Tolerant: this reads data saved on the phone.
  static AlbumRef? fromMap(Map<dynamic, dynamic> m) {
    String s(String k) => m[k] is String ? m[k] as String : '';
    final id = s('id');
    if (!isAlbumId(id)) return null;
    return AlbumRef(
      id: id,
      title: _short(s('title').isEmpty ? 'Album' : s('title')),
      kind: _short(s('kind').isEmpty ? 'Album' : s('kind')),
      year: _short(s('year')),
      coverUrl: safeImage(s('cover')),
      artist: _short(s('artist')),
    );
  }

  static bool isAlbumId(String id) =>
      RegExp(r'^MPRE[A-Za-z0-9_-]{4,60}$').hasMatch(id);

  @override
  bool operator ==(Object o) => o is AlbumRef && o.id == id;
  @override
  int get hashCode => id.hashCode;
}

class ArtistPage {
  const ArtistPage({
    required this.id,
    required this.name,
    this.photoUrl = '',
    this.bio = '',
    this.topSongs = const [],
    this.songsListId = '',
    this.albums = const [],
    this.singles = const [],
    this.similar = const [],
  });
  final String id;
  final String name;
  final String photoUrl;
  final String bio;
  final List<Song> topSongs;

  /// The singer's whole song list (VL…), loaded page by page.
  final String songsListId;
  final List<AlbumRef> albums;
  final List<AlbumRef> singles;
  final List<ArtistRef> similar;
}

class AlbumPage {
  const AlbumPage(
      {required this.album,
      this.artistId = '',
      this.tracks = const [],
      this.info = ''});
  final AlbumRef album;
  final String artistId;
  final List<Song> tracks;

  /// "10 songs · 38 minutes".
  final String info;
}

class SongsPage {
  const SongsPage(this.songs, this.next);
  final List<Song> songs;

  /// Token for the next page; null at the end.
  final String? next;
}

class YtMusicException implements Exception {
  const YtMusicException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Singers, albums and song lists from YouTube Music, asked the way its own
/// web app asks. It is not a public API: every field is read defensively and
/// a page that cannot be understood throws [YtMusicException], so the screen
/// can fall back to a normal search.
class YtMusicService {
  YtMusicService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  static const _base = 'https://music.youtube.com/youtubei/v1/';
  static const _context = {
    'client': {
      'clientName': 'WEB_REMIX',
      'clientVersion': '1.20241120.01.00',
      'hl': 'en',
    }
  };
  static const _artistsOnly = 'EgWKAQIgAWoKEAkQChAFEAMQBA==';
  static const _albumsOnly = 'EgWKAQIYAWoKEAkQChAFEAMQBA==';

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body,
      {String agent = 'Mozilla/5.0'}) async {
    final http.Response r;
    try {
      r = await _client
          .post(Uri.parse('$_base$path?prettyPrint=false'),
              headers: {
                'Content-Type': 'application/json',
                'Origin': 'https://music.youtube.com',
                'User-Agent': agent,
              },
              body: jsonEncode({'context': _context, ...body}))
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const YtMusicException('The music server took too long to answer.');
    } catch (_) {
      throw const YtMusicException('Could not reach the music server.');
    }
    if (r.statusCode != 200) {
      throw YtMusicException('The music server answered ${r.statusCode}.');
    }
    // A login wall, an error page or a cut-off answer: not JSON at all.
    final Object? d;
    try {
      d = jsonDecode(utf8.decode(r.bodyBytes));
    } on FormatException {
      throw const YtMusicException(
          'The music server sent something unexpected.');
    }
    if (d is! Map<String, dynamic>) {
      throw const YtMusicException(
          'The music server sent something unexpected.');
    }
    return d;
  }

  /// Singers matching [query], YouTube Music's order (official artist first).
  Future<List<ArtistRef>> searchArtists(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    return parseArtistSearch(
        await _post('search', {'query': q, 'params': _artistsOnly}));
  }

  /// Albums, singles and EPs matching [query], best first.
  Future<List<AlbumRef>> searchAlbums(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    return parseAlbumSearch(
        await _post('search', {'query': q, 'params': _albumsOnly}));
  }

  Future<ArtistPage> artist(String id) async {
    if (!isArtistId(id)) throw const YtMusicException('Not an artist.');
    final page = parseArtistPage(id, await _post('browse', {'browseId': id}));
    if (page == null) {
      throw const YtMusicException('Could not read this artist\'s page.');
    }
    return page;
  }

  Future<AlbumPage> album(AlbumRef ref) async {
    if (!AlbumRef.isAlbumId(ref.id)) {
      throw const YtMusicException('Not an album.');
    }
    final page =
        parseAlbumPage(ref, await _post('browse', {'browseId': ref.id}));
    if (page == null)
      throw const YtMusicException('Could not read this album.');
    return page;
  }

  /// One page of a song list ([listId] VL…), or the page after [next].
  Future<SongsPage> songs(String listId, {String? next}) async {
    if (next == null && !listId.startsWith('VL')) {
      throw const YtMusicException('Not a song list.');
    }
    final d = await _post(
        'browse', next == null ? {'browseId': listId} : {'continuation': next});
    return parseSongsPage(d);
  }

  /// Songs like the one with [videoId], best first: what would play after it.
  /// The server only packs its answer for who has "gzip" in the name too:
  /// 40 kB in place of 470.
  Future<List<Song>> similarSongs(String videoId) async =>
      parseSimilarSongs(await _post(
          'next',
          {
            'videoId': videoId,
            'playlistId': 'RDAMVM$videoId',
            'isAudioOnly': true,
          },
          agent: 'Mozilla/5.0 (gzip)'));

  void close() => _client.close();
}

// ── Parsing (pure; tested against real answers in test/fixtures/ytmusic) ──

bool isArtistId(String id) => RegExp(r'^UC[A-Za-z0-9_-]{10,40}$').hasMatch(id);

/// Images only from Google's image hosts, over https.
String safeImage(String url) {
  final u = Uri.tryParse(url);
  if (u == null || u.scheme != 'https') return '';
  final h = u.host;
  final ok = h == 'i.ytimg.com' ||
      h.endsWith('.ytimg.com') ||
      h.endsWith('.ggpht.com') ||
      h.endsWith('.googleusercontent.com');
  return ok ? url : '';
}

/// A Google image URL at [size]×[size] (they are resized by their URL).
String sizedImage(String url, int size) {
  final safe = safeImage(url);
  if (safe.isEmpty) return '';
  final u = Uri.parse(safe);
  if (!u.host.endsWith('googleusercontent.com') &&
      !u.host.endsWith('ggpht.com')) {
    return safe;
  }
  final i = safe.lastIndexOf('=');
  final base = i > safe.indexOf('/', 8) ? safe.substring(0, i) : safe;
  return '$base=w$size-h$size-p-l90-rj';
}

String _short(String v, [int max = 200]) {
  final clean = v.replaceAll(
      RegExp(
          r'[\u0000-\u001F\u007F\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]'),
      '');
  final r = clean.runes;
  return r.length <= max ? clean : String.fromCharCodes(r.take(max));
}

Object? _at(Object? o, List<Object> path) {
  var cur = o;
  for (final p in path) {
    if (p is String && cur is Map) {
      cur = cur[p];
    } else if (p is int && cur is List && p >= 0 && p < cur.length) {
      cur = cur[p];
    } else {
      return null;
    }
  }
  return cur;
}

Iterable<Object?> _all(Object? o, String key) sync* {
  if (o is Map) {
    for (final e in o.entries) {
      if (e.key == key) yield e.value;
      yield* _all(e.value, key);
    }
  } else if (o is List) {
    for (final v in o) {
      yield* _all(v, key);
    }
  }
}

/// The joined text of a {runs: [...]} object.
String _text(Object? o) {
  final runs = _at(o, ['runs']);
  if (runs is! List) return '';
  return _short(runs
      .map((r) => r is Map && r['text'] is String ? r['text'] as String : '')
      .join());
}

String _browseId(Object? o) {
  final id = _all(o, 'browseId').whereType<String>().firstOrNull;
  return id ?? '';
}

/// The largest thumbnail of a renderer.
String _thumb(Object? o) {
  final list = _all(o, 'thumbnails').whereType<List>().firstOrNull;
  if (list == null || list.isEmpty) return '';
  final last = list.last;
  return last is Map && last['url'] is String
      ? safeImage(last['url'] as String)
      : '';
}

List<ArtistRef> parseArtistSearch(Map<String, dynamic> d) {
  final out = <ArtistRef>[];
  for (final it in _all(d, 'musicResponsiveListItemRenderer')) {
    final id = _browseId(_at(it, ['navigationEndpoint']));
    if (!isArtistId(id)) continue;
    final name = _text(_at(it, [
      'flexColumns',
      0,
      'musicResponsiveListItemFlexColumnRenderer',
      'text'
    ]));
    if (name.isEmpty || out.any((a) => a.id == id)) continue;
    out.add(ArtistRef(id: id, name: name, photoUrl: _thumb(it)));
  }
  return out;
}

/// The albums of an albums-only search: "Single • Honey Dhillon & Sandeep
/// Aulakh • 2026" under each title gives its kind, artist and year.
List<AlbumRef> parseAlbumSearch(Map<String, dynamic> d) {
  final out = <AlbumRef>[];
  for (final it in _all(d, 'musicResponsiveListItemRenderer')) {
    final id = _browseId(_at(it, ['navigationEndpoint']));
    if (!AlbumRef.isAlbumId(id) || out.any((a) => a.id == id)) continue;
    String col(int i) => _text(_at(it, [
          'flexColumns',
          i,
          'musicResponsiveListItemFlexColumnRenderer',
          'text'
        ]));
    final title = _short(col(0));
    if (title.isEmpty) continue;
    final parts = col(1).split(' • ').map((p) => p.trim()).toList();
    final year = parts.length > 1 && RegExp(r'^\d{4}$').hasMatch(parts.last)
        ? parts.last
        : '';
    out.add(AlbumRef(
      id: id,
      title: title,
      kind: parts.isNotEmpty &&
              const {'Album', 'Single', 'EP'}.contains(parts.first)
          ? parts.first
          : 'Album',
      year: year,
      coverUrl: safeImage(_thumb(it)),
      artist: _short(parts.length > 2
          ? parts.sublist(1, parts.length - (year.isEmpty ? 0 : 1)).join(' • ')
          : (parts.length == 2 && year.isEmpty ? parts[1] : '')),
    ));
  }
  return out;
}

/// A song row (top songs, a song list or an album's track).
Song? _songRow(Object? it,
    {String fallbackArt = '', String fallbackArtist = ''}) {
  final cols = _at(it, ['flexColumns']);
  String col(int i) => _text(
      _at(cols, [i, 'musicResponsiveListItemFlexColumnRenderer', 'text']));
  final id = _at(it, ['playlistItemData', 'videoId']) ??
      _all(_at(cols, [0]), 'videoId').firstOrNull;
  if (id is! String) return null;
  final title = col(0);
  if (title.isEmpty) return null;
  // Second column: the singers (song lists); in some lists it is a count
  // like "152M plays", which is not a name.
  var artist = col(1);
  if (artist.isEmpty ||
      RegExp(r'^[\d.,]+[KMB]? (plays|views)$').hasMatch(artist)) {
    artist = fallbackArtist;
  }
  final art = _thumb(_at(it, ['thumbnail']));
  final song = Song(
    videoId: id,
    title: title,
    artist: artist,
    thumbnailUrl: art.isNotEmpty ? sizedImage(art, 544) : fallbackArt,
    isOfficial: true,
  );
  return song.isPlayable ? song : null;
}

/// The songs of a song's radio, without cuttings and hour long mixes.
List<Song> parseSimilarSongs(Map<String, dynamic> d) {
  final out = <Song>[];
  final seen = <String>{};
  for (final r in _all(d, 'playlistPanelVideoRenderer')) {
    final id = _at(r, ['videoId']);
    final title = _short(_text(_at(r, ['title'])));
    // "Arijit Singh & Sachin-Jigar • Apna Bana Le • 2022"
    final by =
        _short(_text(_at(r, ['longBylineText'])).split(' • ').first.trim());
    if (id is! String || title.isEmpty || by.isEmpty || !seen.add(id)) continue;
    final time =
        _text(_at(r, ['lengthText'])).split(':').map(int.tryParse).toList();
    if (time.length > 1 && !time.contains(null)) {
      final seconds = time.fold(0, (s, n) => s * 60 + n!);
      if (seconds < 95 || seconds > 720) continue;
    }
    final song = Song(
      videoId: id,
      title: title,
      artist: by,
      thumbnailUrl: sizedImage(_thumb(_at(r, ['thumbnail'])), 544),
      isOfficial: true,
    );
    if (song.isPlayable) out.add(song);
  }
  return out;
}

AlbumRef? _albumTile(Object? it, String artist) {
  final id = _browseId(_at(it, ['navigationEndpoint']));
  if (!AlbumRef.isAlbumId(id)) return null;
  final title = _text(_at(it, ['title']));
  final sub = _text(_at(it, ['subtitle']));
  final parts = sub.split(' • ').map((s) => s.trim()).toList();
  final year =
      parts.firstWhere((p) => RegExp(r'^\d{4}$').hasMatch(p), orElse: () => '');
  final kind = parts.firstWhere(
      (p) => p == 'Single' || p == 'EP' || p == 'Album',
      orElse: () => 'Album');
  return AlbumRef(
    id: id,
    title: title.isEmpty ? 'Album' : title,
    kind: kind,
    year: year,
    coverUrl: sizedImage(_thumb(_at(it, ['thumbnailRenderer'])), 544),
    artist: artist,
  );
}

ArtistPage? parseArtistPage(String id, Map<String, dynamic> d) {
  final header = _at(d, ['header', 'musicImmersiveHeaderRenderer']) ??
      _at(d, ['header', 'musicVisualHeaderRenderer']);
  final name = _text(_at(header, ['title']));
  if (name.isEmpty) return null;
  final shelves = _at(d, [
    'contents',
    'singleColumnBrowseResultsRenderer',
    'tabs',
    0,
    'tabRenderer',
    'content',
    'sectionListRenderer',
    'contents'
  ]);
  final top = <Song>[];
  var listId = '';
  final albums = <AlbumRef>[], singles = <AlbumRef>[];
  final similar = <ArtistRef>[];
  if (shelves is List) {
    for (final s in shelves) {
      final shelf = _at(s, ['musicShelfRenderer']);
      if (shelf != null) {
        final title = _text(_at(shelf, ['title'])).toLowerCase();
        if (title.contains('song')) {
          listId = _browseId(_at(shelf, ['bottomEndpoint']));
          if (!listId.startsWith('VL'))
            listId = _browseId(_at(shelf, ['title']));
          for (final row in _all(
              _at(shelf, ['contents']), 'musicResponsiveListItemRenderer')) {
            final song = _songRow(row, fallbackArtist: name);
            if (song != null) top.add(song);
          }
        }
        continue;
      }
      final carousel = _at(s, ['musicCarouselShelfRenderer']);
      if (carousel == null) continue;
      final title = _text(_at(carousel, [
        'header',
        'musicCarouselShelfBasicHeaderRenderer',
        'title'
      ])).toLowerCase();
      final items =
          _all(_at(carousel, ['contents']), 'musicTwoRowItemRenderer');
      if (title == 'albums' || title.startsWith('singles')) {
        for (final it in items) {
          final a = _albumTile(it, name);
          if (a == null) continue;
          (title == 'albums' ? albums : singles).add(a);
        }
      } else if (title.contains('also like')) {
        for (final it in items) {
          final aid = _browseId(_at(it, ['navigationEndpoint']));
          final n = _text(_at(it, ['title']));
          if (isArtistId(aid) && n.isNotEmpty) {
            similar.add(ArtistRef(
                id: aid,
                name: n,
                photoUrl:
                    sizedImage(_thumb(_at(it, ['thumbnailRenderer'])), 226)));
          }
        }
      }
    }
  }
  return ArtistPage(
    id: id,
    name: name,
    photoUrl: sizedImage(_thumb(_at(header, ['thumbnail'])), 544),
    bio: _short(_text(_at(header, ['description'])), 600),
    topSongs: top,
    songsListId: listId.startsWith('VL') ? listId : '',
    albums: albums,
    singles: singles,
    similar: similar,
  );
}

AlbumPage? parseAlbumPage(AlbumRef ref, Map<String, dynamic> d) {
  final header = _all(d, 'musicResponsiveHeaderRenderer').firstOrNull;
  final title = _text(_at(header, ['title']));
  final sub = _text(_at(header, ['subtitle'])).split(' • ');
  final strap = _at(header, ['straplineTextOne']);
  final artist = _text(strap);
  final artistId = _all(strap, 'browseId')
      .whereType<String>()
      .firstWhere(isArtistId, orElse: () => '');
  final cover = sizedImage(_thumb(_at(header, ['thumbnail'])), 544);
  final album = AlbumRef(
    id: ref.id,
    title: title.isNotEmpty ? title : ref.title,
    kind: sub.isNotEmpty && sub.first.trim().isNotEmpty
        ? sub.first.trim()
        : ref.kind,
    year: sub.map((s) => s.trim()).firstWhere(
        (s) => RegExp(r'^\d{4}$').hasMatch(s),
        orElse: () => ref.year),
    coverUrl: cover.isNotEmpty ? cover : ref.coverUrl,
    artist: artist.isNotEmpty ? artist : ref.artist,
  );
  final rows = _all(
      _at(d,
          ['contents', 'twoColumnBrowseResultsRenderer', 'secondaryContents']),
      'musicResponsiveListItemRenderer');
  final tracks = <Song>[];
  for (final r in rows) {
    final s =
        _songRow(r, fallbackArt: album.coverUrl, fallbackArtist: album.artist);
    if (s != null && !tracks.contains(s)) tracks.add(s);
  }
  if (header == null && tracks.isEmpty) return null;
  return AlbumPage(
    album: album,
    artistId: artistId,
    tracks: tracks,
    info: _text(_at(header, ['secondSubtitle'])).replaceAll(' • ', ' · '),
  );
}

SongsPage parseSongsPage(Map<String, dynamic> d) {
  final songs = <Song>[];
  for (final r in _all(d, 'musicResponsiveListItemRenderer')) {
    final s = _songRow(r);
    if (s != null && !songs.contains(s)) songs.add(s);
  }
  final token = _all(d, 'continuationCommand')
      .map((c) => _at(c, ['token']))
      .whereType<String>()
      .firstOrNull;
  return SongsPage(songs, token);
}

/// True when [query] clearly names [artist] ("arijit", "arijit singh"), so
/// search can show the singer's card above the songs.
bool clearlyNames(String query, String artist) {
  String norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final q = norm(query), a = norm(artist);
  if (q.length < 3 || a.isEmpty) return false;
  if (q == a) return true;
  final qWords = q.split(' '), aWords = a.split(' ');
  // Every word typed starts a word of the name, and nothing else was typed.
  return qWords.length <= aWords.length &&
      qWords.every((w) => aWords.any((x) => x.startsWith(w))) &&
      qWords.first.length >= 3;
}
