import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/song.dart';
import '../providers/singer_provider.dart';
import '../services/ytmusic_service.dart' show ArtistRef;
import '../providers/library_provider.dart';
import '../providers/queue_rules.dart';
import '../providers/player_provider.dart';
import '../providers/search_provider.dart';
import '../theme/noor_palette.dart';
import '../theme/noor_song_card.dart';
import '../theme/noor_widgets.dart';
import '../theme/noor_watermark.dart';
import '../widgets/search_filter_bar.dart';
import '../widgets/search_filter_menu.dart';
import '../widgets/search_suggestions.dart';
import '../widgets/song_row.dart';
import 'home_screen.dart' show homeSearchRequestProvider;
import 'mini_player.dart';
import 'singer_screen.dart';
import '../theme/noor_search_button.dart';

/// How long the songs wait for the singer answer, so the singer card and
/// the songs appear together instead of the card pushing the songs down.
const kSingerWait = Duration(milliseconds: 700);

/// True once a singer answer came too late for the list (the user was
/// already touching or scrolling it): the singer then shows as a small
/// chip in the label row under the search bar, which moves nothing.
final singerAsChipProvider =
    StateProvider.autoDispose.family<bool, String>((ref, query) => false);

/// What sits under the search bar on Home: the Best match / Official only
/// chips, a centred label between two thin lines, then the results as song
/// cards. Before any search, a large faded Noor mark.
class SearchPanel extends ConsumerWidget {
  const SearchPanel({
    super.key,
    required this.onRetry,
    this.query,
    this.queryFocus,
    this.onPick,
  });

  /// Runs the last search again (after an error).
  final VoidCallback onRetry;

  /// The search box above the panel. With all three given, suggestions
  /// cover the panel while the box is being typed in.
  final TextEditingController? query;
  final FocusNode? queryFocus;

  /// Searches a suggestion the user tapped.
  final ValueChanged<String>? onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NoorTheme.of(context);
    final search = ref.watch(searchProvider);
    final filter = ref.watch(searchFilterProvider);
    ref.watch(historyProvider); // keep it loaded: it becomes the queue

    final label = switch (search.status) {
      SearchStatus.idle => 'Search',
      SearchStatus.loading => 'Searching…',
      SearchStatus.error => 'Search',
      SearchStatus.offline => 'On this phone',
      SearchStatus.loaded => switch (filter) {
          SearchFilter.officialOnly => 'Official uploads',
          SearchFilter.bestMatch => 'Top Results',
          SearchFilter.all => 'All results',
        },
    };

