import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/gesture_settings_provider.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/now_playing_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/queue_rules.dart';
import 'package:noor/providers/song_actions_provider.dart';
import 'package:noor/screens/noor_dock.dart';
import 'package:noor/screens/noor_queue_sheet.dart';
import 'package:noor/screens/noor_stage_scope.dart';
import 'package:noor/services/rooms/room.dart';
import 'package:noor/services/song_details.dart';
import 'package:noor/theme/noor_icons.dart';
import 'package:noor/theme/noor_look.dart';
import 'package:noor/widgets/noor3/list_parts.dart';
import 'package:noor/widgets/noor3/noor_field.dart';
import 'package:noor/widgets/noor3/noor_picture.dart';
import 'package:noor/widgets/noor3/song_row.dart';

import 'support/noor_frame.dart';

/// The row of a song, the queue, and the sheets that open from them.

final songs = [
  for (final n in ['Kesariya', 'Raataan', 'Chaleya', 'Satranga', 'Lahore'])
    song(n, 'Singer of $n')
];

/// The liked songs as a page.
class LikedPage extends ConsumerWidget {
  const LikedPage(this.list, {this.live = false, super.key});

  /// Shows what is liked right now, as the Library does.
  final bool live;
  final NoorSongList list;
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      CustomScrollView(slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 60)),
        NoorSongSliver(
            songs: live ? ref.watch(likedSongsProvider) : songs, list: list),
        // As every page ends: room to scroll free of the bar.
        SliverToBoxAdapter(child: SizedBox(height: noorPageEnd(context))),
      ]);
}

Future<void> start(WidgetTester t,
    {NebulaPlayerState? playing,
    NoorSongList list = NoorSongList.liked,
    RoomState roomState = const RoomState(),
    Map<String, Object> prefs = const {},
    Size size = const Size(393, 852),
    double text = 1,
    int place = 0,
    bool live = false,
    SongDetailsSource? details}) async {
  await startApp(t,
      playing: playing ?? const NebulaPlayerState(),
      roomState: roomState,
      size: size,
      text: text,
      prefs: {'nebula_liked': saved(songs), ...prefs},
      pages: (p) => p == kNoorFirstPage ? LikedPage(list, live: live) : null,
      overrides: [
        if (details != null)
          songDetailsSourceProvider.overrideWithValue(details),
      ]);
  await box(t).read(libraryReadyProvider.future);
  await rest(t, 3);
  if (place > 0) await openPlace(t, place);
}

Finder row(String title) =>
    find.byWidgetPredicate((w) => w is NoorSongRow && w.song.title == title);
Future<void> swipe(WidgetTester t, String title, [double dx = -160]) async {
  await t.timedDrag(
      row(title), Offset(dx, 0), const Duration(milliseconds: 400));
  await rest(t, 8);
}

/// How far the row is slid aside.
double slid(WidgetTester t, String title) =>
    -t
        .getTopLeft(find.descendant(of: row(title), matching: find.text(title)))
        .dx +
    88;
List<String> titles(Iterable<Song> l) => [for (final s in l) s.title];
List<String> liked(WidgetTester t) => titles(box(t).read(likedSongsProvider));
List<String> upcoming(WidgetTester t) => titles(box(t).read(upcomingProvider));
Future<void> tapAction(WidgetTester t, String title, String word) async {
  await swipe(t, title);
  await t.tap(find.descendant(of: row(title), matching: find.text(word)));
  await rest(t);
}

/// Holds a row, then drags it.
Future<void> carry(WidgetTester t, String title, double dy) async {
  final g = await t.startGesture(t.getCenter(row(title)));
  await t.pump(const Duration(milliseconds: 300));
  for (var i = 0; i < 10; i++) {
    await g.moveBy(Offset(0, dy / 10));
    await t.pump(const Duration(milliseconds: 40));
  }
  await g.up();
  await rest(t);
}

class _Details implements SongDetailsSource {
  _Details(this.d);
  final SongDetails? d;
  @override
  Future<SongDetails?> fetch(String videoId) async => d;
}

class _Later implements SongDetailsSource {
  _Later(this.answer);
  final Completer<SongDetails?> answer;
  @override
  Future<SongDetails?> fetch(String videoId) => answer.future;
}

