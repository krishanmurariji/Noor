// The room in the Queue sheet: what the star and a listener see and can do.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/room_provider.dart';
import 'package:noor/screens/upnext_screen.dart';
import 'package:noor/services/rooms/room.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reorder_and_swipe_test.dart' show holdAndDrag, frames;

Song s(String t) => Song(
    videoId: t.padRight(11, 'x').substring(0, 11),
    title: t,
    artist: 'A',
    thumbnailUrl: '');
final songs = [s('One'), s('Two'), s('Three'), s('Four')];
String enc(List<Song> l) => jsonEncode(l.map((x) => x.toMap()).toList());

/// The player: remembers what it was asked to do.
class _P extends StateNotifier<NebulaPlayerState> implements PlayerNotifier {
  _P(super.s);
  final calls = <String>[];
  List<Song>? order;
  @override
  Future<void> setQueueOrder(List<Song> songs) async => order = songs;
  @override
  dynamic noSuchMethod(Invocation i) {
    calls.add(i.memberName.toString());
    return Future<void>.value();
  }
}

/// A room held still: this phone is [me]; asks are remembered.
class _Room extends RoomNotifier {
  _Room(Ref ref, RoomState s, this.me) : super(ref, null) {
    state = s;
  }
  final String me;
  final asked = <Song>[];
  @override
  String get uid => me;
  @override
  Future<void> askForSong(Song song) async => asked.add(song);
}

RoomSnapshot room(
        {List<RoomMember>? members,
        List<Song> queue = const [],
        Song? playing}) =>
    RoomSnapshot(
      code: 'ABC123',
      name: 'Aanya',
      starUid: 'aanya',
      starName: 'Aanya',
      members: members ??
          const [
            RoomMember('aanya', 'Aanya', 1, 1),
            RoomMember('rohan', 'Rohan', 2, 2),
          ],
      knocks: const [],
      asks: const [],
      blocked: const {},
      play: playing == null ? null : RoomPlay(playing, 0, true, 1),
      queue: queue,
      notes: const {},
    );

late _P player;
late _Room rooms;

Future<void> open(WidgetTester t,
    {required RoomState state,
    required String me,
    bool fromPill = false}) async {
  SharedPreferences.setMockInitialValues({'nebula_liked': enc(songs)});
  t.view.physicalSize = const Size(411, 891);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  player = _P(NebulaPlayerState(
      song: songs[0],
      queue: songs,
      queueIndex: 0,
      status: NebulaPlayerStatus.playing));
  await t.pumpWidget(ProviderScope(
    overrides: [
      playerProvider.overrideWith((ref) => player),
      roomProvider.overrideWith((ref) => rooms = _Room(ref, state, me)),
    ],
    child: MaterialApp(home: UpNextScreen(room: fromPill)),
  ));
  await frames(t, 5);
}

Finder inUpNext(String title) => find.descendant(
    of: find.byKey(const ValueKey('room-upnext')), matching: find.text(title));

