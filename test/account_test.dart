import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/providers/account_provider.dart';
import 'package:noor/providers/connection_provider.dart';
import 'package:noor/providers/library_provider.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/services/account.dart';
import 'package:noor/services/app_log.dart';
import 'package:noor/services/library_merge.dart';
import 'package:noor/services/rooms/firebase_room_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_account.dart';
import 'support/noor_frame.dart';

/// Signing in, and the library going to the account and back, against a
/// Firebase that answers as the real one does.

late FakeFirebase firebase;
late FakeGoogle google;
late FakeNet net;

ProviderContainer phone() {
  final c = ProviderContainer(overrides: [
    ...accountOverrides(firebase, google),
    connectionProvider.overrideWith((ref) => net = FakeNet(Connection.online)),
  ]);
  addTearDown(c.dispose);
  c.listen(accountProvider, (_, __) {});
  return c;
}

AccountNotifier account(ProviderContainer c) =>
    c.read(accountProvider.notifier);
List<String> liked(ProviderContainer c) =>
    [for (final s in c.read(likedProvider)) s.title];
Future<SharedPreferences> get prefs => SharedPreferences.getInstance();
LibraryCopy copy(List<String> titles) =>
    LibraryCopy(liked: [for (final t in titles) song(t)]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    firebase = FakeFirebase();
    google = FakeGoogle();
    AppLog.instance.clear();
  });

  test('a build without accounts asks nobody', () async {
    final c = ProviderContainer(overrides: [
      accountServerProvider.overrideWithValue(AccountServer(
          const RoomConfig('https://noor-test.firebaseio.com', 'key'),
          client: firebase.client)),
    ]);
    addTearDown(c.dispose);
    await account(c).loaded;
    expect(c.read(accountProvider).step, AccountStep.signedOut);
    expect(firebase.asked, isEmpty);
  });

  test('the first phone brings its music, a new one gets it', () async {
    SharedPreferences.setMockInitialValues({
      'nebula_liked': saved([song('Kesariya'), song('Satranga')]),
      'nebula_playlists': jsonEncode([
        Playlist(id: '7', name: 'Road', songs: [song('Lahore')]).toMap()
      ]),
      'noor_saved_singers':
          '[{"id":"UCDxKh1gFWeYsqePvgVzmPoQ","name":"Arijit Singh"}]',
      'noor_saved_albums': '[{"id":"MPREb_gs8HE6WyYy0","title":"Aashiqui 2"}]',
      'nebula_history': saved([song('Secret')]),
    });
    final a = phone();
    expect(await account(a).signIn(), SignedIn.withMusic);
    expect(a.read(accountProvider).step, AccountStep.upToDate);
    expect(firebase.liked, ['Kesariya', 'Satranga']);
    expect(jsonEncode(firebase.library), isNot(contains('Secret')),
        reason: 'history stays on the phone');

    SharedPreferences.setMockInitialValues({});
    final b = phone();
    expect(await account(b).signIn(), SignedIn.withMusic);
    expect(liked(b), ['Kesariya', 'Satranga']);
    expect(b.read(playlistProvider).single.songs.single.title, 'Lahore');
    expect(b.read(savedSingersProvider).single.name, 'Arijit Singh');
    expect(b.read(savedAlbumsProvider).single.title, 'Aashiqui 2');
    // And it is really saved on the phone.
    expect((await prefs).getString('nebula_liked'), contains('Kesariya'));
  });

  test('nobody has anything yet', () async {
    expect(await account(phone()).signIn(), SignedIn.newHere);
  });

  test('what is kept of a person, and what is not', () async {
    final c = phone();
    await account(c).signIn();
    final who = c.read(accountProvider).person!;
    expect(who.name, 'Meera Shah');
    expect(who.photo, '', reason: 'only pictures from Google');
    final all = [
      for (final k in (await prefs).getKeys()) '${(await prefs).get(k)}'
    ].join();
    expect(all, isNot(contains('meera@example.com')));
    expect(jsonEncode(firebase.library), isNot(contains('Meera')));
    final log = AppLog.instance.lines.join('\n');
    expect(log, isNot(contains('refresh-')));
    expect(log, isNot(contains('token-')));
  });

  test('closed, offline and refused sign-ins change nothing', () async {
    SharedPreferences.setMockInitialValues({
      'nebula_liked': saved([song('Kesariya')])
    });
    final c = phone();
    await c.read(likedProvider.notifier).loaded;
    google.token = null;
    expect(await account(c).signIn(), SignedIn.closed);
    google.token = 'bad';
    expect(await account(c).signIn(), SignedIn.failed);
    google.token = 'good';
    firebase.offline = true;
    expect(await account(c).signIn(), SignedIn.offline);
    expect(c.read(accountProvider).step, AccountStep.signedOut);
    expect(liked(c), ['Kesariya']);
  });

  group('signed in', () {
    late ProviderContainer c;
    Future<void> begin() async {
      SharedPreferences.setMockInitialValues({
        'nebula_liked': saved([song('One'), song('Two')])
      });
      c = phone();
      await account(c).signIn();
      firebase.asked.clear();
    }

    /// The app starts again on the same phone.
    Future<void> restart() async {
      final kept = {
        for (final k in (await prefs).getKeys()) k: (await prefs).get(k)!
      };
      SharedPreferences.setMockInitialValues(kept);
      c = phone();
      await account(c).loaded;
      await account(c).sync();
      await pumpEventQueue();
    }

    test('nothing new: one small question', () async {
      await begin();
      await account(c).sync();
      expect(firebase.asked, ['GET /users/meera/library/rev.json']);
    });

    test('likes and removals go up', () async {
      await begin();
      await c.read(likedProvider.notifier).toggle(song('Three'));
      await c.read(likedProvider.notifier).toggle(song('One'));
      await account(c).sync();
      expect(firebase.liked, ['Three', 'Two']);
    });

    test('changes of another phone come, also removals', () async {
      await begin();
      firebase.put(copy(['New', 'Two']), 'r2');
      await account(c).sync();
      expect(liked(c), ['New', 'Two']);
      expect(firebase.library!['rev'], 'r2', reason: 'nothing to write');
    });

    test('changed without internet, on both: all of it counts', () async {
      await begin();
      firebase.offline = true;
      await c.read(likedProvider.notifier).toggle(song('Mine'));
      await account(c).sync();
      expect(c.read(accountProvider).step, AccountStep.waiting);
      firebase
        ..offline = false
        ..put(copy(['Theirs', 'Two']), 'r2');
      await restart();
      expect(liked(c).toSet(), {'Mine', 'Theirs', 'Two'});
      expect(firebase.liked, liked(c));
    });

    test('another phone writes in the same moment: nothing is lost', () async {
      await begin();
      await c.read(likedProvider.notifier).toggle(song('Mine'));
      firebase.before =
          () => firebase.put(copy(['Theirs', 'One', 'Two']), 'r2');
      await account(c).sync();
      expect(c.read(accountProvider).step, AccountStep.upToDate);
      expect(firebase.liked.toSet(), {'Mine', 'Theirs', 'One', 'Two'});
      expect(liked(c), firebase.liked);
    });

    test('a broken list on the phone does not empty the account', () async {
      await begin();
      await (await prefs).setString('nebula_liked', '[{"videoId":');
      await restart();
      expect(firebase.liked, ['One', 'Two']);
      expect(liked(c), ['One', 'Two']);
    });

    test('also when it broke without internet, days before', () async {
      await begin();
      await (await prefs).setString('nebula_liked', '[{"videoId":');
      firebase.offline = true;
      await restart();
      await c.read(likedProvider.notifier).toggle(song('Later'));
      await restart();
      expect(liked(c), ['Later']);
      firebase.offline = false;
      await restart();
      expect(firebase.liked, ['Later', 'One', 'Two']);
      expect(liked(c), ['Later', 'One', 'Two']);
    });

    test('a broken account does not empty the phone, or get lost', () async {
      await begin();
      firebase.library!
        ..['liked'] = '[{"videoId":'
        ..['rev'] = 'r2';
      await account(c).sync();
      expect(c.read(accountProvider).step, AccountStep.failed);
      expect(liked(c), ['One', 'Two']);
      expect(firebase.library!['rev'], 'r2');
    });

    test('a database that says no: it says so, and gives up', () async {
      await begin();
      firebase.noRules = true;
      await account(c).sync();
      expect(c.read(accountProvider).step, AccountStep.failed);
      expect(firebase.asked, hasLength(3));
      expect(liked(c), ['One', 'Two']);
    });

    test('internet comes back: it goes on by itself', () async {
      await begin();
      firebase.offline = true;
      await c.read(likedProvider.notifier).toggle(song('Mine'));
      await account(c).sync();
      firebase.offline = false;
      net.state = Connection.offline;
      net.state = Connection.online;
      await pumpEventQueue();
      expect(c.read(accountProvider).step, AccountStep.upToDate);
      expect(firebase.liked, contains('Mine'));
    });

    test('signed out: the music stays, here and there', () async {
      await begin();
      await c.read(likedProvider.notifier).toggle(song('Last'));
      await account(c).signOut();
      expect(firebase.liked, ['Last', 'One', 'Two'], reason: 'just changed');
      expect(liked(c), ['Last', 'One', 'Two']);
      expect((await prefs).getKeys().where((k) => k.startsWith('noor_account')),
          isEmpty);
      expect(google.left, 1);
      firebase.asked.clear();
      await c.read(likedProvider.notifier).toggle(song('After'));
      await account(c).sync();
      expect(firebase.asked, isEmpty);
    });

    test('signed out from outside', () async {
      await begin();
      firebase.revoked = true;
      await restart();
      expect(c.read(accountProvider).step, AccountStep.signedOut);
      expect(liked(c), ['One', 'Two']);
    });

    test('deleted: gone there, still here', () async {
      await begin();
      firebase.tooOld = true;
      expect(await account(c).delete(), isTrue);
      expect(google.asked, 2, reason: 'Google wants to see them again');
      expect(firebase.library, isNull);
      expect(liked(c), ['One', 'Two']);
      expect(c.read(accountProvider).person, isNull);
    });

    test('signing out while it is being deleted does not hang', () async {
      await begin();
      final deleting = account(c).delete();
      await c.read(likedProvider.notifier).toggle(song('Late'));
      await account(c).signOut().timeout(const Duration(seconds: 5));
      await deleting;
      expect(c.read(accountProvider).person, isNull);
      expect(firebase.library, isNull);
    });

    test('deleted on another phone: it does not come back by itself', () async {
      await begin();
      firebase.library = null;
      await account(c).sync();
      expect(c.read(accountProvider).person, isNull);
      expect(firebase.library, isNull);
      expect(liked(c), ['One', 'Two']);
    });

    test('deleting without internet says so and keeps the account', () async {
      await begin();
      firebase.offline = true;
      expect(await account(c).delete(), isFalse);
      expect(c.read(accountProvider).person, isNotNull);
      firebase.offline = false;
      await account(c).sync();
      expect(firebase.liked, ['One', 'Two']);
    });

    test('a kept person that cannot be read is signed out', () async {
      await begin();
      await (await prefs).setString('noor_account', '{"uid":5');
      await restart();
      expect(c.read(accountProvider).step, AccountStep.signedOut);
      expect(liked(c), ['One', 'Two']);
    });
  });

  testWidgets('ten likes are one upload, a little later', (t) async {
    final c = phone();
    await account(c).loaded;
    await account(c).signIn();
    firebase.asked.clear();
    for (var i = 0; i < 10; i++) {
      await c.read(likedProvider.notifier).toggle(song('Song $i'));
      await t.pump(const Duration(seconds: 1));
    }
    expect(firebase.asked, isEmpty);
    await t.pump(const Duration(seconds: 11));
    await t.pump();
    expect(firebase.asked.where((a) => a.startsWith('PUT')), hasLength(1));
    expect(firebase.liked, hasLength(10));
  });
}
