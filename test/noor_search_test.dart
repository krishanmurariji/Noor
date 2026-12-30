import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/search_provider.dart';
import 'package:noor/providers/search_suggestions_provider.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/screens/noor_library.dart';
import 'package:noor/screens/noor_dock.dart';
import 'package:noor/screens/noor_search.dart';
import 'package:noor/screens/noor_singers.dart';
import 'package:noor/screens/noor_stage_scope.dart';
import 'package:noor/services/speech.dart';
import 'package:noor/services/youtube_search_service.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:noor/widgets/noor3/song_row.dart';
import 'package:noor/widgets/search_filter_bar.dart' show SearchFilter;

import 'support/noor_frame.dart';
import 'support/youtube_music.dart';

/// Search in the new look: before typing, while typing, the results, offline,
/// and by voice.

class _Service implements YoutubeSearchService {
  final searched = <String>[];
  List<Song>? answer;
  Object? error;

  @override
  Future<SongSearchResult> searchAll(String query) async {
    searched.add(query);
    if (error case final e?) throw e;
    final list = answer ??
        [
          for (var i = 0; i < 8; i++)
            Song(
                videoId: 'r$i'.padRight(11, 'x'),
                title: 'Result $i for $query',
                artist: 'Somebody',
                thumbnailUrl: '',
                isOfficial: i.isEven)
        ];
    return SongSearchResult(list, list.reversed.toList());
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

late _Service service;
late List<String> asked;
late Heard heard;
late FakeYtMusic yt;

Future<void> start(WidgetTester t,
    {List<String> recent = const [],
    List<ArtistRef> kept = const [],
    List<Song> liked = const [],
    List<Playlist> playlists = const [],
    Future<ArtistRef?> Function(String)? singer,
    bool offline = false,
    Size size = const Size(393, 852),
    double text = 1,
    bool still = true,
    bool open = true}) async {
  service = _Service();
  asked = [];
  heard = (text: null, available: true);
  yt = FakeYtMusic();
  await startApp(t,
      realPages: true,
      still: still,
      offline: offline,
      size: size,
      text: text,
      prefs: {
        SearchHistoryNotifier.key: jsonEncode(recent),
        'noor_saved_singers': jsonEncode([for (final a in kept) a.toMap()]),
        'nebula_liked': saved(liked),
        if (playlists.isNotEmpty)
          'nebula_playlists':
              jsonEncode([for (final p in playlists) p.toMap()]),
      },
      overrides: [
        ytMusicProvider.overrideWithValue(yt.service),
        searchServiceProvider.overrideWithValue(service),
        speechProvider.overrideWithValue(() async => heard),
        singerForQueryProvider
            .overrideWith((ref, q) async => await singer?.call(q)),
        isOnDeviceProvider.overrideWithValue((id) => id.contains('saved')),
        suggestionFetcherProvider.overrideWithValue((q) async {
          asked.add(q);
          return ['$q song', '$q lyrics', '$q arijit singh'];
        }),
      ]);
  await box(t).read(savedSingersProvider.notifier).loaded;
  if (open) await openPage(t, NoorPage.search);
}

final field = find.byType(TextField);
String words(WidgetTester t) => t.widget<TextField>(field).controller!.text;

Future<void> ask(WidgetTester t, String q) async {
  await t.enterText(field, q);
  await t.testTextInput.receiveAction(TextInputAction.search);
  await rest(t);
}

List<Song> shown(WidgetTester t) =>
    t.widget<NoorSongSliver>(find.byType(NoorSongSliver).first).songs;

/// The black button ignores the second half of a double tap, by the real
/// clock.
Future<void> later(WidgetTester t) =>
    t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 360)));

