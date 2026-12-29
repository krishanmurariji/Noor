import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/home_order_provider.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/local_music_provider.dart';
import 'package:noor/providers/now_playing_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/queue_rules.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/providers/song_actions_provider.dart';
import 'package:noor/screens/noor_library.dart';
import 'package:noor/screens/noor_stage_scope.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:noor/widgets/noor3/noor_grid.dart';
import 'package:noor/widgets/noor3/song_row.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/noor_frame.dart';

/// The Library: five lists, albums and playlists, and playing from them.

final songs = [
  for (final n in ['Kesariya', 'Raataan', 'Chaleya', 'Satranga', 'Lahore'])
    song(n, 'Singer of $n')
];

AlbumRef album(int i, [String kind = 'Album']) => AlbumRef(
    id: 'MPREb_album$i', title: 'Album number $i', kind: kind, year: '201$i');

class FakeLocal extends LocalMusicNotifier {
  FakeLocal(LocalMusicState s) : super(autoLoad: false) {
    state = s;
  }
  int asked = 0, checked = 0;
  @override
  Future<void> requestAccess() async => asked++;
  @override
  Future<void> checkAgain() async => checked++;
}

late FakeLocal local;

Future<void> start(WidgetTester t,
    {NoorTab tab = NoorTab.albums,
    NebulaPlayerState playing = const NebulaPlayerState(),
    Map<String, Object> prefs = const {},
    LocalMusicState music = const LocalMusicState(),
    AlbumPage Function(AlbumRef)? page,
    Size size = const Size(393, 852),
    double text = 1}) async {
  await startApp(t,
      playing: playing,
      prefs: prefs,
      size: size,
      text: text,
      realPages: true,
      overrides: [
        libraryTabProvider.overrideWith((ref) => tab),
        localMusicProvider.overrideWith((ref) => local = FakeLocal(music)),
        albumPageProvider.overrideWith((ref, a) async =>
            page == null ? throw const YtMusicException('no') : page(a)),
      ]);
  await box(t).read(libraryReadyProvider.future);
  await box(t).read(savedAlbumsProvider.notifier).loaded;
  await openPage(t, NoorPage.library);
}

String albums(int n) =>
    jsonEncode([for (var i = 0; i < n; i++) album(i).toMap()]);
String playlists(Map<String, List<Song>> l) => jsonEncode([
      for (final (i, e) in l.entries.indexed)
        Playlist(id: 'p$i', name: e.key, songs: e.value).toMap()
    ]);
List<String> titles(Iterable<Song> l) => [for (final s in l) s.title];
Finder row(String title) =>
    find.byWidgetPredicate((w) => w is NoorSongRow && w.song.title == title);
NoorTab open(WidgetTester t) => box(t).read(libraryTabProvider);
List<String> gridNames(WidgetTester t) =>
    [for (final i in t.widget<NoorGrid>(find.byType(NoorGrid)).items) i.name];

