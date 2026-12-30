import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/connection_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/room_provider.dart';
import 'package:noor/providers/suggestions_provider.dart';
import 'package:noor/screens/noor_dock.dart';
import 'package:noor/screens/noor_stage.dart';
import 'package:noor/screens/noor_stage_scope.dart';
import 'package:noor/services/rooms/room.dart';
import 'package:noor/theme/noor_look.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The new app on a phone that stands still: a player and a room that only
/// remember what they are told.

Song song(String title, [String by = 'Arijit Singh']) => Song(
    videoId: title.replaceAll(' ', '').padRight(11, 'x').substring(0, 11),
    title: title,
    artist: by,
    thumbnailUrl: '');

/// How the library keeps songs in `SharedPreferences`.
String saved(List<Song> songs) =>
    json.encode([for (final s in songs) s.toMap()]);

class FakePlayer extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  FakePlayer(super.state);
  final did = <String>[];

  /// The queue the last song was started with, and the last new order.
  List<Song>? queue, order;
  Duration? place;
  void show(NebulaPlayerState s) => state = s;

  @override
  Future<void> playSong(Song song, {List<Song>? queue}) async {
    did.add('play ${song.title}');
    this.queue = queue;
    state = NebulaPlayerState(
        song: song, status: NebulaPlayerStatus.playing, queue: queue ?? [song]);
  }

  @override
  Future<void> togglePlay() async {
    did.add('toggle');
    state = state.copyWith(
        status: state.status == NebulaPlayerStatus.playing
            ? NebulaPlayerStatus.paused
            : NebulaPlayerStatus.playing);
  }

  @override
  Future<void> seek(Duration d) async {
    did.add('seek');
    place = d;
  }

  @override
  Future<void> setQueueOrder(List<Song> songs) async => order = songs;

  @override
  Future<void> stopAndClear() async {
    did.add('stop');
    state = const NebulaPlayerState();
  }

  @override
  Future<void> retryCurrentSong() async => did.add('retry');

  @override
  Future<void> skipNext() async => did.add('next');

  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

class FakeRoom extends RoomNotifier {
  FakeRoom(Ref ref, RoomState s, this.me) : super(ref, null) {
    state = s;
  }
  final String me;
  final did = <String>[];
  void show(RoomState s) => state = s;
  @override
  String get uid => me;
  @override
  Future<void> askForSong(Song song) async => did.add('ask ${song.title}');

  /// What asking to join answers; null when it went well.
  String? wrong;
  @override
  bool get available => true;
  @override
  bool get askedToBeStar => did.contains('ask to lead');
  @override
  Future<String?> start() async {
    did.add('start');
    return wrong;
  }

  @override
  Future<String?> knock(String code) async {
    did.add('knock $code');
    return wrong;
  }

  @override
  Future<void> cancelKnock() async => did.add('stop asking');
  @override
  Future<void> leave() async => did.add('leave');
  @override
  Future<void> letIn(RoomKnock k) async => did.add('let in ${k.name}');
  @override
  Future<void> notNow(RoomKnock k) async => did.add('not now ${k.name}');
  @override
  Future<void> block(String uid, String name) async => did.add('block $name');
  @override
  Future<void> remove(String uid) async => did.add('remove $uid');
  @override
  Future<void> handOver(RoomMember m) async => did.add('hand over ${m.name}');
  @override
  Future<void> decline(RoomAsk a) async => did.add('decline ${a.id}');
  @override
  Future<void> acceptSong(RoomAsk a, {required bool next}) async =>
      did.add('${next ? 'next' : 'last'} ${a.song!.title}');
  @override
  Future<void> askToBeStar() async {
    did.add('ask to lead');
    state = RoomState(role: state.role, code: state.code, room: state.room);
  }

  @override
  void syncNow() => did.add('sync');
  @override
  void syncEveryone() => did.add('sync everyone');
}

class FakeNet extends ConnectionNotifier {
  FakeNet(Connection c)
      : super(start: false, check: () async => c == Connection.online) {
    state = c;
  }
}

late FakePlayer player;
late FakeRoom rooms;

