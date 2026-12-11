import 'package:flutter/foundation.dart';

import '../../models/song.dart';
import 'room.dart';

// Keeping a room's phones in step: the store's clock, the star's side
// (when to send where the song is) and a listener's side (how to follow).
// Plain Dart with the time passed in, so the same code runs in the app and
// in the sync simulator (test/room_sync_sim_test.dart).

/// This phone's idea of the store's clock, from timed writes: the store
/// stamps a write, and halfway through the round trip is when it did.
/// The reading with the shortest round trip is the most exact one (its
/// error is at most half that round trip).
class ClockSync {
  int offset = 0;

  /// Round trip of the reading in use (ms); null before the first one.
  int? rtt;
  int _readAt = 0;

  bool get ready => rtt != null;

  /// A reading: the local clock [before] and [after] the write, and the
  /// store's stamp [serverAt].
  void add(int before, int serverAt, int after) {
    final trip = after - before;
    if (trip < 0) return;
    // Only a quicker reading replaces the one in use (a quicker round trip
    // is a more exact one). Phone clocks drift slowly, so after 5 minutes
    // a reading not much slower than the best also counts.
    final stale = after - _readAt > 5 * 60 * 1000;
    if (rtt == null || trip < rtt! || (stale && trip <= rtt! * 3 ~/ 2 + 10)) {
      offset = serverAt - (before + after) ~/ 2;
      rtt = trip;
      _readAt = after;
    }
  }

  int serverNow(int local) => local + offset;
}

/// The star's side: when to send the room where the song is.
class RoomPublisher {
  ({String id, bool playing, int pos, int at})? _last;

  /// True when what plays should go up now: a new song, play/pause, the
  /// song more than 60 ms from where the last message says it is (a seek,
  /// the moment of silence after one, or a stall while buffering), or 5 s
  /// since the last time (a small message; it keeps everyone's reference
  /// fresh).
  bool due(String id, bool playing, Duration position, int nowMs) {
    final last = _last;
    if (last == null ||
        last.id != id ||
        last.playing != playing ||
        nowMs - last.at >= 5000) {
      return true;
    }
    final expected = last.pos + (playing ? nowMs - last.at : 0);
    return (position.inMilliseconds - expected).abs() > 60;
  }

  void sent(String id, bool playing, Duration position, int nowMs) => _last =
      (id: id, playing: playing, pos: position.inMilliseconds, at: nowMs);

  /// Sending failed: try again on the next tick.
  void failed() => _last = null;
}

/// What a listener's follower controls: the phone's player.
abstract class FollowPlayer {
  String? get songId;

  /// Where the song is now, by the player.
  Duration get position;
  bool get playing;

  /// Loading a song (nothing to measure yet).
  bool get loading;

  /// Starts [song] (it begins playing when ready).
  void load(Song song);
  void seek(Duration to);
  void play();
  void pause();
  void setSpeed(double speed);
}

enum FollowKind { none, load, seek, play, pause, speed }

class FollowStep {
  const FollowStep(this.kind,
      {this.song, this.at, this.speed = 1.0, this.driftMs});
  final FollowKind kind;
  final Song? song;
  final Duration? at;

  /// For [FollowKind.speed]: the playback speed to use (1.0 = normal).
  final double speed;

  /// This phone minus the star, in ms (+: ahead), when both are on the
  /// same song.
  final int? driftMs;
  static const none = FollowStep(FollowKind.none);
}

/// Further apart than this, a listener jumps (seeks) to the star's place.
const kRoomSeekMs = 700;

/// Closer than [kRoomSeekMs] but more than this, it plays a little faster
/// or slower until it's back with the star (no audible jump).
const kRoomNudgeMs = 20;

/// Back within this, normal speed again.
const kRoomInSyncMs = 8;

/// The most a listener speeds up or slows down (6 %, with the pitch kept).
const kRoomMaxNudge = 0.06;

/// How long after a seek before measuring again (the player is still
/// getting the audio going).
const kRoomSettleMs = 1500;

/// Further off than this for [kRoomStuckForMs] in a row (a lost message,
/// a stall): one jump into place, like "Sync now", instead of creeping
/// there by speed for many seconds.
const kRoomStuckMs = 250;
const kRoomStuckForMs = 3000;

