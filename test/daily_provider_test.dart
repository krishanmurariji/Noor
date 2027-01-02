import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/connection_provider.dart';
import 'package:noor/providers/daily_provider.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/listening_provider.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/services/listening_log.dart';
import 'package:noor/services/ytmusic_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How the message of the day is made, kept and forgotten, and what Home shows
/// in each state.

Song song(String title, [String by = 'Anu']) => Song(
    videoId: title.replaceAll(' ', '').padRight(11, 'x'),
    title: title,
    artist: by,
    thumbnailUrl: '');
List<Song> many(String name, int n, [String by = 'Anu']) =>
    [for (var i = 1; i <= n; i++) song('$name $i', by)];
String idOf(String name) => 'UC$name'.padRight(24, 'x');

/// YouTube Music with a page for every singer: five top songs, ten in the
/// long list. Counts what it is asked.
class Music implements YtMusicService {
  final asked = <String>[];
  bool broken = false;

  Future<T> _answer<T>(String what, T value) async {
    asked.add(what);
    if (broken) throw const YtMusicException('no');
    return value;
  }

  @override
  Future<List<ArtistRef>> searchArtists(String q) =>
      _answer('search $q', [ArtistRef(id: idOf(q), name: q)]);
  @override
  Future<ArtistPage> artist(String id) {
    final name = id.substring(2).replaceAll('x', '');
    return _answer(
        'page $name',
        ArtistPage(
            id: id,
            name: name,
            topSongs: many('$name song', 5, name),
            songsListId: 'VL$name'));
  }

  @override
  Future<SongsPage> songs(String id, {String? next}) => _answer(
      'list ${id.substring(2)}',
      SongsPage(many('${id.substring(2)} song', 10, id.substring(2)), null));

  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class Net extends ConnectionNotifier {
  Net(Connection c) : super(start: false) {
    state = c;
  }
  void go(Connection c) => state = c;
}

// The 365th day: it starts with 1 (new arrivals), then 2, 3, 4…
var now = DateTime(2026, 12, 31, 12);
late Music music;
late Net net;

Future<ProviderContainer> open(Map<String, Object>? saved,
    {Connection connection = Connection.online,
    bool Function(String)? onDevice}) async {
  if (saved != null) SharedPreferences.setMockInitialValues(saved);
  music = Music();
  net = Net(connection);
  final c = ProviderContainer(overrides: [
    clockProvider.overrideWithValue(() => now),
    ytMusicProvider.overrideWithValue(music),
    connectionProvider.overrideWith((ref) => net),
    if (onDevice != null) isOnDeviceProvider.overrideWithValue(onDevice),
  ]);
  addTearDown(c.dispose);
  c.listen(homeViewProvider, (_, __) {});
  await settle();
  return c;
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

String log(Iterable<Song> songs, {int daysAgo = 1, int hour = 12}) =>
    ListeningLog([
      for (final s in songs)
        Listen(s, DateTime(now.year, now.month, now.day - daysAgo, hour))
    ]).encode();
String list(List<Song> l) => jsonEncode([for (final s in l) s.toMap()]);
String singers(List<String> names) => jsonEncode(
    [for (final n in names) ArtistRef(id: idOf(n), name: n).toMap()]);

HomeView view(ProviderContainer c) => c.read(homeViewProvider);
Future<Map<String, dynamic>> stored() async =>
    jsonDecode((await SharedPreferences.getInstance()).getString('noor_daily')!)
        as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => now = DateTime(2026, 12, 31, 12));

  test('nothing at all: says so, asks nobody', () async {
    final c = await open({});
    expect(view(c).message, '**Nothing** played yet');
    expect(view(c).songs, isEmpty);
    expect(music.asked, isEmpty);
  });

  test('singers picked, nothing played: their top songs in turn', () async {
    final c = await open({
      'noor_saved_singers': singers(['Bela', 'Dev'])
    });
    expect(view(c).message, '**Start** with artists you picked');
    expect(view(c).why, 'Play a few songs and this gets closer to you');
    expect([for (final s in view(c).songs) s.title].take(3),
        ['Bela song 1', 'Dev song 1', 'Bela song 2']);
    expect(view(c).songs, hasLength(7));
  });

  test('six listens to one singer: more of them, from the longer list',
      () async {
    final c = await open({'noor_listening': log(many('Bela song', 6, 'Bela'))});
    expect(view(c).message, 'More of **Bela** for you');
    expect(view(c).songs.first.title, 'Bela song 7');
    expect(music.asked, ['search Bela', 'page Bela', 'list Bela']);
  });

  test('stays the same all day, also after a restart and more listens',
      () async {
    final saved = {'noor_listening': log(many('Bela song', 6, 'Bela'))};
    var c = await open(saved);
    final first = view(c);
    for (final s in many('Z', 8, 'Zoya')) {
      await c.read(listeningProvider.notifier).add(s);
    }
    c = await open(null);
    expect(view(c).message, first.message);
    expect(view(c).songs, first.songs);
    expect(music.asked, isEmpty);
  });

  test('the next day another one, and yesterday is remembered', () async {
    var c = await open({'noor_listening': log(many('N', 8), hour: 23)});
    // 5 needs nobody, but 4 comes before it.
    expect(view(c).message, 'More of **Anu** for you');
    now = DateTime(2027, 1, 5, 9); // starts with 5
    c = await open(null);
    expect(view(c).message, 'What you play **late at night**');
    expect((await stored())['before']['kind'], 4);
    expect(music.asked, isEmpty);
  });

