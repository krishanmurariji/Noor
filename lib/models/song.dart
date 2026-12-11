class Song {
  final String videoId;
  final String title;
  final String artist;
  final String thumbnailUrl;
  final bool isOfficial;

  /// For a song stored on the phone: its `content://` address in Android's
  /// media library. Null for YouTube songs.
  final String? localUri;

  const Song({
    required this.videoId,
    required this.title,
    required this.artist,
    required this.thumbnailUrl,
    this.isOfficial = false,
    this.localUri,
  });

  /// A song file on the phone (played directly, never from YouTube).
  bool get isLocal => localUri != null;

  static bool detectOfficial(String title, String channel) {
    final t = title.toLowerCase();
    final c = channel.toLowerCase();
    if (c.endsWith('- topic') || c.contains('vevo')) return true;
    return [
      'official video',
      'official audio',
      'official music video',
      'official mv',
      'official lyric video'
    ].any((k) => t.contains(k));
  }

  Map<String, dynamic> toMap() => {
        'videoId': videoId,
        'title': title,
        'artist': artist,
        'thumbnailUrl': thumbnailUrl,
        'isOfficial': isOfficial,
        if (localUri != null) 'localUri': localUri,
      };

  /// Tolerant on purpose: this reads data saved by older versions and
  /// anything on disk can be corrupted, so wrong types never throw.
  factory Song.fromMap(Map<dynamic, dynamic> m) {
    String str(Object? v, String fallback) => v is String ? v : fallback;
    // Songs also arrive from other phones (rooms): keep titles sane.
    String short(String v) {
      final r = v.runes;
      return r.length <= 200 ? v : String.fromCharCodes(r.take(200));
    }

    return Song(
      videoId: str(m['videoId'], ''),
      title: short(str(m['title'], 'Unknown')),
      artist: short(str(m['artist'], '')),
      thumbnailUrl: str(m['thumbnailUrl'], ''),
      isOfficial: m['isOfficial'] is bool ? m['isOfficial'] as bool : false,
      // Only Android media-library addresses are accepted for phone files.
      localUri: m['localUri'] is String &&
              (m['localUri'] as String).startsWith('content://media/')
          ? m['localUri'] as String
          : null,
    );
  }

  /// True when this can actually be played / cached.
  bool get isPlayable => RegExp(r'^[A-Za-z0-9_-]{6,64}$').hasMatch(videoId);

  /// Who and what, without the upload's decoration: the main title (before
  /// "|", " - ", "(" or "[", so "Kesariya - Brahmāstra | 4K" and "Kesariya
  /// (Lyric Video)" are both "kesariya") and the lead singer. Empty when
  /// there's nothing to go on. Different uploads of one song share it.
  String get songKey => _keys[this] ??= _songKey();

  // Worked out once per song (a Song is immutable).
  static final _keys = Expando<String>('songKey');

  String _songKey() {
    final t = _plain(title.split(RegExp(r'\s[-–—|｜]\s|[|｜(\[]')).first);
    final a = _plain(artist
        .split(RegExp(r',|&|\s(?:x|and|ft\.?|feat\.?)\s', caseSensitive: false))
        .first
        .replaceAll(RegExp(r'\s*-\s*topic$|vevo$', caseSensitive: false), ''));
    if (t.isEmpty || a.isEmpty) return '';
    return '$t|$a';
  }

  static String _plain(String s) {
    const accents = {
      'ā': 'a',
      'á': 'a',
      'à': 'a',
      'â': 'a',
      'ä': 'a',
      'ī': 'i',
      'í': 'i',
      'ì': 'i',
      'î': 'i',
      'ï': 'i',
      'ū': 'u',
      'ú': 'u',
      'ù': 'u',
      'û': 'u',
      'ü': 'u',
      'ē': 'e',
      'é': 'e',
      'è': 'e',
      'ê': 'e',
      'ë': 'e',
      'ō': 'o',
      'ó': 'o',
      'ò': 'o',
      'ô': 'o',
      'ö': 'o',
      'ñ': 'n',
      'ç': 'c',
    };
    final low = s.toLowerCase();
    final b = StringBuffer();
    for (final ch in low.split('')) {
      b.write(accents[ch] ?? ch);
    }
    return b.toString().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
  }

  /// The same song: the same video, or another upload of it (the same main
  /// title by the same lead singer).
  bool isSameSongAs(Song o) {
    if (videoId == o.videoId) return true;
    final k = songKey;
    return k.isNotEmpty && k == o.songKey;
  }

  @override
  bool operator ==(Object o) =>
      identical(this, o) || (o is Song && videoId == o.videoId);
  @override
  int get hashCode => videoId.hashCode;
}