/// On a player whose speed can't be changed (iOS's, in practice: the speed
/// is accepted but the song plays on at 1×), small gaps are closed with a
/// precise jump instead: one when it's this far off for
/// [kRoomNoNudgeForMs], and at most one every [kRoomNoNudgeEveryMs].
const kRoomNoNudgeMs = 45;
const kRoomNoNudgeForMs = 2000;
const kRoomNoNudgeEveryMs = 6000;

/// What a listener's player should do to match the star's [play].
///
/// [last] is the star's song and play/pause as last applied here: a
/// listener may pause on their own, and that holds until the star changes
/// something (plays or picks another song). A listener can't play while
/// the star is paused. [leadMs] is how far ahead to aim a seek (a seek
/// lands late by about that much).
FollowStep followStep({
  required RoomPlay play,
  required int serverNow,
  required Song? mine,
  required Duration myPosition,
  required bool myPlaying,
  required bool myLoading,
  required ({String id, bool playing})? last,
  double mySpeed = 1.0,
  int leadMs = 0,
  bool force = false,
  bool canNudge = true,
}) {
  final song = play.song;
  final changed = last == null ||
      last.id != (song?.videoId ?? '') ||
      last.playing != play.playing;
  if (song == null || play.fromPhone || !song.isPlayable) {
    return myPlaying && !myLoading
        ? const FollowStep(FollowKind.pause)
        : FollowStep.none;
  }
  final target = play.positionAt(serverNow);
  final aim = target + Duration(milliseconds: leadMs);
  if (mine?.videoId != song.videoId) {
    // A new song (or one this phone dropped): only when the star changed
    // it, or this phone isn't loading something already.
    if (myLoading && !changed) return FollowStep.none;
    return FollowStep(FollowKind.load, song: song, at: target);
  }
  final drift = (myPosition - target).inMilliseconds;
  if (myLoading) return FollowStep(FollowKind.none, driftMs: drift);
  if (force) {
    // "Sync now": straight to the star's place, playing if the star is.
    if (!play.playing) {
      return myPlaying
          ? FollowStep(FollowKind.pause, driftMs: drift)
          : FollowStep(FollowKind.seek, at: target, driftMs: drift);
    }
    return FollowStep(myPlaying ? FollowKind.seek : FollowKind.play,
        at: aim, driftMs: drift);
  }
  if (!play.playing) {
    if (myPlaying) return FollowStep(FollowKind.pause, driftMs: drift);
    // Paused together: be at the same place for when it plays again.
    return drift.abs() > kRoomSeekMs
        ? FollowStep(FollowKind.seek, at: target, driftMs: drift)
        : FollowStep(FollowKind.none, driftMs: drift);
  }
  if (!myPlaying) {
    if (!changed) return FollowStep(FollowKind.none, driftMs: drift);
    return FollowStep(FollowKind.play,
        at: drift.abs() > kRoomNudgeMs ? aim : null, driftMs: drift);
  }
  if (drift.abs() > kRoomSeekMs) {
    return FollowStep(FollowKind.seek, at: aim, driftMs: drift);
  }
  // A player that ignores its speed: keep it at 1× (the follower jumps
  // instead, see [RoomFollower.speedWorks]).
  if (!canNudge) {
    return mySpeed != 1.0
        ? FollowStep(FollowKind.speed, speed: 1.0, driftMs: drift)
        : FollowStep(FollowKind.none, driftMs: drift);
  }
  // Small gaps close smoothly: ahead → a little slower, behind → faster,
  // in proportion (a 300 ms gap closes in about 5 s, at most 6 % off).
  double want;
  if (drift.abs() <= kRoomInSyncMs) {
    want = 1.0;
  } else if (drift.abs() > kRoomNudgeMs || mySpeed != 1.0) {
    want = 1.0 - (drift / 2000).clamp(-kRoomMaxNudge, kRoomMaxNudge);
  } else {
    want = mySpeed;
  }
  want = double.parse(want.toStringAsFixed(3));
  if ((want - mySpeed).abs() >= 0.002) {
    return FollowStep(FollowKind.speed, speed: want, driftMs: drift);
  }
  return FollowStep(FollowKind.none, driftMs: drift);
}

