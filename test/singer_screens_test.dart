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
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/screens/home_screen.dart';
import 'package:noor/screens/player_screen.dart';
import 'package:noor/screens/singer_screen.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:noor/theme/noor_artwork.dart';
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
    NebulaPlayerState player = const NebulaPlayerState()}) async {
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