NebulaPlayerState on(Song s,
        [NebulaPlayerStatus status = NebulaPlayerStatus.playing]) =>
    NebulaPlayerState(song: s, status: status);

/// A room of [names]; the first one leads. Their ids are the names in small
/// letters.
RoomSnapshot room(List<String> names,
        {String? star,
        List<Song> queue = const [],
        Song? playing,
        List<RoomKnock> knocks = const [],
        List<RoomAsk> asks = const []}) =>
    RoomSnapshot(
      code: 'K7QM2X',
      name: '${names.first}\'s room',
      starUid: (star ?? names.first).toLowerCase(),
      starName: star ?? names.first,
      members: [
        for (final (i, n) in names.indexed)
          RoomMember(n.toLowerCase(), n, i + 1, i + 1)
      ],
      knocks: knocks,
      asks: asks,
      blocked: const {},
      play: playing == null ? null : RoomPlay(playing, 0, true, 1),
      queue: queue,
      notes: const {},
    );

/// Starts the app. Without [pages] a page only says its name.
Future<void> startApp(
  WidgetTester t, {
  NebulaPlayerState playing = const NebulaPlayerState(),
  RoomState roomState = const RoomState(),
  String me = 'me',
  Map<String, Object> prefs = const {},
  bool offline = false,
  bool still = false,
  Size size = const Size(393, 852),
  double text = 1,
  Widget? Function(NoorPage page)? pages,
  bool realPages = false,
  List<Override> overrides = const [],
  Widget Function(Widget stage)? around,
}) async {
  SharedPreferences.setMockInitialValues({
    'noor_hint_swipe_up': true,
    'noor_hint_slide_cover': true,
    // On only where a test is about them: they ask the music server.
    SuggestSwitches.key: SuggestSwitches.allOff,
    ...prefs,
  });
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  t.view.viewPadding =
      t.view.padding = const FakeViewPadding(top: 54, bottom: 20);
  t.platformDispatcher.textScaleFactorTestValue = text;
  if (still) {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  player = FakePlayer(playing);
  await t.pumpWidget(ProviderScope(
    overrides: [
      playerProvider.overrideWith((ref) => player),
      roomProvider.overrideWith((ref) => rooms = FakeRoom(ref, roomState, me)),
      connectionProvider.overrideWith(
          (ref) => FakeNet(offline ? Connection.offline : Connection.online)),
      ...overrides,
    ],
    child: MaterialApp(
      home: (around ?? (stage) => stage)(NoorStage(
          pageFor: realPages
              ? null
              : (page) =>
                  pages?.call(page) ??
                  Center(child: Text('page ${page.name}')))),
    ),
  ));
  await rest(t);
}

/// Lets every movement finish.
Future<void> rest(WidgetTester t, [int steps = 14]) async {
  for (var i = 0; i < steps; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

NoorStageControl stage(WidgetTester t) =>
    NoorStageScope.of(t.element(find.byType(NoorDock)))!;
ProviderContainer box(WidgetTester t) =>
    ProviderScope.containerOf(t.element(find.byType(NoorStage)));

Future<void> openPage(WidgetTester t, NoorPage page) async {
  stage(t).open(page);
  await rest(t);
}

Future<void> openPlace(WidgetTester t, int place) async {
  stage(t).moveTo(place);
  await rest(t);
}

/// What TalkBack reads, from its start.
Finder labelled(String text) => find.bySemanticsLabel(RegExp('^$text'));

/// Play (or Pause) of the song in [row].
Finder playIn(Finder row) => find.descendant(
    of: row, matching: find.bySemanticsLabel(RegExp('^(Play|Pause) ')));

/// The real letters: the test font's are twice as wide.
Future<void> realLetters() async {
  final l = FontLoader(NoorLook.family);
  for (final f in ['Light', 'Regular', 'Medium', 'Bold']) {
    l.addFont(Future.value(ByteData.sublistView(
        File('assets/fonts/Inter-$f.ttf').readAsBytesSync())));
  }
  await l.load();
}

/// The back button of the phone.
Future<void> back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await rest(t);
}