    final panel = Column(
      children: [
        // The filters live in the pop-up of the settings button above.
        const SizedBox(height: 2),
        // A fixed height, so the singer chip appearing moves nothing.
        SizedBox(
          height: 26,
          child: Stack(alignment: Alignment.center, children: [
            NoorLinedLabel(label),
            if (search.status == SearchStatus.loaded &&
                ref.watch(singerAsChipProvider(search.query)))
              Positioned(
                  right: 14,
                  top: 0,
                  bottom: 0,
                  child: _SingerChip(query: search.query)),
          ]),
        ),
        const SizedBox(height: 4),
        Expanded(child: _body(context, ref, t, search, filter)),
      ],
    );
    if (query == null || queryFocus == null || onPick == null) return panel;
    return Stack(
      children: [
        Positioned.fill(child: panel),
        Positioned.fill(
          child: SearchSuggestions(
              controller: query!, focus: queryFocus!, onPick: onPick!),
        ),
      ],
    );
  }

  Widget _pill(NoorTheme t, String text, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(kNoorCardRadius),
              border: Border.all(color: t.ac, width: 0.8)),
          child: Text(text,
              style: TextStyle(color: t.ac, fontWeight: FontWeight.w600)),
        ),
      );

  Widget _body(BuildContext context, WidgetRef ref, NoorTheme t,
      SearchState search, SearchFilter filter) {
    switch (search.status) {
      case SearchStatus.offline:
        return _OfflineResults(query: search.query);
      case SearchStatus.idle:
        return const NoorGirlWatermark();
      case SearchStatus.loading:
        return Center(
            child: CircularProgressIndicator(color: t.ac, strokeWidth: 1.6));
      case SearchStatus.error:
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.wifi_off_outlined, size: 44, color: t.ac),
              const SizedBox(height: 14),
              Text(search.error ?? 'Error',
                  textAlign: TextAlign.center, style: TextStyle(color: t.mute)),
              const SizedBox(height: 18),
              _pill(t, 'Retry', onRetry),
            ]),
          ),
        );
      case SearchStatus.loaded:
        if (search.results.isEmpty) {
          return const NoorEmptyState(message: 'No results found');
        }
        final visible = searchResultsFor(search, filter);
        if (visible.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.verified_outlined, size: 44, color: t.ac),
                const SizedBox(height: 14),
                Text('No official upload found for this search',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: t.ac, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text('${search.results.length} other results are available.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: t.mute, fontSize: 13)),
                const SizedBox(height: 18),
                _pill(
                    t,
                    'Show all results',
                    () => ref
                        .read(searchFilterProvider.notifier)
                        .set(SearchFilter.bestMatch)),
              ]),
            ),
          );
        }
        return _Results(
            key: ValueKey('results_${search.query}'),
            songs: visible,
            query: search.query);
    }
  }
}

/// The singer a late answer named, as a small chip ("Arijit Singh →").
class _SingerChip extends ConsumerWidget {
  const _SingerChip({required this.query});
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(singerForQueryProvider(query)).valueOrNull;
    if (a == null) return const SizedBox.shrink();
    final t = NoorTheme.of(context);
    return Center(
      child: GestureDetector(
        key: const ValueKey('singer-chip'),
        onTap: () => openSinger(context, artist: a),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 170),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
              color: t.bg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: t.ac, width: 0.8)),
          child: Text('${a.name} →',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: t.ac, fontSize: 12, fontWeight: FontWeight.w600)),
        ),
      ),
    );
  }
}

/// The songs, with the singer card on top when the search names a singer.
///
/// The songs wait up to [kSingerWait] for the singer answer, then both
/// appear together. A later answer slides the card in only while the list
/// is untouched; once the user has touched or scrolled it, the singer goes
/// to a chip instead, so nothing moves under their finger.
class _Results extends ConsumerStatefulWidget {
  const _Results({super.key, required this.songs, this.query = ''});
  final List<Song> songs;

  /// What was searched: a clear singer's name puts their card on top.
  final String query;

  @override
  ConsumerState<_Results> createState() => _ResultsState();
}

class _ResultsState extends ConsumerState<_Results> {
  bool _shown = false;
  bool _touched = false;
  ArtistRef? _card;
  Timer? _wait;
  ProviderSubscription<AsyncValue<ArtistRef?>>? _sub;

  @override
  void initState() {
    super.initState();
    if (sanitizeQuery(widget.query).length < 3) {
      _shown = true;
      return;
    }
    _sub = ref.listenManual(singerForQueryProvider(widget.query), (_, next) {
      if (!next.isLoading) _answered(next.valueOrNull);
    }, fireImmediately: true);
    if (!_shown) _wait = Timer(kSingerWait, () => _show(null));
  }

  void _show(ArtistRef? a) {
    _wait?.cancel();
    if (!mounted || _shown) return;
    setState(() {
      _shown = true;
      _card = a;
    });
  }

