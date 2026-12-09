// The newer screens at every phone and tablet size and the largest text
// Noor allows (nothing overflows or throws), and for TalkBack users:
// big-enough buttons, every button named, readable contrast.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/app.dart' show ResponsiveFrame;
import 'package:noor/models/song.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/room_provider.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/screens/singer_screen.dart';
import 'package:noor/screens/upnext_screen.dart';
import 'package:noor/services/rooms/room.dart';
import 'package:noor/services/song_details.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:noor/widgets/room_capsule.dart';
import 'package:noor/widgets/song_details_panel.dart';
import 'package:noor/widgets/song_info_sheet.dart';
import 'package:noor/theme/noor_artwork.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'singer_screens_test.dart' show FakeYtMusic, arijit;

const sizes = <String, Size>{
  'foldable cover 280x653': Size(280, 653),
  'tiny 320x480': Size(320, 480),
  'small 360x640': Size(360, 640),
  'Galaxy S24 411x915': Size(411, 915),
  'tablet landscape 1280x800': Size(1280, 800),
};

const song = Song(
    videoId: 'XPDec1vxj6s',
    title: 'Tu Mil Jaaye — a rather long title that has to wrap somewhere',
    artist: 'T-Series',
    thumbnailUrl: '');

final details = SongDetails(
    videoId: song.videoId,
    channel: 'T-Series',
    description: 'Singer: Arijit Singh\nLyrics: Irshad Kamil\nMusic: Pritam\n'
        'Album: Yaadan\nLabel: Saregama\nStarring: Kartik Aaryan, Sara Ali Khan',
    views: 12400000,
    likes: 284000,
    published: DateTime(2023, 7));

Song s(String t) => Song(
    videoId: t.padRight(11, 'x').substring(0, 11),
    title: t,
    artist: 'Someone',
    thumbnailUrl: '');

class _Player extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  _Player(super.s);
  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

class _Room extends RoomNotifier {
  _Room(Ref ref, RoomState s) : super(ref, null) {
    state = s;
  }
  @override
  String get uid => 'aanya';
}

final roomState = RoomState(
  role: RoomRole.star,
  code: 'ABC123',
  room: RoomSnapshot(
    code: 'ABC123',
    name: 'Aanya',
    starUid: 'aanya',
    starName: 'Aanya',
    members: [
      for (var i = 0; i < 12; i++)
        RoomMember(i == 0 ? 'aanya' : 'm$i',
            i == 0 ? 'Aanya' : 'Member number $i', i, i),
    ],
    knocks: const [],
    asks: const [],
    blocked: const {},
    play: null,
    queue: const [],
    notes: const {},
  ),
);

/// The screens to check, each built on its own.
final screens = <String, Widget Function()>{
  'singer page': () => const SingerScreen(artist: arijit),
  'album page': () => const AlbumScreen(
      album: AlbumRef(id: 'MPREb_gs8HE6WyYy0', title: 'Yaadan')),
  'open search card': () => Scaffold(
      body: SingleChildScrollView(
          child: SongDetailsPanel(
              song: song, onPlayPause: () {}, onCollapse: () {}))),
  'room in the Queue sheet': () => const UpNextScreen(room: true),
  'room pill': () => const Scaffold(
      body: Padding(padding: EdgeInsets.all(16), child: RoomPill())),
  'song details sheet': () => Builder(
      builder: (context) => Scaffold(
          body: Center(
              child: TextButton(
                  onPressed: () => showSongInfo(context, song),
                  child: const Text('open'))))),
};

Future<void> show(WidgetTester t, String name, Size size, double scale) async {
  SharedPreferences.setMockInitialValues({});
  NoorArtwork.debugImageFor =
      (_) => const AssetImage('assets/images/app_logo_final.png');
  addTearDown(() => NoorArtwork.debugImageFor = null);
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  final yt = FakeYtMusic();
  final queue = [for (var i = 0; i < 8; i++) s('Song number $i')];
  await t.pumpWidget(ProviderScope(
    overrides: [
      playerProvider.overrideWith((ref) => _Player(NebulaPlayerState(
          song: queue[0],
          queue: queue,
          queueIndex: 0,
          status: NebulaPlayerStatus.playing))),
      ytMusicProvider.overrideWithValue(YtMusicService(client: yt.client)),
      songDetailsProvider.overrideWith((ref, id) async => details),
      roomProvider.overrideWith((ref) => _Room(ref, roomState)),
    ],
    child: MaterialApp(
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: ResponsiveFrame(child: c!),
      ),
      home: screens[name]!(),
    ),
  ));
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  if (name == 'song details sheet') {
    await t.tap(find.text('open'));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }
}

void main() {
  group('every size, normal and largest text: nothing overflows', () {
    for (final name in screens.keys) {
      for (final size in sizes.entries) {
        for (final scale in const [1.0, 3.0]) {
          testWidgets('$name · ${size.key} · text ${scale}x', (t) async {
            await show(t, name, size.value, scale);
            expect(t.takeException(), isNull);
          });
        }
      }
    }
  });

  group('TalkBack: big targets, named buttons, readable text', () {
    for (final name in screens.keys) {
      testWidgets(name, (t) async {
        await show(t, name, const Size(411, 915), 1.0);
        final handle = t.ensureSemantics();
        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(t, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  });
}
