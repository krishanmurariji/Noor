import 'dart:async';
import 'dart:convert';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import 'app_log.dart';
import 'library_merge.dart';
import 'rooms/firebase_room_store.dart' show RoomConfig;
import 'rooms/room.dart' show cleanText;
import 'ytmusic_service.dart' show safeImage;

/// Google's own window to choose an account.
abstract interface class GoogleDoor {
  /// Proof of who they are, for Firebase. Null: they closed the window.
  Future<String?> idToken();
  Future<void> signOut();
}

class RealGoogleDoor implements GoogleDoor {
  /// The web client of the Firebase project. Public, as the room settings are.
  static const _client =
      '928553733032-fqdf0un4o819avju3q1ogijtmi47htjn.apps.googleusercontent.com';

  static Future<void>? _begun;

  Future<GoogleSignIn> _google() async {
    try {
      await (_begun ??=
          GoogleSignIn.instance.initialize(serverClientId: _client));
    } catch (_) {
      _begun = null;
      rethrow;
    }
    return GoogleSignIn.instance;
  }

  @override
  Future<String?> idToken() async {
    try {
      final who = await (await _google()).authenticate();
      return who.authentication.idToken ??
          (throw const AccountError(AccountProblem.other, 'no token'));
    } on GoogleSignInException catch (e) {
      // Google also says "canceled" when the app's fingerprint is missing in
      // Firebase, so the log keeps its words.
      nlog('[A] google: ${e.code.name} ${e.description ?? ''}');
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      throw AccountError(AccountProblem.other, e.code.name);
    }
  }

  @override
  Future<void> signOut() async => (await _google()).signOut();
}

enum AccountProblem {
  offline,

  /// The database says no: somebody else wrote first, or its rules are old.
  denied,

  /// Signed out from outside, or the account is gone: sign in again.
  signedOut,

  /// Google wants to see them again before an account is deleted.
  tooLongAgo,
  other
}

class AccountError implements Exception {
  const AccountError(this.problem, [this.what = '']);
  final AccountProblem problem;
  final String what;
  @override
  String toString() => 'account: ${problem.name} $what';
}

/// Who is signed in. The address is not kept: Noor has no use for it.
class AccountPerson {
  const AccountPerson(
      {required this.uid,
      required this.refresh,
      this.name = '',
      this.photo = ''});
  final String uid, refresh, name, photo;

  String get letter =>
      name.isEmpty ? '' : String.fromCharCode(name.runes.first).toUpperCase();

  String toJson() => jsonEncode(
      {'uid': uid, 'refresh': refresh, 'name': name, 'photo': photo});

  static AccountPerson? fromJson(Object? raw) {
    try {
      final m = jsonDecode(raw as String) as Map;
      final uid = m['uid'] as String, refresh = m['refresh'] as String;
      if (uid.isEmpty || refresh.isEmpty) return null;
      return AccountPerson(
          uid: uid,
          refresh: refresh,
          name: m['name'] is String ? m['name'] as String : '',
          photo: safeImage(m['photo'] is String ? m['photo'] as String : ''));
    } catch (_) {
      return null;
    }
  }
}

/// The library as it stands in the account, and which version of it.
typedef KeptLibrary = ({String rev, LibraryCopy? copy});

/// Firebase over REST, in the project of the rooms: signing in with Google,
/// and one library for each person at `users/<uid>/library`. The anonymous
/// sign-in of the rooms is another one and stays as it is.
class AccountServer {
  AccountServer(this.config, {http.Client? client})
      : _http = client ?? http.Client();
  final RoomConfig config;
  final http.Client _http;

  AccountPerson? _who;
  String? _token;
  DateTime _until = DateTime.fromMillisecondsSinceEpoch(0);

  static const _wait = Duration(seconds: 30);

  void become(AccountPerson? who) {
    if (who?.uid != _who?.uid) _token = null;
    _who = who;
  }

  Future<http.Response> _ask(Future<http.Response> Function() ask) async {
    try {
      return await ask().timeout(_wait);
    } catch (_) {
      throw const AccountError(AccountProblem.offline);
    }
  }

  static Map<dynamic, dynamic> _map(http.Response r) {
    try {
      return jsonDecode(r.body) as Map;
    } catch (_) {
      // The login page of a Wi-Fi answers everything.
      throw const AccountError(AccountProblem.offline, 'not the server');
    }
  }

  void _take(Object? token, Object? seconds) {
    _token = '$token';
    _until = DateTime.now()
        .add(Duration(seconds: (int.tryParse('$seconds') ?? 3600) - 300));
  }

