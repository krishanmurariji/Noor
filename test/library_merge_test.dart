import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/services/library_merge.dart';
import 'package:noor/services/ytmusic_service.dart';

/// One library out of the phone's and the account's: nothing is lost, and
/// what was removed does not come back.

Song s(String id) =>
    Song(videoId: id, title: 'Title $id', artist: 'By $id', thumbnailUrl: '');
Song file(String id) => Song(
    videoId: id,
    title: 'File $id',
    artist: 'Me',
    thumbnailUrl: '',
    localUri: 'content://$id');
List<Song> all(String ids) => [for (final i in ids.split('')) s(i)];
String ids(Iterable<Song> l) => l.map((x) => x.videoId).join();

LibraryCopy lib(String liked, [Map<String, String> lists = const {}]) =>
    LibraryCopy(liked: all(liked), playlists: [
      for (final e in lists.entries)
        Playlist(id: e.key, name: 'List ${e.key}', songs: all(e.value))
    ]);
Map<String, String> lists(LibraryCopy c) =>
    {for (final p in c.playlists) p.id: ids(p.songs)};

void main() {
  group('liked songs', () {
    for (final (what, here, there, before, want) in [
      ('a new phone gets all', '', 'abc', null, 'abc'),
      ('the first time nothing is lost', 'xa', 'abc', null, 'xabc'),
      ('added here', 'xabc', 'abc', 'abc', 'xabc'),
      ('added there', 'abc', 'xabc', 'abc', 'xabc'),
      ('added on both', 'xabc', 'yabc', 'abc', 'yxabc'),
      ('removed here', 'ac', 'abc', 'abc', 'ac'),
      ('removed there', 'abc', 'ac', 'abc', 'ac'),
      ('removed here, added there', 'ac', 'abcd', 'abc', 'acd'),
      ('moved here', 'cab', 'abc', 'abc', 'cab'),
      ('moved there', 'abc', 'cab', 'abc', 'cab'),
      ('moved here, added there', 'cab', 'abdc', 'abc', 'cabd'),
      ('all removed, one by one', '', 'a', 'a', ''),
    ]) {
      test(what, () {
        final mark = before == null ? null : LibraryMark.of(lib(before));
        expect(ids(mergeLibraries(lib(here), lib(there), mark).liked), want);
      });
    }

    test('files of this phone stay here, in their place, and stay out of it',
        () {
      final here = LibraryCopy(liked: [
        s('a'),
        file('F'),
        s('b')
      ], playlists: [
        Playlist(id: 'p', name: 'P', songs: [file('G'), s('c')])
      ]);
      final out = here.withoutPhoneSongs;
      expect(ids(out.liked), 'ab');
      expect(jsonEncode(out.toFields()), isNot(contains('content://')));
      final mark = LibraryMark.of(here);
      expect(mark, LibraryMark.of(out));
      final back = mergeLibraries(here, lib('xab', {'p': 'cd'}), mark);
      expect(ids(back.liked), 'xaFb');
      expect(lists(back)['p'], 'Gcd');
    });
  });

  group('playlists', () {
    test('songs added on two phones are both there', () {
      final mark = LibraryMark.of(lib('', {'p': 'ab'}));
      final m =
          mergeLibraries(lib('', {'p': 'abx'}), lib('', {'p': 'aby'}), mark);
      expect(lists(m)['p']!.split('').toSet(), {'a', 'b', 'x', 'y'});
    });

    test('deleted on one phone it goes on the other, unless changed there', () {
      final mark = LibraryMark.of(lib('', {'p': 'ab', 'q': 'c'}));
      expect(
          lists(mergeLibraries(
              lib('', {'q': 'c'}), lib('', {'p': 'ab', 'q': 'c'}), mark)),
          {'q': 'c'});
      expect(
          lists(mergeLibraries(
              lib('', {'p': 'ab', 'q': 'c'}), lib('', {'q': 'c'}), mark)),
          {'q': 'c'});
      expect(
          lists(mergeLibraries(
              lib('', {'q': 'c'}), lib('', {'p': 'abz', 'q': 'c'}), mark))['p'],
          'abz');
      expect(
          lists(mergeLibraries(
              lib('', {'p': 'abz', 'q': 'c'}), lib('', {'q': 'c'}), mark))['p'],
          'abz');
    });

    test('the same name on two phones is one playlist', () {
      final m = mergeLibraries(
          LibraryCopy(playlists: [
            Playlist(id: '1', name: 'Road Trip', songs: all('ab'))
          ]),
          LibraryCopy(playlists: [
            Playlist(id: '2', name: 'road trip ', songs: all('bc'))
          ]),
          null);
      expect(lists(m), {'2': 'abc'});
    });

    test('a new name counts, from either side', () {
      Playlist named(String n) => Playlist(id: 'p', name: n, songs: all('a'));
      final mark = LibraryMark.of(LibraryCopy(playlists: [named('Old')]));
      for (final (a, b) in [('New', 'Old'), ('Old', 'New')]) {
        expect(
            mergeLibraries(LibraryCopy(playlists: [named(a)]),
                    LibraryCopy(playlists: [named(b)]), mark)
                .playlists
                .single
                .name,
            'New');
      }
    });

    test('a song moved to another playlist is only there', () {
      final mark = LibraryMark.of(lib('', {'p': 'ab', 'q': 'c'}));
      final m = mergeLibraries(
          lib('', {'p': 'ab', 'q': 'c'}), lib('', {'p': 'a', 'q': 'cb'}), mark);
      expect(lists(m), {'p': 'a', 'q': 'cb'});
    });

    test('more than ten from two phones: all stay', () {
      LibraryCopy eight(String k) => lib('', {
            for (var i = 0; i < 8; i++)
              '$k$i': String.fromCharCode((k == 'a' ? 97 : 107) + i)
          });
      expect(mergeLibraries(eight('a'), eight('b'), null).playlists,
          hasLength(16));
    });
  });

  group('faults never look like wishes', () {
    final full = lib('abcdefgh');
    test('a list that lost everything at once comes back', () {
      final mark = LibraryMark.of(full);
      for (final (a, b) in [(lib(''), full), (full, lib(''))]) {
        expect(ids(mergeLibraries(a, b, mark.trusted(a, b)).liked), 'abcdefgh');
      }
    });
    test('an account that cannot be read is not an empty one', () {
      final good = full.toFields();
      expect(LibraryCopy.fromFields(good), isNotNull);
      for (final key in good.keys) {
        for (final bad in [null, 5, '{', '{}', 'null']) {
          expect(LibraryCopy.fromFields({...good, key: bad}), isNull,
              reason: '$key $bad');
        }
      }
    });
    test('a mark that cannot be read is none', () {
      for (final bad in [null, '', '{', '[]', '{"liked":[1]}']) {
        expect(LibraryMark.fromJson(bad), isNull);
      }
      final mark = LibraryMark.of(lib('ab', {'p': 'c'}));
      expect(LibraryMark.fromJson(mark.toJson()), mark);
    });
  });

  test('singers and albums come back whole', () {
    const c = LibraryCopy(singers: [
      ArtistRef(
          id: 'UCaaaaaaaaaaaaaaaaaaaaaa',
          name: 'Arijit Singh',
          photoUrl: 'https://lh3.googleusercontent.com/x')
    ], albums: [
      AlbumRef(id: 'MPREb_aaaaaaa', title: 'Aashiqui 2', year: '2013')
    ]);
    final back = LibraryCopy.fromFields(c.toFields())!;
    expect(back.singers.single.toMap(), c.singers.single.toMap());
    expect(back.albums.single.toMap(), c.albums.single.toMap());
  });

  test('two phones that do anything end up the same, and lose nothing', () {
    for (var seed = 0; seed < 400; seed++) {
      final dice = Random(seed);
      var next = 0;
      var account = lib('');
      final phones = [lib(''), lib('')];
      final marks = <LibraryMark?>[null, null];
      final removed = <String>{}, added = <String>{};
      void sync(int i) {
        final m = mergeLibraries(phones[i], account, marks[i]);
        phones[i] = account = m;
        marks[i] = LibraryMark.of(m);
      }

      for (var step = 0; step < 30; step++) {
        final i = dice.nextInt(2);
        final l = [...phones[i].liked];
        switch (dice.nextInt(4)) {
          case 0:
            final id = 'n${next++}';
            added.add(id);
            l.insert(0, s(id));
          case 1 when l.isNotEmpty:
            removed.add(l.removeAt(dice.nextInt(l.length)).videoId);
          case 2 when l.isNotEmpty:
            l.insert(0, l.removeLast());
          case _:
            sync(i);
            continue;
        }
        phones[i] = LibraryCopy(liked: l);
      }
      for (final i in [0, 1, 0, 1]) {
        sync(i);
      }
      final a = [for (final x in phones[0].liked) x.videoId];
      expect(a, [for (final x in phones[1].liked) x.videoId], reason: '$seed');
      expect(a.toSet(), added.difference(removed), reason: 'seed $seed');
    }
  });
}