  void _answered(ArtistRef? a) {
    if (!_shown) {
      // Still inside initState when the answer was already known.
      if (_sub == null) {
        _shown = true;
        _card = a;
      } else {
        _show(a);
      }
      return;
    }
    if (a == null || _card != null || !mounted) return;
    if (_touched) {
      ref.read(singerAsChipProvider(widget.query).notifier).state = true;
    } else {
      setState(() => _card = a);
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    _sub?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final songs = widget.songs;
    final ps = ref.watch(playerProvider);
    if (!_shown) {
      final t = NoorTheme.of(context);
      return Center(
          child: CircularProgressIndicator(color: t.ac, strokeWidth: 1.6));
    }

    void play(Song s) {
      HapticFeedback.lightImpact();
      // It plays on through its own list (its playlist, My Favorites, or
      // My History), not through the search results.
      ref
          .read(playerProvider.notifier)
          .playSong(s, queue: ref.read(playQueueProvider)(s));
    }

    void touched() => _touched = true;

    final card = _card;
    final list = ListView.builder(
      padding: EdgeInsets.only(
          bottom: 120 + MediaQuery.viewInsetsOf(context).bottom),
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: songs.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          // Grows gently when a late answer comes before any touch.
          return AnimatedSize(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: card == null
                ? const SizedBox(width: double.infinity)
                : SingerSearchCard.of(card),
          );
        }
        final s = songs[i - 1];
        final targetId = ps.pendingSong?.videoId ?? ps.song?.videoId;
        final isCurrent = s.videoId == targetId;
        return NoorSongRow(
          key: ValueKey('search_${s.videoId}'),
          song: s,
          // Tap the card for its details; the play button plays.
          expandable: true,
          artist: s.artist
              .replaceAll(RegExp(r' - topic', caseSensitive: false), '')
              .trim(),
          badge: s.isOfficial ? 'Official' : null,
          current: isCurrent,
          playing: isCurrent && ps.status == NebulaPlayerStatus.playing,
          loading: isCurrent &&
              (ps.status == NebulaPlayerStatus.loading ||
                  (ps.pendingSong != null &&
                      ps.status != NebulaPlayerStatus.playing &&
                      ps.status != NebulaPlayerStatus.paused)),
          onPlayPause: () => ps.song?.videoId == s.videoId
              ? ref.read(playerProvider.notifier).togglePlay()
              : play(s),
          onTap: () => ps.song?.videoId == s.videoId
              ? ref.read(playerProvider.notifier).togglePlay()
              : play(s),
        );
      },
    );
    return Listener(
      onPointerDown: (_) => touched(),
      child: NotificationListener<ScrollStartNotification>(
        onNotification: (_) {
          touched();
          return false;
        },
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 220),
          builder: (_, v, child) => Opacity(opacity: v, child: child),
          child: list,
        ),
      ),
    );
  }
}

/// Search as a page of its own, opened from the player's Search button, so
/// back (or Cancel) returns to the player rather than to Home.
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.initialQuery});

  /// Shown in the box (its search already started by the caller).
  final String? initialQuery;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late final _query = TextEditingController(text: widget.initialQuery);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery != null) return;
    Future.delayed(const Duration(milliseconds: 300), () {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _run() {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    ref.read(searchProvider.notifier).search(q);
    _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    // The black button while Search is open: back to typing.
    ref.listen<int>(
        homeSearchRequestProvider, (_, __) => _focus.requestFocus());
    final t = NoorTheme.of(context);
    return Scaffold(
      backgroundColor: t.bg,
      resizeToAvoidBottomInset: false,
      body: Column(
        children: [
          SizedBox(height: MediaQuery.paddingOf(context).top + 14),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 14, 0),
            child: SizedBox(
              height: 44,
              child: Row(children: [
                const NoorLogo(),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    height: 40,
                    alignment: Alignment.centerLeft,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: t.ac, width: 0.8),
                    ),
                    child: TextField(
                      controller: _query,
                      focusNode: _focus,
                      onSubmitted: (_) => _run(),
                      textInputAction: TextInputAction.search,
                      textAlignVertical: TextAlignVertical.center,
                      cursorColor: t.ac,
                      style: TextStyle(
                          color: t.ac,
                          fontSize: 14,
                          height: 1.2,
                          fontWeight: FontWeight.w600),
                      decoration: InputDecoration(
                        isCollapsed: true,
                        hintText: 'Songs, artists…',
                        hintStyle:
                            TextStyle(color: t.mute, fontSize: 14, height: 1.2),
                        border: InputBorder.none,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 16),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                NoorSearchButton(
                    open: true, onTap: () => Navigator.of(context).maybePop()),
                const SizedBox(width: 8),
                Builder(
                    builder: (b) => NoorSettingsButton(
                        label: 'Search filters',
                        onTap: () {
                          _focus.unfocus();
                          showSearchFilters(context, anchor: b);
                        })),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Stack(children: [
              Positioned.fill(
                  child: SearchPanel(
                      onRetry: _run,
                      query: _query,
                      queryFocus: _focus,
                      onPick: (q) {
                        _query.text = q;
                        _run();
                      })),
              // The bottom card shows "Loading…" and the song that plays.
              // Tapping it goes back to the player (already open below).
              Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: MiniPlayer(
                      onOpen: () => Navigator.of(context).maybePop())),
            ]),
          ),
        ],
      ),
    );
  }
}

