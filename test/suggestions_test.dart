import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/listening_provider.dart';
import 'package:noor/providers/queue_rules.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/providers/song_actions_provider.dart';
import 'package:noor/providers/suggestions_provider.dart';
import 'package:noor/screens/noor_library.dart';
import 'package:noor/screens/noor_stage_scope.dart';
import 'package:noor/services/listening_log.dart';
import 'package:noor/services/suggestions.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:noor/theme/noor_icons.dart';
import 'package:noor/theme/noor_look.dart';
import 'package:noor/widgets/noor3/noor_picture.dart';
import 'package:noor/widgets/noor3/song_row.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/noor_frame.dart';

/// Similar songs, similar artists and the playlist check.

final now = DateTime(2026, 12, 30, 18);
List<Song> many(String name, int n, String by) =>
    [for (var i = 1; i <= n; i++) song('$name$i', by)];
ArtistRef artist(String name) => ArtistRef(
    id: 'UC${name.replaceAll(' ', '')}'.padRight(24, 'x'), name: name);

final own = [
  for (final n in ['Kesariya', 'Raataan', 'Chaleya', 'Satranga'])
    song(n, 'Me$n')
];
final near = [for (var i = 1; i <= 6; i++) song('Near$i', 'Somebody $i')];

class Music implements YtMusicService {
  final asked = <String>[];
  bool broken = false;

  @override
  Future<List<Song>> similarSongs(String id) async {
    asked.add('similar $id');
    if (broken) throw const YtMusicException('no');
    return near;
  }

  @override
  Future<ArtistPage> artist(String id) async {
    asked.add('page $id');
    if (broken) throw const YtMusicException('no');
    return ArtistPage(id: id, name: id, similar: [
      for (var i = 1; i <= 7; i++) _ref('Like $i'),
    ]);
  }

  @override
  dynamic noSuchMethod(Invocation i) => throw const YtMusicException('no');
}

ArtistRef _ref(String n) => artist(n);

late Music music;

const on3 = '{"songs":true,"artists":true,"playlists":true}';
String lists(Map<String, List<Song>> l) => jsonEncode([
      for (final (i, e) in l.entries.indexed)
        Playlist(id: 'p$i', name: e.key, songs: e.value).toMap()
    ]);

Future<void> start(WidgetTester t,
    {Map<String, Object> prefs = const {},
    NoorPage page = NoorPage.library,
    String? tab,
    bool offline = false,
    Size size = const Size(393, 852),
    double text = 1,
    DateTime? at,
    Music? answers}) async {
  music = answers ?? Music();
  await startApp(t,
      prefs: {SuggestSwitches.key: on3, ...prefs},
      realPages: true,
      offline: offline,
      size: size,
      text: text,
      overrides: [
        clockProvider.overrideWithValue(() => at ?? now),
        ytMusicProvider.overrideWithValue(music),
        libraryOpenProvider.overrideWith((ref) => tab),
      ]);
  await openPage(t, page);
  await rest(t);
}

List<String> rows(WidgetTester t) {
  final all = t.widgetList<NoorSongRow>(find.byType(NoorSongRow)).toList();
  final at = {for (final r in all) r: t.getTopLeft(find.byWidget(r)).dy};
  all.sort((a, b) => at[a]!.compareTo(at[b]!));
  return [for (final r in all) r.song.title];
}

Finder row(String title) =>
    find.byWidgetPredicate((w) => w is NoorSongRow && w.song.title == title);
bool ringed(WidgetTester t, String title) => t
    .widget<NoorSongPicture>(
        find.descendant(of: row(title), matching: find.byType(NoorSongPicture)))
    .hint;
List<String> names(Iterable<Song> l) => [for (final s in l) s.title];
Finder labelled(String s) => find.bySemanticsLabel(s);

