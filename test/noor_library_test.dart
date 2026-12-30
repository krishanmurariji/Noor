import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/home_order_provider.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/list_song_provider.dart';
import 'package:noor/providers/library_shows_provider.dart';
import 'package:noor/providers/local_music_provider.dart';
import 'package:noor/providers/now_playing_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/queue_rules.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/providers/song_actions_provider.dart';
import 'package:noor/screens/noor_library.dart';
import 'package:noor/screens/noor_stage_scope.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:noor/theme/noor_artwork.dart';
import 'package:noor/widgets/noor3/card_slider.dart';
import 'package:noor/widgets/noor3/song_row.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/noor_frame.dart';

/// The Library: its cards, what they open, and playing from them.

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

/// Everything the Library can show, switched on.
const everything = {
  'noor_library_shows': '{"history":true,"phone":true}',
};

Future<void> start(WidgetTester t,
    {String? tab,
    NebulaPlayerState playing = const NebulaPlayerState(),
    Map<String, Object> prefs = const {},
    bool all = true,
    LocalMusicState music = const LocalMusicState(),
    AlbumPage Function(AlbumRef)? page,
    Size size = const Size(393, 852),
    double text = 1}) async {
  await startApp(t,
      playing: playing,
      prefs: {if (all) ...everything, ...prefs},
      size: size,
      text: text,
      realPages: true,
      overrides: [
        libraryOpenProvider.overrideWith((ref) => tab),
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
NoorCardSlider slider(WidgetTester t) =>
    t.widget<NoorCardSlider>(find.byType(NoorCardSlider));
List<String> cards(WidgetTester t) => [for (final i in slider(t).items) i.name];
String open(WidgetTester t) => slider(t).items[slider(t).open].name;

/// What TalkBack reads after the name of the open card.
String says(WidgetTester t) => slider(t).items[slider(t).open].line;

Rect card(WidgetTester t, String name) => t.getRect(find
    .descendant(
        of: find.byType(NoorCardSlider), matching: find.bySemanticsLabel(name))
    .last);

/// The part of it that is on the screen, to tap the next one.
Offset seen(WidgetTester t, String name) {
  final r = card(t, name);
  return Offset(r.left + 10, r.top + 40);
}

String cardId(WidgetTester t, String name) =>
    slider(t).items.firstWhere((i) => i.name == name).id;

void main() {
  setUpAll(realLetters);

  group('what it shows', () {
    final some = {
      'nebula_history': saved(songs),
      'nebula_liked': saved(songs.sublist(0, 2)),
      'nebula_playlists': playlists({'Road': songs.sublist(0, 3), 'Empty': []}),
      'noor_saved_albums': albums(1),
    };

    testWidgets('liked songs, playlists and albums; nothing without songs',
        (t) async {
      await start(t, all: false, prefs: some);
      expect(cards(t), ['Liked songs', 'Road', 'Album number 0']);
    });

    testWidgets('a first like does not turn the page to Liked songs',
        (t) async {
      await start(t, all: false, prefs: {...some}..remove('nebula_liked'));
      expect(open(t), 'Road');
      final at = t.getTopLeft(row(songs[1].title)) + const Offset(140, 30);
      await t.tapAt(at);
      await t.pump(const Duration(milliseconds: 90));
      await t.tapAt(at);
      await rest(t);
      expect(cards(t), ['Liked songs', 'Road', 'Album number 0']);
      expect(open(t), 'Road');
    });

    testWidgets('on a new phone: what will be here, and no question',
        (t) async {
      await start(t, all: false);
      expect(find.byType(NoorCardSlider), findsNothing);
      expect(find.text('Nothing here yet'), findsOneWidget);
      expect(find.text('Allow access'), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('a switch for each in Settings; it is kept', (t) async {
      await start(t, all: false, prefs: some);
      await openPage(t, NoorPage.settings);
      await t.tap(find.text('Choose what it shows'));
      await rest(t);
      for (final part in [LibraryPart.history, LibraryPart.albums]) {
        await t.tap(find.byKey(ValueKey('shows-${part.name}')));
        await rest(t, 2);
      }
      await back(t);
      await back(t);
      expect(cards(t), ['History', 'Liked songs', 'Road']);
      // Only hidden: the album is still kept.
      expect(box(t).read(savedAlbumsProvider), hasLength(1));
      final p = await SharedPreferences.getInstance();
      expect(jsonDecode(p.getString('noor_library_shows')!),
          containsPair('albums', false));
    });

    testWidgets('a broken choice is as on a new phone', (t) async {
      await start(t, prefs: {...some, 'noor_library_shows': '{"history":'});
      expect(cards(t), ['Liked songs', 'Road', 'Album number 0']);
    });

    testWidgets(
        'a playlist whose last song goes, goes too; Undo brings it back',
        (t) async {
      await start(t, tab: 'p0', prefs: {
        'nebula_playlists': playlists({
          'Road': [songs[0]]
        })
      });
      expect(cards(t), contains('Road'));
      final done =
          await box(t).read(songActionsProvider).deleteEverywhere(songs[0]);
      await rest(t);
      expect(cards(t), isNot(contains('Road')));
      await done.undo!();
      await rest(t);
      expect(cards(t), contains('Road'));
    });
  });

  testWidgets('a new phone: one wide card, Local music, and what to do',
      (t) async {
    await start(t);
    expect(cards(t), ['Local music']);
    expect(card(t, 'Local music').width, closeTo(393 - 40, 1));
    expect(find.text('Nothing here yet'), findsOneWidget);
    await t.tap(find.text('Allow access'));
    expect(local.asked, 1);
    expect(labelled('Settings'), findsNothing, reason: 'it is on Singers');
  });

  testWidgets(
      'only lists with something in them; a tap or a swipe on it opens one, '
      'and the open one is remembered', (t) async {
    await start(t, prefs: {
      'nebula_history': saved(songs),
      'nebula_liked': saved(songs.sublist(0, 2)),
      'nebula_playlists': playlists({'Road': songs.sublist(0, 3)}),
      'noor_saved_albums': albums(1),
    });
    expect(cards(t),
        ['History', 'Liked songs', 'Local music', 'Road', 'Album number 0']);
    expect(open(t), 'History');
    expect(says(t), '5 songs');
    expect(find.text('5 songs'), findsNothing, reason: 'only the name');
    // It stands at the left, and the next one looks in from the right.
    expect(card(t, 'History').left, closeTo(20, 1));
    expect(card(t, 'History').width, greaterThan(280));
    expect(card(t, 'Liked songs').left, inExclusiveRange(360, 380));
    await t.tapAt(seen(t, 'Liked songs'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(card(t, 'Liked songs').left, inExclusiveRange(21, 360),
        reason: 'it slides');
    await rest(t);
    expect(open(t), 'Liked songs');
    expect(says(t), '2 songs');
    // The cards follow a swipe, round the end.
    for (final (dx, name) in [
      (-80.0, 'Local music'),
      (-80.0, 'Road'),
      (-80.0, 'Album number 0'),
      (-80.0, 'History'),
      (80.0, 'Album number 0'),
      (80.0, 'Road'),
    ]) {
      await t.timedDragFrom(const Offset(200, 200), Offset(dx, 0),
          const Duration(milliseconds: 200));
      await rest(t);
      expect(open(t), name);
    }
    await openPage(t, NoorPage.singers);
    await openPage(t, NoorPage.library);
    expect(open(t), 'Road');
    // Under them a swipe never opens another list: a song shows its actions.
    for (final dx in [-200.0, 200.0]) {
      await t.timedDragFrom(const Offset(250, 700), Offset(dx, 0),
          const Duration(milliseconds: 200));
      await rest(t);
      expect(open(t), 'Road');
    }
    await t.timedDrag(row('Raataan'), const Offset(-160, 0),
        const Duration(milliseconds: 300));
    await rest(t);
    expect(open(t), 'Road');
    for (final word in ['Queue', 'Playlist', 'Delete']) {
      expect(find.text(word).hitTestable(), findsOneWidget);
    }
  });

  testWidgets('a finger can catch a card on its way and bring it back',
      (t) async {
    await start(t, prefs: {
      'nebula_history': saved(songs),
      'nebula_liked': saved(songs.sublist(0, 2)),
    });
    expect(open(t), 'History');
    // Slowly past the middle: the songs change, and back again.
    final g = await t.startGesture(const Offset(300, 200));
    for (final (by, name) in [(-11.0, 'Liked songs'), (11.0, 'History')]) {
      for (var i = 0; i < 20; i++) {
        await g.moveBy(Offset(by, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(open(t), name);
    }
    await g.up();
    await rest(t);
    // A quick swipe, caught at once.
    await t.timedDragFrom(const Offset(200, 200), const Offset(-80, 0),
        const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 30));
    final catching = await t.startGesture(const Offset(200, 200));
    await catching.moveBy(const Offset(40, 0));
    await catching.moveBy(const Offset(120, 0));
    await t.pump(const Duration(milliseconds: 100));
    await catching.up();
    await rest(t);
    expect(card(t, open(t)).left, closeTo(20, 1),
        reason: 'the songs are those of the card in front');
    expect(t.takeException(), isNull);
  });

  testWidgets('its picture stands behind the top, in black and white',
      (t) async {
    await start(t, tab: 'MPREb_album0', prefs: {
      'nebula_liked': saved(songs),
      'noor_saved_albums': jsonEncode([
        const AlbumRef(
                id: 'MPREb_album0',
                title: 'A',
                coverUrl: 'https://i.ytimg.com/a.jpg')
            .toMap()
      ])
    });
    final behind = find.descendant(
        of: find.byType(ColorFiltered), matching: find.byType(NoorArtwork));
    expect(t.widget<NoorArtwork>(behind).url, 'https://i.ytimg.com/a.jpg');
    expect(t.getRect(behind).right, 393);
    expect(t.getRect(behind).left, greaterThan(20));
    t.takeException();
  });

  group('local music', () {
    const id = NoorList.local;
    testWidgets('opening it looks again whether access was given', (t) async {
      await start(t,
          tab: NoorList.liked, prefs: {'nebula_liked': saved(songs)});
      final before = local.checked;
      await t.tapAt(seen(t, 'Local music'));
      await rest(t);
      expect(open(t), 'Local music');
      expect(local.checked, before + 1);
    });
    testWidgets('blocked: it opens the settings', (t) async {
      await start(t,
          tab: id, music: const LocalMusicState(access: LocalAccess.blocked));
      expect(find.text('Open settings'), findsOneWidget);
    });
    testWidgets('given, but no music', (t) async {
      await start(t,
          tab: id, music: const LocalMusicState(access: LocalAccess.granted));
      expect(find.text('Nothing here yet'), findsOneWidget);
      expect(find.text('Allow access'), findsNothing);
    });
    testWidgets('the songs, and the picture of the first that has one',
        (t) async {
      await start(t,
          tab: id,
          music: LocalMusicState(access: LocalAccess.granted, songs: [
            songs[0],
            const Song(
                videoId: 'l7',
                title: 'Raataan',
                artist: 'Jubin',
                thumbnailUrl: 'localart://7')
          ]));
      expect(says(t), '2 songs');
      expect(slider(t).items.single.url, 'localart://7');
      expect(row('Kesariya'), findsOneWidget);
    });
  });

  testWidgets('a card shows the song played last from its list', (t) async {
    await start(t, prefs: {
      'nebula_history': saved(songs),
      'nebula_liked': saved(songs.sublist(0, 3)),
      'noor_list_songs': jsonEncode({'liked': songs[2].videoId}),
    });
    String picture(String name) =>
        slider(t).items.firstWhere((i) => i.name == name).url;
    expect(picture('Liked songs'), songs[2].thumbnailUrl);
    expect(picture('History'), songs[0].thumbnailUrl);
    await box(t).read(listSongsProvider.notifier).played(songs[1]);
    await rest(t);
    expect(picture('Liked songs'), songs[1].thumbnailUrl);
  });

  testWidgets('a card opens for its button as it comes to the front',
      (t) async {
    await start(t, prefs: {
      'nebula_history': saved(songs),
      'nebula_liked': saved(songs.sublist(0, 2)),
    });
    double up(String name) => (t
            .widget<ClipPath>(find
                .descendant(
                    of: find.byWidgetPredicate(
                        (w) => w is Semantics && w.properties.label == name),
                    matching: find.byWidgetPredicate(
                        (w) => w is ClipPath && w.clipper is NoorCardShape))
                .last)
            .clipper! as NoorCardShape)
        .up;
    expect((up('History'), up('Liked songs')), (1, 0));
    // It hangs out of the card a little, and can be tapped as a whole.
    final button = t.getRect(find.bySemanticsLabel('Play'));
    expect(button.size, const Size(48, 48));
    expect(button.bottom, closeTo(card(t, 'History').bottom + 12, .1));
    final g = await t.startGesture(const Offset(300, 180));
    for (var i = 0; i < 9; i++) {
      await g.moveBy(const Offset(-12, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(up('History'), inExclusiveRange(0, 1));
    for (var i = 0; i < 14; i++) {
      await g.moveBy(const Offset(-12, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(up('Liked songs'), greaterThan(0));
    await g.up();
    await rest(t);
    expect((up('History'), up('Liked songs')), (0, 1));
  });

  group('Play', () {
    testWidgets(
        'play the list they stand on, also when a song is in a '
        'playlist', (t) async {
      await start(t, tab: NoorList.liked, prefs: {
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

    testWidgets('after Shuffle it is in order again', (t) async {
      await start(t,
          tab: NoorList.history, prefs: {'nebula_history': saved(songs)});
      Future<Object?> mode() async =>
          (await SharedPreferences.getInstance()).get('noor_play_mode');
      final c = box(t);
      expect(c.read(playingListProvider), isNull);
      expect(labelled('Shuffle'), findsNothing);
      c.read(songActionsProvider).playList(
          PlayingList(id: PlayingList.history, title: 'History', songs: songs),
          shuffle: true);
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
      await start(t,
          tab: NoorList.liked, prefs: {'nebula_liked': saved(songs)});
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
      await start(t,
          tab: NoorList.liked, prefs: {'nebula_liked': saved(songs)});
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

    testWidgets('a song played from another list goes on there', (t) async {
      await start(t, tab: NoorList.liked, prefs: {
        'nebula_liked': saved(songs),
        'nebula_history': saved([songs[1], songs[0]])
      });
      await t.tap(find.bySemanticsLabel('Play'));
      await rest(t);
      box(t).read(libraryOpenProvider.notifier).state = NoorList.history;
      await rest(t);
      await t.tap(playIn(row('Raataan')));
      await rest(t);
      expect(box(t).read(playingListProvider)!.id, PlayingList.history);
      expect(titles(player.queue!), ['Raataan', 'Kesariya']);
    });

    testWidgets(
        'a liked song that is in a playlist too: the queue is that of '
        'the list it was played from', (t) async {
      await start(t, tab: NoorList.liked, prefs: {
        'nebula_liked': saved(songs),
        'nebula_playlists': playlists({
          'Road': [songs[1], song('Only in Road')]
        })
      });
      await t.tap(playIn(row('Raataan')));
      await rest(t);
      expect(titles(player.queue!), titles(songs));
      player.show(NebulaPlayerState(
          song: songs[1],
          queue: player.queue!,
          status: NebulaPlayerStatus.playing));
      await rest(t);
      expect(titles(box(t).read(upcomingProvider)),
          ['Chaleya', 'Satranga', 'Lahore', 'Kesariya']);
      // The same song from the playlist: the songs of the playlist.
      player.show(const NebulaPlayerState());
      box(t).read(libraryOpenProvider.notifier).state = cardId(t, 'Road');
      await rest(t);
      await t.tap(playIn(row('Raataan')));
      await rest(t);
      expect(titles(player.queue!), ['Raataan', 'Only in Road']);
    });
  });

  testWidgets('the songs scroll, the name and the cards stay', (t) async {
    await start(t, tab: NoorList.liked, prefs: {
      'nebula_liked':
          saved([for (var i = 0; i < 40; i++) song('Song $i', 'A')]),
      'nebula_history': saved(songs)
    });
    final top = t.getRect(find.byType(NoorCardSlider));
    await t.drag(row('Song 4'), const Offset(0, -500));
    await rest(t);
    expect(t.getRect(find.byType(NoorCardSlider)), top);
    expect(find.text('Noor'), findsOneWidget);
    // No song shows through between the cards.
    expect(row('Song 0').hitTestable(), findsNothing);
    // Another list begins at its first song.
    box(t).read(libraryOpenProvider.notifier).state = NoorList.history;
    await rest(t);
    box(t).read(libraryOpenProvider.notifier).state = NoorList.liked;
    await rest(t);
    expect(t.getRect(row('Song 0')).top, greaterThan(top.bottom - 14));
  });

  testWidgets('on a very low screen all of it scrolls', (t) async {
    await start(t,
        size: const Size(700, 380),
        tab: NoorList.liked,
        prefs: {'nebula_liked': saved(songs)});
    final top = t.getRect(find.byType(NoorCardSlider));
    await t.drag(find.byType(CustomScrollView).last, const Offset(0, -80));
    await rest(t);
    expect(t.getRect(find.byType(NoorCardSlider)).top, lessThan(top.top));
    expect(t.takeException(), isNull);
  });

  testWidgets('holding a liked song and dragging it moves it', (t) async {
    await start(t, tab: NoorList.liked, prefs: {'nebula_liked': saved(songs)});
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

  group('holding a card', () {
    /// Holds [name], drags it to [to], and lets go unless [look] keeps it.
    Future<void> carry(WidgetTester t, String name, Offset to,
        [void Function()? look]) async {
      final g = await t.startGesture(seen(t, name));
      await t.pump(const Duration(milliseconds: 420));
      await g.moveBy(const Offset(0, -4));
      await rest(t, 9);
      final from = card(t, name).center;
      for (var i = 1; i <= 12; i++) {
        await g.moveTo(Offset.lerp(from, to, i / 12)!);
        await t.pump(const Duration(milliseconds: 40));
      }
      look?.call();
      await g.up();
      await rest(t);
    }

    final some = {
      'nebula_history': saved(songs),
      'nebula_liked': saved(songs),
      'nebula_playlists': playlists({
        'Road': [songs[0]],
        'Bollywood': [songs[1], songs[2]]
      }),
      'noor_home_order': '["gone","hist","fav"]',
    };

    testWidgets('moves it, and the order is kept', (t) async {
      await start(t, prefs: some);
      expect(cards(t),
          ['History', 'Liked songs', 'Local music', 'Road', 'Bollywood']);
      await carry(t, 'Liked songs', const Offset(300, 190), () {
        expect(find.text('Drag here to delete'), findsOneWidget);
      });
      final now = cards(t);
      expect(now.indexOf('Liked songs'), greaterThan(1));
      final order = box(t).read(homeOrderProvider);
      expect(order.first, 'hist');
      expect(order, contains('gone'), reason: 'an unknown one stays');
      expect((await SharedPreferences.getInstance()).get('noor_home_order'),
          isNotNull);
      expect(box(t).read(likedSongsProvider), hasLength(5));
      expect(t.takeException(), isNull);
    });

    testWidgets('dropped at the top a playlist goes, Undo brings it back',
        (t) async {
      await start(t, tab: 'p1', prefs: some);
      final was = cards(t);
      expect(open(t), 'Bollywood');
      await carry(t, 'Bollywood', const Offset(196, 97));
      expect(box(t).read(playlistProvider), hasLength(1));
      expect(open(t), 'Road');
      expect(find.text('Bollywood deleted'), findsOneWidget);
      await t.tap(find.text('Undo'));
      await rest(t);
      expect(cards(t), was);
      expect(titles(box(t).read(playlistProvider)[1].songs),
          ['Raataan', 'Chaleya']);
    });

    testWidgets('an album too; History cannot be deleted', (t) async {
      await start(t,
          tab: 'MPREb_album1',
          prefs: {...some, 'noor_saved_albums': albums(3)});
      final was = cards(t);
      await carry(t, 'Album number 1', const Offset(196, 97));
      expect(box(t).read(savedAlbumsProvider), hasLength(2));
      await t.tap(find.text('Undo'));
      await rest(t);
      expect(cards(t), was);
      box(t).read(libraryOpenProvider.notifier).state = NoorList.history;
      await rest(t);
      await carry(t, 'History', const Offset(196, 97));
      expect(box(t).read(historyProvider), hasLength(5));
      expect(cards(t), contains('History'));
    });
  });

  group('an album', () {
    AlbumPage page(AlbumRef a) => AlbumPage(album: a, tracks: songs);
    testWidgets('its songs, and it plays on from the one tapped', (t) async {
      await start(t,
          tab: 'MPREb_album0',
          prefs: {'noor_saved_albums': albums(1)},
          page: page);
      expect(says(t), 'Album, 2010');
      await t.tap(playIn(row('Raataan')));
      await rest(t);
      expect(player.did, ['play Raataan']);
      expect(titles(player.queue!), titles(songs));
      expect(box(t).read(playingListProvider)!.title, 'Album number 0');
    });
    testWidgets('opened from a singer it can be kept', (t) async {
      await start(t, prefs: {'noor_saved_albums': albums(1)}, page: page);
      openAlbumPage(t.element(find.byType(NoorLibrary)), album(0));
      await rest(t);
      expect(find.text('Album'), findsOneWidget);
      await t.tap(labelled('Keep in Albums'));
      await rest(t);
      expect(find.text('Removed from Albums'), findsOneWidget);
      expect(box(t).read(savedAlbumsProvider), isEmpty);
    });
    testWidgets('that cannot be loaded says so', (t) async {
      await start(t,
          tab: 'MPREb_album0', prefs: {'noor_saved_albums': albums(1)});
      expect(find.text('Could not reach the music server.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });
  });

  testWidgets('a playlist: its songs', (t) async {
    await start(t, tab: 'p0', prefs: {
      'nebula_playlists': playlists({'Road Trip': songs})
    });
    expect(says(t), 'Playlist, 5 songs');
    await t.tap(find.bySemanticsLabel('Play'));
    await rest(t);
    expect(player.did, ['play Kesariya']);
    expect(titles(box(t).read(upcomingProvider)), titles(songs.skip(1)));
  });

  testWidgets('5,000 liked songs open and scroll as fast as 300', (t) async {
    // How long opening and scrolling take. Compared with a short list, so a
    // busy computer slows both and only a list that is really slower fails.
    Future<int> time(int n) async {
      await t.pumpWidget(const SizedBox());
      await start(t, tab: NoorList.local, prefs: {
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
      await t.tapAt(seen(t, 'Liked songs'));
      await t.pump();
      expect(says(t), '$n songs');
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
      for (final item in slider(t).items) {
        box(t).read(libraryOpenProvider.notifier).state = item.id;
        await rest(t);
        expect(t.takeException(), isNull, reason: item.name);
      }
      final g = await t.startGesture(card(t, open(t)).center);
      await t.pump(const Duration(milliseconds: 420));
      await g.moveBy(const Offset(-20, 0));
      await rest(t);
      expect(t.takeException(), isNull);
      await g.up();
      await rest(t);
    });
  }

  testWidgets('what TalkBack taps is big enough', (t) async {
    final view = t.ensureSemantics();
    await start(t,
        prefs: {'noor_saved_albums': albums(4), 'nebula_liked': saved(songs)});
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    box(t).read(libraryOpenProvider.notifier).state = NoorList.liked;
    await rest(t);
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    view.dispose();
  });
}