void main() {
  testWidgets('the star: now playing on its own, Up next drags as ever',
      (t) async {
    await open(t,
        me: 'aanya',
        state: RoomState(role: RoomRole.star, code: 'ABC123', room: room()));
    expect(find.text('Now playing'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('room-now-playing')),
            matching: find.text('One')),
        findsOneWidget);
    // Up next is the rest, without the playing song.
    expect(inUpNext('One'), findsNothing);
    for (final x in ['Two', 'Three', 'Four']) {
      expect(inUpNext(x), findsOneWidget);
    }
    // Two dragged past Three: the favourites (and what plays) follow,
    // with the playing song still first.
    await holdAndDrag(t, 'Two', 'Three');
    final c = ProviderScope.containerOf(t.element(find.byType(UpNextScreen)));
    expect(c.read(likedProvider).map((x) => x.title),
        ['One', 'Three', 'Two', 'Four']);
    expect(player.order?.map((x) => x.title), ['One', 'Three', 'Two', 'Four']);
    expect(t.takeException(), isNull);
  });

  testWidgets('the star: Four dragged to the top of Up next comes right next',
      (t) async {
    await open(t,
        me: 'aanya',
        state: RoomState(role: RoomRole.star, code: 'ABC123', room: room()));
    final from = t.getCenter(inUpNext('Four'));
    final to = t.getCenter(inUpNext('Two'));
    final g = await t.startGesture(from);
    await t.pump(const Duration(milliseconds: 700));
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(Offset.lerp(from, to - const Offset(0, 30), i / 10)!);
      await t.pump(const Duration(milliseconds: 30));
    }
    await g.up();
    await frames(t, 6);
    final c = ProviderScope.containerOf(t.element(find.byType(UpNextScreen)));
    expect(c.read(likedProvider).map((x) => x.title),
        ['One', 'Four', 'Two', 'Three']);
  });

  testWidgets('a listener: the star\'s list, a tap asks for the song',
      (t) async {
    final a = s('Alpha'), b = s('Beta');
    await open(t,
        me: 'rohan',
        state: RoomState(
            role: RoomRole.listener,
            code: 'ABC123',
            room: room(queue: [a, b], playing: s('Gamma'))));
    expect(find.text('Aanya is playing'), findsOneWidget);
    expect(find.text('Gamma'), findsOneWidget);
    expect(find.text('Tap a song to ask Aanya to play it.'), findsOneWidget);
    // Not this phone's favourites: the star's list.
    expect(inUpNext('Two'), findsNothing);
    await t.tap(inUpNext('Beta'));
    await frames(t, 5); // past the double-tap wait (a double tap likes)
    expect(rooms.asked.map((x) => x.title), ['Beta']);
    expect(player.calls.where((c) => c.contains('playSong')), isEmpty);
    // A hold does not move anything for a listener.
    final g = await t.startGesture(t.getCenter(inUpNext('Beta')));
    await t.pump(const Duration(milliseconds: 700));
    await g.moveTo(t.getCenter(inUpNext('Alpha')) - const Offset(0, 40));
    await g.up();
    await frames(t, 4);
    final ys = [
      t.getCenter(inUpNext('Alpha')).dy,
      t.getCenter(inUpNext('Beta')).dy
    ];
    expect(ys[0], lessThan(ys[1]));
  });

  testWidgets('a listener with nothing queued is told so', (t) async {
    await open(t,
        me: 'rohan',
        state:
            RoomState(role: RoomRole.listener, code: 'ABC123', room: room()));
    expect(find.text('Nothing is playing yet.'), findsOneWidget);
    expect(find.text('Nothing queued after this song.'), findsOneWidget);
  });

  testWidgets('alone in this phone\'s own room: the plain Queue', (t) async {
    await open(t,
        me: 'aanya',
        state: RoomState(
            role: RoomRole.star,
            code: 'ABC123',
            room: room(members: const [RoomMember('aanya', 'Aanya', 1, 1)])));
    expect(find.text('Queue'), findsOneWidget);
    expect(find.byKey(const ValueKey('room-name-pill')), findsNothing);
  });

  testWidgets('alone, but opened from the room pill: the room shows',
      (t) async {
    await open(t,
        me: 'aanya',
        fromPill: true,
        state: RoomState(
            role: RoomRole.star,
            code: 'ABC123',
            room: room(members: const [RoomMember('aanya', 'Aanya', 1, 1)])));
    expect(find.byKey(const ValueKey('room-name-pill')), findsOneWidget);
    expect(find.byKey(const ValueKey('room-member-aanya')), findsOneWidget);
  });

  testWidgets('the room vanishes while the sheet is open: back to the Queue',
      (t) async {
    await open(t,
        me: 'rohan',
        state: RoomState(
            role: RoomRole.listener,
            code: 'ABC123',
            room: room(queue: [s('Alpha')], playing: s('Gamma'))));
    expect(find.byKey(const ValueKey('room-name-pill')), findsOneWidget);
    // Removed from the room (or the star ended it).
    rooms.state = const RoomState();
    await frames(t, 4);
    expect(find.byKey(const ValueKey('room-name-pill')), findsNothing);
    expect(find.text('Queue'), findsOneWidget);
    // Back in, then the members change many times quickly.
    for (var i = 0; i < 30; i++) {
      rooms.state = RoomState(
          role: RoomRole.listener,
          code: 'ABC123',
          room: room(members: [
            const RoomMember('aanya', 'Aanya', 1, 1),
            for (var j = 0; j <= i % 19; j++) RoomMember('m$j', 'M$j', 2, 2),
          ]));
      await t.pump(const Duration(milliseconds: 16));
    }
    await frames(t, 4);
    expect(t.takeException(), isNull);
  });
}
