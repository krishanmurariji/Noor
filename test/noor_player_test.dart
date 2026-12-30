import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/now_playing_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/queue_rules.dart';
import 'package:noor/screens/noor_cover.dart';
import 'package:noor/screens/noor_dock.dart';
import 'package:noor/services/rooms/room.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/services/song_details.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:noor/theme/noor_shapes.dart';
import 'package:noor/widgets/noor3/noor_picture.dart';
import 'package:noor/screens/noor_player_sheet.dart';
import 'package:noor/screens/noor_queue_sheet.dart';
import 'package:noor/screens/noor_singers.dart';
import 'package:noor/widgets/noor3/noor_flight.dart';
import 'package:noor/widgets/noor3/singer_group.dart';
import 'package:noor/widgets/noor3/song_details.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/noor_frame.dart';

/// The new player: its cover, the ring, and what a finger does there.

final songs = [song('Kesariya'), song('Raataan'), song('Tum Hi Ho')];
const place = PlaybackProgress(Duration(minutes: 1), Duration(minutes: 4));

Future<void> start(WidgetTester t,
    {NebulaPlayerState? playing,
    RoomState roomState = const RoomState(),
    Map<String, Object> prefs = const {},
    Size size = const Size(393, 852),
    double text = 1,
    bool still = false,
    SongDetails? details,
    SongDetailsSource? source,
    List<Override> more = const [],
    PlaybackProgress at = place}) async {
  await startApp(t,
      playing: playing ?? on(songs[0]),
      roomState: roomState,
      prefs: prefs,
      size: size,
      text: text,
      still: still,
      overrides: [
        songPlaceProvider.overrideWithValue(at),
        ...more,
        songDetailsSourceProvider.overrideWithValue(source ?? _Known(details)),
        playingListProvider.overrideWith(
            (ref) => PlayingList(id: 'l', title: 'L', songs: songs)),
      ]);
  await openPlace(t, 1);
}

class _Known implements SongDetailsSource {
  _Known(this.d);
  final SongDetails? d;
  @override
  Future<SongDetails?> fetch(String videoId) async => d;
}

Finder cover() => find.byType(NoorCover);
Finder picture() => find.descendant(
    of: cover(),
    matching: find.byWidgetPredicate((w) => w is NoorPicture && w.size > 60));
double wave(WidgetTester t) => t.widget<NoorPicture>(picture()).wave;
Finder dot() => find.byKey(const ValueKey('ring dot'));
NoorRingPainter ring(WidgetTester t) => t
    .widgetList<CustomPaint>(
        find.descendant(of: cover(), matching: find.byType(CustomPaint)))
    .map((c) => c.painter)
    .whereType<NoorRingPainter>()
    .first;
Future<void> slide(WidgetTester t, double dx, {int ms = 500}) async {
  await t.timedDragFrom(
      t.getCenter(cover()), Offset(dx, 0), Duration(milliseconds: ms));
  await rest(t);
}

/// No answer the first time.
class _Late implements SongDetailsSource {
  int asked = 0;
  @override
  Future<SongDetails?> fetch(String videoId) async => ++asked < 2
      ? null
      : SongDetails(videoId: videoId, channel: 'x', views: 1200, likes: 3);
}

