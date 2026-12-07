// The singer pages, saved albums and the ways in (search card, the player's
// artist line), against real YouTube Music answers served from fixtures.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/queue_rules.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/screens/home_screen.dart';
import 'package:noor/screens/player_screen.dart';
import 'package:noor/screens/singer_screen.dart';
import 'package:noor/services/song_details.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:noor/widgets/song_details_panel.dart';
import 'package:noor/widgets/song_info_sheet.dart';
import 'package:noor/theme/noor_artwork.dart';
import 'package:noor/theme/noor_play_pause.dart';
import 'package:noor/widgets/album_sleeve.dart';
import 'package:shared_preferences/shared_preferences.dart';

String fx(String name) =>
    File('test/fixtures/ytmusic/$name.json').readAsStringSync();

/// YouTube Music, answering from the saved real answers.
class FakeYtMusic {
  int calls = 0;
  bool down = false;
  late final client = MockClient((req) async {
    calls++;
    if (down) return http.Response('', 503);
    final b = jsonDecode(req.body) as Map<String, dynamic>;
    if (req.url.path.endsWith('/search'))
      return http.Response(fx('artist_search'), 200);
    if (b['continuation'] != null)
      return http.Response(fx('artist_songs_more'), 200);
    final id = b['browseId'] as String;
    if (id.startsWith('UC')) return http.Response(fx('artist_page'), 200);
    if (id.startsWith('VL')) return http.Response(fx('artist_songs'), 200);
    if (id.startsWith('MPRE')) return http.Response(fx('album'), 200);
    return http.Response('{}', 404);
  });
}

class _Player extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  _Player([NebulaPlayerState s = const NebulaPlayerState()]) : super(s);
  final played = <(Song, List<Song>?)>[];
  @override
  Future<void> playSong(Song song, {List<Song>? queue}) async =>
      played.add((song, queue));
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

// A 1×1 picture instead of the network.
final _png = Uint8List.fromList(base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));

const arijit = ArtistRef(id: 'UCDxKh1gFWeYsqePvgVzmPoQ', name: 'Arijit Singh');

