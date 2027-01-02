import 'dart:convert';

import '../models/song.dart';
import '../providers/library_provider.dart' show Playlist, dedupeSongs;
import 'ytmusic_service.dart';

/// What is kept with an account: liked songs, playlists, singers and albums.
/// History stays on the phone.
class LibraryCopy {
  const LibraryCopy(
      {this.liked = const [],
      this.playlists = const [],
      this.singers = const [],
      this.albums = const []});
  final List<Song> liked;
  final List<Playlist> playlists;
  final List<ArtistRef> singers;
  final List<AlbumRef> albums;

  bool get isEmpty =>
      liked.isEmpty && playlists.isEmpty && singers.isEmpty && albums.isEmpty;

  /// Music files of this phone mean nothing on another one.
  LibraryCopy get withoutPhoneSongs => LibraryCopy(
      liked: _online(liked),
      playlists: [
        for (final p in playlists) p.copyWith(songs: _online(p.songs))
      ],
      singers: singers,
      albums: albums);

  static List<Song> _online(List<Song> l) => [
        for (final s in l)
          if (!s.isLocal) s
      ];

  /// Each list as one text: the database cannot reorder or drop parts of it.
  Map<String, String> toFields() => {
        'liked': jsonEncode([for (final s in liked) s.toMap()]),
        'playlists': jsonEncode([for (final p in playlists) p.toMap()]),
        'singers': jsonEncode([for (final a in singers) a.toMap()]),
        'albums': jsonEncode([for (final a in albums) a.toMap()]),
      };

  /// Null when any list is missing or cannot be read. Then nothing may be
  /// concluded from it, least of all that songs were removed.
  static LibraryCopy? fromFields(Map<dynamic, dynamic> m) {
    List<T>? list<T>(String key, T? Function(Map<dynamic, dynamic>) parse) {
      try {
        return [
          for (final e in jsonDecode(m[key] as String) as List)
            if (e is Map)
              if (parse(e) case final v?) v
        ];
      } catch (_) {
        return null;
      }
    }

    Song? song(Map<dynamic, dynamic> m) {
      final s = Song.fromMap(m);
      return s.videoId.isEmpty || s.isLocal ? null : s;
    }

    final liked = list('liked', song);
    final playlists = list('playlists', (m) {
      final p = Playlist.fromMap(m);
      return p.id.isEmpty ? null : p.copyWith(songs: _online(p.songs));
    });
    final singers = list('singers', ArtistRef.fromMap);
    final albums = list('albums', AlbumRef.fromMap);
    if (liked == null ||
        playlists == null ||
        singers == null ||
        albums == null) {
      return null;
    }
    return LibraryCopy(
        liked: liked, playlists: playlists, singers: singers, albums: albums);
  }
}

/// What phone and account had in common the last time, by id. Only with it can
/// "added there" be told from "removed here". A null list is not known: then
/// nothing of it is taken away.
class LibraryMark {
  const LibraryMark({this.liked, this.playlists, this.singers, this.albums});

  LibraryMark.of(LibraryCopy c)
      : liked = [
          for (final s in c.liked)
            if (!s.isLocal) s.videoId
        ],
        playlists = {for (final p in c.playlists) p.id: MarkedPlaylist.of(p)},
        singers = [for (final a in c.singers) a.id],
        albums = [for (final a in c.albums) a.id];

  final List<String>? liked, singers, albums;
  final Map<String, MarkedPlaylist>? playlists;

  /// Without the lists that lost everything at once: that is more likely a
  /// fault than a wish.
  LibraryMark trusted(LibraryCopy local, LibraryCopy remote) {
    const many = 5;
    bool ok(int? had, List<Object> a, List<Object> b) =>
        (had ?? 0) <= many || (a.isNotEmpty && b.isNotEmpty);
    return LibraryMark(
      liked: ok(liked?.length, local.liked, remote.liked) ? liked : null,
      playlists: ok(playlists?.length, local.playlists, remote.playlists)
          ? playlists
          : null,
      singers:
          ok(singers?.length, local.singers, remote.singers) ? singers : null,
      albums: ok(albums?.length, local.albums, remote.albums) ? albums : null,
    );
  }

  String toJson() => jsonEncode({
        'liked': liked,
        'singers': singers,
        'albums': albums,
        'playlists': [
          for (final e in (playlists ?? const {}).entries)
            [e.key, e.value.name, e.value.songs]
        ],
      });

  static LibraryMark? fromJson(String? raw) {
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw) as Map;
      List<String> ids(Object? v) => [for (final i in v as List) i as String];
      return LibraryMark(
        liked: ids(m['liked']),
        singers: ids(m['singers']),
        albums: ids(m['albums']),
        playlists: {
          for (final p in m['playlists'] as List)
            p[0] as String: MarkedPlaylist(p[1] as String, ids(p[2]))
        },
      );
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is LibraryMark && other.toJson() == toJson();
  @override
  int get hashCode => toJson().hashCode;
}