void main() {
  setUpAll(realLetters);

  testWidgets(
      'five lists: titles, lines and a swipe open them, and the open '
      'one is remembered', (t) async {
    await start(t, prefs: {'nebula_history': saved(songs)});
    expect(find.text('No albums yet'), findsOneWidget);
    await t.tap(find.text('History'));
    await rest(t);
    expect(open(t), NoorTab.history);
    expect(find.text('5 songs'), findsOneWidget);
    expect(t.getTopLeft(find.text('History')).dx, closeTo(20, 1));
    await t.timedDragFrom(const Offset(200, 760 - 60), const Offset(80, 0),
        const Duration(milliseconds: 200));
    await rest(t);
    expect(open(t), NoorTab.playlists);
    await t.tapAt(const Offset(385, 138)); // the last thin line
    await rest(t);
    expect(open(t), NoorTab.local);
    expect(t.getTopLeft(find.text('Local songs')).dx, closeTo(20, 1));
    await openPage(t, NoorPage.home);
    await openPage(t, NoorPage.library);
    expect(open(t), NoorTab.local);
  });

  testWidgets('empty lists say how to fill them', (t) async {
    await start(t);
    for (final (tab, title) in [
      (NoorTab.albums, 'No albums yet'),
      (NoorTab.playlists, 'No playlists yet'),
      (NoorTab.history, 'No history yet'),
      (NoorTab.liked, 'No liked songs yet'),
      (NoorTab.local, 'Play the music on this phone'),
    ]) {
      box(t).read(libraryTabProvider.notifier).state = tab;
      await rest(t);
      expect(find.text(title), findsOneWidget);
      expect(find.byTooltip('Edit'), findsNothing);
      expect(labelled('Edit'), findsNothing);
    }
  });

  group('local songs', () {
    testWidgets('one tap asks for access', (t) async {
      await start(t, tab: NoorTab.local);
      await t.tap(find.text('Allow access'));
      expect(local.asked, 1);
    });
    testWidgets('opening the list looks again whether access was given',
        (t) async {
      await start(t, tab: NoorTab.liked);
      expect(local.checked, 0);
      await t.drag(find.byType(NoorLibrary), const Offset(-200, 0));
      await rest(t);
      expect(open(t), NoorTab.local);
      expect(local.checked, 1);
    });
    testWidgets('blocked: it opens the settings', (t) async {
      await start(t,
          tab: NoorTab.local,
          music: const LocalMusicState(access: LocalAccess.blocked));
      expect(find.text('Open settings'), findsOneWidget);
    });
    testWidgets('given, but no music', (t) async {
      await start(t,
          tab: NoorTab.local,
          music: const LocalMusicState(access: LocalAccess.granted));
      expect(find.text('Songs saved on this phone show here.'), findsOneWidget);
    });
    testWidgets('the songs', (t) async {
      await start(t,
          tab: NoorTab.local,
          music: LocalMusicState(access: LocalAccess.granted, songs: songs));
      expect(find.text('5 songs on this phone'), findsOneWidget);
    });
  });

  group('Play and Shuffle', () {
    testWidgets(
        'play the list they stand on, also when a song is in a '
        'playlist', (t) async {
      await start(t, tab: NoorTab.liked, prefs: {
        'nebula_liked': saved(songs),
        'nebula_playlists': playlists({
          'Road': [songs[0]]
        }),
      });
      await t.tap(find.bySemanticsLabel('Play'));
      await rest(t);
      expect(player.did, ['play Kesariya']);
      expect(titles(player.queue!), titles(songs));
      expect(titles(box(t).read(upcomingProvider)), titles(songs.skip(1)));
      expect(titles(box(t).read(playQueueProvider)(songs[0])), titles(songs));
    });

    testWidgets('Shuffle turns shuffle on, Play off again', (t) async {
      await start(t,
          tab: NoorTab.history, prefs: {'nebula_history': saved(songs)});
      Future<Object?> mode() async =>
          (await SharedPreferences.getInstance()).get('noor_play_mode');
      final c = box(t);
      expect(c.read(playingListProvider), isNull);
      await t.tap(labelled('Shuffle').first);
      await rest(t);
      expect(player.did, hasLength(1));
      expect(player.queue!.toSet(), songs.toSet());
      expect(c.read(playingListProvider)!.id, PlayingList.history);
      expect(await mode(), 'shuffle');
      await t.tap(find.bySemanticsLabel('Play'));
      await rest(t);
      expect(player.did.last, 'play Kesariya');
    });

    testWidgets('a deleted song leaves the list that plays', (t) async {
      await start(t, tab: NoorTab.liked, prefs: {'nebula_liked': saved(songs)});
      final c = box(t);
      await t.tap(find.bySemanticsLabel('Play'));
      await rest(t);
      await c.read(songActionsProvider).deleteEverywhere(songs[2]);
      await rest(t);
      expect(titles(c.read(playingListProvider)!.songs),
          isNot(contains('Chaleya')));
      expect(titles(c.read(playQueueProvider)(songs[0])),
          isNot(contains('Chaleya')));
    });

    testWidgets('moving a song in the queue also moves it in Liked songs',
        (t) async {
      await start(t, tab: NoorTab.liked, prefs: {'nebula_liked': saved(songs)});
      final c = box(t);
      await t.tap(find.bySemanticsLabel('Play'));
      await rest(t);
      await c.read(songActionsProvider).move(0, 2);
      await rest(t);
      expect(titles(c.read(likedSongsProvider)),
          ['Kesariya', 'Chaleya', 'Satranga', 'Raataan', 'Lahore']);
      expect(titles(c.read(playingListProvider)!.songs),
          titles(c.read(likedSongsProvider)));
    });

    testWidgets('a song tapped in another list ends it', (t) async {
      await start(t, tab: NoorTab.liked, prefs: {
        'nebula_liked': saved(songs),
        'nebula_history': saved([songs[1], songs[0]])
      });
      await t.tap(find.bySemanticsLabel('Play'));
      await rest(t);
      box(t).read(libraryTabProvider.notifier).state = NoorTab.history;
      await rest(t);
      await t.tap(row('Raataan'));
      await rest(t);
      expect(box(t).read(playingListProvider), isNull);
    });
  });

  testWidgets('holding a liked song and dragging it moves it', (t) async {
    await start(t, tab: NoorTab.liked, prefs: {'nebula_liked': saved(songs)});
    final g = await t.startGesture(t.getCenter(row('Raataan')));
    await t.pump(const Duration(milliseconds: 320));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(0, 14.5));
      await t.pump(const Duration(milliseconds: 40));
    }
    await g.up();
    await rest(t);
    expect(titles(box(t).read(likedSongsProvider)),
        ['Kesariya', 'Chaleya', 'Satranga', 'Raataan', 'Lahore']);
  });

  group('editing', () {
    testWidgets('× removes an album, Undo puts it back in its place',
        (t) async {
      await start(t, prefs: {'noor_saved_albums': albums(4)});
      expect(labelled('Remove'), findsNothing);
      await t.tap(labelled('Edit'));
      await rest(t);
      await t.tap(labelled('Remove Album number 1'));
      await rest(t);
      expect(
          gridNames(t), ['Album number 0', 'Album number 2', 'Album number 3']);
      expect(find.text('Removed'), findsOneWidget);
      await t.tap(find.text('Undo'));
      await rest(t);
      expect(gridNames(t), [for (var i = 0; i < 4; i++) 'Album number $i']);
      await t.tap(labelled('Done'));
      await rest(t);
      expect(labelled('Remove'), findsNothing);
    });

    testWidgets('a playlist comes back with its songs', (t) async {
      await start(t, tab: NoorTab.playlists, prefs: {
        'nebula_playlists': playlists({
          'Road': [songs[0]],
          'Bollywood': [songs[1], songs[2]],
          'English': []
        })
      });
      expect(gridNames(t), ['Road', 'Bollywood', 'English', 'New playlist']);
      expect(find.text('2 songs'), findsOneWidget);
      await t.tap(labelled('Edit'));
      await rest(t);
      expect(gridNames(t), ['Road', 'Bollywood', 'English']);
      await t.tap(labelled('Remove Bollywood'));
      await rest(t);
      expect(box(t).read(playlistProvider), hasLength(2));
      await t.tap(find.text('Undo'));
      await rest(t);
      expect(gridNames(t), ['Road', 'Bollywood', 'English']);
      expect(titles(box(t).read(playlistProvider)[1].songs),
          ['Raataan', 'Chaleya']);
    });

    testWidgets('holding one and dragging it moves it, and the order is kept',
        (t) async {
      await start(t, prefs: {
        'noor_saved_albums': albums(4),
        'noor_home_order': '["fav","hist"]'
      });
      await t.tap(labelled('Edit'));
      await rest(t);
      final to = t.getCenter(find.text('Album number 3')) - const Offset(0, 90);
      final from =
          t.getCenter(find.text('Album number 0')) - const Offset(0, 90);
      final g = await t.startGesture(from);
      await t.pump(const Duration(milliseconds: 320));
      for (var i = 1; i <= 12; i++) {
        await g.moveTo(Offset.lerp(from, to, i / 12)!);
        await t.pump(const Duration(milliseconds: 40));
      }
      await g.up();
      await rest(t);
      expect(gridNames(t).last, 'Album number 0');
      final order = box(t).read(homeOrderProvider);
      expect(order.last, 'hist', reason: 'the old order of lists stays');
      expect(order.indexOf('MPREb_album0'), 3);
      expect(t.takeException(), isNull);
    });
  });

  group('an album', () {
    AlbumPage page(AlbumRef a) => AlbumPage(album: a, tracks: songs);
    testWidgets('plays on from the song tapped, and can be kept', (t) async {
      await start(t, prefs: {'noor_saved_albums': albums(1)}, page: page);
      await t.tap(find.text('Album number 0'));
      await rest(t);
      expect(find.text('Album'), findsOneWidget);
      expect(find.text('2010, 5 songs'), findsOneWidget);
      await t.ensureVisible(row('Raataan'));
      await t.tap(row('Raataan'));
      await rest(t);
      expect(player.did, ['play Raataan']);
      expect(titles(player.queue!), titles(songs));
      expect(box(t).read(playingListProvider)!.title, 'Album number 0');
      await t.drag(find.byType(CustomScrollView).last, const Offset(0, 600));
      await rest(t);
      await t.tap(labelled('Keep in Albums'));
      await rest(t);
      expect(find.text('Removed from Albums'), findsOneWidget);
      expect(box(t).read(savedAlbumsProvider), isEmpty);
    });
    testWidgets('that cannot be loaded says so', (t) async {
      await start(t, prefs: {'noor_saved_albums': albums(1)});
      await t.tap(find.text('Album number 0'));
      await rest(t);
      expect(find.text('Could not reach YouTube Music.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });
  });

  testWidgets('a playlist: its songs, and how to fill an empty one', (t) async {
    await start(t, tab: NoorTab.playlists, prefs: {
      'nebula_playlists': playlists({'Road Trip': songs, 'Empty': []})
    });
    await t.tap(find.text('Road Trip'));
    await rest(t);
    expect(find.text('Playlist'), findsOneWidget);
    expect(find.text('5 songs'), findsOneWidget);
    await t.tap(find.text('Play'));
    await rest(t);
    expect(player.did, ['play Kesariya']);
    expect(titles(box(t).read(upcomingProvider)), titles(songs.skip(1)));
    await t.tap(labelled('Back'));
    await rest(t);
    await t.tap(find.text('Empty'));
    await rest(t);
    expect(find.text('Swipe any song left to add it here.'), findsOneWidget);
  });

  testWidgets('5,000 liked songs open and scroll as fast as 300', (t) async {
    // How long opening and scrolling take. Compared with a short list, so a
    // busy computer slows both and only a list that is really slower fails.
    Future<int> time(int n) async {
      await t.pumpWidget(const SizedBox());
      await start(t, prefs: {
        'nebula_liked': saved([
          for (var i = 0; i < n; i++)
            Song(
                videoId: 'v${i.toString().padLeft(10, '0')}',
                title: 'Song number $i',
                artist: 'Artist ${i % 97}',
                thumbnailUrl: '')
        ])
      });
      final w = Stopwatch()..start();
      await t.tapAt(const Offset(275, 138)); // its thin line
      await t.pump();
      expect(find.text('$n songs'), findsOneWidget);
      expect(find.byType(NoorSongRow).evaluate().length, lessThan(30));
      for (var i = 0; i < 20; i++) {
        await t.drag(find.byType(CustomScrollView).last, const Offset(0, -600));
        await t.pump();
      }
      expect(find.byType(NoorSongRow).evaluate().length, lessThan(30));
      return w.elapsedMilliseconds;
    }

    await time(300); // the first one also warms up
    var short = await time(300), long = await time(5000);
    for (var again = 0; again < 2 && long > short * 1.6; again++) {
      short = math.max(short, await time(300));
      long = math.min(long, await time(5000));
    }
    expect(long, lessThan(short * 1.6 + 100), reason: '$long, $short ms');
  });

  for (final size in const [Size(280, 653), Size(800, 1280)]) {
    testWidgets('fits ${size.width.round()} with large text', (t) async {
      await start(t,
          size: size,
          text: 1.35,
          playing: on(songs[0]),
          page: (a) => AlbumPage(album: a, tracks: songs),
          prefs: {
            'noor_saved_albums': albums(6),
            'nebula_liked': saved(songs),
            'nebula_playlists': playlists({'Road Trip': songs})
          });
      for (final tab in NoorTab.values) {
        box(t).read(libraryTabProvider.notifier).state = tab;
        await rest(t);
        expect(t.takeException(), isNull, reason: tab.name);
      }
      box(t).read(libraryTabProvider.notifier).state = NoorTab.albums;
      await rest(t);
      await t.tap(labelled('Edit'));
      await rest(t);
      expect(t.takeException(), isNull);
      await t.tap(labelled('Done'));
      await rest(t);
      await t.tap(find.text('Album number 0'));
      await rest(t);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('what TalkBack taps is big enough', (t) async {
    final view = t.ensureSemantics();
    await start(t,
        prefs: {'noor_saved_albums': albums(4), 'nebula_liked': saved(songs)});
    await t.tap(labelled('Edit'));
    await rest(t);
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    box(t).read(libraryTabProvider.notifier).state = NoorTab.liked;
    await rest(t);
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    view.dispose();
  });
}