/// A listener's side: run [tick] twice a second with the star's latest
/// [RoomPlay]; it drives the [player] to match.
class RoomFollower {
  RoomFollower(this.player, {this.log, bool? speedWorks})
      : speedWorks = speedWorks ?? defaultTargetPlatform != TargetPlatform.iOS;

  final FollowPlayer player;
  final void Function(String line)? log;

  /// How far ahead to aim a seek so the song lands in place once the
  /// player has actually moved there (learned on this phone).
  int leadMs = 300;
  double speed = 1.0;

  /// Seeks so far (the simulator checks they stay rare).
  int seeks = 0;

  /// Whether this phone's player really changes speed. iOS's doesn't (in a
  /// room on an iPhone the gap stayed put at 1.05× for 12 s, and each
  /// change set the song back ~200 ms), so there small gaps are closed by
  /// precise jumps from the start. Elsewhere it's found out by watching: if
  /// nudges twice leave the gap where it was, jumps from then on.
  bool speedWorks;
  int? _nudgeFrom;
  int _nudgeDrift0 = 0;
  double _nudgeExpect = 0;
  int? _lastTickMs;
  int? _smallOffSince;
  int _speedStrikes = 0;
  int _lastCorrection = -1 << 40;

  ({String id, bool playing})? _last;
  int? _settleUntil;
  int _lastLog = -1 << 40;

  /// The last measured gap to the star (ms, +: ahead).
  int? driftMs;

  bool _force = false;
  int? _syncSeen;

  /// The next seek is the one-off settling seek (no second one after it).
  bool _settleSeek = false;

  /// "Sync now": on the next tick, jump straight to the star's place.
  void resync() => _force = true;

  void reset() {
    _force = false;
    _syncSeen = null;
    _last = null;
    _settleUntil = null;
    _offSince = null;
    _setSpeed(1.0);
  }

  void _setSpeed(double x) {
    if ((x - speed).abs() < 0.001) return;
    speed = x;
    player.setSpeed(x);
  }

  void _seek(Duration to, int nowMs) {
    _setSpeed(1.0);
    seeks++;
    _settleUntil = nowMs + kRoomSettleMs;
    player.seek(to);
  }

  int? _offSince;

  /// While nudging, adds up how far the speed should have moved the song;
  /// after 4 s, if it moved less than a third of that, the speed is being
  /// ignored.
  void _watchSpeed(int? off, int nowMs, bool settling) {
    final last = _lastTickMs;
    _lastTickMs = nowMs;
    if (!speedWorks ||
        speed == 1.0 ||
        off == null ||
        settling ||
        player.loading ||
        !player.playing) {
      _nudgeFrom = null;
      return;
    }
    if (_nudgeFrom == null || last == null) {
      _nudgeFrom = nowMs;
      _nudgeDrift0 = off;
      _nudgeExpect = 0;
      return;
    }
    _nudgeExpect += (speed - 1.0) * (nowMs - last);
    if (nowMs - _nudgeFrom! < 4000 || _nudgeExpect.abs() < 80) return;
    final moved = (off - _nudgeDrift0) * _nudgeExpect.sign;
    // Two windows in a row, so one unlucky stretch of a slow network can't
    // turn smooth nudging off for good.
    _speedStrikes = moved < _nudgeExpect.abs() / 3 ? _speedStrikes + 1 : 0;
    if (_speedStrikes >= 2) {
      speedWorks = false;
      log?.call('[R] sync: this player ignores its speed (moved ${moved}ms of '
          '${_nudgeExpect.round().abs()}ms); jumping into place instead');
      _setSpeed(1.0);
      _force = true;
      _lastCorrection = nowMs;
    }
    _nudgeFrom = null;
  }

