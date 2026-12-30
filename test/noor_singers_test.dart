import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/listening_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/queue_rules.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/screens/noor_library.dart';
import 'package:noor/screens/noor_singers.dart';
import 'package:noor/screens/noor_welcome.dart';
import 'package:noor/screens/noor_stage_scope.dart';
import 'package:noor/services/listening_log.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:noor/widgets/noor3/noor_morph.dart';
import 'package:noor/widgets/noor3/song_row.dart';

import 'support/noor_frame.dart';
import 'support/youtube_music.dart';

/// Singers you keep, one singer, all songs: on real answers of YouTube Music.

ArtistRef singer(int i) =>
    ArtistRef(id: 'UC${'singer$i'.padRight(22, 'x')}', name: 'Singer $i');

late FakeYtMusic yt;

Future<void> start(WidgetTester t,
    {List<ArtistRef> kept = const [],
    List<String> listened = const [],
    bool down = false,
    bool still = true,
    Future<ArtistPage>? page,
    NebulaPlayerState playing = const NebulaPlayerState(),
    Size size = const Size(393, 852),
    double text = 1}) async {
  yt = FakeYtMusic()..down = down;
  final log = ListeningLog([
    for (final (i, by) in listened.indexed)
      Listen(song('Song $i', by), DateTime.now())
  ]);
  await startApp(t,
      realPages: true,
      still: still,
      playing: playing,
      size: size,
      text: text,
      prefs: {
        'noor_saved_singers': jsonEncode([for (final a in kept) a.toMap()]),
        'noor_listening': log.encode(),
      },
      overrides: [
        ytMusicProvider.overrideWithValue(yt.service),
        if (page != null) singerPageProvider.overrideWith((ref, id) => page),
      ]);
  await box(t).read(savedSingersProvider.notifier).loaded;
  await box(t).read(listeningProvider.notifier).loaded;
  await openPage(t, NoorPage.singers);
}

Future<void> openArijit(WidgetTester t, {String? name}) async {
  openSingerPage(t.element(find.byType(NoorSingers)),
      artist: name == null ? arijit : null, name: name);
  await rest(t);
}

List<String> kept(WidgetTester t) =>
    [for (final a in box(t).read(savedSingersProvider)) a.name];
double wide(WidgetTester t, String name) => t
    .getSize(
        find.ancestor(of: find.text(name), matching: find.byType(Column)).first)
    .width;

/// Scrolls the open page until [what] can be seen.
Future<void> scrollTo(WidgetTester t, Finder what) async {
  for (var i = 0; i < 40 && what.hitTestable().evaluate().isEmpty; i++) {
    await t.drag(find.byType(CustomScrollView).last, const Offset(0, -200));
    await rest(t, 3);
  }
  await t.drag(find.byType(CustomScrollView).last, const Offset(0, -120));
  await rest(t, 3);
}