void main() {
  setUpAll(realLetters);

  group('before typing', () {
    testWidgets('only the searches made; the keyboard waits for a tap',
        (t) async {
      await start(t, recent: ['tum hi ho', 'kesariya'], kept: [arijit]);
      bool typing() => t.widget<TextField>(field).focusNode!.hasFocus;
      expect(typing(), isFalse);
      expect(find.text('Recent'), findsOneWidget);
      expect(
          find.descendant(
              of: find.byType(NoorSearch), matching: find.text('Arijit Singh')),
          findsNothing);
      await t.tap(labelled('Remove tum hi ho'));
      await rest(t);
      expect(box(t).read(searchHistoryProvider), ['kesariya']);
      await t.tap(field);
      await rest(t);
      expect(typing(), isTrue);
      await t.tap(find.text('kesariya', findRichText: true));
      await rest(t);
      expect(service.searched, ['kesariya']);
      expect(words(t), 'kesariya');
    });

    testWidgets('a swipe to the right takes one out, and it moves', (t) async {
      await start(t, recent: ['one', 'two', 'three'], still: false);
      List<String> left() => box(t).read(searchHistoryProvider);
      Finder line(String w) => find.text(w, findRichText: true);
      Future<void> swipe(String w, double dx) => t.timedDrag(
          line(w), Offset(dx, 0), const Duration(milliseconds: 400));
      await swipe('one', -200);
      await rest(t);
      await swipe('one', 60);
      await rest(t);
      expect(left(), hasLength(3), reason: 'the wrong way, or too short');
      final was = t.getTopLeft(line('two')).dy;
      await swipe('one', 200);
      await t.pump();
      await t.pump(const Duration(milliseconds: 280));
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      final now = t.getTopLeft(line('two')).dy;
      await rest(t);
      expect(now, lessThan(was));
      expect(now, greaterThan(t.getTopLeft(line('two')).dy),
          reason: 'the lines close up, they do not jump');
      expect(left(), ['two', 'three']);
    });

    testWidgets('nothing searched yet', (t) async {
      await start(t);
      expect(find.text('What you search for stays here, to find it again.'),
          findsOneWidget);
    });

    testWidgets('a card from the top: it ends above the bar and the keyboard',
        (t) async {
      await start(t);
      final card = find.byType(NoorSearch);
      expect(t.getRect(card).top, 0);
      final button = t.getTopLeft(find.byType(NoorDock)).dy + 85 - 28;
      expect(t.getRect(card).bottom, lessThan(button));
      t.view.viewInsets = const FakeViewPadding(bottom: 320);
      await rest(t);
      // Under the page is the handle to push it back up.
      expect(t.getRect(card).bottom, closeTo(852 - 320 - 10 - 30, 1));
      t.view.resetViewInsets();
      await rest(t);
      await t.tapAt(Offset(40, t.getRect(card).bottom + 35));
      await rest(t);
      expect(card, findsNothing);
    });

    testWidgets('pushed back up it closes, a little push does nothing',
        (t) async {
      await start(t);
      final card = find.byType(NoorSearch);
      Future<void> push(Offset from, double dy) async {
        await t.timedDragFrom(
            from, Offset(0, dy), const Duration(milliseconds: 500));
        await rest(t);
      }

      final handle = Offset(196, t.getRect(card).bottom + 15);
      await push(handle, -50);
      expect(t.getRect(card).top, 0, reason: 'it is back');
      await push(handle, 200);
      expect(t.getRect(card).top, 0, reason: 'down is no way');
      await push(handle, -160);
      expect(card, findsNothing);
      // Anywhere on it while nothing scrolls.
      await openPage(t, NoorPage.search);
      await push(const Offset(196, 400), -160);
      expect(card, findsNothing);
    });

    testWidgets('a long list scrolls first, at its end it closes', (t) async {
      await start(t, recent: [for (var i = 0; i < 20; i++) 'search $i']);
      final card = find.byType(NoorSearch);
      Future<void> up() async {
        await t.timedDragFrom(const Offset(196, 400), const Offset(0, -260),
            const Duration(milliseconds: 500));
        await rest(t);
      }

      await up();
      expect(card, findsOneWidget);
      for (var i = 0; i < 12 && card.evaluate().isNotEmpty; i++) {
        await up();
      }
      expect(card, findsNothing);
    });
  });

  group('while typing', () {
    testWidgets('asks YouTube once for fast typing', (t) async {
      await start(t);
      for (final w in ['k', 'ke', 'kes']) {
        await t.enterText(field, w);
        await t.pump(const Duration(milliseconds: 80));
      }
      await rest(t);
      expect(asked, ['kes']);
      expect(find.text('kes song', findRichText: true), findsOneWidget);
    });

    testWidgets('a tap searches, the arrow only puts it in the box', (t) async {
      await start(t);
      await t.enterText(field, 'kes');
      await rest(t);
      await t.tap(labelled('Put kes arijit singh in the search box'));
      await rest(t);
      expect(words(t), 'kes arijit singh ');
      expect(service.searched, isEmpty);
      expect(t.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      await t.enterText(field, 'kes');
      await rest(t);
      await t.tap(find.text('kes lyrics', findRichText: true));
      await rest(t);
      expect(service.searched, ['kes lyrics']);
      expect(find.text('Result 0 for kes lyrics'), findsOneWidget);
    });

    testWidgets('× empties the box and brings the keyboard back', (t) async {
      await start(t, recent: ['kesariya']);
      await ask(t, 'tum hi ho');
      await t.tap(labelled('Clear'));
      await rest(t);
      expect(words(t), '');
      expect(find.text('Recent'), findsOneWidget);
      expect(t.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    });
  });

  group('the results', () {
    testWidgets('five songs, then all of them', (t) async {
      await start(t);
      await ask(t, 'kesariya');
      expect(shown(t), hasLength(5));
      await t.tap(find.text('Songs').first);
      await rest(t);
      expect(shown(t), hasLength(8));
    });

    testWidgets('Play on a song plays it', (t) async {
      await start(t);
      await ask(t, 'kesariya');
      await t.tap(labelled('Play Result 1 for kesariya'));
      await rest(t);
      expect(player.did, ['play Result 1 for kesariya']);
    });

    testWidgets('which songs show is chosen, and remembered', (t) async {
      await start(t);
      await ask(t, 'kesariya');
      Future<void> choose(String what) async {
        await t.tap(labelled('Show: '));
        await rest(t);
        await t.tap(find.text(what).last);
        await rest(t);
      }

      await choose('Official only');
      expect(shown(t).every((s) => s.isOfficial), isTrue);
      expect(box(t).read(searchFilterProvider), SearchFilter.officialOnly);
      await t.ensureVisible(find.byType(NoorSongRow).first);
      await t.tap(labelled('Show: '));
      await rest(t);
      await t.tap(find.text('Everything, in the server’s order'));
      await rest(t);
      expect(shown(t).first.title, 'Result 7 for kesariya');
    });

    testWidgets('nothing official: says so and offers the others', (t) async {
      await start(t);
      service.answer = [song('Fan upload')];
      await box(t)
          .read(searchFilterProvider.notifier)
          .set(SearchFilter.officialOnly);
      await ask(t, 'kesariya');
      expect(find.text('No official upload found for this search.'),
          findsOneWidget);
      await t.tap(find.text('Show the other results'));
      await rest(t);
      expect(find.text('Fan upload'), findsOneWidget);
    });

    testWidgets('the singer comes together with the songs', (t) async {
      final answer = Completer<ArtistRef?>();
      await start(t, singer: (_) => answer.future);
      await t.enterText(field, 'arijit');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(NoorSongRow), findsNothing);
      answer.complete(arijit);
      await rest(t);
      expect(find.byType(NoorSongRow), findsWidgets);
      expect(find.text('Singer'), findsOneWidget);
      await t.tap(find.text('Singer'));
      await rest(t);
      expect(find.byType(NoorSingerPage), findsOneWidget);
    });

    testWidgets('a singer that comes late does not push the songs', (t) async {
      final answer = Completer<ArtistRef?>();
      await start(t, singer: (_) => answer.future);
      await ask(t, 'arijit');
      await t.pump(kNoorSingerWait);
      await rest(t);
      final at = t.getTopLeft(find.byType(NoorSongRow).first);
      answer.complete(arijit);
      await rest(t);
      expect(t.getTopLeft(find.byType(NoorSongRow).first), at);
      expect(find.text('Singer'), findsNothing);
    });

    testWidgets('singers and albums from YouTube Music', (t) async {
      await start(t);
      await ask(t, 'arijit singh');
      // Not the title of the page behind the card.
      await t.tap(find.descendant(
          of: find.byType(NoorSearch), matching: find.text('Singers')));
      await rest(t);
      expect(find.text('Arijit Singh'), findsWidgets);
      await t.drag(find.byType(CustomScrollView).last, const Offset(0, 500));
      await t.tap(find.text('Albums').first);
      await rest(t);
      final album =
          (await box(t).read(albumsFoundProvider('arijit singh').future)).first;
      await t.tap(find.text(album.title).first);
      await rest(t);
      expect(find.byType(NoorAlbumPage), findsOneWidget);
    });

    testWidgets('your own playlists', (t) async {
      await start(t, playlists: [
        Playlist(id: 'p1', name: 'Road Trip', songs: [song('Kesariya')]),
      ]);
      await ask(t, 'road');
      await t.ensureVisible(find.text('Playlists'));
      await t.tap(find.text('Playlists'));
      await rest(t);
      await t.tap(find.text('Road Trip'));
      await rest(t);
      expect(find.byType(NoorPlaylistPage), findsOneWidget);
    });

    testWidgets('no match', (t) async {
      await start(t);
      service.answer = [];
      yt.down = true;
      await ask(t, 'xqzw');
      expect(find.text('No match for “xqzw”'), findsOneWidget);
    });

    testWidgets('an error: try again', (t) async {
      await start(t);
      service.error = const SearchException('The server did not answer.');
      await ask(t, 'kesariya');
      expect(find.text('The server did not answer.'), findsOneWidget);
      service.error = null;
      await t.tap(find.text('Try again'));
      await rest(t);
      expect(find.byType(NoorSongRow), findsWidgets);
    });

    testWidgets('back from another search: this one again', (t) async {
      await start(t);
      await ask(t, 'kesariya');
      openSearchFor(t.element(find.byType(NoorSearch)), 'raabta');
      await rest(t);
      // The first one waits behind it.
      expect(find.text('Result 0 for raabta').hitTestable(), findsOneWidget);
      stage(t).pages!.pop();
      await rest(t);
      expect(find.text('Result 0 for kesariya'), findsOneWidget);
    });
  });

  group('offline', () {
    const here = Song(
        videoId: 'saved000001',
        title: 'Monsoon Rain',
        artist: 'A',
        thumbnailUrl: '');
    const away = Song(
        videoId: 'away0000001',
        title: 'Rainy Night',
        artist: 'A',
        thumbnailUrl: '');

    testWidgets('looks through the phone and says so', (t) async {
      await start(t, offline: true, liked: const [here, away]);
      expect(
          find.text(
              "You're offline. Search looks through the songs on this phone."),
          findsOneWidget);
      await ask(t, 'rain');
      expect(service.searched, isEmpty);
      expect(find.text('Monsoon Rain'), findsOneWidget);
      expect(find.text('Rainy Night'), findsNothing);
      await ask(t, 'qawwali');
      expect(find.text('No match for “qawwali” on this phone'), findsOneWidget);
    });
  });

  group('by voice', () {
    testWidgets('the black button listens and searches', (t) async {
      await start(t);
      await later(t);
      heard = (text: 'tum hi ho', available: true);
      await t.tap(find.bySemanticsLabel('Search by voice'));
      await rest(t);
      expect(service.searched, ['tum hi ho']);
      expect(words(t), 'tum hi ho');
    });

    testWidgets('nothing said changes nothing', (t) async {
      await start(t);
      await later(t);
      await t.enterText(field, 'kes');
      await t.tap(find.bySemanticsLabel('Search by voice'));
      await rest(t);
      expect(words(t), 'kes');
      expect(service.searched, isEmpty);
    });

    testWidgets('a phone without it says so', (t) async {
      await start(t);
      await later(t);
      heard = (text: null, available: false);
      await t.tap(find.bySemanticsLabel('Search by voice'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('This phone has no voice search'), findsOneWidget);
      await rest(t);
    });

    testWidgets('what Android answers', (t) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      const channel = MethodChannel('noor/speech');
      final phone = t.binding.defaultBinaryMessenger;
      addTearDown(() => phone.setMockMethodCallHandler(channel, null));
      final listen = container.read(speechProvider);
      phone.setMockMethodCallHandler(channel, (_) async => ' Kesariya ');
      expect(await listen(), (text: 'Kesariya', available: true));
      phone.setMockMethodCallHandler(channel, (_) async => null);
      expect(await listen(), (text: null, available: true));
      phone.setMockMethodCallHandler(
          channel, (_) async => throw PlatformException(code: 'none'));
      expect(await listen(), (text: null, available: false));
    });
  });

  for (final size in const [Size(280, 653), Size(800, 1280)]) {
    testWidgets('fits ${size.width.round()} with large text', (t) async {
      await start(t,
          size: size,
          text: 1.35,
          recent: ['a very long search that goes on and on and on'],
          kept: [arijit],
          singer: (_) async => arijit);
      expect(t.takeException(), isNull);
      await t.enterText(field, 'kes');
      await rest(t);
      expect(t.takeException(), isNull);
      await ask(t, 'arijit singh');
      for (final k in SearchKind.values) {
        await t.ensureVisible(find.text(k.title).first);
        await t.tap(find.text(k.title).first);
        await rest(t);
        expect(t.takeException(), isNull, reason: k.title);
      }
    });
  }

  testWidgets('what TalkBack taps is big enough and has a name', (t) async {
    final view = t.ensureSemantics();
    await start(t, recent: ['kesariya'], kept: [arijit]);
    Future<void> check() async {
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    }

    await check();
    await t.enterText(field, 'kes');
    await rest(t);
    await check();
    await ask(t, 'kesariya');
    await check();
    await t.tap(labelled('Show: '));
    await rest(t);
    await check();
    view.dispose();
  });
}
