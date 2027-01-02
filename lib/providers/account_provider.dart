import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../platform.dart';
import '../services/account.dart';
import '../services/app_log.dart';
import '../services/library_merge.dart';
import '../services/rooms/firebase_room_store.dart' show RoomConfig;
import 'connection_provider.dart';
import 'library_provider.dart';
import 'singer_provider.dart';

/// Whether this build can sign anybody in. If not, nothing speaks of accounts.
final accountsProvider =
    Provider<bool>((ref) => isAndroid && RoomConfig.fromBuild.ready);

final accountServerProvider =
    Provider<AccountServer>((ref) => AccountServer(RoomConfig.fromBuild));
final googleDoorProvider = Provider<GoogleDoor>((ref) => RealGoogleDoor());

enum AccountStep {
  /// The phone is still being read.
  unknown,
  signedOut,
  signingIn,

  /// Phone and account are compared.
  syncing,
  upToDate,

  /// No internet: it goes on when there is.
  waiting,
  failed
}

class AccountState {
  const AccountState(this.step, [this.person]);
  final AccountStep step;
  final AccountPerson? person;
}

enum SignedIn { closed, offline, failed, newHere, withMusic }

final accountProvider =
    StateNotifierProvider<AccountNotifier, AccountState>((ref) {
  final n = AccountNotifier(ref);
  ref.listen(likedProvider, (_, __) => n.changed());
  ref.listen(playlistProvider, (_, __) => n.changed());
  ref.listen(savedSingersProvider, (_, __) => n.changed());
  ref.listen(savedAlbumsProvider, (_, __) => n.changed());
  ref.listen(connectionProvider, (_, now) {
    if (now == Connection.online) n.backOnline();
  });
  return n;
});

/// Who is signed in, and keeping their library the same on every phone.
///
/// The phone always has all of it and never waits for the account. What was
/// the same the last time is remembered ([LibraryMark]), so a song removed on
/// one phone goes on the others, and one added on both stays.
class AccountNotifier extends StateNotifier<AccountState> {
  AccountNotifier(this._ref) : super(const AccountState(AccountStep.unknown)) {
    loaded = _load();
    _life = AppLifecycleListener(onResume: _back, onPause: _away);
  }

  final Ref _ref;
  late final Future<void> loaded;
  late final AppLifecycleListener _life;

  static const _kPerson = 'noor_account',
      _kMark = 'noor_account_mark',
      _kRev = 'noor_account_rev';

  /// Changes are collected this long: liking ten songs is one upload.
  static const _collect = Duration(seconds: 10);

  /// Coming back to Noor looks for changes of other phones this seldom.
  static const _seldom = Duration(minutes: 15);

  Timer? _soon;
  Future<void>? _running;
  bool _again = false, _applying = false;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  AccountServer get _server => _ref.read(accountServerProvider);

  Future<void> _load() async {
    if (!_ref.read(accountsProvider)) {
      state = const AccountState(AccountStep.signedOut);
      return;
    }
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    final who = AccountPerson.fromJson(p.get(_kPerson));
    if (who == null) {
      state = const AccountState(AccountStep.signedOut);
      return;
    }
    _server.become(who);
    state = AccountState(AccountStep.syncing, who);
    unawaited(sync());
  }

  // ── In and out ────────────────────────────────────────────────────────────

  Future<SignedIn> signIn() async {
    if (state.person != null || state.step == AccountStep.signingIn) {
      return SignedIn.closed;
    }
    state = const AccountState(AccountStep.signingIn);
    SignedIn end(SignedIn how) {
      if (mounted) state = const AccountState(AccountStep.signedOut);
      return how;
    }

    final AccountPerson who;
    try {
      final token = await _ref.read(googleDoorProvider).idToken();
      if (token == null || !mounted) return end(SignedIn.closed);
      who = await _server.signIn(token);
    } on AccountError catch (e) {
      return end(e.problem == AccountProblem.offline
          ? SignedIn.offline
          : SignedIn.failed);
    } catch (e) {
      nlog('[A] sign-in failed: ${e.runtimeType}');
      return end(SignedIn.failed);
    }
    final p = await SharedPreferences.getInstance();
    // Nothing in common yet: whatever either side has is kept.
    await p.remove(_kMark);
    await p.remove(_kRev);
    await p.setString(_kPerson, who.toJson());
    if (!mounted) return SignedIn.closed;
    state = AccountState(AccountStep.syncing, who);
    await sync();
    if (!mounted || state.person == null) return SignedIn.closed;
    return _now().isEmpty ? SignedIn.newHere : SignedIn.withMusic;
  }

  /// The music stays on the phone, and in the account.
  Future<void> signOut() async {
    // What was changed just now still goes to the account.
    if (_soon?.isActive ?? false) await sync();
    await _forget();
  }

  Future<void> _forget() async {
    _soon?.cancel();
    if (mounted) state = const AccountState(AccountStep.signedOut);
    _server.become(null);
    final p = await SharedPreferences.getInstance();
    await p.remove(_kPerson);
    await p.remove(_kMark);
    await p.remove(_kRev);
    try {
      await _ref.read(googleDoorProvider).signOut();
    } catch (_) {/* the next sign-in just does not ask which account */}
  }

  /// Deletes what the account keeps, and the account. The phone keeps its
  /// music. False: nothing is certain, they can try again.
  Future<bool> delete() async {
    final who = state.person;
    if (who == null) return false;
    _soon?.cancel();
    // Nothing may be written again behind the deleting.
    await _running;
    if (!mounted || state.person == null) return false;
    final over = Completer<void>();
    _running = over.future;
    try {
      try {
        await _server.delete();
      } on AccountError catch (e) {
        if (e.problem != AccountProblem.tooLongAgo) rethrow;
        final token = await _ref.read(googleDoorProvider).idToken();
        if (token == null) return false;
        final again = await _server.signIn(token);
        if (again.uid != who.uid) {
          _server.become(who);
          return false;
        }
        await _server.delete();
      }
      await _forget();
      return true;
    } catch (e) {
      nlog('[A] deleting failed: $e');
      return false;
    } finally {
      _running = null;
      over.complete();
    }
  }

