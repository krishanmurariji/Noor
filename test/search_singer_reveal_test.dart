// Search: the singer card and the songs appear together, and a late singer
// answer never moves the songs under the user's finger.
import 'dart:async';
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
import 'package:noor/providers/search_provider.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/screens/search_screen.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:noor/theme/noor_artwork.dart';
import 'package:shared_preferences/shared_preferences.dart';

Song song(int i) => Song(
    videoId: 'song$i'.padRight(11, 'x'),
    title: 'Song number $i',
    artist: 'Arijit Singh',
    thumbnailUrl: '');

final songs = [for (var i = 0; i < 20; i++) song(i)];

const arijit = ArtistRef(id: 'UCDxKh1gFWeYsqePvgVzmPoQ', name: 'Arijit Singh');

class _Player extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  _Player() : super(const NebulaPlayerState());
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Search extends SearchNotifier {
  _Search(Ref ref, String query) : super(ref) {
    state =
        SearchState(results: songs, status: SearchStatus.loaded, query: query);
  }
}

final _png = Uint8List.fromList(base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));

final card = find.byKey(const ValueKey('singer-card'));
final chip = find.byKey(const ValueKey('singer-chip'));
final first = find.text('Song number 0');

/// Opens search results for [query]; the singer answer is whatever
/// [singer] gives.
Future<void> open(WidgetTester t, Future<ArtistRef?> Function() singer,
    {String query = 'arijit'}) async {
  SharedPreferences.setMockInitialValues({});
  NoorArtwork.debugImageFor = (_) => MemoryImage(_png);
  addTearDown(() => NoorArtwork.debugImageFor = null);
  t.view.physicalSize = const Size(411, 891);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [
      playerProvider.overrideWith((ref) => _Player()),
      searchProvider.overrideWith((ref) => _Search(ref, query)),
      singerForQueryProvider.overrideWith((ref, q) => singer()),
    ],
    child: MaterialApp(home: Scaffold(body: SearchPanel(onRetry: () {}))),
  ));
}

Future<void> wait(WidgetTester t, int ms) async {
  for (var i = 0; i < ms ~/ 50; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('a quick singer answer: card and songs appear together',
      (t) async {
    final answer = Completer<ArtistRef?>();
    await open(t, () => answer.future);
    await wait(t, 200);
    // Songs held back while the singer is being looked up.
    expect(first, findsNothing);
    expect(card, findsNothing);
    answer.complete(arijit);
    await wait(t, 50);
    expect(card, findsOneWidget);
    expect(first, findsOneWidget);
    final y = t.getTopLeft(first).dy;
    await wait(t, 600);
    expect(t.getTopLeft(first).dy, y, reason: 'nothing moves afterwards');
    expect(t.getTopLeft(card).dy, lessThan(y));
  });

  testWidgets('no singer: the songs show as soon as the answer says so',
      (t) async {
    await open(t, () async => null);
    await wait(t, 50);
    expect(first, findsOneWidget);
    expect(card, findsNothing);
  });

  testWidgets('a slow answer: songs show after the wait, without the card',
      (t) async {
    final answer = Completer<ArtistRef?>();
    await open(t, () => answer.future);
    await wait(t, 650);
    expect(first, findsNothing);
    await wait(t, 100);
    expect(first, findsOneWidget);
    expect(card, findsNothing);
  });

  testWidgets(
      'a late answer after the user touched the list: songs stay put, '
      'the singer shows as a chip', (t) async {
    final answer = Completer<ArtistRef?>();
    await open(t, () => answer.future);
    await wait(t, 800);
    expect(first, findsOneWidget);
    final y = t.getTopLeft(first).dy;
    final second = t.getTopLeft(find.text('Song number 1')).dy;

    // The finger is on the list when the answer comes.
    final g = await t.startGesture(t.getCenter(find.text('Song number 3')));
    answer.complete(arijit);
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
      expect(t.getTopLeft(first).dy, y, reason: 'frame $i: songs moved');
      expect(t.getTopLeft(find.text('Song number 1')).dy, second);
    }
    await g.up();
    await wait(t, 500);
    expect(t.getTopLeft(first).dy, y);
    expect(card, findsNothing);
    expect(chip, findsOneWidget);
    expect(find.text('Arijit Singh →'), findsOneWidget);
  });

  testWidgets('a late answer before any touch: the card slides in gently',
      (t) async {
    final answer = Completer<ArtistRef?>();
    await open(t, () => answer.future);
    await wait(t, 800);
    final y = t.getTopLeft(first).dy;
    answer.complete(arijit);
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    final mid = t.getTopLeft(first).dy;
    expect(mid, greaterThan(y));
    await wait(t, 500);
    final end = t.getTopLeft(first).dy;
    expect(mid, lessThan(end), reason: 'it grows over time, not in a jump');
    expect(card, findsOneWidget);
    expect(chip, findsNothing);
  });

  testWidgets('short searches do not wait for a singer', (t) async {
    var asked = false;
    await open(t, () {
      asked = true;
      return Completer<ArtistRef?>().future;
    }, query: 'ab');
    await t.pump();
    expect(first, findsOneWidget);
    expect(asked, isFalse);
  });

  test('singer answers are remembered, a clear "no singer" too', () async {
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      return http.Response(
          File('test/fixtures/ytmusic/artist_search.json').readAsStringSync(),
          200);
    });
    final c = ProviderContainer(overrides: [
      ytMusicProvider.overrideWithValue(YtMusicService(client: client)),
    ]);
    addTearDown(c.dispose);
    for (final q in ['arijit', 'tum hi ho']) {
      for (var i = 0; i < 2; i++) {
        final sub = c.listen(singerForQueryProvider(q), (_, __) {});
        await c.read(singerForQueryProvider(q).future);
        sub.close();
        await Future<void>.delayed(Duration.zero);
      }
    }
    expect(calls, 2, reason: 'one lookup per search, not per visit');
    expect((await c.read(singerForQueryProvider('arijit').future))?.name,
        'Arijit Singh');
    expect(await c.read(singerForQueryProvider('tum hi ho').future), isNull);
  });
}