  void tick(RoomPlay? play,
      {required int serverNow, required int nowMs, int? clockRtt}) {
    if (play == null) return;
    // The star asked everyone to sync.
    if (_syncSeen != null && play.sync != _syncSeen) _force = true;
    _syncSeen = play.sync;
    final settling = _settleUntil != null && nowMs < _settleUntil!;
    final step = followStep(
      play: play,
      serverNow: serverNow,
      mine: player.songId == null
          ? null
          : Song(
              videoId: player.songId!, title: '', artist: '', thumbnailUrl: ''),
      myPosition: player.position,
      myPlaying: player.playing,
      myLoading: player.loading || settling,
      mySpeed: speed,
      leadMs: leadMs,
      last: _last,
      force: _force && !player.loading,
      canNudge: speedWorks,
    );
    if (_force && !player.loading && player.songId == play.song?.videoId) {
      _force = false;
      log?.call('[R] sync now: ${step.driftMs ?? '?'}ms from the star');
    }
    driftMs = step.driftMs;
    final off = step.driftMs;
    if (off != null &&
        off.abs() > kRoomStuckMs &&
        !player.loading &&
        !settling) {
      _offSince ??= nowMs;
      if (nowMs - _offSince! >= kRoomStuckForMs && !_force) {
        _force = true;
        _offSince = null;
        log?.call('[R] sync: still ${off}ms off, jumping into place');
      }
    } else {
      _offSince = null;
    }
    _watchSpeed(off, nowMs, settling);
    // Without speed: a small gap that stays is closed with one jump.
    if (!speedWorks &&
        off != null &&
        off.abs() > kRoomNoNudgeMs &&
        play.playing &&
        player.playing &&
        !player.loading &&
        !settling) {
      _smallOffSince ??= nowMs;
      if (nowMs - _smallOffSince! >= kRoomNoNudgeForMs &&
          nowMs - _lastCorrection >= kRoomNoNudgeEveryMs &&
          !_force) {
        _force = true;
        _smallOffSince = null;
        _lastCorrection = nowMs;
        log?.call('[R] sync: ${off}ms off, one jump into place');
      }
    } else {
      _smallOffSince = null;
    }
    // Just settled after a seek: how far off it landed teaches the lead.
    if (_settleUntil != null && !settling && !player.loading) {
      _settleUntil = null;
      final d = step.driftMs;
      if (d != null && d.abs() < 3000) {
        // Half the error each time, at most 200 ms: one unlucky seek
        // (the star stalled meanwhile) can't throw it far off.
        leadMs = (leadMs - (d * 0.5).round().clamp(-200, 200)).clamp(0, 1500);
        log?.call('[R] sync: landed ${d > 0 ? '+' : ''}${d}ms off, '
            'seek lead now ${leadMs}ms');
        // A seek right after a song loads (or a jump) lands roughly; once
        // the song plays steadily, one more lands where it should, the way
        // "Sync now" does, instead of creeping there slowly.
        if (d.abs() > 25 && !_settleSeek) {
          _force = true;
          _settleSeek = true;
        } else {
          _settleSeek = false;
        }
      }
    }
    if (step.driftMs != null && nowMs - _lastLog > 6000) {
      _lastLog = nowMs;
      log?.call('[R] sync: ${step.driftMs! > 0 ? '+' : ''}${step.driftMs}ms '
          'from the star, speed ${speed.toStringAsFixed(3)}'
          '${clockRtt == null ? '' : ', clock ±${clockRtt ~/ 2}ms'}');
    }
    if (step.kind != FollowKind.none && step.kind != FollowKind.speed) {
      log?.call('[R] follow: ${step.kind.name}'
          '${step.at == null ? '' : ' @${step.at!.inMilliseconds}ms'}');
    }
    _last = (id: play.song?.videoId ?? '', playing: play.playing);
    switch (step.kind) {
      case FollowKind.none:
        break;
      case FollowKind.speed:
        _setSpeed(step.speed);
        break;
      case FollowKind.load:
        // Once it's loaded, the next ticks seek it into place (and pause
        // it if the star is paused).
        _setSpeed(1.0);
        _settleUntil = null;
        player.load(step.song!);
        break;
      case FollowKind.seek:
        _seek(step.at!, nowMs);
        break;
      case FollowKind.play:
        if (step.at != null) _seek(step.at!, nowMs);
        player.play();
        break;
      case FollowKind.pause:
        _setSpeed(1.0);
        player.pause();
        break;
    }
  }
}
