import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noor/providers/account_provider.dart';
import 'package:noor/services/account.dart';
import 'package:noor/services/library_merge.dart';
import 'package:noor/services/rooms/firebase_room_store.dart';

/// A Firebase and a Google that answer as the real ones do.
List<Override> accountOverrides(FakeFirebase firebase, FakeGoogle google) => [
      accountsProvider.overrideWithValue(true),
      accountServerProvider.overrideWithValue(AccountServer(
          const RoomConfig('https://noor-test.firebaseio.com/', 'key'),
          client: firebase.client)),
      googleDoorProvider.overrideWithValue(google),
    ];

class FakeFirebase {
  Map<String, dynamic>? library;
  bool offline = false, revoked = false, tooOld = false, noRules = false;
  String uid = 'meera';
  final asked = <String>[];

  /// Runs once before the next write: another phone is faster.
  void Function()? before;

  late final client = MockClient((r) async {
    if (offline) throw http.ClientException('no internet');
    final what = '${r.method} ${r.url.path}';
    asked.add(what);
    http.Response json(Object? v, [int code = 200]) =>
        http.Response.bytes(utf8.encode(jsonEncode(v)), code,
            headers: {'content-type': 'application/json'});
    http.Response wrong(String m) => json({
          'error': {'message': m}
        }, 400);
    if (r.url.path.endsWith(':signInWithIdp')) {
      final body = jsonDecode(r.body) as Map;
      if (!'${body['postBody']}'.contains('id_token=good')) {
        return wrong('INVALID_IDP_RESPONSE : no');
      }
      tooOld = false;
      return json({
        'localId': uid,
        'refreshToken': 'refresh-$uid',
        'idToken': 'token-$uid',
        'expiresIn': '3600',
        'displayName': 'Meera\u202E Shah',
        'photoUrl': 'https://evil.example/x.jpg',
        'email': 'meera@example.com',
      });
    }
    if (r.url.path == '/v1/token') {
      return revoked
          ? wrong('TOKEN_EXPIRED')
          : json({'id_token': 'token-$uid', 'expires_in': '3600'});
    }
    if (r.url.path.endsWith(':delete')) {
      return tooOld ? wrong('CREDENTIAL_TOO_OLD_LOGIN_AGAIN') : json({});
    }
    if (noRules || r.url.queryParameters['auth'] != 'token-$uid') {
      return json({'error': 'Permission denied'}, 401);
    }
    final under = r.url.path;
    if (r.method == 'DELETE') {
      expect(under, '/users/$uid.json');
      library = null;
      return json(null);
    }
    if (r.method == 'PUT') {
      final first = before;
      before = null;
      first?.call();
      final m = jsonDecode(r.body) as Map<String, dynamic>;
      if (library != null && library!['rev'] != m['was']) {
        return json({'error': 'Permission denied'}, 401);
      }
      library = m;
      return http.Response('', 204);
    }
    final all = library;
    return json(under.endsWith('/rev.json') ? (all ?? const {})['rev'] : all);
  });

  /// What another phone left there.
  void put(LibraryCopy c, String rev) =>
      library = {'v': 1, 'rev': rev, 'was': '', 'at': 1, ...c.toFields()};
  LibraryCopy get kept => LibraryCopy.fromFields(library!)!;
  List<String> get liked => [for (final s in kept.liked) s.title];
}

class FakeGoogle implements GoogleDoor {
  String? token = 'good';
  int asked = 0, left = 0;
  @override
  Future<String?> idToken() async {
    asked++;
    return token;
  }

  @override
  Future<void> signOut() async => left++;
}