/// Searching without internet: say so, then show the songs on the phone (its
/// own music and the songs Noor saved) that match the words typed.
class _OfflineResults extends ConsumerWidget {
  const _OfflineResults({required this.query});
  final String query;

  /// Every song that can play right now without internet.
  static List<Song> playableOffline(WidgetRef ref) {
    final onDevice = ref.watch(isOnDeviceProvider);
    final seen = <String>{};
    final out = <Song>[];
    void take(Iterable<Song> l) {
      for (final s in l) {
        if ((s.isLocal || onDevice(s.videoId)) && seen.add(s.videoId))
          out.add(s);
      }
    }

    take(ref.watch(myMusicProvider));
    take(ref.watch(likedSongsProvider));
    take(ref.watch(historyProvider));
    for (final p in ref.watch(playlistProvider)) {
      take(p.songs);
    }
    return out;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NoorTheme.of(context);
    final ps = ref.watch(playerProvider);
    final words =
        query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final matches = playableOffline(ref).where((s) {
      final hay = '${s.title} ${s.artist}'.toLowerCase();
      return words.every(hay.contains);
    }).toList();

    final banner = Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
      child: Row(children: [
        Icon(Icons.wifi_off_rounded, size: 20, color: t.ac),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
              "You're offline. Showing songs on this phone that match "
              '"$query".',
              style: TextStyle(color: t.ac, fontSize: 13, height: 1.3)),
        ),
      ]),
    );

    if (matches.isEmpty) {
      return Column(children: [
        banner,
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(32, 0, 32, 110),
              child: Text(
                  'No saved song matches. Search the music server again when you are back online.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: t.mute, fontSize: 13)),
            ),
          ),
        ),
      ]);
    }
    return ListView.builder(
      padding: EdgeInsets.only(
          bottom: 120 + MediaQuery.viewInsetsOf(context).bottom),
      physics: const BouncingScrollPhysics(),
      itemCount: matches.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) return banner;
        final s = matches[i - 1];
        final isCurrent =
            (ps.pendingSong?.videoId ?? ps.song?.videoId) == s.videoId;
        void play() {
          HapticFeedback.lightImpact();
          if (ps.song?.videoId == s.videoId) {
            ref.read(playerProvider.notifier).togglePlay();
          } else {
            ref
                .read(playerProvider.notifier)
                .playSong(s, queue: ref.read(playQueueProvider)(s));
          }
        }

        return NoorSongRow(
          key: ValueKey('offline_${s.videoId}'),
          song: s,
          current: isCurrent,
          playing: isCurrent && ps.status == NebulaPlayerStatus.playing,
          loading: isCurrent && ps.status == NebulaPlayerStatus.loading,
          onTap: play,
          onPlayPause: play,
        );
      },
    );
  }
}
