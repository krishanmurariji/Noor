import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noor/services/ytmusic_service.dart';

String _saved(String name) =>
    File('test/fixtures/ytmusic/$name.json').readAsStringSync();

/// YouTube Music, answering from the saved real answers.
class FakeYtMusic {
  int calls = 0;
  bool down = false;
  late final client = MockClient((req) async {
    calls++;
    if (down) return http.Response('', 503);
    final b = jsonDecode(req.body) as Map<String, dynamic>;
    if (req.url.path.endsWith('/search')) {
      return http.Response(
          _saved(b['params'] == 'EgWKAQIYAWoKEAkQChAFEAMQBA=='
              ? 'album_search'
              : 'artist_search'),
          200);
    }
    if (b['continuation'] != null) {
      return http.Response(_saved('artist_songs_more'), 200);
    }
    final id = b['browseId'] as String;
    if (id.startsWith('UC')) return http.Response(_saved('artist_page'), 200);
    if (id.startsWith('VL')) return http.Response(_saved('artist_songs'), 200);
    if (id.startsWith('MPRE')) return http.Response(_saved('album'), 200);
    return http.Response('{}', 404);
  });

  YtMusicService get service => YtMusicService(client: client);
}

const arijit = ArtistRef(id: 'UCDxKh1gFWeYsqePvgVzmPoQ', name: 'Arijit Singh');
