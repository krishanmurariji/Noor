import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import '../services/daily_message.dart' show shortTitle;
import 'last_played_provider.dart';
import 'library_provider.dart';
import 'now_playing_provider.dart';
import 'player_provider.dart';
import 'queue_rules.dart';
import 'room_provider.dart';

/// What happened, in the words of the message, and how to take it back.
typedef Done = ({String said, Future<void> Function()? undo});

/// What can be done with a song in a list, the same in every list.
final songActionsProvider = Provider((ref) => SongActions(ref));

/// The song waits in the queue because it was put there.
final isQueuedProvider = Provider.autoDispose.family<bool, String>((ref, id) =>
    ref.watch(userQueueProvider.select((q) => q?.added.contains(id) ?? false)));

class SongActions {
  const SongActions(this._ref);
  final Ref _ref;

  PlayerNotifier get _player => _ref.read(playerProvider.notifier);
  Song? get _now => _ref.read(nowPlayingProvider).song;

  /// Someone else leads the room: only they change what plays.
  bool get guest => _ref.read(roomProvider).isListener;
  String get leader => _ref.read(roomProvider).room?.starName ?? '';

  /// A song tapped in a list. In someone else's room it becomes a wish.
  void play(Song song) =>
      _player.playSong(song, queue: _ref.read(playQueueProvider)(song));

  /// Play and Shuffle on a list, and a song tapped in an album or at a
  /// singer's: from now on this list plays, whatever other lists have it.
  void playList(PlayingList list, {bool shuffle = false, Song? start}) {
    final songs = list.songs;
    if (songs.isEmpty) return;
    HapticFeedback.lightImpact();
    final first = start ??
        (shuffle ? songs[Random().nextInt(songs.length)] : songs.first);
    if (guest) {
      _player.playSong(first); // asks the one who leads
      return;
    }
    if (start == null) {
      final modes = _ref.read(playModeProvider.notifier);
      final mode = _ref.read(playModeProvider);
      if (shuffle && mode != NoorPlayMode.shuffle) {
        modes.set(NoorPlayMode.shuffle);
      } else if (!shuffle && mode == NoorPlayMode.shuffle) {
        modes.set(NoorPlayMode.inOrder);
      }
    }
    _ref.read(userQueueProvider.notifier).state = null;
    _ref.read(playingListProvider.notifier).state =
        list.id == PlayingList.playlist ? null : list;
    _player.playSong(first, queue: songs);
  }

  /// [song] played out of [list], one of the listener's own: the queue goes on
  /// with that list, also when the song is in a playlist too. Songs that were
  /// put into the queue stay while the same list goes on.
  void playFrom(PlayingList list, Song song) {
    if (guest) return play(song);
    final queue = _ref.read(userQueueProvider);
    final now = _now;
    String of(Song s, PlayingList? from) {
      final source = contextSourceFor(s,
          playlists: _ref.read(playlistProvider),
          liked: _ref.read(likedSongsProvider),
          onDevice: _ref.read(myMusicProvider),
          album: from);
      return switch (source.kind) {
        'list' || 'playlist' => source.playlistId!,
        'liked' => PlayingList.liked,
        'music' => PlayingList.local,
        _ => PlayingList.history,
      };
    }

    final playing = list.id == PlayingList.playlist ? null : list;
    final same = now != null &&
        of(now, _ref.read(playingListProvider)) == of(song, playing);
    if (queue != null && !(same && queue.has(song))) {
      _ref.read(userQueueProvider.notifier).state = null;
    }
    _ref.read(playingListProvider.notifier).state = playing;
    play(song);
  }

  // ── Queue ─────────────────────────────────────────────────────────────────

  /// The queue is [q] from now on. The player hears of it at once: queued
  /// songs first, or shuffle would put them just anywhere.
  void _use(UserQueue? q) {
    _ref.read(userQueueProvider.notifier).state = q;
    final song = _now;
    if (song == null || !_ref.read(nowPlayingProvider).live) return;
    _player.setQueued(q?.added ?? const {});
    _player.setQueueOrder(_ref.read(playQueueProvider)(song));
  }

  /// Puts the song behind the one that plays, and behind those that were put
  /// there before it. Again: takes it out. Null: it says something itself.
  Done? toggleQueue(Song song) {
    final name = shortTitle(song);
    final q = _ref.read(userQueueProvider);
    if (q != null && q.added.contains(song.videoId)) {
      _use(q.without(song.videoId));
      return (said: '$name taken out of the queue', undo: null);
    }
    if (guest) {
      _player.playSong(song); // asks the one who leads
      return null;
    }
    final now = _now;
    if (now == null) {
      play(song);
      return null;
    }
    if (now.videoId == song.videoId) {
      return (said: '$name is playing now', undo: null);
    }
    _use(UserQueue.add(q, song,
        current: now, base: _ref.read(playQueueProvider)(now)));
    final next = _ref.read(upcomingProvider).firstOrNull;
    return (
      said: next?.videoId == song.videoId
          ? '$name plays next'
          : '$name added to the queue',
      undo: null
    );
  }