class MarkedPlaylist {
  const MarkedPlaylist(this.name, this.songs);
  MarkedPlaylist.of(Playlist p)
      : name = p.name,
        songs = [
          for (final s in p.songs)
            if (!s.isLocal) s.videoId
        ];
  final String name;
  final List<String> songs;

  bool sameAs(MarkedPlaylist o) => name == o.name && _same(songs, o.songs);
}

bool _same(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// One list out of the phone's and the account's. What only one of them has
/// is new there, unless it was in [before]: then the other one removed it.
/// The phone's order counts when it was changed here, else the account's.
List<T> mergeLists<T>(
    List<T> local, List<T> remote, List<String>? before, String Function(T) id,
    {bool Function(T)? phoneOnly}) {
  final here = {for (final x in local) id(x)};
  final there = {for (final x in remote) id(x)};
  if (before == null) {
    return [
      ...local,
      for (final x in remote)
        if (!here.contains(id(x))) x
    ];
  }
  final was = before.toSet();
  final mine = [
    for (final x in local)
      if (there.contains(id(x)) || !was.contains(id(x))) x
  ];
  final theirs = [
    for (final x in remote)
      if (here.contains(id(x)) || !was.contains(id(x))) x
  ];
  final changedHere = !_same([
    for (final x in local)
      if (!(phoneOnly?.call(x) ?? false)) id(x)
  ], before);
  final out = [...changedHere ? mine : theirs];
  final has = {for (final x in out) id(x)};
  // The others go behind the one they stood behind.
  String? last;
  for (final x in changedHere ? theirs : mine) {
    if (has.add(id(x))) {
      out.insert(
          last == null ? 0 : out.indexWhere((o) => id(o) == last) + 1, x);
    }
    last = id(x);
  }
  return out;
}

/// The library of this phone and the one of the account, as one.
LibraryCopy mergeLibraries(
    LibraryCopy local, LibraryCopy remote, LibraryMark? before) {
  String song(Song s) => s.videoId;
  bool onPhone(Song s) => s.isLocal;

  // The same name made on two phones is one playlist.
  final there = {for (final p in remote.playlists) p.id: p};
  final known = before?.playlists;
  final herePlaylists = <Playlist>[];
  final hereIds = {for (final p in local.playlists) p.id};
  final joined = <String>{};
  for (final p in local.playlists) {
    final twin = there.containsKey(p.id) || (known?.containsKey(p.id) ?? false)
        ? null
        : remote.playlists
            .where((r) =>
                !hereIds.contains(r.id) &&
                !joined.contains(r.id) &&
                !(known?.containsKey(r.id) ?? false) &&
                r.name.trim().toLowerCase() == p.name.trim().toLowerCase())
            .firstOrNull;
    if (twin != null) joined.add(twin.id);
    herePlaylists.add(twin == null
        ? p
        : Playlist(id: twin.id, name: twin.name, songs: p.songs));
  }
  final here = {for (final p in herePlaylists) p.id: p};

  // Deleted on one phone while songs were put in on another: it stays.
  bool goes(String id, MarkedPlaylist was) {
    final left = here[id] ?? there[id];
    return left == null || MarkedPlaylist.of(left).sameAs(was);
  }

  final order = mergeLists<Playlist>(
      herePlaylists,
      remote.playlists,
      known == null
          ? null
          : [
              for (final e in known.entries)
                if ((here.containsKey(e.key) && there.containsKey(e.key)) ||
                    goes(e.key, e.value))
                  e.key
            ],
      (p) => p.id);
  final ids = <String>{}, keys = <String>{};
  final playlists = [
    for (final p in order)
      if ((here[p.id], there[p.id]) case (final a?, final b?))
        Playlist(
            id: p.id,
            name: known?[p.id] != null && known![p.id]!.name != a.name
                ? a.name
                : b.name,
            songs: mergeLists(a.songs, b.songs, known?[p.id]?.songs, song,
                phoneOnly: onPhone))
      else
        p
  ];
  return LibraryCopy(
    liked: dedupeSongs(mergeLists(
        local.liked, remote.liked, before?.liked, song,
        phoneOnly: onPhone)),
    // A song lives in one playlist.
    playlists: [
      for (final p in playlists)
        p.copyWith(songs: [
          for (final s in p.songs)
            if (!ids.contains(s.videoId) &&
                (s.songKey.isEmpty || !keys.contains(s.songKey)))
              () {
                ids.add(s.videoId);
                if (s.songKey.isNotEmpty) keys.add(s.songKey);
                return s;
              }()
        ])
    ],
    singers:
        mergeLists(local.singers, remote.singers, before?.singers, (a) => a.id),
    albums:
        mergeLists(local.albums, remote.albums, before?.albums, (a) => a.id),
  );
}
