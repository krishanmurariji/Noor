// Uses test-only hooks on purpose: this is a test, kept outside test/ so
// CI does not run it.
// ignore_for_file: invalid_use_of_visible_for_testing_member

// Renders the screens for the promo video from the real app widgets, with
// real songs and their artwork (fetched by tool/promo/fetch.py into
// PROMO_ART, which holds songs.json and 1.jpg, 2.jpg, ...).
//
//   PROMO_ART=/path/to/art flutter test tool/promo/screens_test.dart --update-goldens
//
// Frames land in build/promo/ (git-ignored).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/search_provider.dart';
import 'package:noor/screens/home_screen.dart';
import 'package:noor/screens/player_screen.dart';
import 'package:noor/screens/settings_screen.dart';
import 'package:noor/services/song_details.dart';
import 'package:noor/services/updater.dart';
import 'package:noor/theme/noor_artwork.dart';
import 'package:noor/theme/noor_palette.dart';
import 'package:noor/theme/noor_search_button.dart';
import 'package:noor/widgets/song_info_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _out = Platform.environment['PROMO_OUT'] ?? 'build/promo2';

/// Where the finger is, per frame sequence (logical pixels), for the video
/// to draw a real finger on the screen.
final touches = <String, Object>{};
List<double> _xy(Offset o) => [o.dx, o.dy];
final _artDir = Platform.environment['PROMO_ART'] ?? 'build/promo_art';

final songs = [
  for (final (i, m)
      in (jsonDecode(File('$_artDir/songs.json').readAsStringSync()) as List)
          .indexed)
    Song(
        videoId: (m['videoId'] as String),
        title: m['title'] as String,
        artist: m['artist'] as String,
        thumbnailUrl: 'promo://art/${i + 1}',
        isOfficial: true),
];

List<Song> pick(List<String> titles) =>
    [for (final t in titles) songs.firstWhere((s) => s.title == t)];

final history = pick([
  'Kesariya',
  'Tum Hi Ho',
  'Khuda Jaane',
  'Channa Mereya',
  'Yaaron',
  'Raataan Lambiyan',
  'Apna Bana Le',
  'Kun Faya Kun',
  'Zara Sa',
]);
final favorites =
    pick(['Heeriye', 'Tadap Tadap', 'Pehla Nasha', 'Agar Tum Saath Ho']);

class _Updater extends Updater {
  _Updater() : super(null, currentBuild: 251);
  void put(UpdateState s) => state = s;
}

Map<String, Object> _library({int playlists = 2}) => {
      'nebula_history': jsonEncode(history.map((s) => s.toMap()).toList()),
      'nebula_liked': jsonEncode(favorites.map((s) => s.toMap()).toList()),
      'nebula_playlists': jsonEncode([
        for (var i = 0; i < playlists; i++)
          {
            'id': 'p$i',
            'name': const [
              'Road Trip',
              'Late Night',
              'Sufi',
              'Workout',
              'Rainy Days',
              'Old Gold',
              'Focus',
              'Wedding'
            ][i],
            'songs': i == 0
                ? [songs[5].toMap(), songs[9].toMap()]
                : i == 1
                    ? [songs[1].toMap()]
                    : [],
          }
      ]),
    };

final kesariya = SongDetails(
  videoId: songs[0].videoId,
  channel: 'Sony Music India',
  description: 'Song: Kesariya\n'
      'Singer: Arijit Singh\n'
      'Lyrics: Amitabh Bhattacharya\n'
      'Music: Pritam\n'
      'Starring: Ranbir Kapoor, Alia Bhatt\n'
      'Album: Brahmastra\n'
      'Label: Sony Music India',
  published: DateTime(2022, 7, 17),
  duration: const Duration(minutes: 4, seconds: 28),
  keywords: const ['kesariya', 'arijit singh', 'pritam', 'brahmastra'],
  songName: 'Kesariya',
  artistName: 'Arijit Singh',
  albumName: 'Brahmastra',
);

class _Player extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  _Player(super.s);
  @override
  Future<void> playSong(Song song, {List<Song>? queue}) async {
    state = NebulaPlayerState(
        song: state.song,
        pendingSong: song,
        status: NebulaPlayerStatus.loading,
        queue: queue ?? [song]);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    state = NebulaPlayerState(
        song: song, status: NebulaPlayerStatus.playing, queue: queue ?? [song]);
  }

  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Search extends SearchNotifier {
  _Search(super.ref, SearchState s) {
    state = s;
  }
  @override
  void clear() {}
}

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