  test('a new day while Noor stays open: when it is looked at again', () async {
    final c = await open({'noor_listening': log(many('N', 8), hour: 23)});
    now = DateTime(2027, 1, 5, 9);
    await c.read(dailyProvider.notifier).work();
    expect(view(c).message, 'What you play **late at night**');
  });

  test('never more than six requests a day', () async {
    // Ten listens to five singers nobody has a page for: every kind tries.
    final c = await open({
      'noor_listening':
          log([for (final n in 'ABCDE'.split('')) ...many('$n s', 4, '$n$n')]),
    });
    expect(music.asked.length, lessThanOrEqualTo(6));
    final n = music.asked.length;
    await c.read(dailyProvider.notifier).clear();
    await c.read(dailyProvider.notifier).work();
    expect(music.asked.length, lessThanOrEqualTo(6));
    expect((await stored())['asked'], greaterThanOrEqualTo(n));
  });

  test('YouTube does not answer: one try, no message about it, liked songs',
      () async {
    SharedPreferences.setMockInitialValues({
      'noor_listening': log(many('Bela song', 6, 'Bela')),
      'nebula_liked': list(many('L', 9)),
    });
    music = Music();
    final broken = music..broken = true;
    net = Net(Connection.online);
    final c = ProviderContainer(overrides: [
      clockProvider.overrideWithValue(() => now),
      ytMusicProvider.overrideWithValue(broken),
      connectionProvider.overrideWith((ref) => net),
    ]);
    addTearDown(c.dispose);
    c.listen(homeViewProvider, (_, __) {});
    await settle();
    expect(broken.asked, hasLength(1));
    expect(view(c).message, '**Liked songs** to play again');
    expect(view(c).why, 'The ones you have not played for the longest');

    // Back online: the better one is still to come.
    broken.broken = false;
    net.go(Connection.offline);
    net.go(Connection.online);
    await settle();
    expect(view(c).message, 'More of **Bela** for you');
  });

  test('one song played: that singer, not "nothing played yet"', () async {
    final c = await open({});
    expect(view(c).message, '**Nothing** played yet');
    await c.read(historyProvider.notifier).add(song('First', 'Bela'));
    await settle();
    expect(view(c).message, 'Songs that match **your taste**');
    expect(view(c).why, 'Play a few songs and this gets closer to you');
    expect(view(c).songs.first.title, 'Bela song 1');
    expect(view(c).songs.last.title, 'First');
  });

  group('offline', () {
    test('saved songs, which stay where they are', () async {
      final all = many('S', 9);
      final c = await open({'nebula_history': list(all)},
          connection: Connection.offline, onDevice: (id) => id[1] != '2');
      expect(view(c).message, '**Offline.** These songs still play');
      expect(view(c).why, 'Saved on this phone');
      expect([for (final s in view(c).songs) s.title],
          ['S 1', 'S 3', 'S 4', 'S 5', 'S 6', 'S 7', 'S 8']);
      final before = view(c).songs;
      await c.read(historyProvider.notifier).add(all[6]);
      await settle();
      expect(view(c).songs, before);
      expect(music.asked, isEmpty);
    });

    test('nothing saved: does not promise songs', () async {
      final c = await open({'nebula_history': list(many('S', 3))},
          connection: Connection.offline);
      expect(view(c).message, '**Offline.** Nothing saved yet');
      expect(view(c).songs, isEmpty);
    });

    test('back online: the message of the day', () async {
      final c = await open(
          {'noor_listening': log(many('Bela song', 6, 'Bela'))},
          connection: Connection.offline);
      net.go(Connection.online);
      await settle();
      expect(view(c).message, 'More of **Bela** for you');
    });
  });

  test('suggestions off: liked songs, nobody is asked', () async {
    final c = await open({
      'noor_suggest': false,
      'noor_listening': log(many('L', 6, 'Anu')),
      'nebula_liked': list(many('L', 9)),
    });
    expect(view(c).message, '**Liked songs** to play again');
    expect(view(c).why, 'Suggestions are off in Settings');
    expect(view(c).songs.first.title, 'L 7');
    expect(music.asked, isEmpty);
    // A listen of today does not move the covers.
    final before = view(c).songs;
    await c.read(listeningProvider.notifier).add(before.first);
    await c.read(likedProvider.notifier).loaded;
    await settle();
    expect(view(c).songs, before);
  });

  test('cleared history takes the message with it', () async {
    final c = await open({'noor_listening': log(many('Bela song', 6, 'Bela'))});
    await c.read(historyProvider.notifier).clear();
    await c.read(listeningProvider.notifier).clear();
    await c.read(dailyProvider.notifier).clear();
    expect(view(c).message, '**Nothing** played yet');
    final text =
        (await SharedPreferences.getInstance()).getString('noor_daily')!;
    expect(text.toLowerCase(), isNot(contains('bela')));
  });

  test('broken saved data: worked out again', () async {
    for (final bad in [
      '{"day":',
      '[]',
      '7',
      '{"day":3,"asked":"x","singers":4}'
    ]) {
      final c = await open({
        'noor_daily': bad,
        'noor_suggest': 'yes',
        'noor_listening': log(many('Bela song', 6, 'Bela')),
      });
      expect(view(c).message, 'More of **Bela** for you', reason: bad);
    }
  });
}
