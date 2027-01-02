import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/listening_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/services/listening_log.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What was listened to and when, which the message on Home comes from.

Song song(String id) => Song(
    videoId: id.padRight(11, 'x'), title: id, artist: 'A', thumbnailUrl: '');

class _Player extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  _Player() : super(const NebulaPlayerState());
  void show(Song s, NebulaPlayerStatus status) =>
      state = NebulaPlayerState(song: s, status: status);
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

final noon = DateTime(2026, 12, 29, 12);

void main() {
  group('the log', () {
    test('comes back as it was saved, each song written once', () {
      var log = const ListeningLog();
      log = log.add(song('one'), noon);
      log = log.add(song('two'), noon.add(const Duration(minutes: 4)));
      log = log.add(song('one'), noon.add(const Duration(minutes: 9)));
      final text = log.encode();
      expect((jsonDecode(text)['songs'] as List).length, 2);
      final back = ListeningLog.decode(text);
      expect([for (final l in back.listens) (l.song.title, l.at)],
          [for (final l in log.listens) (l.song.title, l.at)]);
    });

    test('forgets after 90 days, and keeps 2,000 at most', () {
      var log = const ListeningLog().add(song('old'), noon);
      log = log.add(song('new'), noon.add(const Duration(days: 91)));
      expect(log.listens.single.song.title, 'new');

      log = ListeningLog(
          [for (var i = 0; i < 2000; i++) Listen(song('s$i'), noon)]);
      log = log.add(song('last'), noon);
      expect(log.listens.length, 2000);
      expect(log.listens.first.song.title, 's1');
      expect(log.listens.last.song.title, 'last');
    });

    test('a broken entry costs only itself', () {
      final good = song('good').toMap();
      final minute = noon.millisecondsSinceEpoch ~/ 60000;
      final back = ListeningLog.decode(jsonEncode({
        'songs': [good, 7, <String, String>{}],
        'listens': [
          0, minute, 1, minute, 2, minute, 9, minute, -1, minute, //
          'x', minute, 0, 'x', 0, -5, 0, 1 << 52, 0, minute + 1, 0
        ],
      }));
      expect(back.listens.length, 2);
      expect(() => ListeningLog.decode('[]'), throwsFormatException);
    });
  });

  group('kept on the phone', () {
    Future<ProviderContainer> open(Map<String, Object> saved) async {
      SharedPreferences.setMockInitialValues(saved);
      final c = ProviderContainer(
          overrides: [clockProvider.overrideWithValue(() => noon)]);
      addTearDown(c.dispose);
      await c.read(listeningProvider.notifier).loaded;
      return c;
    }

    Future<String?> stored(String key) async =>
        (await SharedPreferences.getInstance()).getString(key);

    test('the first time, History counts as one listen each, yesterday',
        () async {
      final c = await open({
        'nebula_history':
            jsonEncode([song('last').toMap(), song('first').toMap()])
      });
      final l = c.read(listeningProvider).listens;
      expect([for (final x in l) x.song.title], ['first', 'last']);
      expect(l.every((x) => x.at.day == 28 && x.at.hour == 12), isTrue);
    });

    test('unreadable: a copy is kept, and it starts empty', () async {
      final c = await open({
        'noor_listening': '{"songs":[{"vid',
        'nebula_history': jsonEncode([song('h').toMap()]),
      });
      expect(c.read(listeningProvider).isEmpty, isTrue);
      expect(await stored('noor_listening_corrupt_backup'), '{"songs":[{"vid');
      await c.read(listeningProvider.notifier).add(song('one'));
      expect(ListeningLog.decode((await stored('noor_listening'))!).listens,
          hasLength(1));
    });

    test('cleared stays cleared, also when History is not empty', () async {
      final c = await open({
        'nebula_history': jsonEncode([song('h').toMap()])
      });
      await c.read(listeningProvider.notifier).clear();
      expect(ListeningLog.decode((await stored('noor_listening'))!).isEmpty,
          isTrue);
      final again = ProviderContainer();
      addTearDown(again.dispose);
      await again.read(listeningProvider.notifier).loaded;
      expect(again.read(listeningProvider).isEmpty, isTrue);
      expect(again.read(historyProvider), isNotNull);
    });

    test('a listen while the saved ones are still being read is not lost',
        () async {
      SharedPreferences.setMockInitialValues({
        'noor_listening': const ListeningLog().add(song('a'), noon).encode()
      });
      final c = ProviderContainer(
          overrides: [clockProvider.overrideWithValue(() => noon)]);
      addTearDown(c.dispose);
      await c.read(listeningProvider.notifier).add(song('b'));
      expect([for (final l in c.read(listeningProvider).listens) l.song.title],
          ['a', 'b']);
    });
  });

  group('counting', () {
    /// Runs [play] with a player and gives the titles that counted.
    List<String> counted(void Function(FakeAsync time, _Player player) play) {
      late List<String> out;
      fakeAsync((time) {
        SharedPreferences.setMockInitialValues({});
        final player = _Player();
        final c = ProviderContainer(overrides: [
          playerProvider.overrideWith((ref) => player),
          clockProvider.overrideWithValue(() => noon.add(time.elapsed)),
        ]);
        c.listen(listenCounterProvider, (_, __) {});
        time.flushMicrotasks();
        play(time, player);
        time.flushMicrotasks();
        out = [for (final l in c.read(listeningProvider).listens) l.song.title];
        c.dispose();
      }, initialTime: noon);
      return out;
    }

    const plays = NebulaPlayerStatus.playing,
        paused = NebulaPlayerStatus.paused,
        loads = NebulaPlayerStatus.loading;
    void wait(FakeAsync t, int s) => t.elapse(Duration(seconds: s));

    test('after 30 seconds of sound, once', () {
      expect(counted((t, p) {
        p.show(song('a'), plays);
        wait(t, 29);
      }), isEmpty);
      expect(counted((t, p) {
        p.show(song('a'), plays);
        wait(t, 200);
      }), ['a']);
    });

    test('a pause and loading are not sound', () {
      expect(counted((t, p) {
        p.show(song('a'), loads);
        wait(t, 60);
        p.show(song('a'), plays);
        wait(t, 20);
        p.show(song('a'), paused);
        wait(t, 500);
        p.show(song('a'), plays);
        wait(t, 9);
      }), isEmpty);
      expect(counted((t, p) {
        p.show(song('a'), plays);
        wait(t, 20);
        p.show(song('a'), paused);
        wait(t, 500);
        p.show(song('a'), plays);
        wait(t, 11);
        p.show(song('a'), paused);
        p.show(song('a'), plays);
        wait(t, 100);
      }), ['a']);
    });

    test('skipped songs do not count, and each song counts for itself', () {
      expect(counted((t, p) {
        p.show(song('a'), plays);
        wait(t, 20);
        p.show(song('b'), plays);
        wait(t, 31);
        p.show(song('a'), plays);
        wait(t, 31);
      }), ['b', 'a']);
    });
  });
}
