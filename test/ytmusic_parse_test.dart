// The singer pages read YouTube Music's own answers. These are real answers
// (saved by tool/probes/artist_fixtures.py in CI, trimmed), so a change in
// what YouTube sends shows up here and in the weekly probe.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noor/services/ytmusic_service.dart';

Map<String, dynamic> fixture(String name) =>
    jsonDecode(File('test/fixtures/ytmusic/$name.json').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  group('real YouTube Music answers', () {
    test('artist search: the official artist comes first', () {
      final list = parseArtistSearch(fixture('artist_search'));
      expect(list.first.name, 'Arijit Singh');
      expect(list.first.id, 'UCDxKh1gFWeYsqePvgVzmPoQ');
      expect(list.first.photoUrl, startsWith('https://'));
      expect(list.map((a) => a.id).toSet(), hasLength(list.length));
    });

    test('artist page: photo, bio, top songs, albums, singles, similar', () {
      final p =
          parseArtistPage('UCDxKh1gFWeYsqePvgVzmPoQ', fixture('artist_page'))!;
      expect(p.name, 'Arijit Singh');
      expect(p.photoUrl, contains('=w544-h544'));
      expect(p.bio, contains('Indian singer'));
      expect(p.topSongs, isNotEmpty);
      expect(p.topSongs.every((s) => s.isPlayable), isTrue);
      expect(p.topSongs.first.artist, isNot(contains('plays')));
      expect(p.songsListId, startsWith('VL'));
      expect(p.albums, isNotEmpty);
      expect(p.albums.every((a) => AlbumRef.isAlbumId(a.id)), isTrue);
      expect(p.albums.first.year, matches(RegExp(r'^\d{4}$')));
      expect(p.singles, isNotEmpty);
      expect(p.singles.first.kind, anyOf('Single', 'EP'));
      expect(p.similar, isNotEmpty);
      expect(p.similar.every((a) => isArtistId(a.id)), isTrue);
    });

    test('song list and its next page', () {
      final first = parseSongsPage(fixture('artist_songs'));
      expect(first.songs.length, greaterThan(5));
      expect(first.next, isNotNull);
      final more = parseSongsPage(fixture('artist_songs_more'));
      expect(more.songs, isNotEmpty);
      expect(
          more.songs.every((s) => s.isPlayable && s.title.isNotEmpty), isTrue);
    });

    test('album: title, kind, year, tracks with the cover as artwork', () {
      const ref = AlbumRef(id: 'MPREb_p9UzAek29Dn', title: '');
      final a = parseAlbumPage(ref, fixture('album'))!;
      expect(a.album.title, 'KING');
      expect(a.album.kind, 'Single');
      expect(a.album.year, '2026');
      expect(a.album.coverUrl, startsWith('https://'));
      expect(a.tracks, hasLength(2));
      expect(a.tracks.every((t) => t.thumbnailUrl.isNotEmpty), isTrue);
      expect(a.info, contains('2 songs'));
      expect(isArtistId(a.artistId), isTrue);
    });
  });

  group('never trusts the answer', () {
    test('empty or strange answers give nothing, not a crash', () {
      for (final junk in <Map<String, dynamic>>[
        {},
        {'contents': 5},
        {
          'header': {
            'musicImmersiveHeaderRenderer': {
              'title': {'runs': 'x'}
            }
          }
        },
        {
          'contents': [null, 1, 'a', {}]
        },
      ]) {
        expect(parseArtistSearch(junk), isEmpty);
        expect(parseArtistPage('UCDxKh1gFWeYsqePvgVzmPoQ', junk), isNull);
        expect(parseSongsPage(junk).songs, isEmpty);
        expect(
            parseAlbumPage(const AlbumRef(id: 'MPREb_x1234', title: 'A'), junk),
            isNull);
      }
    });

    test('images only from Google image hosts over https', () {
      expect(safeImage('https://lh3.googleusercontent.com/a=w60'), isNotEmpty);
      expect(safeImage('https://i.ytimg.com/vi/x/hq.jpg'), isNotEmpty);
      expect(safeImage('http://lh3.googleusercontent.com/a'), isEmpty);
      expect(safeImage('https://evil.example/a.png'), isEmpty);
      expect(safeImage('https://googleusercontent.com.evil.io/a'), isEmpty);
      expect(
          sizedImage(
              'https://lh3.googleusercontent.com/abc=w60-h60-l90-rj', 544),
          'https://lh3.googleusercontent.com/abc=w544-h544-p-l90-rj');
    });

    test('ids are checked before use', () {
      expect(isArtistId('UCDxKh1gFWeYsqePvgVzmPoQ'), isTrue);
      expect(isArtistId('UC../../etc'), isFalse);
      expect(AlbumRef.isAlbumId('MPREb_p9UzAek29Dn'), isTrue);
      expect(AlbumRef.isAlbumId('VLabc'), isFalse);
      expect(AlbumRef.fromMap({'id': 'nope', 'title': 'x'}), isNull);
      final a = AlbumRef.fromMap(
          {'id': 'MPREb_p9UzAek29Dn', 'title': 5, 'cover': 'http://x'})!;
      expect(a.title, 'Album');
      expect(a.coverUrl, isEmpty);
    });

    test('hidden and direction characters are removed from names', () {
      final p = parseArtistPage('UCDxKh1gFWeYsqePvgVzmPoQ', {
        'header': {
          'musicImmersiveHeaderRenderer': {
            'title': {
              'runs': [
                {'text': 'Ari\u202Ejit\u200B'}
              ]
            }
          }
        }
      })!;
      expect(p.name, 'Arijit');
    });
  });

  test('a clear singer search', () {
    expect(clearlyNames('arijit', 'Arijit Singh'), isTrue);
    expect(clearlyNames('Arijit Singh', 'Arijit Singh'), isTrue);
    expect(clearlyNames('arijit sin', 'Arijit Singh'), isTrue);
    expect(clearlyNames('ar', 'Arijit Singh'), isFalse);
    expect(clearlyNames('tum hi ho', 'Arijit Singh'), isFalse);
    expect(clearlyNames('arijit singh tum hi ho', 'Arijit Singh'), isFalse);
    expect(clearlyNames('singh', 'Arijit Singh'), isTrue);
  });

  group('the network', () {
    test('errors become a readable YtMusicException', () async {
      final s = YtMusicService(
          client: MockClient((_) async => http.Response('nope', 503)));
      expect(() => s.searchArtists('arijit'), throwsA(isA<YtMusicException>()));
      final s2 = YtMusicService(
          client: MockClient((_) async => http.Response('[1,2]', 200)));
      expect(() => s2.artist('UCDxKh1gFWeYsqePvgVzmPoQ'),
          throwsA(isA<YtMusicException>()));
    });

    test('bad ids never reach the network', () async {
      var calls = 0;
      final s = YtMusicService(client: MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }));
      await expectLater(s.artist('../x'), throwsA(isA<YtMusicException>()));
      await expectLater(s.album(const AlbumRef(id: 'x', title: 'x')),
          throwsA(isA<YtMusicException>()));
      await expectLater(s.songs('PLx'), throwsA(isA<YtMusicException>()));
      expect(await s.searchArtists('   '), isEmpty);
      expect(calls, 0);
    });

    test('sends the YouTube Music web client and the query', () async {
      late Map<String, dynamic> sent;
      final s = YtMusicService(client: MockClient((req) async {
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        expect(req.url.host, 'music.youtube.com');
        return http.Response(
            File('test/fixtures/ytmusic/artist_search.json').readAsStringSync(),
            200);
      }));
      final list = await s.searchArtists('arijit');
      expect(sent['query'], 'arijit');
      expect(sent['context']['client']['clientName'], 'WEB_REMIX');
      expect(list.first.name, 'Arijit Singh');
    });
  });
}