void main() {
  setUpAll(realLetters);

  group('which songs are asked about', () {
    test('of the eighteen played most the next six every day', () {
      final songs = many('S', 20, 'A');
      final heard = [
        // Often, but long ago.
        for (var i = 0; i < 3; i++)
          Listen(songs[18], now.subtract(const Duration(days: 80))),
        for (final i in [7, 7, 8]) Listen(songs[i], now)
      ];
      final days = [
        for (var d = 0; d < 3; d++)
          names(Suggestions.seeds(songs, heard, now.add(Duration(days: d))))
      ];
      for (final day in days) {
        expect(day, hasLength(6));
      }
      expect({
        for (final day in days) ...day
      }, {
        'S8', 'S9', 'S19', //
        for (var i = 1; i <= 7; i++) 'S$i',
        for (var i = 10; i <= 17; i++) 'S$i',
      });
      expect(days.singleWhere((d) => d.contains('S8')).take(3),
          ['S8', 'S9', 'S19']);
    });

    test('no jukebox, unless there is nothing else', () {
      final box = song('Best 90s Songs Jukebox', 'Label');
      expect(names(Suggestions.seeds([box, own[0]], const [], now)),
          [own[0].title]);
      expect(Suggestions.seeds([box], const [], now), [box]);
    });

    test('never the music on the phone itself', () {
      const mine = Song(
          videoId: 'local12345',
          title: 'x',
          artist: 'y',
          thumbnailUrl: '',
          localUri: 'content://media/1');
      expect(Suggestions.seeds(const [mine], const [], now), isEmpty);
    });
  });

  group('which songs are suggested', () {
    test('in both answers comes first; nothing known; artists take turns', () {
      final a = [song('One1', 'Anu'), song('Two2', 'Anu'), song('Known', 'B')];
      final b = [song('Three', 'Cem'), song('Two2', 'Anu')];
      final found = Suggestions.similar([
        a,
        b
      ], known: [
        const Song(
            videoId: 'otherupload',
            title: 'Known',
            artist: 'Some channel',
            thumbnailUrl: '')
      ]);
      expect(names(found), ['Two2', 'Three', 'One1']);
      expect(
          names(Suggestions.similar([a], before: {Suggestions.keyOf(a[0])}))
              .last,
          'One1');
    });

    test('artists of the list first, every third one is by somebody new', () {
      final mine = many('Mine', 6, 'Arijit');
      final found = Suggestions.similar([
        [...many('Pop', 5, 'Selena'), ...many('More', 5, 'Arijit')],
        [...many('Rap', 5, 'Drake'), ...many('More', 5, 'Arijit')],
      ], own: mine);
      final by = [for (final s in found.take(6)) s.artist];
      expect(by.take(3), ['Arijit', 'Arijit', 'Selena']);
      expect(by[5], isNot('Arijit'));
      // Nobody takes all the places that are left.
      expect(by, contains('Drake'));
    });

    test('an answer that knows the list counts more', () {
      final mine = many('Mine', 6, 'Arijit');
      final found = Suggestions.similar([
        [mine[0], song('Stray', 'Selena')],
        [...mine, song('Fits', 'Shreya')],
      ], own: mine);
      expect(names(found), ['Fits', 'Stray']);
    });

    test('no jukebox or slowed copy, unless the list has such songs', () {
      final answer = [
        song('Hits Jukebox', 'Label'),
        song('Pal (Slowed + Reverb)', 'Chan'),
        song('Pal', 'Jubin'),
      ];
      expect(names(Suggestions.similar([answer], own: own)), ['Pal']);
      expect(
          names(Suggestions.similar([answer],
              own: [song('Ranjha (Slowed + Reverb)', 'Chan')])),
          contains('Pal (Slowed + Reverb)'));
    });

    test('an artist whose songs were deleted falls back', () {
      final answer = [song('Loud', 'Badshah'), song('Soft', 'Anuv')];
      expect(names(Suggestions.similar([answer])), ['Loud', 'Soft']);
      expect(
          names(Suggestions.similar([
            answer
          ], refused: [
            for (final s in many('No', 2, 'Badshah')) Suggestions.keyOf(s)
          ])),
          ['Soft', 'Loud']);
    });
  });

  group('the right playlist', () {
    Playlist list(String name, List<Song> songs) =>
        Playlist(id: name, name: name, songs: songs);
    final stray = song('Stray', 'Dhillon');
    final punjabi = list('Punjabi', many('P', 5, 'Dhillon'));
    final hindi = list('Hindi', [...many('H', 5, 'Arijit'), stray]);

    test('its artist has a playlist of their own', () {
      final h = Suggestions.misplaced(
          playlists: [punjabi, hindi], liked: const [], listens: const []);
      expect(h.keys, [stray.videoId]);
      expect(h.values.single.playlist.name, 'Punjabi');
      expect(h.values.single.moves, isTrue);
    });

    test('a liked song in no playlist', () {
      final h = Suggestions.misplaced(
          playlists: [punjabi],
          liked: [stray, song('Other', 'Nobody')],
          listens: const []);
      expect(h.keys, [stray.videoId]);
      expect(h.values.single.moves, isFalse);
    });

    test('says nothing when it is not clear, or was refused', () {
      final mixed = list('Mixed', [...many('M', 3, 'Dhillon'), song('Z', 'Q')]);
      expect(
          Suggestions.misplaced(
              playlists: [punjabi, mixed, hindi],
              liked: const [],
              listens: const []),
          isEmpty);
      expect(
          Suggestions.misplaced(
              playlists: [punjabi, hindi],
              liked: const [],
              listens: const [],
              refused: {Suggestions.refusal(stray, 'Punjabi')}),
          isEmpty);
      expect(
          Suggestions.misplaced(
              playlists: [list('Few', many('P', 2, 'Dhillon')), hindi],
              liked: const [],
              listens: const []),
          isEmpty,
          reason: 'two songs are no playlist of an artist');
    });

    test('nearly always played with songs of another one', () {
      final road =
          list('Road', [for (var i = 0; i < 6; i++) song('R$i', 'By $i')]);
      final home =
          list('Home', [for (var i = 0; i < 6; i++) song('H$i', 'An $i')]);
      final s = song('Roadie', 'Someone');
      final heard = [
        for (final (i, x)
            in [...road.songs.take(3), s, ...road.songs.skip(3)].indexed)
          Listen(x, now.add(Duration(minutes: 4 * i))),
      ];
      Map<String, PlaylistHint> found(List<Listen> l) =>
          Suggestions.misplaced(playlists: [
            road,
            home.copyWith(songs: [...home.songs, s])
          ], liked: const [], listens: l);
      expect(found(heard)[s.videoId]?.playlist.name, 'Road');
      expect(found(heard.take(4).toList()), isEmpty);
    });
  });

  test('the answer of the music server; broken ones are empty', () {
    Map<String, dynamic> one(String id, String title, String by, String time) =>
        {
          'playlistPanelVideoRenderer': {
            'videoId': id,
            'title': {
              'runs': [
                {'text': title}
              ]
            },
            'longBylineText': {
              'runs': [
                {'text': by},
                {'text': ' • '},
                {'text': 'Album'}
              ]
            },
            'lengthText': {
              'runs': [
                {'text': time}
              ]
            },
          }
        };
    final songs = parseSimilarSongs({
      'contents': [
        one('YALvuUpY_b0', 'Apna Bana Le', 'Arijit Singh & Sachin-Jigar',
            '4:22'),
        one('3YB27R2t_04', 'One minute mix', 'x', '1:33'),
        one('3YB27R2t_05', 'All night mix', 'x', '1:02:33'),
        one('!', 'Bad', 'x', '3:00'),
        {'playlistPanelVideoRenderer': 7},
      ]
    });
    expect(songs.single.title, 'Apna Bana Le');
    expect(songs.single.artist, 'Arijit Singh & Sachin-Jigar');
    expect(parseSimilarSongs(const {}), isEmpty);
  });

  test('first the check is off; broken settings are as on a new phone',
      () async {
    for (final raw in <Object?>[null, '{"songs":7}', 'nonsense', 5]) {
      SharedPreferences.setMockInitialValues(
          {if (raw != null) SuggestSwitches.key: raw});
      final s = SuggestSwitches();
      await s.loaded;
      expect(s.state, {Suggest.songs, Suggest.artists}, reason: '$raw');
    }
  });

  group('similar songs', () {
    final some = {
      'nebula_liked': saved(own),
      'nebula_playlists': lists({'Road': many('Road', 3, 'Driver')}),
    };

    testWidgets('three behind the second song, with a thumb; asked once a day',
        (t) async {
      await start(t, prefs: some);
      expect(rows(t), [
        'Kesariya',
        'Raataan',
        'Near1',
        'Near2',
        'Near3',
        'Chaleya',
        'Satranga'
      ]);
      // Only the thumb tells them from the others.
      Finder thumb(String title) => find.descendant(
          of: row(title),
          matching: find.byWidgetPredicate(
              (w) => w is NoorIcon && w.glyph == NoorGlyph.thumb));
      expect(ringed(t, 'Near1'), isFalse);
      expect(thumb('Near1'), findsOneWidget);
      expect(thumb('Chaleya'), findsNothing);
      expect(music.asked, hasLength(4));
      expect(t.hasRunningAnimations, isFalse);
      final kept = (await SharedPreferences.getInstance())
          .getString(SuggestedNotifier.key)!;
      await t.pumpWidget(const SizedBox());
      await start(t, prefs: {...some, SuggestedNotifier.key: kept});
      expect(rows(t), contains('Near3'));
      expect(music.asked, isEmpty);

      // The next day others come, and the day after that others again.
      Future<List<String>> later(int days) async {
        final kept = (await SharedPreferences.getInstance())
            .getString(SuggestedNotifier.key)!;
        await t.pumpWidget(const SizedBox());
        await start(t,
            prefs: {...some, SuggestedNotifier.key: kept},
            at: now.add(Duration(days: days)));
        expect(music.asked, hasLength(4));
        return rows(t).sublist(2, 5);
      }

      expect(await later(1), ['Near4', 'Near5', 'Near6']);
      expect(await later(2), ['Near1', 'Near2', 'Near3']);
    });

    testWidgets('what an older Noor kept from today is found again', (t) async {
      final today = '${now.year}-${now.month}-${now.day}';
      await start(t, prefs: {
        ...some,
        SuggestedNotifier.key: jsonEncode({
          'day': today,
          'asked': 2,
          'days': {PlayingList.liked: today},
          'songs': {
            PlayingList.liked: [song('Oldpick', 'Somebody').toMap()]
          },
        }),
      });
      expect(music.asked, hasLength(4));
      expect(rows(t), contains('Near1'));
      expect(rows(t), isNot(contains('Oldpick')));
    });

    testWidgets('the thumb puts it into Liked songs, the next one comes; Undo',
        (t) async {
      await start(t, prefs: some);
      await t.tap(labelled('Add Near2 to Liked songs'));
      await rest(t);
      expect(names(box(t).read(likedSongsProvider)).first, 'Near2');
      expect(ringed(t, 'Near2'), isFalse);
      expect(rows(t), containsAll(['Near1', 'Near3', 'Near4']));
      await t.tap(find.text('Undo'));
      await rest(t);
      expect(names(box(t).read(likedSongsProvider)), names(own));
    });

    testWidgets('swiped: Delete in place of Like, gone for good; Undo',
        (t) async {
      await start(t, prefs: some);
      Future<void> delete(String name) async {
        await t.timedDrag(find.text(name), const Offset(-170, 0),
            const Duration(milliseconds: 300));
        await rest(t);
        expect(find.text('Like'), findsNothing);
        await t.tap(find.text('Delete').hitTestable());
        await rest(t);
      }

      await delete('Near2');
      expect(rows(t), containsAllInOrder(['Near1', 'Near3', 'Near4']));
      expect(rows(t), isNot(contains('Near2')));
      expect(names(box(t).read(likedSongsProvider)), names(own));
      await t.tap(find.text('Undo'));
      await rest(t);
      expect(rows(t), containsAllInOrder(['Near1', 'Near2', 'Near3']));

      await delete('Near2');
      // Another day, asked anew, and in another list.
      final no = (await SharedPreferences.getInstance())
          .getString(SuggestedNotifier.noKey)!;
      for (final tab in [null, 'p0']) {
        await t.pumpWidget(const SizedBox());
        await start(t, prefs: {...some, SuggestedNotifier.noKey: no}, tab: tab);
        expect(music.asked, isNotEmpty);
        expect(rows(t), containsAll(['Near1', 'Near3', 'Near4']));
        expect(rows(t), isNot(contains('Near2')));
      }
    });

    testWidgets('deleted while they play: it does not come later on',
        (t) async {
      await start(t, prefs: some);
      await t.tap(labelled('Play Near1'));
      await rest(t);
      expect(names(box(t).read(playingListProvider)!.songs), contains('Near3'));
      await t.timedDrag(find.text('Near3'), const Offset(-170, 0),
          const Duration(milliseconds: 300));
      await rest(t);
      await t.tap(find.text('Delete').hitTestable());
      await rest(t);
      expect(names(box(t).read(playingListProvider)!.songs),
          ['Kesariya', 'Raataan', 'Near1', 'Near2', 'Chaleya', 'Satranga']);
      // So does one of the list's own.
      await box(t).read(songActionsProvider).deleteEverywhere(own[2]);
      await rest(t);
      expect(names(box(t).read(playingListProvider)!.songs),
          ['Kesariya', 'Raataan', 'Near1', 'Near2', 'Satranga']);
    });

    testWidgets('in a playlist the whole playlist is the queue', (t) async {
      await start(t, prefs: some, tab: 'p0');
      await t.tap(labelled('Play Near1'));
      await rest(t);
      expect(names(player.queue!),
          ['Road1', 'Road2', 'Near1', 'Near2', 'Near3', 'Road3']);
    });

    testWidgets('two taps like it', (t) async {
      await start(t, prefs: some);
      await t.tap(find.text('Near2'));
      await t.pump(const Duration(milliseconds: 80));
      await t.tap(find.text('Near2'));
      await rest(t);
      expect(names(box(t).read(likedSongsProvider)), contains('Near2'));
    });

    testWidgets('the thumb puts it into the playlist it stands in', (t) async {
      await start(t, prefs: some, tab: 'p0');
      await t.tap(labelled('Add Near1 to Road'));
      await rest(t);
      expect(find.text('Added to Road'), findsOneWidget);
      expect(names(box(t).read(playlistProvider).single.songs).last, 'Near1');
      expect(box(t).read(likedSongsProvider), hasLength(4));
    });

    testWidgets('one plays in the whole list; an own song without them',
        (t) async {
      await start(t, prefs: some);
      await t.tap(labelled('Play Near2'));
      await rest(t);
      expect(player.did, ['play Near2']);
      const whole = [
        'Kesariya',
        'Raataan',
        'Near1',
        'Near2',
        'Near3',
        'Chaleya',
        'Satranga'
      ];
      expect(names(player.queue!), whole);
      expect(names(box(t).read(playQueueProvider)(near[1])), whole);
      await t.tap(labelled('Play Kesariya'));
      await rest(t);
      expect(names(player.queue!), isNot(contains('Near1')));
      expect(box(t).read(playingListProvider)!.id, PlayingList.liked);
    });

    testWidgets('a song dragged past them lands in its place', (t) async {
      await start(t, prefs: some);
      final g = await t.startGesture(t.getCenter(row('Chaleya')));
      await t.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 10; i++) {
        await g.moveBy(const Offset(0, -29));
        await t.pump(const Duration(milliseconds: 40));
      }
      await g.up();
      await rest(t);
      expect(names(box(t).read(likedSongsProvider)),
          ['Kesariya', 'Chaleya', 'Raataan', 'Satranga']);
      expect(rows(t).sublist(2, 5), ['Near1', 'Near2', 'Near3']);
    });

    testWidgets('switched off, offline or not found: only the songs',
        (t) async {
      for (final (prefs, offline, broken) in [
        ({SuggestSwitches.key: SuggestSwitches.allOff}, false, false),
        (<String, Object>{}, true, false),
        (<String, Object>{}, false, true),
      ]) {
        await start(t,
            prefs: {...some, ...prefs},
            offline: offline,
            answers: Music()..broken = broken);
        expect(rows(t), names(own));
        expect(music.asked, hasLength(broken ? 4 : 0));
        await t.pumpWidget(const SizedBox());
      }
    });

    testWidgets('Clear history forgets them', (t) async {
      await start(t, prefs: some);
      music.broken = true;
      await box(t).read(suggestedProvider.notifier).clear();
      await rest(t);
      expect(rows(t), names(own));
    });
  });

  group('similar artists', () {
    final kept = {
      'noor_saved_singers': jsonEncode([artist('Arijit Singh').toMap()]),
    };

    testWidgets('five after the own ones; plus keeps, Undo', (t) async {
      await start(t, page: NoorPage.singers, prefs: kept);
      expect(box(t).read(savedSingersProvider), hasLength(1));
      expect(find.text('Like 5'), findsOneWidget);
      expect(find.text('Like 6'), findsNothing);
      Color ring(String name) => t
          .widget<NoorPicture>(find.descendant(
              of: find.ancestor(
                  of: find.text(name),
                  matching: find.byType(AnimatedPositioned)),
              matching: find.byType(NoorPicture)))
          .line;
      expect(ring('Like 1'), NoorLook.hint);
      expect(ring('Arijit Singh'), NoorLook.line);
      await t.tap(labelled('Keep Like 1'));
      await rest(t);
      expect(ring('Like 1'), NoorLook.line);
      expect(find.text('Like 6'), findsOneWidget);
      await t.tap(find.text('Undo'));
      await rest(t);
      expect(box(t).read(savedSingersProvider), hasLength(1));
    });

    testWidgets('held: the × says no for good', (t) async {
      await start(t, page: NoorPage.singers, prefs: kept);
      await t.longPress(find.text('Like 2'));
      await rest(t);
      expect(labelled('Keep Like 1'), findsNothing);
      await t.tap(labelled('Do not suggest Like 2').last);
      await rest(t);
      expect(find.text('Like 2'), findsNothing);
      expect(
          (await SharedPreferences.getInstance())
              .getString(SuggestedNotifier.noKey),
          contains('artist/UCLike2'));
      await t.tap(find.text('Undo'));
      await rest(t);
      expect(find.text('Like 2'), findsOneWidget);
    });

    testWidgets('switched off: only the own ones', (t) async {
      await start(t,
          page: NoorPage.singers,
          prefs: {...kept, SuggestSwitches.key: SuggestSwitches.allOff});
      expect(find.textContaining('Like'), findsNothing);
      expect(music.asked, isEmpty);
    });
  });

  group('playlist check', () {
    final stray = song('Stray', 'Dhillon');
    final some = {
      SuggestSwitches.key: '{"songs":false,"artists":false,"playlists":true}',
      'nebula_playlists': lists({
        'Hindi': [stray, ...many('Hin', 5, 'Arijit')],
        'Punjabi': many('Pun', 5, 'Dhillon'),
      }),
    };

    testWidgets('a ring in the list, Move in the details, Undo', (t) async {
      await start(t, prefs: some, tab: 'p0');
      expect(ringed(t, 'Stray'), isTrue);
      expect(ringed(t, 'Hin1'), isFalse);
      await t.tap(row('Stray'));
      await rest(t, 30);
      expect(find.text('Fits better in Punjabi'), findsOneWidget);
      await t.tap(labelled('Move to Punjabi'));
      await rest(t);
      expect(find.text('Moved to Punjabi'), findsOneWidget);
      expect(row('Stray'), findsNothing);
      await t.tap(find.text('Undo'));
      await rest(t);
      expect(rows(t).first, 'Stray');
    });

    testWidgets('the × keeps it there, for good', (t) async {
      await start(t, prefs: some, tab: 'p0');
      await t.tap(row('Stray'));
      await rest(t, 30);
      await t.tap(labelled('Do not suggest Punjabi'));
      await rest(t);
      expect(find.text('Fits better in Punjabi'), findsNothing);
      expect(ringed(t, 'Stray'), isFalse);
      expect(t.takeException(), isNull);
      await t.pump(const Duration(seconds: 6));
    });

    testWidgets('switched off: no ring', (t) async {
      await start(t,
          prefs: {...some, SuggestSwitches.key: SuggestSwitches.allOff},
          tab: 'p0');
      expect(ringed(t, 'Stray'), isFalse);
    });
  });

  for (final (size, text) in [
    (const Size(280, 653), 1.0),
    (const Size(393, 852), 2.0)
  ]) {
    testWidgets('fits ${size.width.round()} at $text, big enough to tap',
        (t) async {
      final view = t.ensureSemantics();
      final stray = song('Stray', 'Dhillon');
      await start(t, size: size, text: text, tab: 'p0', prefs: {
        'nebula_playlists': lists({
          'Hindi': [stray, ...many('Hin', 5, 'Arijit')],
          'Punjabi with a long name': many('Pun', 5, 'Dhillon'),
        }),
        'noor_saved_singers': jsonEncode([artist('Arijit Singh').toMap()]),
      });
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      expect(find.semantics.byHint('Suggested'), findsWidgets);
      await t.tap(row('Stray'));
      await rest(t, 30);
      expect(t.takeException(), isNull);
      await openPage(t, NoorPage.singers);
      await rest(t);
      expect(labelled('Keep Like 1'), findsOneWidget);
      expect(t.takeException(), isNull);
      view.dispose();
    });
  }
}