Future<(_Player, FakeYtMusic)> pump(WidgetTester t, Widget screen,
    {Map<String, Object> prefs = const {},
    NebulaPlayerState player = const NebulaPlayerState(),
    List<Override> overrides = const []}) async {
  SharedPreferences.setMockInitialValues(prefs);
  NoorArtwork.debugImageFor = (_) => MemoryImage(_png);
  addTearDown(() => NoorArtwork.debugImageFor = null);
  t.view.physicalSize = const Size(411, 891);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final yt = FakeYtMusic();
  final p = _Player(player);
  await t.pumpWidget(ProviderScope(
    overrides: [
      playerProvider.overrideWith((ref) => p),
      ytMusicProvider.overrideWithValue(YtMusicService(client: yt.client)),
      ...overrides,
    ],
    child: MaterialApp(home: screen),
  ));
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  return (p, yt);
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('the singer page: photo, name, top songs, albums, similar',
      (t) async {
    final (p, _) = await pump(t, const SingerScreen(artist: arijit));
    expect(find.text('Arijit Singh'), findsWidgets);
    expect(find.text('Top Songs'), findsOneWidget);
    expect(find.text('Play all'), findsOneWidget);

    // Nothing scrolls sideways: a swipe from the edge is always Back.
    final sideways = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.right);
    expect(sideways, findsNothing);

    await t.tap(find.text('Play all'));
    expect(p.played, hasLength(1));
    expect(p.played.single.$2, isNotEmpty);

    await t.scrollUntilVisible(find.text('Albums'), 300,
        scrollable: find.byType(Scrollable).first);
    await t.scrollUntilVisible(find.text('Fans Also Like'), 400,
        scrollable: find.byType(Scrollable).first);
    expect(t.takeException(), isNull);
  });

  testWidgets('saving an album from the singer page', (t) async {
    await pump(t, const SingerScreen(artist: arijit));
    await t.scrollUntilVisible(find.text('Albums'), 300,
        scrollable: find.byType(Scrollable).first);
    await t.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await settle(t);
    final first = find.byType(SaveAlbumButton).first;
    expect(t.widget<SaveAlbumButton>(first).saved, isFalse);
    await t.ensureVisible(first);
    await settle(t);
    await t.tap(first);
    await t.pump();
    expect(t.widget<SaveAlbumButton>(find.byType(SaveAlbumButton).first).saved,
        isTrue);
    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('noor_saved_albums')!) as List;
    expect(saved, hasLength(1));
    expect(AlbumRef.isAlbumId(saved.single['id'] as String), isTrue);
  });

  testWidgets('an album: sleeve, tracks, play, save', (t) async {
    const album = AlbumRef(id: 'MPREb_p9UzAek29Dn', title: 'KING');
    final (p, _) = await pump(t, const AlbumScreen(album: album));
    expect(find.text('KING'), findsWidgets);
    expect(find.text('Tu Mil Jaaye (From "KING")'), findsWidgets);
    await t.tap(find.text('Play'));
    expect(p.played.single.$2, hasLength(2));
    await t.tap(find.bySemanticsLabel('Save album'));
    await t.pump();
    expect(find.bySemanticsLabel('Saved album'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('all songs: more load as you scroll, never twice', (t) async {
    final c = ProviderContainer(overrides: [
      ytMusicProvider
          .overrideWithValue(YtMusicService(client: FakeYtMusic().client)),
    ]);
    addTearDown(c.dispose);
    final page = await c.read(singerPageProvider(arijit.id).future);
    await pump(t, SingerSongsScreen(page: page));
    expect(find.textContaining('All songs ·'), findsOneWidget);
    final list = find.byType(Scrollable).first;
    for (var i = 0; i < 6; i++) {
      await t.drag(list, const Offset(0, -1500));
      await settle(t);
    }
    final ids = <String>[];
    for (final e in find.byType(KeyedSubtree).evaluate()) {
      final k = e.widget.key;
      if (k is ValueKey && '${k.value}'.startsWith('singer_'))
        ids.add('${k.value}');
    }
    expect(ids.toSet(), hasLength(ids.length));
    expect(t.takeException(), isNull);
  });

  testWidgets('YouTube Music down: say so, offer a normal search', (t) async {
    SharedPreferences.setMockInitialValues({});
    NoorArtwork.debugImageFor = (_) => MemoryImage(_png);
    addTearDown(() => NoorArtwork.debugImageFor = null);
    final yt = FakeYtMusic()..down = true;
    await t.pumpWidget(ProviderScope(
      overrides: [
        playerProvider.overrideWith((ref) => _Player()),
        ytMusicProvider.overrideWithValue(YtMusicService(client: yt.client)),
      ],
      child: const MaterialApp(home: SingerScreen(artist: arijit)),
    ));
    await settle(t);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Search "Arijit Singh"'), findsOneWidget);
    yt.down = false;
    await t.tap(find.text('Try again'));
    await settle(t);
    expect(find.text('Top Songs'), findsOneWidget);
  });

  testWidgets('search shows the singer card only for a clear singer name',
      (t) async {
    await pump(t, const Scaffold(body: SingerSearchCard(query: 'arijit')));
    expect(find.byKey(const ValueKey('singer-card')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('singer-card')));
    await settle(t);
    expect(find.text('Top Songs'), findsOneWidget);

    await pump(t, const Scaffold(body: SingerSearchCard(query: 'tum hi ho')));
    expect(find.byKey(const ValueKey('singer-card')), findsNothing);
  });

  testWidgets('the player: the singer\'s name opens their page', (t) async {
    const song = Song(
        videoId: 'XPDec1vxj6s',
        title: 'Tu Mil Jaaye',
        artist: 'Arijit Singh',
        thumbnailUrl: '');
    await pump(t, const PlayerScreen(),
        player: const NebulaPlayerState(
            song: song, status: NebulaPlayerStatus.paused, queue: [song]));
    await t.tap(find.byKey(const ValueKey('player-artist')));
    await settle(t);
    expect(find.byType(SingerScreen), findsOneWidget);
    expect(find.text('Top Songs'), findsOneWidget);
  });

  testWidgets('Home: Saved Albums appears once an album is saved', (t) async {
    expect(
        homeCategories(liked: [], history: [], onDevice: [], playlists: [])
            .map((c) => c.id),
        isNot(contains('albums')));
    const a = AlbumRef(id: 'MPREb_p9UzAek29Dn', title: 'KING', coverUrl: '');
    final cats = homeCategories(
        liked: [], history: [], onDevice: [], playlists: [], savedAlbums: [a]);
    final albums = cats.firstWhere((c) => c.id == 'albums');
    expect(albums.title, 'Saved Albums');
    expect(albums.isEmpty, isFalse);
    expect(kFixedHomeCards, contains('albums')); // never deleted as a playlist

    final (p, _) =
        await pump(t, const Scaffold(body: SavedAlbumsList(albums: [a])));
    expect(find.text('KING'), findsOneWidget);
    await t.tap(find.bySemanticsLabel(RegExp('Play')).last);
    await settle(t);
    expect(p.played, hasLength(1));
  });

  test('saved albums survive a restart and a corrupt file', () async {
    SharedPreferences.setMockInitialValues({});
    final n = SavedAlbumsNotifier();
    await n.loaded;
    await n.toggle(const AlbumRef(id: 'MPREb_p9UzAek29Dn', title: 'KING'));
    final again = SavedAlbumsNotifier();
    await again.loaded;
    expect(again.state.single.title, 'KING');
    await again.toggle(again.state.single);
    expect(again.state, isEmpty);

    SharedPreferences.setMockInitialValues({'noor_saved_albums': '{oops'});
    final broken = SavedAlbumsNotifier();
    await broken.loaded;
    expect(broken.state, isEmpty);
  });

  testWidgets('playing an album makes it the list Up next shows', (t) async {
    const album = AlbumRef(id: 'MPREb_p9UzAek29Dn', title: 'KING');
    final (p, _) = await pump(t, const AlbumScreen(album: album));
    await t.tap(find.text('Play'));
    final c = ProviderScope.containerOf(t.element(find.byType(AlbumScreen)));
    final q = c.read(playingListProvider)!;
    expect(q.id, album.id);
    expect(q.title, 'KING');
    final (first, queue) = p.played.single;
    expect(queue!.map((s) => s.videoId), q.songs.map((s) => s.videoId));
    // The album's own order, whatever list the song is also in.
    expect(c.read(playQueueProvider)(first), q.songs);
    expect(c.read(playingAlbumProvider), album.id);
  });

  testWidgets('playing a singer\'s songs makes them the Up next list',
      (t) async {
    final (p, _) = await pump(t, const SingerScreen(artist: arijit));
    await t.tap(find.text('Play all'));
    final c = ProviderScope.containerOf(t.element(find.byType(SingerScreen)));
    final list = c.read(playingListProvider)!;
    expect(list.title, 'Arijit Singh');
    expect(c.read(playingSingerProvider), list.id);
    final (first, queue) = p.played.single;
    expect(c.read(playQueueProvider)(first), queue);
    expect(
        contextTitleFor(first,
            playlists: [], liked: [first], history: [], album: list),
        'Arijit Singh');
    // An album started afterwards takes over.
    await pump(
        t,
        const AlbumScreen(
            album: AlbumRef(id: 'MPREb_p9UzAek29Dn', title: 'KING')));
    await t.tap(find.text('Play'));
    final c2 = ProviderScope.containerOf(t.element(find.byType(AlbumScreen)));
    expect(c2.read(playingListProvider)!.title, 'KING');
    expect(c2.read(playingSingerProvider), isNull);
  });

  testWidgets('the singer card: its play ring plays their top songs',
      (t) async {
    final (p, _) =
        await pump(t, const Scaffold(body: SingerSearchCard(query: 'arijit')));
    await t.tap(find
        .byKey(const ValueKey('singer-play-${'UCDxKh1gFWeYsqePvgVzmPoQ'}')));
    await settle(t);
    expect(find.byType(SingerScreen), findsNothing); // it plays, not opens
    expect(p.played, hasLength(1));
    expect(p.played.single.$2, isNotEmpty);
    final c =
        ProviderScope.containerOf(t.element(find.byType(SingerSearchCard)));
    expect(c.read(playingSingerProvider), arijit.id);
    expect(c.read(playingAlbumProvider), isNull);
    final list = c.read(playingListProvider)!;
    expect(list.title, 'Arijit Singh');
    expect(c.read(playQueueProvider)(p.played.single.$1), list.songs);
  });

  testWidgets('saving a singer: heart on their page, a card on Home',
      (t) async {
    await pump(t, const SingerScreen(artist: arijit));
    expect(find.bySemanticsLabel('Save singer'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Save singer'));
    await t.pump();
    expect(find.bySemanticsLabel('Saved singer'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('noor_saved_singers')!) as List;
    expect(saved.single['id'], arijit.id);

    expect(
        homeCategories(liked: [], history: [], onDevice: [], playlists: [])
            .map((c) => c.id),
        isNot(contains('singers')));
    final cats = homeCategories(
        liked: [],
        history: [],
        onDevice: [],
        playlists: [],
        savedSingers: [arijit]);
    final singers = cats.firstWhere((c) => c.id == 'singers');
    expect(singers.title, 'Saved Singers');
    expect(singers.isEmpty, isFalse);
    expect(kFixedHomeCards, contains('singers'));

    await pump(t, const Scaffold(body: SavedSingersList(singers: [arijit])));
    expect(find.text('Arijit Singh'), findsOneWidget);
    await t.tap(find.text('Arijit Singh'));
    await settle(t);
    expect(find.text('Top Songs'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('saved singers survive a restart and a corrupt file', () async {
    SharedPreferences.setMockInitialValues({});
    final n = SavedSingersNotifier();
    await n.loaded;
    await n.toggle(arijit);
    final again = SavedSingersNotifier();
    await again.loaded;
    expect(again.state.single.name, 'Arijit Singh');
    await again.toggle(arijit);
    expect(again.state, isEmpty);
    expect(ArtistRef.fromMap({'id': 'nope', 'name': 'x'}), isNull);

    SharedPreferences.setMockInitialValues({'noor_saved_singers': '{oops'});
    final broken = SavedSingersNotifier();
    await broken.loaded;
    expect(broken.state, isEmpty);
  });

  group('the singers of a song', () {
    const song = Song(
        videoId: 'XPDec1vxj6s',
        title: 'Tu Mil Jaaye',
        artist: 'T-Series',
        thumbnailUrl: '');
    SongDetails details({String description = 'Singer: Arijit Singh'}) =>
        SongDetails(
            videoId: song.videoId,
            channel: 'T-Series',
            description: '$description\nLyrics: Irshad Kamil',
            views: 12400000,
            likes: 284000,
            published: DateTime(2023, 7));

    test('names come from the credits, the music tag and Topic channels', () {
      expect(
          singerNamesFor(song,
              details(description: 'Singers: Arijit Singh & Shreya Ghoshal')),
          ['Arijit Singh', 'Shreya Ghoshal']);
      expect(
          singerNamesFor(
              const Song(
                  videoId: 'x',
                  title: 't',
                  artist: 'Arijit Singh - Topic',
                  thumbnailUrl: ''),
              null),
          ['Arijit Singh']);
      expect(
          singerNamesFor(
              song,
              SongDetails(
                  videoId: 'x',
                  channel: 'T-Series',
                  description:
                      'Singer: A One, B Two, C Three feat. D Four, E Five',
                  artistName: 'a one')),
          ['A One', 'B Two', 'C Three', 'D Four']); // four at most, no repeats
      // A label channel is not a singer.
      expect(singerNamesFor(song, null), isEmpty);
    });

    Override detailsOf(SongDetails d) =>
        songDetailsProvider.overrideWith((ref, id) async => d);

    testWidgets('search: the open card shows the singer as a photo', (t) async {
      await pump(
          t,
          Scaffold(
              body: SingleChildScrollView(
                  child: SongDetailsPanel(
                      song: song, onPlayPause: () {}, onCollapse: () {}))),
          overrides: [detailsOf(details())]);
      final singer = find.byKey(ValueKey('song-singer-${arijit.id}'));
      expect(singer, findsOneWidget);
      // Views, likes and date ride on the thumbnail.
      expect(find.text('12.4M views'), findsOneWidget);
      expect(find.text('284K likes'), findsOneWidget);
      expect(find.text('Jul 2023'), findsOneWidget);
      // The singer is the photo now, not a "Singer" line; lyrics stay.
      expect(find.text('Singer'), findsNothing);
      expect(find.text('Irshad Kamil'), findsOneWidget);
      // Play sits in the middle, under the name.
      final play = t.getCenter(find.byType(NoorPlayPauseButton));
      expect(play.dx, closeTo(411 / 2, 2));
      expect(play.dy, greaterThan(t.getRect(find.text('Tu Mil Jaaye')).bottom));
      await t.tap(singer);
      await settle(t);
      expect(find.byType(SingerScreen), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('search: no singer found keeps the Singer line', (t) async {
      await pump(
          t,
          Scaffold(
              body: SingleChildScrollView(
                  child: SongDetailsPanel(
                      song: song, onPlayPause: () {}, onCollapse: () {}))),
          overrides: [
            detailsOf(details(description: 'Singer: Nobody Known Here'))
          ]);
      expect(find.byKey(ValueKey('song-singer-${arijit.id}')), findsNothing);
      expect(find.text('Nobody Known Here'), findsOneWidget);
    });

    testWidgets('player details: the record card and the singer pills',
        (t) async {
      await pump(
          t,
          Builder(
              builder: (context) => Scaffold(
                  body: Center(
                      child: TextButton(
                          onPressed: () => showSongInfo(context, song),
                          child: const Text('open'))))),
          overrides: [
            detailsOf(details(
                description: 'Singers: Arijit Singh, Nobody Known Here'))
          ]);
      await t.tap(find.text('open'));
      await settle(t);
      await settle(t);
      // The numbers sit to the right of the sleeve and record.
      final disc = t.getRect(find.byType(RotationTransition).last);
      expect(t.getRect(find.text('12.4M')).left, greaterThan(disc.left));
      expect(find.text('Jul 2023'), findsOneWidget);
      // One pill per singer YouTube Music has a page for.
      final pill = find.byKey(ValueKey('song-singer-${arijit.id}'));
      expect(pill, findsOneWidget);
      expect(t.getRect(pill).top,
          greaterThan(t.getRect(find.text('Tu Mil Jaaye')).bottom));
      await t.tap(pill);
      await settle(t);
      expect(find.byType(SingerScreen), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  test('back is the predictive back gesture everywhere', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:enableOnBackInvokedCallback="true"'));
    final app = File('lib/app.dart').readAsStringSync();
    expect(app, contains('PredictiveBackPageTransitionsBuilder()'));
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('accessible and fits at text ${scale}x', (t) async {
      const album = AlbumRef(id: 'MPREb_p9UzAek29Dn', title: 'KING');
      for (final screen in <Widget>[
        const SingerScreen(artist: arijit),
        const AlbumScreen(album: album),
        const Scaffold(body: SavedAlbumsList(albums: [album])),
        const Scaffold(body: SingerSearchCard(query: 'arijit')),
      ]) {
        await pump(
            t,
            MediaQuery(
                data: MediaQueryData(
                    size: const Size(411, 891),
                    textScaler: TextScaler.linear(scale)),
                child: screen));
        expect(t.takeException(), isNull, reason: '$screen at ${scale}x');
        if (scale == 1.0) {
          final h = t.ensureSemantics();
          await expectLater(t, meetsGuideline(androidTapTargetGuideline));
          await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(t, meetsGuideline(textContrastGuideline));
          h.dispose();
        }
      }
    });
  }
}