  bool get _shuffled =>
      _ref.read(playModeProvider) == NoorPlayMode.shuffle &&
      _ref.read(nowPlayingProvider).live;

  /// [after] is what comes after the song now, in this order.
  void _order(Song now, List<Song> after) => _player.setUpcoming(after);

  /// The list the queue comes from, in its new order: [after] follows the
  /// song that plays, and all but the moved song stay on their side of it.
  List<Song> _listOf(Song now, List<Song> after, int from, int to) {
    final list = _ref.read(playQueueProvider)(now);
    final at = list.indexWhere((s) => s.videoId == now.videoId);
    final was = (after.length - (at < 0 ? 0 : at)).clamp(0, after.length);
    final behind =
        from < was ? (to < was ? was : was - 1) : (to < was ? was + 1 : was);
    return [...after.skip(behind), now, ...after.take(behind)];
  }

  /// The song at [from] of what comes next goes to [to] (its place once it
  /// has been taken out). As ever this rearranges the list the queue comes
  /// from; a shuffled queue, or one with songs put into it, changes alone.
  Future<void> move(int from, int to) async {
    final now = _now;
    final after = [..._ref.read(upcomingProvider)];
    if (now == null || guest || from == to) return;
    if (from < 0 || from >= after.length || to < 0 || to >= after.length) {
      return;
    }
    final song = after.removeAt(from);
    after.insert(to, song);
    if (_shuffled) return _order(now, after);
    final list = _listOf(now, after, from, to);
    final id = song.videoId;
    final at = list.indexWhere((s) => s.videoId == id);
    final source = contextSourceFor(now,
        playlists: _ref.read(playlistProvider),
        liked: _ref.read(likedSongsProvider),
        onDevice: _ref.read(myMusicProvider),
        album: _ref.read(playingListProvider),
        queued: _ref.read(userQueueProvider));
    switch (source.kind) {
      case 'queue':
        final q = _ref.read(userQueueProvider)!;
        _ref.read(userQueueProvider.notifier).state =
            UserQueue(list: list, added: q.added);
      case 'music':
        break; // the phone's own order stays; only what plays next moves
      case 'list':
        final album = _ref.read(playingListProvider)!;
        _ref.read(playingListProvider.notifier).state =
            PlayingList(id: album.id, title: album.title, songs: list);
        if (album.id == PlayingList.liked) {
          await _ref.read(likedProvider.notifier).move(id, at);
        }
      case 'playlist':
        await _ref
            .read(playlistProvider.notifier)
            .moveSong(source.playlistId!, id, at);
      case 'liked':
        await _ref.read(likedProvider.notifier).move(id, at);
      default:
        // The queue began when its first song did, History goes on with every
        // song: the place is behind the song that stands in front of it now.
        final history = _ref.read(historyProvider);
        final rest = history.where((s) => s.videoId != id).toList();
        final before = at == 0 ? null : list[at - 1].videoId;
        final place = rest.indexWhere((s) => s.videoId == before) + 1;
        await _ref.read(historyProvider.notifier).move(id, place);
    }
    _player.setQueueOrder(list);
  }

  /// "Play next" and "Play last" in the queue: only the queue changes, never
  /// a playlist, Liked songs or History.
  Done playNext(int from) => _shift(from, 0, 'plays next');
  Done playLast(int from) =>
      _shift(from, _ref.read(upcomingProvider).length - 1, 'plays last');

  Done _shift(int from, int to, String what) {
    final after = [..._ref.read(upcomingProvider)];
    final song = after.removeAt(from);
    after.insert(to, song);
    _onlyQueue(after);
    return (said: '${shortTitle(song)} $what', undo: null);
  }

  /// Takes a song out of the queue, and only there.
  Done leaveQueue(int from) {
    final now = _now!;
    final was = _ref.read(userQueueProvider);
    final before = [..._ref.read(upcomingProvider)];
    final after = [...before];
    final song = after.removeAt(from);
    _onlyQueue(after, gone: song);
    return (
      said: '${shortTitle(song)} left the queue',
      undo: () async {
        if (_now?.videoId != now.videoId) {
          // Another song plays by now: the song comes back behind it.
          final q = _ref.read(userQueueProvider);
          if (q != null && !q.has(song)) {
            _use(UserQueue(list: [...q.list, song], added: q.added));
          }
          return;
        }
        _use(was);
        _order(now, before);
      }
    );
  }