void main() {
  setUpAll(realLetters);

  group('singers you keep', () {
    testWidgets('none yet', (t) async {
      await start(t);
      expect(find.text('No artists yet'), findsOneWidget);
      expect(find.text('Artists'), findsNWidgets(2), reason: 'top and bar');
      expect(find.text('Noor'), findsNothing);
      await t.tap(find.text('Pick artists'));
      await rest(t);
      expect(find.byType(NoorPickSingers), findsOneWidget);
    });

    testWidgets('the one played most is the big one in the middle', (t) async {
      await start(t,
          kept: [for (var i = 0; i < 5; i++) singer(i)],
          listened: ['Singer 3', 'Singer 1', 'Singer 3 & Somebody']);
      expect(box(t).read(keptSingersProvider).singers.first.name, 'Singer 3');
      expect(t.getCenter(find.text('Singer 3')).dx, closeTo(196.5, 1));
      expect(find.textContaining('The biggest is who you play most.'),
          findsOneWidget);
      expect(find.textContaining('you keep', findRichText: true), findsNothing);
      await t.tap(find.text('Singer 4'));
      await rest(t);
      expect(find.byType(NoorSingerPage), findsOneWidget);
    });

    testWidgets('nothing played: nobody is the biggest; Settings on top',
        (t) async {
      await start(t, kept: [singer(0)]);
      expect(find.textContaining('The biggest'), findsNothing);
      await t.tap(labelled('Settings'));
      await rest(t);
      expect(find.text('Set up Noor'), findsOneWidget);
    });

    testWidgets('held: × removes one at once, Undo puts them back', (t) async {
      await start(t, kept: [for (var i = 0; i < 4; i++) singer(i)]);
      expect(labelled('Remove Singer'), findsNothing);
      await t.longPress(find.text('Singer 1'));
      await rest(t);
      expect(labelled('Remove Singer'), findsNWidgets(4));
      await t.tap(labelled('Remove Singer 2'));
      await rest(t);
      expect(kept(t), ['Singer 0', 'Singer 1', 'Singer 3']);
      await t.tap(find.text('Undo'));
      await rest(t);
      expect(kept(t), [for (var i = 0; i < 4; i++) 'Singer $i']);
      // A tap beside them, on a singer, or Back ends it and opens nothing.
      for (final end in [
        () => t.tapAt(const Offset(20, 600)),
        () => t.tap(find.text('Singer 2')),
        () => t.binding.handlePopRoute(),
      ]) {
        expect(labelled('Remove Singer'), findsNWidgets(4));
        await end();
        await rest(t);
        expect(labelled('Remove Singer'), findsNothing);
        expect(find.byType(NoorSingerPage), findsNothing);
        expect(find.byType(NoorSingers), findsOneWidget);
        await t.longPress(find.text('Singer 1'));
        await rest(t);
      }
      expect(kept(t), hasLength(4));
    });

    for (final (size, text) in const [
      (Size(280, 653), 1.35),
      (Size(393, 852), 1.0),
      (Size(800, 1280), 1.35)
    ]) {
      testWidgets('twenty fit ${size.width.round()} without touching',
          (t) async {
        await start(t,
            size: size,
            text: text,
            kept: [for (var i = 0; i < 20; i++) singer(i)]);
        expect(t.takeException(), isNull);
        final names = [
          for (var i = 0; i < 20; i++) t.getRect(find.text('Singer $i'))
        ];
        for (final (i, a) in names.indexed) {
          expect(a.left, greaterThanOrEqualTo(0));
          expect(a.right, lessThanOrEqualTo(size.width));
          for (final b in names.skip(i + 1)) {
            expect(a.overlaps(b), isFalse, reason: 'name $i');
          }
        }
      });
    }
  });

  group('one singer', () {
    testWidgets('photo, name, numbers, songs, albums, others', (t) async {
      await start(t);
      await openArijit(t);
      expect(find.text('Artist'), findsOneWidget);
      expect(find.text('Arijit Singh', findRichText: true), findsWidgets);
      expect(find.textContaining('albums'), findsOneWidget);
      await scrollTo(t, find.text('Top songs', findRichText: true));
      expect(find.byType(NoorSongRow, skipOffstage: false), findsNWidgets(4));
      for (final h in ['Albums', 'Singles', 'Fans also like']) {
        await scrollTo(t, find.text(h, findRichText: true));
        expect(find.text(h, findRichText: true), findsOneWidget);
      }
      expect(t.takeException(), isNull);
    });

    testWidgets('Play all plays all top songs, in their order', (t) async {
      await start(t);
      await openArijit(t);
      await t.tap(find.text('Play all'));
      await rest(t);
      final list = box(t).read(playingListProvider)!;
      expect(list.title, 'Arijit Singh');
      expect(list.id, arijit.id);
      expect(player.queue, list.songs);
      expect(list.songs.length, greaterThan(4));
    });

    testWidgets('a song goes on through all of them', (t) async {
      await start(t);
      await openArijit(t);
      final second = find.byType(NoorSongRow).at(1);
      await scrollTo(t, second);
      final Song s = t.widget<NoorSongRow>(second).song;
      await t.tap(playIn(second));
      await rest(t);
      expect(player.did, ['play ${s.title}']);
      expect(player.queue!.length, greaterThan(4));
    });

    testWidgets('the heart keeps them', (t) async {
      await start(t);
      await openArijit(t);
      await t.tap(labelled('Keep in Artists'));
      await rest(t);
      expect(find.text('Kept in Artists'), findsOneWidget);
      expect(kept(t), ['Arijit Singh']);
      await t.tap(labelled('Keep in Artists'));
      await rest(t);
      expect(kept(t), isEmpty);
    });

    testWidgets('an album opens', (t) async {
      await start(t);
      await openArijit(t);
      final page = await box(t).read(singerPageProvider(arijit.id).future);
      final album = find.text(page.albums.first.title);
      await scrollTo(t, album);
      await t.tap(album.first);
      await rest(t);
      expect(find.byType(NoorAlbumPage), findsOneWidget);
    });

    testWidgets('found by name', (t) async {
      await start(t);
      await openArijit(t, name: 'Arijit Singh - Topic');
      expect(find.text('Play all'), findsOneWidget);
    });

    testWidgets('no page of that name', (t) async {
      await start(t);
      await openArijit(t, name: 'Nobody Knows');
      expect(
          find.text('No artist page found for Nobody Knows.'), findsOneWidget);
      expect(find.text('Search Nobody Knows'), findsOneWidget);
    });

    testWidgets('YouTube Music does not answer: try again', (t) async {
      await start(t, down: true);
      await openArijit(t);
      expect(find.text('Could not reach the music server.'), findsOneWidget);
      yt.down = false;
      await t.tap(find.text('Try again'));
      await rest(t);
      expect(find.text('Play all'), findsOneWidget);
    });

    testWidgets('melts while it loads, and stands still when asked to',
        (t) async {
      for (final still in [false, true]) {
        await t.pumpWidget(const SizedBox());
        final answer = Completer<ArtistPage>();
        await start(t, still: still, page: answer.future);
        openSingerPage(t.element(find.byType(NoorSingers)),
            artist: singer(1), name: null);
        await rest(t);
        // Never a blank page: the name, a shape, and rows to come.
        expect(find.text(singer(1).name), findsWidgets);
        expect(find.byType(NoorComingSongs), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('Loading')), findsWidgets);
        expect(t.hasRunningAnimations, !still);
        final at = t.getRect(find.byType(NoorComingPicture));
        answer.complete(ArtistPage(
            id: singer(1).id,
            name: singer(1).name,
            topSongs: [song('Kesariya')]));
        await rest(t, 12);
        expect(find.byType(NoorComingSongs), findsNothing);
        expect(find.text('Play all'), findsOneWidget);
        expect(t.getRect(find.byType(NoorComingPicture)), at,
            reason: 'nothing jumps');
        expect(t.hasRunningAnimations, isFalse, reason: 'it rests');
      }
    });
  });

  group('all songs', () {
    testWidgets('more load while scrolling, never one twice; A to Z sorts',
        (t) async {
      await start(t);
      await openArijit(t);
      await scrollTo(t, find.text('See all'));
      await t.tap(find.text('See all'));
      await rest(t);
      expect(find.byType(NoorSingerSongs), findsOneWidget);
      List<Song> shown() =>
          t.widget<NoorSongSliver>(find.byType(NoorSongSliver).last).songs;
      final first = shown().length;
      for (var i = 0; i < 12; i++) {
        await t.drag(
            find.byType(CustomScrollView).last, const Offset(0, -1500));
        await rest(t, 4);
      }
      expect(shown().length, greaterThan(first));
      final ids = [for (final s in shown()) s.videoId];
      expect(ids.toSet(), hasLength(ids.length));
      await t.drag(find.byType(CustomScrollView).last, const Offset(0, 40000));
      await rest(t);
      await t.tap(find.text('A to Z'));
      await rest(t);
      final names = [for (final s in shown()) s.title.toLowerCase()];
      expect(names, [...names]..sort());
      await t.tap(playIn(find.byType(NoorSongRow).first));
      await rest(t);
      expect(player.queue, shown());
    });

    testWidgets('a failure asks once, then waits for "Try again"', (t) async {
      await start(t);
      await openArijit(t);
      await scrollTo(t, find.text('See all'));
      yt.down = true;
      await t.tap(find.text('See all'));
      await rest(t);
      for (var i = 0; i < 6; i++) {
        await t.drag(find.byType(CustomScrollView).last, const Offset(0, -800));
        await rest(t, 3);
      }
      expect(find.text('Could not load more songs.'), findsOneWidget);
      final calls = yt.calls;
      await t.drag(find.byType(CustomScrollView).last, const Offset(0, 60));
      await rest(t);
      expect(yt.calls, calls);
      yt.down = false;
      await t.tap(find.text('Try again'));
      await rest(t);
      expect(yt.calls, greaterThan(calls));
      expect(find.text('Could not load more songs.'), findsNothing);
    });
  });

  for (final size in const [Size(280, 653), Size(800, 1280)]) {
    testWidgets('a singer fits ${size.width.round()} with large text',
        (t) async {
      await start(t, size: size, text: 1.35, playing: on(song('Kesariya')));
      await openArijit(t);
      for (var i = 0; i < 8; i++) {
        await t.drag(find.byType(CustomScrollView).last, const Offset(0, -400));
        await rest(t, 3);
        expect(t.takeException(), isNull);
      }
    });
  }

  testWidgets('what TalkBack taps is big enough and has a name', (t) async {
    final view = t.ensureSemantics();
    await start(t, kept: [for (var i = 0; i < 6; i++) singer(i)]);
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await openArijit(t);
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    view.dispose();
  });
}