String _flutterRoot() {
  final env = Platform.environment['FLUTTER_ROOT'];
  if (env != null) return env;
  // .../flutter/bin/cache/dart-sdk/bin/dart -> .../flutter
  return File(Platform.resolvedExecutable)
      .parent
      .parent
      .parent
      .parent
      .parent
      .path;
}

void main() {
  final art = <String, MemoryImage>{};
  tearDownAll(() => File('$_out/touches.json')
      .writeAsStringSync(const JsonEncoder.withIndent(' ').convert(touches)));
  late _Updater updater;

  setUpAll(() async {
    final m = '${_flutterRoot()}/bin/cache/artifacts/material_fonts';
    await _font('Roboto', [
      '$m/Roboto-Regular.ttf',
      '$m/Roboto-Medium.ttf',
      '$m/Roboto-Bold.ttf'
    ]);
    await _font('MaterialIcons', ['$m/MaterialIcons-Regular.otf']);
    await _font('NoorScript', ['assets/fonts/DancingScript-Bold.ttf']);
    await _font('Cormorant', ['assets/fonts/CormorantGaramond-Bold.ttf']);
    final pub =
        Directory('${Platform.environment['HOME']}/.pub-cache/hosted/pub.dev')
            .listSync()
            .whereType<Directory>()
            .lastWhere((d) => d.path.contains('font_awesome_flutter-'));
    await _font('packages/font_awesome_flutter/FontAwesomeBrands',
        ['${pub.path}/lib/fonts/Font-Awesome-7-Brands-Regular-400.otf']);
    for (var i = 1; i <= songs.length; i++) {
      art['promo://art/$i'] =
          MemoryImage(File('$_artDir/$i.jpg').readAsBytesSync());
    }
    NoorArtwork.debugImageFor = (url) => art[url];
  });

  Future<void> boot(WidgetTester t, Widget home,
      {Map<String, Object>? prefs,
      NebulaPlayerState? player,
      SearchState? search,
      bool dark = false,
      bool settle_ = true}) async {
    SharedPreferences.setMockInitialValues(prefs ?? _library());
    // An iPhone 15's screen (393 x 852), with room for its status bar and
    // Dynamic Island at the top and the home bar at the bottom.
    t.view.physicalSize = const Size(393 * 2, 852 * 2);
    t.view.devicePixelRatio = 2;
    t.view.padding = const FakeViewPadding(top: 59 * 2, bottom: 34 * 2);
    t.view.viewPadding = const FakeViewPadding(top: 59 * 2, bottom: 34 * 2);
    addTearDown(t.view.reset);
    final t0 = NoorTheme.byMode(dark);
    updater = _Updater();
    await t.runAsync(() async {
      await t.pumpWidget(ProviderScope(
        overrides: [
          playerProvider.overrideWith((ref) => _Player(player ??
              NebulaPlayerState(
                  song: history[0],
                  status: NebulaPlayerStatus.playing,
                  queue: history))),
          playbackProgressProvider.overrideWith((ref) => Stream.value(
              const PlaybackProgress(Duration(minutes: 1, seconds: 42),
                  Duration(minutes: 4, seconds: 28)))),
          if (search != null)
            searchProvider.overrideWith((ref) => _Search(ref, search)),
          updaterProvider.overrideWith((ref) => updater),
          songDetailsProvider.overrideWith((ref, id) async => kesariya),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            brightness: dark ? Brightness.dark : Brightness.light,
            fontFamily: 'Roboto',
            scaffoldBackgroundColor: t0.bg,
            colorScheme: ColorScheme.fromSeed(
                seedColor: t0.ac,
                brightness: dark ? Brightness.dark : Brightness.light,
                primary: t0.ac,
                surface: t0.bg),
          ),
          home: home,
        ),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await _precache(t);
    });
    if (!settle_) return;
    await settle(t, 20);
    await t.runAsync(() => _precache(t));
    await t.pump();
  }

  Future<void> shot(WidgetTester t, String name) => expectLater(
      find.byType(MaterialApp), matchesGoldenFile('../../$_out/$name.png'));

  Future<void> frames(
      WidgetTester t, String name, int count, int stepMs) async {
    for (var i = 0; i < count; i++) {
      await shot(t, '${name}_${i.toString().padLeft(3, '0')}');
      await t.pump(Duration(milliseconds: stepMs));
    }
  }

  Future<void> openHistory(WidgetTester t) async {
    await t.tap(find.byIcon(Icons.history_rounded));
    await settle(t, 20);
    await t.runAsync(() => _precache(t));
    await t.pump();
  }

  for (final dark in [false, true]) {
    final sfx = dark ? '_dark' : '';
    testWidgets('home$sfx', (t) async {
      await boot(t, const HomeScreen(), dark: dark);
      await openHistory(t);
      await shot(t, 'home$sfx');
    });

    testWidgets('player$sfx', (t) async {
      await boot(t, const PlayerScreen(), dark: dark);
      await shot(t, 'player$sfx');
    });
  }

  testWidgets('home: scrolling the history', (t) async {
    await boot(t, const HomeScreen());
    await openHistory(t);
    var at = t.getCenter(find.text('Channa Mereya'));
    final g = await t.startGesture(at);
    final drag = <List<double>>[];
    touches['scroll'] = {'drag': drag, 'up': 16};
    for (var i = 0; i < 16; i++) {
      at += Offset(0, i < 10 ? -16 : 12);
      drag.add(_xy(at));
      await g.moveTo(at);
      await t.pump(const Duration(milliseconds: 40));
      await shot(t, 'scroll_${i.toString().padLeft(3, '0')}');
    }
    await g.up();
    for (var i = 16; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 40));
      await shot(t, 'scroll_${i.toString().padLeft(3, '0')}');
    }
  });

  testWidgets('home slider animation', (t) async {
    await boot(t, const HomeScreen());
    await openHistory(t);
    await t.pump(const Duration(milliseconds: 600));
    final fav = find.byIcon(Icons.favorite_rounded).first;
    touches['slider'] = {'tap': _xy(t.getCenter(fav))};
    await t.tap(fav);
    await t.pump();
    await frames(t, 'slider', 26, 50);
  });

  testWidgets('player record swap animation', (t) async {
    await boot(t, const _LibraryLoaded(child: PlayerScreen()));
    final turntable =
        t.getCenter(find.byType(PlayerScreen)) - const Offset(0, 120);
    final g = await t.startGesture(turntable);
    var n = 0;
    var ms = 0;
    var at = turntable;
    final drag = <List<double>>[];
    touches['swap'] = {'drag': drag, 'up': 28};
    Future<void> step(double dx) async {
      ms += 60;
      at += Offset(dx, 0);
      drag.add(_xy(at));
      await g.moveBy(Offset(dx, 0), timeStamp: Duration(milliseconds: ms));
      await t.pump(const Duration(milliseconds: 60));
      await shot(t, 'swap_${(n++).toString().padLeft(3, '0')}');
    }

    for (var i = 0; i < 12; i++) {
      await step(-10);
    }
    for (var i = 0; i < 6; i++) {
      await step(8);
    }
    for (var i = 0; i < 10; i++) {
      await step(-12);
    }
    await g.up();
    for (var i = 0; i < 16; i++) {
      await t.pump(const Duration(milliseconds: 60));
      await shot(t, 'swap_${(n++).toString().padLeft(3, '0')}');
    }
    await settle(t, 12);
  });

  testWidgets('search', (t) async {
    final arijit = [
      for (final s in songs)
        if (s.artist.contains('Arijit')) s
    ];
    await boot(t, const HomeScreen(),
        search: SearchState(
            results: arijit, status: SearchStatus.loaded, query: 'arijit'));
    await t.tap(find.byType(NoorSearchButton));
    await settle(t, 8);
    await t.runAsync(() => _precache(t));
    await t.pump();
    await shot(t, 'search');
  });

  testWidgets('song details sheet', (t) async {
    await boot(t, const PlayerScreen());
    final ctx = t.element(find.byType(PlayerScreen));
    showSongInfo(ctx, history[0]);
    await t.pump();
    await frames(t, 'details', 26, 50);
    await settle(t, 10);
    await t.runAsync(() => _precache(t));
    await t.pump();
    await shot(t, 'details');
  });

  testWidgets('song actions and playlist circle', (t) async {
    await boot(t, const HomeScreen(), prefs: _library(playlists: 8));
    await openHistory(t);
    var at = t.getCenter(find.text('Channa Mereya'));
    final g = await t.startGesture(at);
    final drag = <List<double>>[];
    touches['swipe'] = {'drag': drag, 'up': 12};
    for (var i = 0; i < 12; i++) {
      at += const Offset(-22, 0);
      drag.add(_xy(at));
      await g.moveTo(at);
      await t.pump(const Duration(milliseconds: 30));
      await shot(t, 'swipe_${i.toString().padLeft(3, '0')}');
    }
    await g.up();
    for (var i = 12; i < 24; i++) {
      await t.pump(const Duration(milliseconds: 40));
      await shot(t, 'swipe_${i.toString().padLeft(3, '0')}');
    }
    await settle(t, 12);
    await shot(t, 'actions');
    final add = find.bySemanticsLabel('Add to playlist');
    touches['circle'] = {'tap': _xy(t.getCenter(add))};
    await t.tap(add);
    await t.pump();
    await frames(t, 'circle', 22, 50);
    await settle(t, 6);
    await shot(t, 'circle');
    await t.tapAt(const Offset(20, 60));
    await settle(t, 14);
  });

  testWidgets('settings: arrival and gestures acting out', (t) async {
    await boot(t, const SettingsScreen(), settle_: false);
    await frames(t, 'set_open', 40, 60);
  });

  testWidgets('settings: song quality glides', (t) async {
    await boot(t, const SettingsScreen());
    await shot(t, 'set_quality_000');
    touches['set_quality'] = {
      'taps': [
        [..._xy(t.getCenter(find.byKey(const ValueKey('quality-high')))), 1],
        [..._xy(t.getCenter(find.byKey(const ValueKey('quality-low')))), 21],
      ]
    };
    await t.tap(find.byKey(const ValueKey('quality-high')));
    await t.pump();
    var n = 1;
    for (var i = 0; i < 14; i++) {
      await shot(t, 'set_quality_${(n++).toString().padLeft(3, '0')}');
      await t.pump(const Duration(milliseconds: 50));
    }
    await settle(t, 8);
    for (var i = 0; i < 6; i++) {
      await shot(t, 'set_quality_${(n++).toString().padLeft(3, '0')}');
    }
    await t.tap(find.byKey(const ValueKey('quality-low')));
    await t.pump();
    for (var i = 0; i < 14; i++) {
      await shot(t, 'set_quality_${(n++).toString().padLeft(3, '0')}');
      await t.pump(const Duration(milliseconds: 50));
    }
  });

  testWidgets('settings: a gesture switched off and on', (t) async {
    await boot(t, const SettingsScreen());
    await t.drag(find.byType(ListView), const Offset(0, -220));
    await settle(t, 6);
    final row = find.byKey(const ValueKey('gesture-songCardSwipe'));
    final toggle = find.descendant(of: row, matching: find.byType(NoorToggle));
    await shot(t, 'set_gesture_000');
    final c = _xy(t.getCenter(toggle));
    touches['set_gesture'] = {
      'taps': [
        [...c, 1],
        [...c, 11]
      ]
    };
    var n = 1;
    await t.tap(toggle);
    await t.pump();
    for (var i = 0; i < 10; i++) {
      await shot(t, 'set_gesture_${(n++).toString().padLeft(3, '0')}');
      await t.pump(const Duration(milliseconds: 50));
    }
    await settle(t, 5);
    await t.tap(toggle);
    await t.pump();
    for (var i = 0; i < 18; i++) {
      await shot(t, 'set_gesture_${(n++).toString().padLeft(3, '0')}');
      await t.pump(const Duration(milliseconds: 50));
    }
  });

  testWidgets('settings: an update arrives and downloads', (t) async {
    await boot(t, const SettingsScreen());
    await t.scrollUntilVisible(find.text('Software update'), 300);
    await t.runAsync(() => Scrollable.ensureVisible(
        t.element(find.text('Software update')),
        alignment: 0.3));
    await settle(t, 6);
    final info = UpdateInfo(
        build: 252,
        apkUrl: Uri.parse('https://github.com/x/noor.apk'),
        size: 1,
        sha256: 'a' * 64);
    var n = 0;
    Future<void> snap(int count) async {
      for (var i = 0; i < count; i++) {
        await shot(t, 'set_update_${(n++).toString().padLeft(3, '0')}');
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    updater.put(const UpdateState(phase: UpdatePhase.checking));
    await t.pump();
    await snap(10);
    updater.put(UpdateState(phase: UpdatePhase.available, info: info));
    await t.pump();
    await snap(10);
    touches['set_update'] = {
      'taps': [
        [..._xy(t.getCenter(find.text('Download'))), 19]
      ]
    };
    for (var p = 0.0; p <= 1.0001; p += 0.08) {
      updater.put(
          UpdateState(phase: UpdatePhase.downloading, info: info, progress: p));
      await t.pump();
      await snap(2);
    }
    updater.put(UpdateState(phase: UpdatePhase.ready, info: info));
    await t.pump();
    await snap(10);
  });
}

/// Keeps the library providers alive, as Home does in the app, so the
/// player knows which song comes next.
class _LibraryLoaded extends ConsumerWidget {
  const _LibraryLoaded({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(historyProvider);
    ref.watch(likedSongsProvider);
    ref.watch(playlistProvider);
    return child;
  }
}

Future<void> settle(WidgetTester t, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _precache(WidgetTester t) async {
  for (final e in find.byType(Image).evaluate()) {
    await precacheImage((e.widget as Image).image, e);
  }
}