  void _onlyQueue(List<Song> after, {Song? gone}) {
    final now = _now!;
    final added = {...?_ref.read(userQueueProvider)?.added}
      ..remove(gone?.videoId);
    if (_shuffled) {
      // The list behind the shuffle keeps its order; only [gone] leaves it.
      if (gone != null) {
        final list = _ref.read(playQueueProvider)(now);
        _use(UserQueue(
            list: list.where((s) => s.videoId != gone.videoId).toList(),
            added: added));
      }
    } else {
      _use(UserQueue(list: [now, ...after], added: added));
    }
    _order(now, after);
  }

  // ── Library ───────────────────────────────────────────────────────────────

  Done toggleLike(Song song) {
    final liked = _ref.read(isSongLikedProvider(song));
    final likes = _ref.read(likedProvider.notifier);
    final (at, was) = _ref
            .read(likedProvider)
            .indexed
            .where((e) => e.$2.isSameSongAs(song))
            .firstOrNull ??
        (0, song);
    likes.toggle(song);
    final name = shortTitle(song);
    return (
      said: liked ? '$name is not liked any more' : '$name liked',
      // Back to its place in the list.
      undo: liked ? () => likes.restore(was, at) : null
    );
  }

  /// Puts the song into the playlist, or takes it out when it is there. It
  /// lives in one playlist, so it leaves the one it was in.
  Future<Done> toggleInPlaylist(Playlist playlist, Song song) async {
    final lists = _ref.read(playlistProvider.notifier);
    if (!lists.isLoaded) await lists.loaded;
    final was = _places(song);
    final there = lists.hasSong(playlist.id, song);
    if (there) {
      for (final (s, _) in was) {
        await lists.removeSong(playlist.id, s.videoId);
      }
    } else {
      await lists.addSong(playlist.id, song);
    }
    return (
      said: there
          ? 'Taken out of ${playlist.name}'
          : was.isNotEmpty
              ? 'Moved to ${playlist.name}'
              : 'Added to ${playlist.name}',
      undo: () async {
        if (!there) await lists.removeSong(playlist.id, song.videoId);
        for (final (s, where) in was) {
          await lists.restoreSong(s, where);
        }
      }
    );
  }

  /// Every upload of [song] in a playlist, with where it is.
  List<(Song, Map<String, int>)> _places(Song song) => [
        for (final p in _ref.read(playlistProvider))
          for (final (i, s) in p.songs.indexed)
            if (s.isSameSongAs(song)) (s, {p.id: i})
      ];

  /// Deletes the song from everywhere at once: History, Liked songs, its
  /// playlist and the queue, whichever upload of it is there. The song that
  /// plays stops. Undo puts back exactly what was taken.
  Future<Done> deleteEverywhere(Song song) async {
    bool same(Song s) => s.isSameSongAs(song);
    List<(int, Song)> found(List<Song> l) => [
          for (final (i, s) in l.indexed)
            if (same(s)) (i, s)
        ];
    // Just after the start some of it may still be on its way in.
    await _ref.read(libraryReadyProvider.future);
    final inHistory = found(_ref.read(historyProvider));
    final inLiked = found(_ref.read(likedSongsProvider));
    final inLists = _places(song);
    final histories = _ref.read(historyProvider.notifier);
    final likes = _ref.read(likedProvider.notifier);
    final playlists = _ref.read(playlistProvider.notifier);
    final last = _ref.read(lastPlayedProvider.notifier);
    var q = _ref.read(userQueueProvider);
    if (q != null) {
      for (final s in [...q.list]) {
        if (same(s)) q = q!.without(s.videoId);
      }
      _ref.read(userQueueProvider.notifier).state = q!.list.isEmpty ? null : q;
    }
    final playingList = _ref.read(playingListProvider);
    if (playingList != null &&
        playingList.follows &&
        playingList.songs.any(same)) {
      _ref.read(playingListProvider.notifier).state = playingList.without(same);
    }
    // The song that plays, or waits in the song card after a restart.
    final playing = _ref.read(playerProvider).displaySong;
    if (playing != null && same(playing)) await _player.stopAndClear();
    await last.loaded;
    final lastSong = _ref.read(lastPlayedProvider);
    if (lastSong != null && same(lastSong)) await last.clear();
    for (final (_, s) in inHistory) {
      await histories.remove(s.videoId);
    }
    for (final (_, s) in inLiked) {
      await likes.remove(s.videoId);
    }
    for (final (s, _) in inLists) {
      await playlists.removeEverywhere(s.videoId);
    }
    return (
      said: '${shortTitle(song)} deleted',
      undo: () async {
        for (final (i, s) in inHistory) {
          await histories.restore(s, i);
        }
        for (final (i, s) in inLiked) {
          await likes.restore(s, i);
        }
        for (final (s, was) in inLists) {
          await playlists.restoreSong(s, was);
        }
      }
    );
  }
}