void main() {
  setUpAll(realLetters);

  testWidgets(
      'a wave while it plays, a circle when paused, in between it '
      'melts', (t) async {
    await start(t);
    expect(wave(t), closeTo(kNoorWave, .0001));
    player.show(on(songs[0], NebulaPlayerStatus.paused));
    await t.pump();
    await t.pump(const Duration(milliseconds: 250));
    expect(wave(t), inExclusiveRange(0, kNoorWave));
    expect(ring(t).wave, wave(t), reason: 'the ring goes along');
    await rest(t);
    expect(wave(t), 0);
  });

  testWidgets('with less motion it changes at once', (t) async {
    await start(t, still: true);
    player.show(on(songs[0], NebulaPlayerStatus.paused));
    await t.pump();
    await t.pump();
    expect(wave(t), 0);
  });

  testWidgets('at rest nothing asks for another frame', (t) async {
    await start(t);
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  testWidgets(
      'sliding: left the next song, right the one before, round at '
      'the ends', (t) async {
    await start(t);
    await slide(t, -150);
    await slide(t, 150);
    await slide(t, 150);
    expect(player.did, ['play Raataan', 'play Kesariya', 'play Tum Hi Ho']);
    expect(player.queue, hasLength(3));
    expect(t.getCenter(picture()).dx, closeTo(196.5, .6), reason: 'it is back');
  });

  testWidgets('a short slide, or one taken back, changes nothing', (t) async {
    await start(t);
    await slide(t, -50);
    final g = await t.startGesture(t.getCenter(cover()));
    for (final dx in [-60.0, -90.0, 80.0, 60.0]) {
      await g.moveBy(Offset(dx, 0));
      await t.pump(const Duration(milliseconds: 60));
    }
    await g.up();
    await rest(t);
    expect(player.did, isEmpty);
  });

  testWidgets('the picture follows the finger, the ring stays', (t) async {
    await start(t);
    final g = await t.startGesture(t.getCenter(cover()));
    await g.moveBy(const Offset(-30, 0));
    await g.moveBy(const Offset(-60, 0));
    await t.pump();
    expect(t.getCenter(picture()).dx, lessThan(150));
    expect(t.getCenter(cover()).dx, closeTo(196.5, .6));
    await g.up();
    await rest(t);
  });

  testWidgets('sliding can be switched off', (t) async {
    await start(t, prefs: {'noor_gestures_off': '["playerRecordSwipe"]'});
    await slide(t, -150);
    expect(player.did, isEmpty);
  });

  testWidgets('two taps like the song with a heart, two more take it back',
      (t) async {
    await start(t);
    Future<void> twice() async {
      await t.tap(cover());
      await t.pump(const Duration(milliseconds: 120));
      await t.tap(cover());
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }

    bool liked() => box(t).read(isSongLikedProvider(songs[0]));
    await twice();
    expect(liked(), isTrue);
    await rest(t);
    await twice();
    expect(liked(), isFalse);
    // Two slow taps pause it and play on.
    expect(player.did, isEmpty);
    await t.tap(cover());
    await t.pump(const Duration(milliseconds: 500));
    expect(player.did, ['toggle']);
    await t.tap(cover());
    await rest(t);
    expect(liked(), isFalse);
    expect(player.did, ['toggle', 'toggle']);
  });

  testWidgets('holding it opens the details; again, a pull or Back closes them',
      (t) async {
    await start(t);
    final big = t.getRect(picture());
    await t.longPress(cover());
    await rest(t);
    expect(find.byType(NoorSongDetails), findsOneWidget);
    final small = t.getRect(picture());
    expect(small.width, lessThan(big.width / 2));
    expect(small.left, lessThan(big.left));
    expect(find.text('Song details'), findsOneWidget);
    expect(find.text('Now playing'), findsNothing);
    await slide(t, -80);
    expect(player.did, isEmpty, reason: 'it only slides when it is large');
    await t.tap(cover());
    await rest(t);
    expect(player.did, ['toggle'], reason: 'a tap always pauses');
    expect(find.byType(NoorSongDetails), findsOneWidget);
    await t.longPress(cover());
    await rest(t);
    expect(find.byType(NoorSongDetails), findsNothing);
    expect(t.getRect(picture()), rectMoreOrLessEquals(big, epsilon: .5));
    // A pull down closes them and leaves the player, also on the handle.
    for (final from in [
      () => t.getCenter(find.text('Song details')),
      () => t.getCenter(labelled('Open Arijit Singh')),
    ]) {
      await t.longPress(cover());
      await rest(t);
      await t.dragFrom(from(), const Offset(0, 160));
      await rest(t);
      expect(find.byType(NoorSongDetails), findsNothing);
      expect(find.byType(NoorPlayerSheet), findsOneWidget);
      expect(t.getRect(picture()), rectMoreOrLessEquals(big, epsilon: .5));
    }
    await t.longPress(cover());
    await rest(t);
    await t.tap(labelled('Close the details'));
    await rest(t);
    expect(find.byType(NoorSongDetails), findsNothing);
    await t.longPress(cover());
    await rest(t);
    await back(t);
    expect(find.byType(NoorSongDetails), findsNothing);
    expect(find.byType(NoorPlayerSheet), findsOneWidget);
    // Closing the player forgets them.
    await t.longPress(cover());
    await rest(t);
    await openPlace(t, 0);
    await openPlace(t, 1);
    expect(find.byType(NoorSongDetails), findsNothing);
  });

  testWidgets('details that cannot be loaded: no empty card and no message',
      (t) async {
    await start(t);
    stage(t).showDetails(true);
    await rest(t);
    expect(find.textContaining('could not be loaded'), findsNothing);
    expect(find.textContaining('views'), findsNothing);
    expect(labelled('Open Arijit Singh'), findsOneWidget);
    // Beside the cover: like it, and put it into a playlist.
    await t.tap(labelled('Like'));
    await rest(t);
    expect(box(t).read(likedProvider).map((s) => s.title), ['Kesariya']);
    await t.tap(labelled('Add to a playlist'));
    await rest(t);
    expect(labelled('New playlist'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('details that failed once are asked for again', (t) async {
    final source = _Late();
    await start(t, source: source);
    expect(source.asked, 1);
    stage(t).showDetails(true);
    await rest(t);
    expect(source.asked, 2);
    expect(find.text('views'), findsOneWidget);
  });

  testWidgets('the time stands over the name, in the player and the queue',
      (t) async {
    await start(t);
    for (final at in [1, 2]) {
      await openPlace(t, at);
      final sheet = find.byType(NoorPlayerSheet);
      expect(
          t
              .getCenter(find.descendant(
                  of: sheet,
                  matching: find.textContaining('01:00', findRichText: true)))
              .dy,
          lessThan(t
              .getCenter(
                  find.descendant(of: sheet, matching: find.text('Kesariya')))
              .dy));
    }
  });

  group('into the queue', () {
    for (final (name, by, size, text) in const [
      ('Kesariya', 'Arijit Singh', Size(393, 852), 1.0),
      (
        'A long name that needs more than one line here',
        'Aa One, Bb Two, Cc Three, Dd Four, Ee Five',
        Size(393, 852),
        1.0
      ),
      ('Party', 'Aa One, Bb Two', Size(280, 653), 1.35),
    ]) {
      testWidgets('$by: name, time and singers go there, none disappears',
          (t) async {
        await start(t, playing: on(song(name, by)), size: size, text: text);
        for (final to in [2, 1]) {
          stage(t).moveTo(to);
          await t.pump();
          var seen = 0;
          for (var i = 0; i < 40; i++) {
            await t.pump(const Duration(milliseconds: 16));
            final words = find.byWidgetPredicate(
                (w) => w is CustomPaint && w.painter is NoorWordFlight);
            if (words.evaluate().isEmpty) continue;
            seen++;
            final flight =
                t.widget<CustomPaint>(words).painter! as NoorWordFlight;
            expect(flight.words, isNotEmpty);
            // No word goes from or to another word's place.
            for (final (i, a) in flight.words.indexed) {
              for (final b in flight.words.skip(i + 1)) {
                expect(a.from.deflate(1).overlaps(b.from.deflate(1)), isFalse);
                expect(a.to.deflate(1).overlaps(b.to.deflate(1)), isFalse);
              }
            }
            expect(find.byType(NoorSingerFlight), findsOneWidget);
            expect(find.textContaining('01:00', findRichText: true),
                findsOneWidget);
            expect(t.takeException(), isNull);
          }
          expect(seen, greaterThan(5));
          await rest(t);
          expect(find.byType(NoorSingerFlight), findsNothing);
          expect(
              find.textContaining('01:00', findRichText: true), findsOneWidget);
        }
      });
    }

    testWidgets('they begin and end just where they stand', (t) async {
      await start(t);
      final name = find.descendant(
          of: find.byType(NoorPlayerSheet), matching: find.text('Kesariya'));
      final big = t.getRect(name);
      stage(t).moveTo(2);
      await t.pump();
      await t.pump(const Duration(milliseconds: 32));
      final flight = t
          .widget<CustomPaint>(find.byWidgetPredicate(
              (w) => w is CustomPaint && w.painter is NoorWordFlight))
          .painter! as NoorWordFlight;
      final sheet = t.getTopLeft(find.byType(NoorPlayerSheet));
      expect(flight.words.single.from.left, closeTo(big.left, 1));
      await rest(t);
      final small = t.getRect(name);
      expect(flight.words.single.to.center.dx, closeTo(small.center.dx, 1));
      expect(flight.words.single.to.center.dy, closeTo(small.center.dy, 2));
      expect(sheet.dx, 0);
    });

    testWidgets('one button for the mode, no number and no second text',
        (t) async {
      await start(t);
      await openPlace(t, 2);
      expect(find.textContaining(RegExp(r'^\d+ songs?$')), findsNothing);
      for (final (mode, head) in [
        (NoorPlayMode.shuffle, 'Queue shuffled'),
        (NoorPlayMode.repeatSong, 'Queue on hold'),
        (NoorPlayMode.inOrder, 'Queue'),
      ]) {
        await t.tap(find.descendant(
            of: find.byType(NoorQueueSheet), matching: labelled('Play mode')));
        await rest(t);
        expect(box(t).read(playModeProvider), mode);
        expect(find.text(head, findRichText: true), findsOneWidget);
        expect(find.textContaining('repeats'), findsNothing);
      }
    });
  });

  group('who sings', () {
    testWidgets('one: on the right; a tap opens the details, there their page',
        (t) async {
      await start(t);
      final pill = labelled('Arijit Singh. Song details');
      expect(t.getRect(pill).right, closeTo(373, 1));
      await t.tap(pill);
      await rest(t);
      expect(find.byType(NoorSongDetails), findsOneWidget);
      await t.tap(labelled('Open Arijit Singh'));
      await rest(t);
      expect(find.byType(NoorSingerPage), findsOneWidget);
      expect(find.byType(NoorPlayerSheet), findsNothing);
    });

    testWidgets('two: across from the name too, the second a circle',
        (t) async {
      await start(t,
          playing: on(song('Duet', 'Arijit Singh, Shreya Ghoshal - Topic')));
      final all = labelled('Singers: Arijit Singh, Shreya Ghoshal');
      expect(t.getRect(all).right, closeTo(373, 1));
      expect(t.getRect(all).center.dy,
          closeTo(t.getRect(find.text('Duet').first).center.dy, 3));
      expect(find.text('Arijit Singh'), findsWidgets);
      expect(find.text('Shreya Ghoshal'), findsNothing);
      await openPlace(t, 2);
      final stack = t.getRect(all);
      expect(stack.right, closeTo(373, 1));
      expect(stack.height, greaterThan(stack.width * 1.5),
          reason: 'one under the other');
      await t.tap(all);
      await rest(t);
      expect(find.byType(NoorSongDetails), findsOneWidget);
      expect(labelled('Open Shreya Ghoshal'), findsOneWidget);
    });

    for (final size in const [Size(280, 653), Size(393, 852)]) {
      testWidgets(
          'eight on ${size.width.round()}: those that fit, and how many more',
          (t) async {
        await start(t,
            size: size,
            text: size.width < 300 ? 1.35 : 1,
            playing: on(song(
                'Party',
                'Aa One, Bb Two, Cc Three, Dd Four, Ee Five, Ff Six, Gg Seven, '
                    'Hh Eight')));
        expect(find.textContaining(RegExp(r'^\+[3-7]$')), findsOneWidget);
        final all = t.getRect(labelled('Singers: Aa One'));
        expect(all.right, closeTo(size.width - 20, 1));
        // The name of the song keeps its place.
        expect(all.left, greaterThan(size.width * .4));
        expect(find.text('Party'), findsWidgets);
        expect(all.bottom,
            lessThanOrEqualTo(t.getTopLeft(find.byType(NoorDock)).dy + 1));
        await openPlace(t, 2);
        expect(find.text('+5'), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }

    test('details that name only the first of them take nobody away', () {
      const d = SongDetails(
          videoId: 'x', channel: 'Sony', artistName: 'Arijit Singh');
      expect(allSingersOf(song('Duet', 'Arijit Singh, Shreya Ghoshal'), d),
          ['Arijit Singh', 'Shreya Ghoshal']);
      expect(allSingersOf(song('Kesariya', 'T-Series'), d), ['Arijit Singh']);
    });

    testWidgets('without a page nobody shows, and each person once', (t) async {
      final names = {
        'Diljit Dosanjh':
            const ArtistRef(id: 'UCaaaaaaaaaaaaaaaa1', name: 'Diljit'),
        'Diljit': const ArtistRef(id: 'UCaaaaaaaaaaaaaaaa1', name: 'Diljit'),
        'Speed Records': null,
      };
      await start(t,
          playing: on(song('Channo | Punjab 1984', names.keys.join(', '))),
          more: [
            singerByNameProvider.overrideWith((ref, n) async => names[n])
          ]);
      expect(labelled('Diljit Dosanjh. Song details'), findsOneWidget);
      expect(find.textContaining('Speed Records'), findsNothing);
      expect(find.text('Channo'), findsWidgets);
      player.show(on(song('Kaim', 'Speed Records')));
      await rest(t);
      expect(labelled('Speed Records'), findsNothing);
      stage(t).showDetails(true);
      await rest(t);
      expect(labelled('Open Speed'), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('the details know more than the channel', (t) async {
      await start(t,
          playing: on(song('Kesariya', 'T-Series')),
          details: const SongDetails(
              videoId: 'x',
              channel: 'T-Series',
              description: 'Singers: Arijit Singh, Shreya Ghoshal'));
      expect(labelled('Singers: Arijit Singh, Shreya Ghoshal'), findsOneWidget);
    });
  });

  group('the dot on the ring', () {
    testWidgets(
        'dragged half way round: the time goes along, the song jumps '
        'when the finger lets go', (t) async {
      await start(t);
      expect(find.text('01:00  |  04:00', findRichText: true), findsOneWidget);
      final middle = t.getCenter(cover());
      final g = await t.startGesture(t.getCenter(dot()));
      await g.moveTo(middle + const Offset(90, 90));
      await g.moveTo(middle + const Offset(0, 120));
      await t.pump();
      expect(find.text('02:00  |  04:00', findRichText: true), findsOneWidget);
      expect(player.place, isNull);
      await g.up();
      await rest(t);
      expect(player.place, const Duration(minutes: 2));
      expect(player.did, ['seek']);
      expect(find.text('01:00  |  04:00', findRichText: true), findsOneWidget,
          reason: 'from here on the song itself says where it is');
    });

    testWidgets('past the top it stops', (t) async {
      await start(t);
      final middle = t.getCenter(cover());
      final g = await t.startGesture(t.getCenter(dot()));
      await g.moveTo(middle + const Offset(20, -110));
      await g.moveTo(middle + const Offset(-20, -110));
      await g.up();
      await rest(t);
      expect(player.place, Duration.zero);
    });

    testWidgets('is not there while a song loads or failed', (t) async {
      await start(t, playing: on(songs[0], NebulaPlayerStatus.loading));
      expect(dot(), findsNothing);
      expect(ring(t).played, isNull);
      player.show(on(songs[0], NebulaPlayerStatus.error));
      await rest(t);
      expect(dot(), findsNothing);
      expect(find.text('Could not play. Tap play to try again.'), findsWidgets);
    });

    testWidgets('TalkBack moves it in steps of ten seconds', (t) async {
      final view = t.ensureSemantics();
      await start(t);
      final node = t.getSemantics(labelled('Place in the song'));
      expect(node.value, '01:00 of 04:00');
      expect(node.increasedValue, '01:10');
      t.binding.performSemanticsAction(SemanticsActionEvent(
          type: SemanticsAction.increase,
          viewId: t.view.viewId,
          nodeId: node.id));
      expect(player.place, const Duration(seconds: 70));
      view.dispose();
    });
  });

  group('in a room', () {
    final guest = RoomState(
        role: RoomRole.listener,
        code: 'K7QM2X',
        room: room(['Aisha', 'Me', 'Rohan', 'Zoya'], playing: songs[0]));

    testWidgets("someone else leads: neither slide nor dot, it says so",
        (t) async {
      await start(t, roomState: guest);
      expect(find.text('Aisha leads'), findsOneWidget);
      await slide(t, -150);
      expect(player.did, ['next'], reason: 'that says who picks the songs');
      final g = await t.startGesture(t.getCenter(dot()));
      await g.moveBy(const Offset(-40, 60));
      await g.up();
      await rest(t);
      expect(player.place, place.position, reason: 'nothing moved');
    });

    testWidgets('the others are on the ring', (t) async {
      final view = t.ensureSemantics();
      await start(t, roomState: guest);
      expect(labelled('Aisha leads'), findsWidgets);
      expect(labelled('Rohan listens'), findsOneWidget);
      expect(labelled('You listen'), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);
      rooms.show(const RoomState());
      await rest(t);
      expect(find.text('+1'), findsNothing);
      view.dispose();
    });
  });

  testWidgets('the first opened player says that the cover slides, once',
      (t) async {
    await start(t, prefs: {'noor_hint_slide_cover': false});
    expect(find.text('Slide the cover for the next song'), findsOneWidget);
    final p = await SharedPreferences.getInstance();
    expect(p.getBool('noor_hint_slide_cover'), isTrue);
    await openPlace(t, 0);
    await openPlace(t, 1);
    expect(find.text('Slide the cover for the next song'), findsNothing);
  });

  testWidgets('the play mode is there again after a restart', (t) async {
    await start(t);
    box(t).read(playModeProvider.notifier).set(NoorPlayMode.shuffle);
    await rest(t);
    final p = await SharedPreferences.getInstance();
    expect(p.getString('noor_play_mode'), 'shuffle');
    await t.pumpWidget(const SizedBox());
    await start(t, prefs: {'noor_play_mode': 'shuffle'});
    expect(box(t).read(playModeProvider), NoorPlayMode.shuffle);
  });

  testWidgets('a broken saved play mode is no harm', (t) async {
    await start(t, prefs: {'noor_play_mode': 7});
    expect(box(t).read(playModeProvider), NoorPlayMode.inOrder);
  });

  testWidgets('waiting for YouTube says for how long', (t) async {
    await start(t,
        playing: NebulaPlayerState(
            song: songs[0],
            status: NebulaPlayerStatus.loading,
            cooldownSeconds: 12));
    expect(find.text('The music server is busy, plays in 12 s'), findsWidgets);
  });

  testWidgets('TalkBack has every gesture of the cover', (t) async {
    final view = t.ensureSemantics();
    await start(t);
    final data =
        t.getSemantics(labelled('Cover of Kesariya')).getSemanticsData();
    final names = [
      for (final id in data.customSemanticsActionIds!)
        CustomSemanticsAction.getAction(id)!.label
    ];
    expect(names, ['Next song', 'Previous song', 'Like', 'Song details']);
    view.dispose();
  });

  for (final size in const [Size(280, 653), Size(360, 640), Size(800, 1280)]) {
    testWidgets('fits ${size.width.round()} with large text', (t) async {
      await start(t, size: size, text: 1.35);
      expect(t.takeException(), isNull);
      await openPlace(t, 2);
      expect(t.takeException(), isNull);
      expect(t.getSize(cover()).width, greaterThanOrEqualTo(120));
      await openPlace(t, 1);
      stage(t).showDetails(true);
      await rest(t);
      expect(t.takeException(), isNull);
    });
  }
}