  Future<http.Response> _identity(String what, Map<String, Object?> body) =>
      _ask(() => _http.post(
          Uri.parse('https://identitytoolkit.googleapis.com/v1/'
              'accounts:$what?key=${config.apiKey}'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body)));

  Future<AccountPerson> signIn(String googleToken) async {
    final r = await _identity('signInWithIdp', {
      'postBody': 'id_token=${Uri.encodeQueryComponent(googleToken)}'
          '&providerId=google.com',
      'requestUri': 'http://localhost',
      'returnSecureToken': true,
    });
    final m = _map(r);
    if (r.statusCode != 200) {
      nlog('[A] sign-in: ${r.statusCode} ${_code(m)}');
      throw AccountError(AccountProblem.other, _code(m));
    }
    final photo = m['photoUrl'];
    final who = AccountPerson.fromJson(jsonEncode({
      'uid': m['localId'],
      'refresh': m['refreshToken'],
      'name': cleanText('${m['displayName'] ?? ''}', 40),
      'photo': photo is String ? photo : '',
    }));
    if (who == null) throw const AccountError(AccountProblem.other, 'no id');
    become(who);
    _take(m['idToken'], m['expiresIn']);
    return who;
  }

  /// "INVALID_ID_TOKEN : more words" without the words.
  static String _code(Map<dynamic, dynamic> m) {
    final e = m['error'];
    final text = e is Map ? '${e['message'] ?? ''}' : '$e';
    return text.split(RegExp(r'[^A-Z_]')).first;
  }

  Future<String> _fresh() async {
    final who = _who;
    if (who == null) throw const AccountError(AccountProblem.signedOut);
    if (_token != null && DateTime.now().isBefore(_until)) return _token!;
    final r = await _ask(() => _http.post(
        Uri.parse('https://securetoken.googleapis.com/v1/token'
            '?key=${config.apiKey}'),
        body: {'grant_type': 'refresh_token', 'refresh_token': who.refresh}));
    final m = _map(r);
    if (r.statusCode == 200) {
      _take(m['id_token'], m['expires_in']);
      return _token!;
    }
    final code = _code(m);
    nlog('[A] still signed in? ${r.statusCode} $code');
    throw AccountError(
        const {
          'TOKEN_EXPIRED',
          'USER_DISABLED',
          'USER_NOT_FOUND',
          'INVALID_REFRESH_TOKEN'
        }.contains(code)
            ? AccountProblem.signedOut
            : AccountProblem.other,
        code);
  }

  Future<Object?> _data(String method,
      [String under = '', Object? body]) async {
    final token = await _fresh();
    final base = config.dbUrl.replaceFirst(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/users/${_who?.uid}$under.json?auth=$token'
        '${method == 'PUT' ? '&print=silent' : ''}');
    final r = await _ask(() async {
      final req = http.Request(method, uri);
      if (body != null) {
        req.headers['Content-Type'] = 'application/json';
        req.body = jsonEncode(body);
      }
      return http.Response.fromStream(await _http.send(req));
    });
    if (r.statusCode == 401 || r.statusCode == 403) {
      throw AccountError(AccountProblem.denied, method);
    }
    if (r.statusCode >= 300) {
      throw AccountError(AccountProblem.other, '${r.statusCode}');
    }
    if (method != 'GET') return null;
    try {
      return jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      throw const AccountError(AccountProblem.offline, 'not the server');
    }
  }

  /// Which version there is, without loading it. Null: none.
  Future<String?> version() async {
    final v = await _data('GET', '/library/rev');
    return v is String ? v : null;
  }

  Future<KeptLibrary?> read() async {
    final m = await _data('GET', '/library');
    if (m is! Map || m['rev'] is! String) return null;
    return (rev: m['rev'] as String, copy: LibraryCopy.fromFields(m));
  }

  /// Writes [copy] over the version [was], and says how the new one is called.
  /// Denied when another phone wrote meanwhile: the rules compare [was].
  Future<String> write(LibraryCopy copy, {String? was}) async {
    final rev = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    await _data('PUT', '/library', {
      'v': 1,
      'rev': rev,
      'was': was ?? '',
      'at': {'.sv': 'timestamp'},
      ...copy.withoutPhoneSongs.toFields(),
    });
    return rev;
  }

  /// First what is kept, then the account itself.
  Future<void> delete() async {
    await _data('DELETE');
    final r = await _identity('delete', {'idToken': await _fresh()});
    if (r.statusCode == 200) return;
    final code = _code(_map(r));
    if (code == 'USER_NOT_FOUND') return;
    throw AccountError(
        code == 'CREDENTIAL_TOO_OLD_LOGIN_AGAIN'
            ? AccountProblem.tooLongAgo
            : AccountProblem.other,
        code);
  }
}
