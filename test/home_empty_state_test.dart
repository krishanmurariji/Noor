import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noor/providers/home_order_provider.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:noor/screens/home_screen.dart';
import 'package:noor/screens/mini_player.dart';
import 'package:noor/theme/noor_song_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'search_filter_test.dart' show FakePlayer;

Future<void> openHome(WidgetTester t, Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  t.view.physicalSize = const Size(411, 915);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [playerProvider.overrideWith((ref) => FakePlayer())],
    child: const MaterialApp(home: HomeScreen()),
  ));
}

const _song = {
  'videoId': 'abcdefghijk',
  'title': 'Saved Song',
  'artist': 'Someone',
  'thumbnailUrl': ''
};

void main() {
  const first = 'No song available';

  testWidgets(
      'new install: the three cards and "No song available", no bottom card',
      (t) async {
    await openHome(t, {});
    expect(find.text(first), findsNothing); // not before the library is read
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text(first), findsOneWidget);
    expect(find.byIcon(Icons.music_off_rounded), findsOneWidget);
    // Only the open card's name, under the slider; the cards show icons.
    // My History comes first now; My Favorites is the card beside it.
    expect(find.text('My History'), findsOneWidget);
    expect(find.text('My Favorites'), findsNothing);
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    expect(find.text('Saved Song'), findsNothing);
    expect(
        find.descendant(
            of: find.byType(MiniPlayer), matching: find.byType(Text)),
        findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'saved history: opens on My History, never flashes the empty message',
      (t) async {
    await openHome(t, {
      'nebula_history': jsonEncode([_song])
    });
    expect(find.text(first), findsNothing);
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text(first), findsNothing);
    await t.pump(const Duration(milliseconds: 1500));
    expect(find.widgetWithText(NoorSongCard, 'Saved Song'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'after a restart the last played song waits, paused, in the bottom card',
      (t) async {
    await openHome(t, {'noor_last_played': jsonEncode(_song)});
    await t.pump(const Duration(milliseconds: 100));
    expect(
        find.descendant(
            of: find.byType(MiniPlayer), matching: find.text('Saved Song')),
        findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('tapping a side card opens it and shows its songs', (t) async {
    final other = Map<String, Object>.from(_song)
      ..['videoId'] = 'zzzzzzzzzzz'
      ..['title'] = 'Loved Song';
    await openHome(t, {
      'nebula_history': jsonEncode([_song]),
      'nebula_liked': jsonEncode([other]),
    });
    await t.pump(const Duration(milliseconds: 1500));
    // Opens on My History (first), then the favorites card beside it.
    expect(find.widgetWithText(NoorSongCard, 'Saved Song'), findsOneWidget);
    await t.tap(find.byIcon(Icons.favorite_rounded));
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.widgetWithText(NoorSongCard, 'Loved Song'), findsOneWidget);
    expect(find.widgetWithText(NoorSongCard, 'Saved Song'), findsNothing);
  });

  testWidgets('search opens from the icon, shows the watermark, and closes',
      (t) async {
    await openHome(t, {});
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.bySemanticsLabel('Search'));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(TextField), findsOneWidget);
    // The filters now sit behind the settings button, which says so.
    expect(find.bySemanticsLabel('Search filters'), findsOneWidget);
    expect(find.bySemanticsLabel('Noor'), findsWidgets); // the faded mark
    expect(find.text(first), findsNothing);
    await t.tap(find.bySemanticsLabel('Close search'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(TextField), findsNothing);
    expect(find.text(first), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('back closes search instead of leaving Home', (t) async {
    await openHome(t, {});
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.bySemanticsLabel('Search'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(TextField), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(TextField), findsNothing);
  });

  test('the Library has the three default cards; playlists are in Albums', () {
    final cats =
        homeCategories(liked: [], history: [], onDevice: [], playlists: [
      const Playlist(id: 'p', name: 'Empty one'),
    ]);
    expect(homeTabCards(cats, HomeTab.library).map((c) => c.title),
        ['My History', 'My Favorites', 'My Music']);
    expect(
        homeTabCards(cats, HomeTab.albums).map((c) => c.title), ['Empty one']);
    expect(homeTabCards(cats, HomeTab.singers), isEmpty);
  });

  test('Albums: each saved album first, then every playlist; Singers apart',
      () {
    const album = AlbumRef(id: 'MPREb_p9UzAek29Dn', title: 'KING');
    const singer = ArtistRef(id: 'UCDxKh1gFWeYsqePvgVzmPoQ', name: 'Arijit');
    final cats = homeCategories(
        liked: [],
        history: [],
        onDevice: [],
        playlists: [const Playlist(id: 'p', name: 'Road')],
        savedAlbums: [album],
        savedSingers: [singer]);
    expect(homeTabCards(cats, HomeTab.albums).map((c) => c.title),
        ['KING', 'Road']);
    expect(homeTabCards(cats, HomeTab.singers).map((c) => c.title), ['Arijit']);
    expect(homeTabCards(cats, HomeTab.library), hasLength(3));
  });

  test('arranging one slider leaves the others\' places alone', () {
    // Saved: Library arranged, then a playlist order.
    final saved = ['music', 'hist', 'fav', 'q', 'p'];
    // Arranging only the Albums slider: p before q.
    expect(
        mergeHomeOrder(saved, ['p', 'q']), ['p', 'q', 'music', 'hist', 'fav']);
    // Arranging only the Library: fav first.
    expect(mergeHomeOrder(saved, ['fav', 'music', 'hist']),
        ['fav', 'music', 'hist', 'q', 'p']);
    final cats = homeCategories(
        liked: [],
        history: [],
        onDevice: [],
        playlists: [
          const Playlist(id: 'p', name: 'P'),
          const Playlist(id: 'q', name: 'Q')
        ],
        order: mergeHomeOrder(saved, ['fav', 'music', 'hist']));
    expect(homeTabCards(cats, HomeTab.library).map((c) => c.id),
        ['fav', 'music', 'hist']);
    expect(homeTabCards(cats, HomeTab.albums).map((c) => c.id), ['q', 'p']);
  });

  test('the slider follows the order the user arranged; new playlists go last',
      () {
    final cats = homeCategories(
        liked: [],
        history: [],
        onDevice: [],
        playlists: [
          const Playlist(id: 'p', name: 'Road'),
          const Playlist(id: 'q', name: 'New')
        ],
        order: [
          'p',
          'music',
          'hist',
          'fav'
        ]);
    // Playlists are in the Albums slider, the rest in Library.
    expect(homeTabCards(cats, HomeTab.library).map((c) => c.id),
        ['music', 'hist', 'fav']);
    expect(homeTabCards(cats, HomeTab.albums).map((c) => c.id), ['p', 'q']);
  });

  Future<void> frames(WidgetTester t, int n) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<ProviderContainer> home(WidgetTester t) async {
    await openHome(t, {
      'nebula_playlists': jsonEncode([
        {
          'id': 'p1',
          'name': 'Road Trip',
          'songs': [_song]
        }
      ]),
    });
    await frames(t, 10);
    return ProviderScope.containerOf(t.element(find.byType(HomeScreen)));
  }

  /// Switches the switch on top to [tab].
  Future<void> goTo(WidgetTester t, HomeTab tab) async {
    await t.tap(find.byKey(ValueKey('home-tab-${tab.name}')));
    await frames(t, 8);
  }

  /// Holds [icon]'s card long enough to pick it up.
  Future<TestGesture> pickUp(WidgetTester t, IconData icon) async {
    final g = await t.startGesture(t.getCenter(find.byIcon(icon).first));
    await frames(t, 5);
    return g;
  }

  testWidgets(
      'holding a card: it stays under the finger, the others gather round it narrow',
      (t) async {
    await home(t);
    final where = t.getCenter(find.byIcon(Icons.history_rounded));
    final g = await pickUp(t, Icons.history_rounded);
    await frames(t, 6);
    // Only this slider's cards gather: the Library's three.
    for (final icon in [
      Icons.history_rounded,
      Icons.favorite_rounded,
      Icons.download_done_rounded,
    ]) {
      expect(find.byIcon(icon), findsWidgets);
    }
    expect(find.byIcon(Icons.queue_music_rounded), findsNothing);
    // The card being held is drawn under the finger, not moved away.
    final lifted = t.getCenter(find.byIcon(Icons.history_rounded).last);
    expect((lifted.dx - where.dx).abs(), lessThan(30));
    expect(find.text('Drag to a new place, let go to finish'), findsOneWidget);
    expect(find.text('Done'), findsNothing); // no button: letting go finishes
    await g.up();
    await frames(t, 6);
    expect(find.text('Drag to a new place, let go to finish'), findsNothing);
    expect(find.text('My History'), findsOneWidget); // back to the open card
  });

  testWidgets('drag over another card to swap places; letting go keeps it',
      (t) async {
    final c = await home(t);
    final g = await pickUp(t, Icons.download_done_rounded);
    await frames(t, 6);
    await g.moveTo(t.getCenter(find.byIcon(Icons.history_rounded).first));
    await frames(t, 3);
    await g.up();
    await frames(t, 6);
    expect(c.read(homeOrderProvider).first, 'music');
  });

  testWidgets(
      'a playlist let go over the delete notch at the top is swallowed and deleted; Undo brings it back',
      (t) async {
    final c = await home(t);
    await goTo(t, HomeTab.albums);
    expect(find.text('Drag here to delete').hitTestable(), findsNothing);
    final g = await pickUp(t, Icons.queue_music_rounded);
    await g.moveBy(const Offset(0, -10));
    await frames(t, 4);
    final zone = find.text('Drag here to delete');
    expect(zone.hitTestable(), findsOneWidget); // faint, at the top
    expect(t.getRect(zone).top, lessThan(140));
    // The drop hangs from the top with a real delete icon in it.
    expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
    expect(t.getRect(find.byIcon(Icons.delete_outline_rounded)).top,
        lessThan(t.getRect(zone).top));
    await g.moveTo(t.getCenter(zone));
    await frames(t, 3);
    expect(find.text('Let go to delete'), findsOneWidget); // turned red
    await frames(t, 6);
    expect(find.byIcon(Icons.delete_rounded), findsOneWidget); // filled bin
    await g.up();
    await frames(t, 12); // drawn up into the drop and gone
    expect(c.read(playlistProvider), isEmpty);
    // The message: a pill at the bottom of the screen, all of it to be seen,
    // with Undo. (At the top until the new frame; design/noor-v3/SPEC.md 2.)
    expect(find.text('"Road Trip" deleted'), findsOneWidget);
    final said = t.getRect(find.text('"Road Trip" deleted'));
    final screen = t.getSize(find.byType(MaterialApp));
    expect(said.top, greaterThan(screen.height - 80));
    expect(said.bottom, lessThan(screen.height - 22));
    await t.tap(find.text('Undo'));
    await frames(t, 6);
    expect(c.read(playlistProvider).single.name, 'Road Trip');
  });

  testWidgets('My History, Favorites and Music cannot be deleted', (t) async {
    await home(t);
    final g = await pickUp(t, Icons.download_done_rounded);
    await g.moveBy(const Offset(0, -10));
    await frames(t, 4);
    expect(find.text('Drag here to delete').hitTestable(), findsNothing);
    await g.up();
    await frames(t, 4);
  });

  testWidgets(
      'held at the edge, the slider scrolls on to its end and the card goes there',
      (t) async {
    await openHome(t, {
      'nebula_playlists': jsonEncode([
        for (var i = 0; i < 12; i++)
          {
            'id': 'p$i',
            'name': 'List $i',
            'songs': [_song]
          }
      ]),
    });
    await frames(t, 10);
    await goTo(t, HomeTab.albums);
    final c = ProviderScope.containerOf(t.element(find.byType(HomeScreen)));
    final before = [...c.read(homeOrderProvider)];
    // Opens on the first list with songs (List 0). The slider loops, so
    // the last list (List 11) is the strip before it and List 1 after it.
    final g = await t.startGesture(
        t.getCenter(find.byIcon(Icons.queue_music_rounded).at(1)));
    await frames(t, 5);
    await frames(t, 6);
    final scroll = find.descendant(
        of: find.byType(HomeScreen),
        matching: find.byWidgetPredicate((w) =>
            w is SingleChildScrollView &&
            w.scrollDirection == Axis.horizontal));
    final ctrl = t.widget<SingleChildScrollView>(scroll.first).controller!;
    expect(ctrl.offset, 0);
    // Carry it to the right edge of the screen and hold it there.
    final y = t.getCenter(find.byIcon(Icons.queue_music_rounded).last).dy;
    await g.moveTo(Offset(405, y));
    for (var i = 0; i < 120; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(ctrl.offset, ctrl.position.maxScrollExtent); // all the way
    expect(ctrl.offset, greaterThan(0));
    await g.up();
    await frames(t, 6);
    final order = c.read(homeOrderProvider);
    expect(order, isNot(before));
    expect(order.last, 'p0'); // the held list went to the very end
  });

  /// Home with YouTube Music unreachable (its saved cards then show the
  /// "could not open" message instead of reaching the network).
  Future<ProviderContainer> homeOffline(
      WidgetTester t, Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    t.view.physicalSize = const Size(411, 915);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        playerProvider.overrideWith((ref) => FakePlayer()),
        ytMusicProvider.overrideWithValue(YtMusicService(
            client: MockClient((_) async => http.Response('', 503)))),
      ],
      child: const MaterialApp(home: HomeScreen()),
    ));
    await frames(t, 10);
    return ProviderScope.containerOf(t.element(find.byType(HomeScreen)));
  }

  const album = {
    'id': 'MPREb_p9UzAek29Dn',
    'title': 'KING',
    'kind': 'Album',
    'year': '',
    'cover': '',
    'artist': 'Arijit Singh'
  };
  const singer = {
    'id': 'UCDxKh1gFWeYsqePvgVzmPoQ',
    'name': 'Arijit Singh',
    'photo': ''
  };
  const playlist = {
    'nebula_playlists': '[{"id":"p1","name":"Road Trip","songs":[]}]'
  };

  testWidgets('the switch: each slider shows only its own cards', (t) async {
    await homeOffline(t, {
      ...playlist,
      'noor_saved_albums': jsonEncode([album]),
      'noor_saved_singers': jsonEncode([singer]),
    });
    // Library: the three built-in cards, nothing else.
    expect(find.text('My History'), findsOneWidget);
    expect(find.byIcon(Icons.history_rounded), findsWidgets);
    expect(find.byIcon(Icons.queue_music_rounded), findsNothing);
    expect(find.byIcon(Icons.album_rounded), findsNothing);
    expect(find.byIcon(Icons.mic_external_on_rounded), findsNothing);

    await goTo(t, HomeTab.albums); // saved albums, then playlists
    expect(find.byIcon(Icons.album_rounded), findsOneWidget);
    expect(find.byIcon(Icons.queue_music_rounded), findsOneWidget);
    expect(find.byIcon(Icons.history_rounded), findsNothing);
    expect(find.byIcon(Icons.mic_external_on_rounded), findsNothing);
    expect(find.text('KING'), findsOneWidget);

    await goTo(t, HomeTab.singers);
    expect(find.byIcon(Icons.mic_external_on_rounded), findsOneWidget);
    expect(find.byIcon(Icons.album_rounded), findsNothing);
    expect(find.byIcon(Icons.queue_music_rounded), findsNothing);
    expect(find.text('Arijit Singh'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('an empty Albums or Singers slider says so', (t) async {
    await homeOffline(t, {});
    await goTo(t, HomeTab.albums);
    expect(find.text('No albums or playlists yet'), findsWidgets);
    await goTo(t, HomeTab.singers);
    expect(find.text('No singers yet'), findsWidgets);
    await goTo(t, HomeTab.library);
    expect(find.text('My History'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('each slider remembers the card it was left on', (t) async {
    await homeOffline(t, playlist);
    await t.fling(
        find.byIcon(Icons.history_rounded), const Offset(-300, 0), 1000);
    await frames(t, 8);
    expect(find.text('My Favorites'), findsOneWidget);
    await goTo(t, HomeTab.albums);
    expect(find.text('Road Trip'), findsOneWidget);
    await goTo(t, HomeTab.library);
    expect(find.text('My Favorites'), findsOneWidget); // not My History
  });

  testWidgets('the slider loops: past the last card is the first, and back',
      (t) async {
    await homeOffline(t, {});
    expect(find.text('My History'), findsOneWidget);
    // Swipe right on the first card: round to the last.
    await t.fling(
        find.byIcon(Icons.history_rounded), const Offset(300, 0), 1000);
    await frames(t, 8);
    expect(find.text('My Music'), findsOneWidget);
    // Swipe left on the last card: round to the first.
    await t.fling(find.byIcon(Icons.download_done_rounded).first,
        const Offset(-300, 0), 1000);
    await frames(t, 8);
    expect(find.text('My History'), findsOneWidget);
    // Three cards: both neighbours are always showing as narrow strips.
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    expect(find.byIcon(Icons.download_done_rounded), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a saved album dropped on the notch is unsaved; Undo saves it',
      (t) async {
    final c = await homeOffline(t, {
      'noor_saved_albums': jsonEncode([album])
    });
    await goTo(t, HomeTab.albums);
    final g = await pickUp(t, Icons.album_rounded);
    await g.moveBy(const Offset(0, -10));
    await frames(t, 4);
    final zone = find.text('Drag here to delete');
    expect(zone.hitTestable(), findsOneWidget);
    await g.moveTo(t.getCenter(zone));
    await frames(t, 9);
    await g.up();
    await frames(t, 12);
    expect(c.read(savedAlbumsProvider), isEmpty);
    expect(find.text('"KING" deleted'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await frames(t, 6);
    expect(c.read(savedAlbumsProvider).single.title, 'KING');
  });

  testWidgets(
      'a saved singer dropped on the notch is removed; Undo saves again',
      (t) async {
    final c = await homeOffline(t, {
      'noor_saved_singers': jsonEncode([singer])
    });
    await goTo(t, HomeTab.singers);
    final g = await pickUp(t, Icons.mic_external_on_rounded);
    await g.moveBy(const Offset(0, -10));
    await frames(t, 4);
    await g.moveTo(t.getCenter(find.text('Drag here to delete')));
    await frames(t, 9);
    await g.up();
    await frames(t, 12);
    expect(c.read(savedSingersProvider), isEmpty);
    expect(find.text('"Arijit Singh" removed'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await frames(t, 6);
    expect(c.read(savedSingersProvider).single.name, 'Arijit Singh');
  });

  testWidgets('arranging Albums does not disturb the Library\'s order',
      (t) async {
    final c = await homeOffline(t, {
      ...playlist,
      'noor_home_order': jsonEncode(['music', 'hist', 'fav']),
    });
    await goTo(t, HomeTab.albums);
    final g = await pickUp(t, Icons.queue_music_rounded);
    await frames(t, 4);
    await g.up();
    await frames(t, 6);
    expect(c.read(homeOrderProvider),
        containsAllInOrder(['music', 'hist', 'fav']));
    expect(c.read(homeOrderProvider), contains('p1'));
  });
}