  // ── The library ───────────────────────────────────────────────────────────

  void changed() {
    if (_applying || state.person == null) return;
    _soon?.cancel();
    _soon = Timer(_collect, () => unawaited(sync()));
  }

  void backOnline() {
    if (state.step == AccountStep.waiting) unawaited(sync());
  }

  void _back() {
    if (state.person != null && DateTime.now().difference(_last) > _seldom) {
      unawaited(sync());
    }
  }

  void _away() {
    if (_soon?.isActive ?? false) unawaited(sync());
  }

  LibraryCopy _now() => LibraryCopy(
      liked: _ref.read(likedProvider),
      playlists: _ref.read(playlistProvider),
      singers: _ref.read(savedSingersProvider),
      albums: _ref.read(savedAlbumsProvider));

  /// Makes phone and account the same. Never throws; [state] says how it went.
  Future<void> sync() {
    _soon?.cancel();
    if (state.person == null) return Future.value();
    if (_running case final running?) {
      _again = true;
      return running;
    }
    return _running = _sync().whenComplete(() {
      _running = null;
      if (_again && mounted) {
        _again = false;
        changed();
      }
    });
  }

  Future<void> _sync() async {
    final who = state.person!;
    void say(AccountStep step) {
      if (mounted && state.person != null) state = AccountState(step, who);
    }

    say(AccountStep.syncing);
    try {
      await Future.wait([
        _ref.read(likedProvider.notifier).loaded,
        _ref.read(playlistProvider.notifier).loaded,
        _ref.read(savedSingersProvider.notifier).loaded,
        _ref.read(savedAlbumsProvider.notifier).loaded,
      ]);
      // A list that could not be read lost its songs by a fault. Without the
      // mark nothing is taken away, also when this is only sent days later.
      if (_ref.read(likedProvider.notifier).unreadable ||
          _ref.read(playlistProvider.notifier).unreadable ||
          _ref.read(savedSingersProvider.notifier).unreadable ||
          _ref.read(savedAlbumsProvider.notifier).unreadable) {
        await (await SharedPreferences.getInstance()).remove(_kMark);
      }
      // Another phone may write in the same moment: then once more.
      for (var i = 0;; i++) {
        try {
          await _compare(who);
          break;
        } on AccountError catch (e) {
          if (e.problem != AccountProblem.denied || i == 2) rethrow;
        }
      }
      _last = DateTime.now();
      say(AccountStep.upToDate);
    } on AccountError catch (e) {
      nlog('[A] sync: $e');
      if (e.problem == AccountProblem.signedOut) {
        if (mounted && state.person?.uid == who.uid) await _forget();
      } else {
        say(e.problem == AccountProblem.offline
            ? AccountStep.waiting
            : AccountStep.failed);
      }
    } catch (e) {
      nlog('[A] sync failed: ${e.runtimeType}');
      say(AccountStep.failed);
    }
  }

  Future<void> _compare(AccountPerson who) async {
    bool left() => !mounted || state.person?.uid != who.uid;
    final p = await SharedPreferences.getInstance();
    if (left()) return;
    final mark = LibraryMark.fromJson(p.getString(_kMark));
    final rev = p.getString(_kRev);

    Future<void> remember(String rev, LibraryCopy copy) async {
      if (left()) return;
      await p.setString(_kMark, LibraryMark.of(copy).toJson());
      await p.setString(_kRev, rev);
    }

    final version = await _server.version();
    if (left()) return;
    if (version == null) {
      if (mark != null) {
        // Deleted from another phone. It must not come back by itself.
        nlog('[A] the library of the account was deleted');
        return _forget();
      }
      final mine = _now();
      return remember(await _server.write(mine), mine);
    }

    if (version == rev && mark != null) {
      final mine = _now();
      final marked = LibraryMark.of(mine);
      if (marked == mark) return;
      // Only this phone changed something. If a list is suddenly empty the
      // account is read all the same.
      if (mark.trusted(mine, mine) == mark) {
        return remember(await _server.write(mine, was: version), mine);
      }
    }

    final kept = await _server.read();
    if (left()) return;
    if (kept == null) throw const AccountError(AccountProblem.denied, 'gone');
    final theirs = kept.copy;
    if (theirs == null) {
      // Not ours to overwrite: perhaps a newer Noor wrote it.
      throw const AccountError(AccountProblem.other, 'cannot be read');
    }
    final mine = _now();
    final both = mergeLibraries(mine, theirs, mark?.trusted(mine, theirs));
    // They change at once and are saved after that: a song liked while they
    // are saved is a change of its own.
    _applying = true;
    final saving = [
      _ref.read(likedProvider.notifier).replace(both.liked),
      _ref.read(playlistProvider.notifier).replace(both.playlists),
      _ref.read(savedSingersProvider.notifier).replace(both.singers),
      _ref.read(savedAlbumsProvider.notifier).replace(both.albums),
    ];
    _applying = false;
    await Future.wait(saving);
    if (left()) return;
    if (LibraryMark.of(both) == LibraryMark.of(theirs)) {
      return remember(kept.rev, both);
    }
    await remember(await _server.write(both, was: kept.rev), both);
  }

  @override
  void dispose() {
    _soon?.cancel();
    _life.dispose();
    super.dispose();
  }
}