void main() {
  setUpAll(realLetters);

  testWidgets('no dots beside a song; only while the swipe is switched off',
      (t) async {
    await start(t);
    final dots = find
        .byWidgetPredicate((w) => w is NoorIcon && w.glyph == NoorGlyph.more);
    expect(dots, findsNothing);
    await t.pumpWidget(const SizedBox());
    await start(t, prefs: {GestureSettingsNotifier.key: '["songCardSwipe"]'});
    expect(dots, findsWidgets);
  });

  group('swipe', () {
    testWidgets('left opens the actions, right closes them', (t) async {
      await start(t);
      await swipe(t, 'Raataan');
      expect(slid(t, 'Raataan'), closeTo(198, 1));
      for (final word in ['Queue', 'Playlist', 'Delete']) {
        expect(find.text(word).hitTestable(), findsOneWidget);
      }
      await swipe(t, 'Raataan', 120);
      expect(slid(t, 'Raataan'), closeTo(0, 1));
      expect(find.text('Delete'), findsNothing);
    });

    testWidgets('a short one goes back', (t) async {
      await start(t);
      await swipe(t, 'Raataan', -60);
      expect(slid(t, 'Raataan'), closeTo(0, 1));
    });

    testWidgets('one row at a time; a tap on it or beside it closes it',
        (t) async {
      await start(t);
      await swipe(t, 'Raataan');
      await swipe(t, 'Chaleya');
      expect(slid(t, 'Raataan'), closeTo(0, 1));
      expect(slid(t, 'Chaleya'), closeTo(198, 1));
      await t.tapAt(t.getCenter(row('Chaleya')) - const Offset(150, 0));
      await rest(t);
      expect(slid(t, 'Chaleya'), closeTo(0, 1));
      expect(player.did, isEmpty, reason: 'it only closed');
      await swipe(t, 'Chaleya');
      await t.tapAt(const Offset(200, 640));
      await rest(t);
      expect(slid(t, 'Chaleya'), closeTo(0, 1));
    });

    testWidgets('Back closes it first', (t) async {
      await start(t);
      await swipe(t, 'Raataan');
      await t.binding.handlePopRoute();
      await rest(t);
      expect(slid(t, 'Raataan'), closeTo(0, 1));
    });

    testWidgets('switched off, ⋯ still does it', (t) async {
      await start(t, prefs: {'noor_gestures_off': '["songCardSwipe"]'});
      await swipe(t, 'Raataan');
      expect(slid(t, 'Raataan'), closeTo(0, 1));
      await t.tapAt(t.getCenter(row('Raataan')) + const Offset(108, 0));
      await rest(t);
      expect(slid(t, 'Raataan'), closeTo(198, 1));
    });

    testWidgets('Settings names exactly the actions a song shows', (t) async {
      await start(t);
      await swipe(t, 'Raataan');
      final said = NoorGesture.songCardSwipe.subtitle;
      for (final word in ['Queue', 'Playlist', 'Delete']) {
        expect(find.text(word), findsOneWidget);
        expect(said.toLowerCase(), contains(word.toLowerCase()));
      }
    });
  });

  testWidgets('only Play plays the song; on the one that plays it pauses',
      (t) async {
    await start(t);
    await t.tap(row('Chaleya'));
    await rest(t);
    expect(player.did, isEmpty, reason: 'that opens its details');
    await t.tap(playIn(row('Chaleya')));
    await rest(t);
    expect(player.did, ['play Chaleya']);
    expect(titles(player.queue!), titles(songs));
    player.show(on(songs[2]));
    await rest(t);
    expect(labelled('Pause Chaleya'), findsOneWidget);
    await t.tap(playIn(row('Chaleya')));
    await rest(t);
    expect(player.did, hasLength(2));
    expect(player.did.last, isNot(startsWith('play ')));
    expect(stage(t).place, 0);
  });

  group('two taps', () {
    Future<void> twice(WidgetTester t, String title) async {
      final at = t.getTopLeft(row(title)) + const Offset(140, 30);
      await t.tapAt(at);
      await t.pump(const Duration(milliseconds: 90));
      await t.tapAt(at);
      await rest(t);
    }

    testWidgets('in Liked songs take it out; Undo puts it back in its place',
        (t) async {
      await start(t, live: true);
      final was = liked(t);
      await twice(t, 'Raataan');
      expect(liked(t), isNot(contains('Raataan')));
      expect(row('Raataan'), findsNothing);
      expect(find.text('Raataan is not liked any more'), findsOneWidget);
      await t.tap(find.text('Undo'));
      await rest(t);
      expect(liked(t), was);
    });

    testWidgets(
        'in another list like it, again and it is taken back; '
        'nothing opens or plays', (t) async {
      await start(t, list: NoorSongList.other, prefs: {
        'nebula_liked': saved([songs[0]])
      });
      final high = t.getSize(row('Raataan'));
      final next = t.getTopLeft(row('Chaleya'));
      await twice(t, 'Raataan');
      expect(liked(t), ['Raataan', 'Kesariya']);
      expect(t.getSize(row('Raataan')), high);
      expect(t.getTopLeft(row('Chaleya')), next);
      await twice(t, 'Raataan');
      expect(liked(t), ['Kesariya']);
      expect(player.did, isEmpty);
      await t.pump(const Duration(seconds: 6));
      await rest(t);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('on two songs are one tap on each', (t) async {
      await start(t, details: _Details(null));
      await t.tap(row('Raataan'));
      await t.pump(const Duration(milliseconds: 60));
      await t.tap(row('Chaleya'));
      await rest(t);
      expect(liked(t), titles(songs));
    });
  });

  group('a tap opens the song into a card', () {
    const known = SongDetails(
        videoId: 'x',
        channel: 'c',
        views: 2500000,
        likes: 1200,
        albumName: 'Pathaan');
    double high(WidgetTester t, String title) => t
        .getSize(find
            .ancestor(of: row(title), matching: find.byType(ClipPath))
            .first)
        .height;

    for (final (size, text) in const [
      (Size(393, 852), 1.0),
      (Size(280, 653), 1.35),
    ]) {
      testWidgets('one at a time, on ${size.width.round()}', (t) async {
        await start(t, details: _Details(known), size: size, text: text);
        final plain = high(t, 'Raataan');
        await t.tap(row('Raataan'));
        await rest(t);
        expect(high(t, 'Raataan'), greaterThan(plain + 100));
        expect(labelled('2.5M views'), findsOneWidget);
        expect(find.text('Pathaan'), findsOneWidget);
        expect(labelled('Open Singer of Raataan'), findsOneWidget);
        await t.tap(row('Kesariya'));
        await rest(t);
        expect(high(t, 'Raataan'), plain);
        expect(high(t, 'Kesariya'), greaterThan(plain + 100));
        expect(labelled('2.5M views'), findsOneWidget);
        await t.tap(row('Kesariya'));
        await rest(t);
        expect(high(t, 'Kesariya'), plain);
        expect(labelled('2.5M views'), findsNothing);
        expect(player.did, isEmpty);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('it waits for everything, then shows all of it at once',
        (t) async {
      final answer = Completer<SongDetails?>();
      await start(t, details: _Later(answer));
      final plain = high(t, 'Raataan');
      await t.tap(row('Raataan'));
      // A second tap could have followed.
      await t.pump(NoorLook.doubleTapCover);
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      final waiting = high(t, 'Raataan');
      expect(waiting, greaterThan(plain + 40));
      expect(labelled('Loading'), findsOneWidget);
      expect(labelled('Open Singer of Raataan'), findsNothing,
          reason: 'known already, but it would be pushed down');
      answer.complete(known);
      // From here on it only grows, and no tile comes later than another.
      var before = waiting;
      for (var i = 0; i < 40; i++) {
        await t.pump(const Duration(milliseconds: 20));
        final now = high(t, 'Raataan');
        expect(now, greaterThanOrEqualTo(before - .01));
        before = now;
        expect(labelled('2.5M views').evaluate().length,
            labelled('Open Singer of Raataan').evaluate().length);
      }
      expect(labelled('2.5M views'), findsOneWidget);
      expect(find.text('Pathaan'), findsOneWidget);
      expect(before, greaterThan(waiting + 100));
    });

    testWidgets('nothing known: only who sings it, no message', (t) async {
      await start(t, details: _Details(null));
      await t.tap(row('Raataan'));
      await rest(t);
      expect(labelled('Open Singer of Raataan'), findsOneWidget);
      expect(find.textContaining('could not'), findsNothing);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('a low one comes up from behind the bar', (t) async {
      await start(t,
          details: _Details(known),
          playing: on(songs[0]),
          prefs: {'nebula_liked': '[]'},
          size: const Size(393, 640));
      await t.tap(row('Satranga'));
      await rest(t);
      expect(t.getRect(find.text('Pathaan')).bottom,
          lessThan(t.getTopLeft(find.byType(NoorDock)).dy));
    });

    testWidgets('it can still be swiped, and TalkBack says that it is open',
        (t) async {
      final view = t.ensureSemantics();
      await start(t, details: _Details(known));
      await t.tap(row('Raataan'));
      await rest(t);
      expect(t.getSemantics(find.text('Raataan')).flagsCollection.isExpanded,
          Tristate.isTrue);
      await swipe(t, 'Raataan');
      expect(slid(t, 'Raataan'), closeTo(198, 1));
      expect(find.text('Playlist').hitTestable(), findsOneWidget);
      view.dispose();
    });
  });

  group('Queue', () {
    testWidgets('puts songs behind the one that plays, in the order added',
        (t) async {
      await start(t, playing: on(songs[0]));
      await tapAction(t, 'Satranga', 'Queue');
      expect(find.text('Satranga plays next'), findsOneWidget);
      await tapAction(t, 'Lahore', 'Queue');
      expect(find.text('Lahore added to the queue'), findsOneWidget);
      expect(upcoming(t), ['Satranga', 'Lahore', 'Raataan', 'Chaleya']);
      expect(titles(player.order!).first, 'Kesariya');
      // Again takes it out.
      await tapAction(t, 'Satranga', 'Queued');
      expect(find.text('Satranga taken out of the queue'), findsOneWidget);
      expect(upcoming(t), isNot(contains('Satranga')));
      expect(liked(t), titles(songs), reason: 'the list itself stays');
    });

    testWidgets('nothing plays: it just plays', (t) async {
      await start(t);
      await tapAction(t, 'Satranga', 'Queue');
      expect(player.did, ['play Satranga']);
    });

    testWidgets('the song that plays is not put in again', (t) async {
      await start(t, playing: on(songs[0]));
      await tapAction(t, 'Kesariya', 'Queue');
      expect(find.text('Kesariya is playing now'), findsOneWidget);
    });

    testWidgets("in someone's room it asks for the song", (t) async {
      await start(t,
          playing: on(songs[0]),
          roomState: RoomState(
              role: RoomRole.listener, code: 'K', room: room(['Aisha', 'Me'])));
      await tapAction(t, 'Satranga', 'Queue');
      expect(player.did, ['play Satranga'],
          reason: 'the player turns that into a wish');
      expect(box(t).read(userQueueProvider), isNull);
    });
  });

  group('Delete', () {
    testWidgets('takes the song away everywhere, Undo brings it back',
        (t) async {
      await start(t, prefs: {
        'nebula_history': saved([songs[2], songs[1]])
      });
      final c = box(t);
      final list = await c.read(playlistProvider.notifier).create('Road');
      await c.read(playlistProvider.notifier).addSong(list.id, songs[1]);
      await tapAction(t, 'Raataan', 'Delete');
      expect(find.text('Raataan deleted'), findsOneWidget);
      expect(liked(t), isNot(contains('Raataan')));
      expect(titles(c.read(historyProvider)), ['Chaleya']);
      expect(c.read(playlistProvider).single.songs, isEmpty);
      await t.tap(find.text('Undo'));
      await rest(t);
      expect(liked(t), titles(songs));
      expect(titles(c.read(historyProvider)), ['Chaleya', 'Raataan']);
      expect(titles(c.read(playlistProvider).single.songs), ['Raataan']);
    });

    testWidgets('stops the song when it plays', (t) async {
      await start(t, playing: on(songs[1]));
      await tapAction(t, 'Raataan', 'Delete');
      expect(player.did, ['stop']);
    });

    testWidgets('is not there in an album or in search: like is', (t) async {
      await start(t, list: NoorSongList.other, prefs: {'nebula_liked': '[]'});
      await tapAction(t, 'Raataan', 'Like');
      expect(find.text('Raataan liked'), findsOneWidget);
      expect(liked(t), ['Raataan']);
      await swipe(t, 'Raataan');
      expect(find.text('Unlike'), findsOneWidget);
      expect(find.text('Delete'), findsNothing);
    });

    testWidgets('holding a song in such a list opens its actions', (t) async {
      await start(t, list: NoorSongList.other);
      await t.longPress(row('Raataan'));
      await rest(t);
      expect(slid(t, 'Raataan'), closeTo(198, 1));
    });
  });

  group('add to a playlist', () {
    Future<Playlist> made(WidgetTester t, String name, [Song? s]) async {
      final n = box(t).read(playlistProvider.notifier);
      final p = await n.create(name);
      if (s != null) await n.addSong(p.id, s);
      await rest(t, 2);
      return p;
    }

    Map<String, List<String>> lists(WidgetTester t) => {
          for (final p in box(t).read(playlistProvider)) p.name: titles(p.songs)
        };

    testWidgets('adds, moves and takes out, with Undo', (t) async {
      await start(t);
      await made(t, 'Road', songs[3]);
      await made(t, 'Bollywood', songs[1]);
      await tapAction(t, 'Kesariya', 'Playlist');
      expect(labelled('Add to Road'), findsOneWidget);
      expect(labelled('New playlist'), findsOneWidget);
      await t.tap(find.text('Road'));
      await rest(t);
      expect(find.text('Added to Road'), findsOneWidget);
      expect(find.byType(NoorField), findsNothing);
      // It lives in one playlist: another one moves it.
      await tapAction(t, 'Raataan', 'Playlist');
      expect(labelled('Take out of Bollywood'), findsOneWidget);
      await t.tap(find.text('Road'));
      await rest(t);
      expect(find.text('Moved to Road'), findsOneWidget);
      expect(lists(t), {
        'Road': ['Satranga', 'Kesariya', 'Raataan'],
        'Bollywood': <String>[]
      });
      await t.tap(find.text('Undo'));
      await rest(t);
      expect(lists(t), {
        'Road': ['Satranga', 'Kesariya'],
        'Bollywood': ['Raataan']
      });
      await tapAction(t, 'Raataan', 'Playlist');
      await t.tap(find.text('Bollywood'));
      await rest(t);
      expect(find.text('Taken out of Bollywood'), findsOneWidget);
      await t.tap(find.text('Undo'));
      await rest(t);
      expect(lists(t)['Bollywood'], ['Raataan']);
    });

    Finder tick() => find.bySemanticsLabel('Create the playlist');
    Future<void> newOne(WidgetTester t) async {
      await tapAction(t, 'Kesariya', 'Playlist');
      await t.tap(labelled('New playlist'));
      await rest(t);
    }

    testWidgets('a new one: the circle becomes a field, the tick waits',
        (t) async {
      await start(t);
      await made(t, 'Road', songs[2]);
      await tapAction(t, 'Kesariya', 'Playlist');
      final circle = t.getRect(labelled('New playlist'));
      await t.tap(labelled('New playlist'));
      await rest(t);
      final field = find.byType(TextField);
      expect(field, findsOneWidget);
      expect(t.getRect(field).width, greaterThan(circle.width));
      expect(find.text('Name your playlist'), findsOneWidget);
      expect(tick().hitTestable(), findsNothing);
      expect(find.bySemanticsLabel('Cancel'), findsOneWidget);
      for (final (name, says) in [
        ('M', 'At least 2 letters'),
        ('   ', 'Name your playlist'),
        (' road ', 'You already have one with this name'),
      ]) {
        await t.enterText(field, name);
        await rest(t, 3);
        expect(find.text(says), findsOneWidget);
        expect(tick().hitTestable(), findsNothing, reason: name);
        // Done on the keyboard is no way around it.
        await t.testTextInput.receiveAction(TextInputAction.done);
        await rest(t, 3);
        expect(lists(t).keys, ['Road']);
      }
      await t.enterText(field, ' Monday ');
      await rest(t, 3);
      expect(find.text('Kesariya goes in first'), findsOneWidget);
      await t.tap(tick());
      await t.pump();
      await t.pump(const Duration(milliseconds: 700));
      expect(find.text('Monday is ready'), findsOneWidget);
      await rest(t, 20);
      expect(find.byType(TextField), findsNothing);
      expect(labelled('Add to Road'), findsNothing);
      expect(lists(t)['Monday'], ['Kesariya']);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('the cross and Back go one step back, nothing is made',
        (t) async {
      await start(t);
      await made(t, 'Road', songs[2]);
      await newOne(t);
      await t.enterText(find.byType(TextField), 'Monday');
      await rest(t, 3);
      await t.tap(find.bySemanticsLabel('Cancel'));
      await rest(t);
      expect(find.byType(TextField), findsNothing);
      expect(labelled('Add to Road'), findsOneWidget);
      await t.tap(labelled('New playlist'));
      await rest(t);
      expect(find.text('Name your playlist'), findsOneWidget,
          reason: 'the old name is dropped');
      await t.binding.handlePopRoute();
      await rest(t);
      expect(find.byType(TextField), findsNothing);
      expect(labelled('Add to Road'), findsOneWidget);
      expect(lists(t).keys, ['Road']);
    });

    testWidgets('an empty one is not offered', (t) async {
      await start(t);
      await made(t, 'Empty');
      await made(t, 'Road', songs[2]);
      await tapAction(t, 'Kesariya', 'Playlist');
      expect(labelled('Add to Road'), findsOneWidget);
      expect(labelled('Add to Empty'), findsNothing);
    });

    testWidgets('ten is the most', (t) async {
      await start(t, size: const Size(280, 653), text: 1.35);
      for (var i = 0; i < kMaxPlaylists; i++) {
        await made(t, 'List $i', song('Other $i'));
      }
      await tapAction(t, 'Kesariya', 'Playlist');
      expect(find.text('New playlist'), findsNothing);
      expect(find.text('10 is the most'), findsOneWidget);
      expect(t.takeException(), isNull);
      // All ten are on the screen, large enough, and none covers another.
      final spots = [
        for (var i = 0; i < kMaxPlaylists; i++)
          t.getCenter(find.descendant(
              of: labelled('Add to List $i'),
              matching: find.byType(NoorPicture)))
      ];
      for (final (i, a) in spots.indexed) {
        expect(a.dx, inInclusiveRange(27, 253));
        expect(a.dy, inInclusiveRange(54 + 27, 653 - 27));
        for (final b in spots.skip(i + 1)) {
          expect((a - b).distance, greaterThan(48));
        }
      }
      await t.tap(find.text('10 is the most'));
      await rest(t);
      expect(find.text('10 is the most'), findsNothing);
    });

    testWidgets('they swing out of the button one after the other, and back',
        (t) async {
      await start(t);
      for (final n in ['One', 'Two', 'Three']) {
        await made(t, n, song('In $n'));
      }
      await swipe(t, 'Kesariya');
      await t.tap(find.descendant(
          of: row('Kesariya'), matching: find.text('Playlist')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 16));
      await t.pump(const Duration(milliseconds: 180));
      // How far on its way each one is: they show while they come out.
      double out(String n) => t
          .widget<Opacity>(find
              .ancestor(
                  of: labelled('Add to $n'), matching: find.byType(Opacity))
              .first)
          .opacity;
      expect(out('One'), greaterThan(out('Two')));
      expect(out('Two'), greaterThan(out('Three')));
      expect(out('One'), lessThan(1));
      final before = t.getCenter(labelled('Add to One'));
      await rest(t);
      expect([out('One'), out('Two'), out('Three')], [1, 1, 1]);
      expect((t.getCenter(labelled('Add to One')) - before).distance,
          greaterThan(4));
      await t.tapAt(const Offset(20, 700)); // beside them
      await rest(t);
      expect(labelled('Add to One'), findsNothing);
      expect(titles(box(t).read(playlistProvider).expand((p) => p.songs)),
          isNot(contains('Kesariya')));
    });
  });

  group('the queue', () {
    Finder inQueue(String title) =>
        find.descendant(of: find.byType(NoorQueueSheet), matching: row(title));

    testWidgets(
        'holding a song and dragging it rearranges the list it comes '
        'from', (t) async {
      await start(t, playing: on(songs[1]), place: 2);
      expect(upcoming(t), ['Chaleya', 'Satranga', 'Lahore', 'Kesariya']);
      final g = await t.startGesture(t.getCenter(inQueue('Chaleya')));
      await t.pump(const Duration(milliseconds: 320));
      for (var i = 0; i < 10; i++) {
        await g.moveBy(const Offset(0, 7.5));
        await t.pump(const Duration(milliseconds: 40));
      }
      await g.up();
      await rest(t);
      expect(
          liked(t), ['Kesariya', 'Raataan', 'Satranga', 'Chaleya', 'Lahore']);
      expect(titles(player.order!), liked(t));
    });

    testWidgets('a quick drag scrolls instead', (t) async {
      await start(t, playing: on(songs[1]), place: 2);
      await t.timedDrag(inQueue('Chaleya'), const Offset(0, 80),
          const Duration(milliseconds: 150));
      await rest(t);
      expect(liked(t), titles(songs));
    });

    testWidgets('Play next, Play last and Delete leave the list alone',
        (t) async {
      await start(t, playing: on(songs[0]), place: 2);
      Future<void> act(String title, String word) async {
        await t.timedDrag(inQueue(title), const Offset(-160, 0),
            const Duration(milliseconds: 400));
        await rest(t, 8);
        await t.tap(
            find.descendant(of: inQueue(title), matching: find.text(word)));
        await rest(t);
      }

      await act('Satranga', 'Play next');
      expect(find.text('Satranga plays next'), findsOneWidget);
      expect(upcoming(t), ['Satranga', 'Raataan', 'Chaleya', 'Lahore']);
      await act('Satranga', 'Play last');
      expect(find.text('Satranga plays last'), findsOneWidget);
      expect(upcoming(t), ['Raataan', 'Chaleya', 'Lahore', 'Satranga']);
      await act('Chaleya', 'Delete');
      expect(find.text('Chaleya left the queue'), findsOneWidget);
      expect(upcoming(t), ['Raataan', 'Lahore', 'Satranga']);
      await t.tap(find.text('Undo'));
      await rest(t);
      expect(upcoming(t), contains('Chaleya'));
      expect(liked(t), titles(songs));
    });

    testWidgets("in someone's room nothing moves, a tap asks", (t) async {
      await start(t,
          playing: on(songs[0]),
          roomState: RoomState(
              role: RoomRole.listener,
              code: 'K',
              room: room(['Aisha', 'Me'],
                  playing: songs[0], queue: songs.sublist(1))),
          place: 2);
      await t.timedDrag(inQueue('Chaleya'), const Offset(-160, 0),
          const Duration(milliseconds: 400));
      await rest(t, 8);
      await t.tap(find.descendant(
          of: inQueue('Chaleya'), matching: find.text('Play next')));
      await rest(t);
      expect(find.text('Only Aisha can change the queue'), findsOneWidget);
      expect(upcoming(t).first, 'Raataan');
      await t.tap(playIn(inQueue('Satranga')));
      await rest(t);
      expect(player.did, ['play Satranga']);
    });

    testWidgets('one song alone: it says how to fill it', (t) async {
      await start(t,
          playing: on(song('Alone')),
          prefs: {
            'nebula_liked': saved([song('Alone')])
          },
          place: 2);
      expect(find.text('Swipe any song left to add it here.'), findsOneWidget);
      expect(find.text('0 songs'), findsNothing);
    });
  });

  testWidgets('a song moved past the end of the list lands at its front',
      (t) async {
    await start(t, playing: on(songs[2]));
    expect(upcoming(t), ['Satranga', 'Lahore', 'Kesariya', 'Raataan']);
    await box(t).read(songActionsProvider).move(0, 3);
    await rest(t);
    expect(upcoming(t), ['Lahore', 'Kesariya', 'Raataan', 'Satranga']);
    expect(liked(t).toSet(), titles(songs).toSet());
  });

  // What TalkBack stops at: the whole row.
  SemanticsNode node(String title) {
    var n = find.semantics.byLabel(RegExp('^$title')).evaluate().first;
    while (n.isMergedIntoParent) {
      n = n.parent!;
    }
    return n;
  }

  group('TalkBack', () {
    testWidgets('every action and moving is on the row', (t) async {
      final view = t.ensureSemantics();
      await start(t, playing: on(songs[0]));
      await openPlace(t, 2);
      final data = node('Chaleya').getSemanticsData();
      final names = {
        for (final id in data.customSemanticsActionIds!)
          CustomSemanticsAction.getAction(id)!.label
      };
      expect(names, {
        'Play next',
        'Add to a playlist',
        'Take out of the queue',
        'Unlike',
        'Move up',
        'Move down'
      });
      t.binding.performSemanticsAction(SemanticsActionEvent(
          type: SemanticsAction.customAction,
          viewId: t.view.viewId,
          nodeId: node('Chaleya').id,
          arguments: CustomSemanticsAction.getIdentifier(
              const CustomSemanticsAction(label: 'Move up'))));
      await rest(t);
      expect(upcoming(t).first, 'Chaleya');
      view.dispose();
    });

    testWidgets('a song in Liked songs', (t) async {
      final view = t.ensureSemantics();
      await start(t);
      final data = node('Raataan').getSemanticsData();
      expect({
        for (final id in data.customSemanticsActionIds!)
          CustomSemanticsAction.getAction(id)!.label
      }, {
        'Add to queue',
        'Add to a playlist',
        'Delete',
        'Unlike'
      });
      view.dispose();
    });
  });

  group('song details', () {
    Future<void> open(WidgetTester t, SongDetails? d) async {
      await start(t, playing: on(songs[0]), place: 1, details: _Details(d));
      stage(t).showDetails(true);
      await rest(t);
    }

    testWidgets('numbers, who sings it and the label', (t) async {
      await open(
          t,
          SongDetails(
              videoId: songs[0].videoId,
              channel: 'Sony',
              views: 500000000,
              likes: 5000000,
              published: DateTime(2022, 7, 17),
              duration: const Duration(minutes: 4, seconds: 28),
              description: 'Song: Kesariya\nLyrics: Amitabh Bhattacharya\n'
                  'Label: Sony Music India'));
      for (final text in [
        for (final (a, b) in [('500M', 'views'), ('5M', 'likes')]) ...[a, b],
        'Released Jul 2022',
        'Sony Music India',
      ]) {
        expect(find.text(text, findRichText: true), findsOneWidget,
            reason: text);
      }
      for (final text in ['4:28', 'Sound', 'Add to a playlist']) {
        expect(find.textContaining(text), findsNothing, reason: text);
      }
    });

    testWidgets('nothing found: neither a message nor an empty card',
        (t) async {
      await open(t, null);
      expect(find.textContaining('could not be loaded'), findsNothing);
      expect(find.textContaining('views', findRichText: true), findsNothing);
    });
  });

  for (final size in const [Size(280, 653), Size(800, 1280)]) {
    testWidgets('fits ${size.width.round()} with large text', (t) async {
      await start(t, size: size, text: 1.35, playing: on(songs[0]), place: 2);
      expect(t.takeException(), isNull);
      await openPlace(t, 0);
      await swipe(t, 'Raataan');
      expect(t.takeException(), isNull);
      expect(find.text('Delete').hitTestable(), findsOneWidget);
      expect(NoorSongRow.heightOf(t.element(row('Raataan'))),
          greaterThanOrEqualTo(NoorLook.songRow));
      await t.tap(find.text('Playlist').hitTestable());
      await rest(t);
      await t.tap(labelled('New playlist'));
      await rest(t);
      await t.enterText(find.byType(TextField), 'A name for a long evening');
      await rest(t);
      expect(t.takeException(), isNull);
      expect(find.bySemanticsLabel('Create the playlist'), findsOneWidget);
    });
  }
}
