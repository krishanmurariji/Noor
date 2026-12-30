import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import '../providers/connection_provider.dart';
import '../providers/library_provider.dart';
import '../providers/library_shows_provider.dart';
import '../providers/search_provider.dart';
import '../providers/search_suggestions_provider.dart';
import '../providers/singer_provider.dart';
import '../services/speech.dart';
import '../services/ytmusic_service.dart';
import '../theme/noor_icons.dart';
import '../theme/noor_look.dart';
import '../theme/noor_shapes.dart';
import '../widgets/noor3/list_parts.dart' show NoorFailed;
import '../widgets/noor3/noor_buttons.dart';
import '../widgets/noor3/noor_empty.dart';
import '../widgets/noor3/noor_heading.dart';
import '../widgets/noor3/noor_picture.dart';
import '../widgets/noor3/noor_spinner.dart';
import '../widgets/noor3/noor_strip.dart';
import '../widgets/noor3/noor_tap.dart';
import '../widgets/noor3/playlist_sheets.dart';
import '../widgets/noor3/song_row.dart';
import '../widgets/noor_toast.dart';
import '../widgets/search_filter_bar.dart' show SearchFilter;
import 'noor_library.dart' show albumLine, openAlbumPage, openPlaylistPage;
import 'noor_singers.dart' show openSingerPage;
import 'noor_stage_scope.dart';
import 'noor_top_card.dart';

/// The black button on this page: listen.
final voiceSearchRequestProvider = StateProvider<int>((ref) => 0);

/// How long the songs wait for the singer, so both appear together instead of
/// the singer pushing the songs down.
const kNoorSingerWait = Duration(milliseconds: 700);

/// What the results show.
enum SearchKind {
  all('All'),
  songs('Songs'),
  singers('Artists'),
  albums('Albums'),
  playlists('Playlists');

  const SearchKind(this.title);
  final String title;
}

/// Every singer and every album the music server finds. Remembered, so going
/// between the chips asks once.
final singersFoundProvider = FutureProvider.autoDispose
    .family<List<ArtistRef>, String>((ref, query) async {
  final list = await ref.read(ytMusicProvider).searchArtists(query);
  ref.keepAlive();
  return list;
});
final albumsFoundProvider = FutureProvider.autoDispose
    .family<List<AlbumRef>, String>((ref, query) async {
  final list = await ref.read(ytMusicProvider).searchAlbums(query);
  ref.keepAlive();
  return list;
});

/// Every song that can play right now without internet.
final songsOnPhoneProvider = Provider.autoDispose<List<Song>>((ref) {
  final onPhone = ref.watch(isOnDeviceProvider);
  final seen = <String>{};
  return [
    for (final s in [
      if (ref.watch(libraryShowsProvider).contains(LibraryPart.phone))
        ...ref.watch(myMusicProvider),
      ...ref.watch(likedSongsProvider),
      ...ref.watch(historyProvider),
      for (final p in ref.watch(playlistProvider)) ...p.songs,
    ])
      if ((s.isLocal || onPhone(s.videoId)) && seen.add(s.videoId)) s
  ];
});

/// Opens Search with [query] already searched.
void openSearchFor(BuildContext context, String query) {
  HapticFeedback.selectionClick();
  ProviderScope.containerOf(context, listen: false)
      .read(searchProvider.notifier)
      .search(query);
  NoorStageScope.pages(context).push(NoorTopCardRoute(
      settings: NoorPage.search.route, card: (_) => NoorSearch(query: query)));
}

class NoorSearch extends ConsumerStatefulWidget {
  const NoorSearch({super.key, this.query});

  /// Its search was started by who opened the page.
  final String? query;

  @override
  ConsumerState<NoorSearch> createState() => _NoorSearchState();
}

class _NoorSearchState extends ConsumerState<NoorSearch> {
  late final _text = TextEditingController(text: widget.query);
  final _focus = FocusNode();
  final _scroll = ScrollController();

  /// The results show, not the suggestions.
  late bool _asked = widget.query != null;
  SearchKind _kind = SearchKind.all;
  bool _listening = false;
  String _typed = '';

  /// YouTube's last suggestions stay until the next ones are there, so the
  /// list does not blink at every letter.
  List<String> _youtube = const [];

  @override
  void initState() {
    super.initState();
    _typed = _text.text;
    _text.addListener(_changed);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (_text.text == _typed) return; // only the cursor moved
    setState(() {
      _typed = _text.text;
      _asked = false;
    });
  }

  void _top() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _put(String words) => _text.value = TextEditingValue(
      text: words, selection: TextSelection.collapsed(offset: words.length));

  void _search([String? words]) {
    if (words != null) _put(words);
    if (_text.text.trim().isEmpty) return;
    ref.read(searchProvider.notifier).search(_text.text);
    _focus.unfocus();
    setState(() {
      _asked = true;
      _kind = SearchKind.all;
    });
    _top();
  }

  Future<void> _listen() async {
    if (_listening) return;
    _listening = true;
    _focus.unfocus();
    final heard = await ref.read(speechProvider)();
    _listening = false;
    if (!mounted) return;
    if (!heard.available) {
      NoorToast.show(context, 'This phone has no voice search');
    } else if (heard.text case final text?) {
      _search(text);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(voiceSearchRequestProvider, (_, __) {
      if (ModalRoute.isCurrentOf(context) ?? true) _listen();
    });
    // Back from a page where something else was searched: this search again.
    if (_asked && (ModalRoute.isCurrentOf(context) ?? true)) {
      final mine = sanitizeQuery(_text.text);
      if (mine.isNotEmpty && ref.read(searchProvider).query != mine) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_asked) return;
          if (ref.read(searchProvider).query != mine) {
            ref.read(searchProvider.notifier).search(mine);
          }
        });
      }
    }
    return Material(
      color: NoorLook.page,
      child: Column(children: [
        SizedBox(height: MediaQuery.paddingOf(context).top + 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _Box(
            text: _text,
            focus: _focus,
            onDone: _search,
            onClear: () {
              HapticFeedback.selectionClick();
              _text.clear();
              _top();
              _focus.requestFocus();
            },
          ),
        ),
        Expanded(
          child: CustomScrollView(
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              if (_typed.trim().isEmpty)
                ..._recent()
              else if (!_asked)
                ..._suggestions()
              else
                _Results(
                  key: ValueKey(
                      ref.watch(searchProvider.select((s) => s.query))),
                  kind: _kind,
                  onKind: (k) {
                    HapticFeedback.selectionClick();
                    setState(() => _kind = k);
                    _top();
                  },
                  onRetry: _search,
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 28)),
            ],
          ),
        ),
      ]),
    );
  }

  // ── Before a search ───────────────────────────────────────────────────────

  static Widget _label(String text) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
          child: Semantics(
              header: true,
              child:
                  Text(text, style: NoorLook.small.copyWith(fontSize: 13.5))),
        ),
      );

  static Widget _note(String text) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
          child: Text(text,
              style:
                  NoorLook.small.copyWith(fontSize: 13.5, height: 19 / 13.5)),
        ),
      );

  bool get _offline => ref.watch(connectionProvider) == Connection.offline;

  List<Widget> _recent() {
    final recent = mergeSuggestions('', ref.watch(searchHistoryProvider), []);
    return [
      if (recent.isNotEmpty) ...[
        _label('Recent'),
        SliverList.builder(
          itemCount: recent.length,
          itemBuilder: (_, i) {
            final words = recent[i].text;
            return _Leaving(
              key: ValueKey(words),
              onGone: () =>
                  ref.read(searchHistoryProvider.notifier).remove(words),
              builder: (leave) => _Line(
                icon: NoorGlyph.history,
                words: words,
                onTap: () => _search(words),
                side: NoorGlyph.close,
                sideLabel: 'Remove $words',
                onSide: leave,
              ),
            );
          },
        ),
      ],
      if (_offline)
        _note("You're offline. Search looks through the songs on this phone.")
      else if (recent.isEmpty)
        _note('What you search for stays here, to find it again.'),
    ];
  }

  List<Widget> _suggestions() {
    final fresh = ref.watch(youtubeSuggestionsProvider(_typed)).valueOrNull;
    if (fresh != null) _youtube = fresh;
    final typed = _typed.trim().toLowerCase();
    final list = mergeSuggestions(_typed, ref.watch(searchHistoryProvider), [
      for (final y in _youtube)
        if (fresh != null || y.toLowerCase().contains(typed)) y
    ]);
    return [
      const SliverToBoxAdapter(child: SizedBox(height: 10)),
      if (list.isEmpty)
        _note(_offline
            ? "You're offline. Press search to look through this phone."
            : 'Press search to look for this.')
      else
        SliverList.builder(
          itemCount: list.length,
          itemBuilder: (_, i) {
            final s = list[i];
            return _Line(
              key: ValueKey(s.text),
              icon: s.recent ? NoorGlyph.history : NoorGlyph.search,
              words: s.text,
              bold: typed,
              onTap: () => _search(s.text),
              side: NoorGlyph.insert,
              sideLabel: 'Put ${s.text} in the search box',
              onSide: () {
                HapticFeedback.selectionClick();
                _put('${s.text} '); // ready for the next word
                _focus.requestFocus();
              },
            );
          },
        ),
    ];
  }
}

/// The search box: back, the words, and × once there are any.
class _Box extends StatelessWidget {
  const _Box(
      {required this.text,
      required this.focus,
      required this.onDone,
      required this.onClear});
  final TextEditingController text;
  final FocusNode focus;
  final VoidCallback onDone, onClear;

  static final _style = NoorLook.body.copyWith(fontSize: 16);

  static Widget _button(NoorGlyph icon, String label, VoidCallback onTap) =>
      NoorTap(
        onTap: onTap,
        label: label,
        radius: 24,
        child: SizedBox(
          width: 50,
          height: 52,
          child: Center(child: NoorIcon(icon, size: 19, color: NoorLook.ink)),
        ),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([text, focus]),
        builder: (context, _) => Container(
          constraints: const BoxConstraints(minHeight: 54),
          decoration: BoxDecoration(
            color: NoorLook.raised,
            borderRadius: BorderRadius.circular(27),
            border: Border.all(
                color: focus.hasFocus ? NoorLook.ink : NoorLook.line),
          ),
          child: Row(children: [
            _button(
                NoorGlyph.back, 'Back', () => Navigator.of(context).maybePop()),
            Expanded(
              child: Semantics(
                label: 'Search',
                child: TextField(
                  controller: text,
                  focusNode: focus,
                  onSubmitted: (_) => onDone(),
                  textInputAction: TextInputAction.search,
                  cursorColor: NoorLook.ink,
                  style: _style,
                  decoration: InputDecoration(
                    isCollapsed: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    hintText: 'Songs, artists, albums',
                    hintMaxLines: 1,
                    hintStyle: _style.copyWith(color: NoorLook.soft),
                  ),
                ),
              ),
            ),
            if (text.text.isNotEmpty)
              _button(NoorGlyph.close, 'Clear', onClear)
            else
              const SizedBox(width: 20),
          ]),
        ),
      );
}

/// A line that can be taken away: a swipe to the right or its × slides it out,
/// then the lines under it close up.
class _Leaving extends StatefulWidget {
  const _Leaving({super.key, required this.onGone, required this.builder});
  final VoidCallback onGone;
  final Widget Function(VoidCallback leave) builder;

  @override
  State<_Leaving> createState() => _LeavingState();
}

class _LeavingState extends State<_Leaving> with TickerProviderStateMixin {
  /// How far it is slid to the right: at 1 it is out.
  late final _out = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 260));

  /// Its height, from 1 to 0.
  late final _tall = AnimationController(
      vsync: this, value: 1, duration: const Duration(milliseconds: 220));
  bool _leaves = false;

  @override
  void dispose() {
    _out.dispose();
    _tall.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    if (_leaves) return;
    _leaves = true;
    HapticFeedback.selectionClick();
    if (!MediaQuery.disableAnimationsOf(context)) {
      await _out.animateTo(1, curve: Curves.easeIn);
      if (!mounted) return;
      await _tall.animateBack(0, curve: NoorLook.ease);
      if (!mounted) return;
    }
    widget.onGone();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return SizeTransition(
      sizeFactor: _tall,
      axisAlignment: -1,
      child: GestureDetector(
        excludeFromSemantics: true, // the × says it better
        onHorizontalDragUpdate: (d) {
          if (!_leaves) _out.value += (d.primaryDelta ?? 0) / width;
        },
        onHorizontalDragEnd: (d) {
          if (_leaves) return;
          final fast = (d.primaryVelocity ?? 0) > 500;
          _out.value > .3 || (fast && _out.value > .06)
              ? _leave()
              : _out.animateBack(0,
                  duration: NoorLook.quick, curve: NoorLook.ease);
        },
        child: AnimatedBuilder(
          animation: _out,
          child: widget.builder(_leave),
          builder: (_, child) => Opacity(
            opacity: 1 - _out.value,
            child: Transform.translate(
                offset: Offset(_out.value * width, 0), child: child),
          ),
        ),
      ),
    );
  }
}

/// A search that was made, or one that is suggested.
class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.icon,
    required this.words,
    required this.onTap,
    required this.side,
    required this.sideLabel,
    required this.onSide,
    this.bold = '',
  });
  final NoorGlyph icon, side;
  final String words, sideLabel;

  /// What was typed: stronger than the rest.
  final String bold;
  final VoidCallback onTap, onSide;

  static const _style = NoorLook.section;

  @override
  Widget build(BuildContext context) {
    final at = bold.isEmpty ? -1 : words.toLowerCase().indexOf(bold);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: NoorLook.line))),
      child: Row(children: [
        Expanded(
          child: NoorTap(
            onTap: onTap,
            label: 'Search $words',
            radius: 14,
            child: ExcludeSemantics(
              child: Container(
                constraints: const BoxConstraints(minHeight: 57),
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  NoorIcon(icon, size: 18, color: NoorLook.ink),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: [
                        if (at < 0)
                          TextSpan(text: words)
                        else ...[
                          TextSpan(text: words.substring(0, at)),
                          TextSpan(
                              text: words.substring(at, at + bold.length),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w500)),
                          TextSpan(text: words.substring(at + bold.length)),
                        ],
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _style.copyWith(fontSize: 21, height: 1.3),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
        Transform.translate(
          offset: const Offset(14, 0),
          child: NoorTap(
            onTap: onSide,
            label: sideLabel,
            radius: 22,
            child: SizedBox.square(
                dimension: 48,
                child: Center(
                    child: NoorIcon(side, size: 18, color: NoorLook.ink))),
          ),
        ),
      ]),
    );
  }
}

// ── Results ─────────────────────────────────────────────────────────────────

class _Results extends ConsumerStatefulWidget {
  const _Results(
      {super.key,
      required this.kind,
      required this.onKind,
      required this.onRetry});
  final SearchKind kind;
  final void Function(SearchKind) onKind;
  final VoidCallback onRetry;

  @override
  ConsumerState<_Results> createState() => _ResultsState();
}

class _ResultsState extends ConsumerState<_Results> {
  late final String _query = ref.read(searchProvider).query;

  /// The songs wait for the singer until this is true.
  bool _waited = false;

  /// The singer on top. One that comes later stays out: the songs would move
  /// under a finger. The chip "Singers" has them all the same.
  ArtistRef? _singer;
  Timer? _wait;
  ProviderSubscription<AsyncValue<ArtistRef?>>? _sub;

  @override
  void initState() {
    super.initState();
    if (_query.length < 3) {
      _waited = true;
      return;
    }
    _sub = ref.listenManual(singerForQueryProvider(_query), (_, next) {
      if (next.isLoading || _waited) return;
      _singer = next.valueOrNull;
      _enough();
    }, fireImmediately: true);
    if (!_waited) _wait = Timer(kNoorSingerWait, _enough);
  }

  void _enough() {
    _waited = true;
    _wait?.cancel();
    // From initState when the answer was known already.
    if (mounted && _sub != null) setState(() {});
  }

  @override
  void dispose() {
    _wait?.cancel();
    _sub?.close();
    super.dispose();
  }

  static Widget _one(Widget child) => SliverToBoxAdapter(child: child);

  static const _loading = SliverToBoxAdapter(
    child: Padding(
      padding: EdgeInsets.only(top: 90),
      child: Center(child: NoorSpinner(size: 26, color: NoorLook.ink)),
    ),
  );

  Widget _none(String title, String line, [Widget? action]) => _one(NoorEmpty(
      shape: NoorShape.wave,
      icon: NoorGlyph.search,
      title: title,
      line: line,
      action: action));

  Widget get _noMatch => _none(
      'No match for “$_query”', 'Check the spelling, or try an artist’s name.');

  List<Playlist> get _own {
    final q = _query.toLowerCase();
    return [
      for (final p in ref.watch(filledPlaylistsProvider))
        if (p.name.toLowerCase().contains(q)) p
    ];
  }

  Widget _playlists(List<Playlist> list) => SliverList.list(children: [
        for (final p in list)
          _Big(
            shape: NoorShape.star,
            url: p.songs.firstOrNull?.thumbnailUrl ?? '',
            name: p.name,
            line: 'Playlist, ${songCount(p.songs.length)}',
            onTap: () => openPlaylistPage(context, p.id),
          ),
      ]);

  @override
  Widget build(BuildContext context) {
    final search = ref.watch(searchProvider);
    return SliverMainAxisGroup(slivers: [
      if (search.status == SearchStatus.offline)
        ..._offline()
      else ...[
        _one(_Chips(kind: widget.kind, onKind: widget.onKind)),
        ...switch (widget.kind) {
          SearchKind.all => _all(search),
          SearchKind.songs => _songs(search),
          SearchKind.singers => _singers(),
          SearchKind.albums => _albums(),
          SearchKind.playlists => switch (_own) {
              final own when own.isNotEmpty => [_playlists(own)],
              _ => [
                  _none('No playlist called “$_query”',
                      'Only your own playlists are searched.')
                ],
            },
        },
      ],
    ]);
  }

  List<Widget> _failed(String text, VoidCallback again) =>
      [_one(NoorFailed(text, onRetry: again))];

  List<Widget> _all(SearchState search) {
    if (search.status == SearchStatus.error) {
      return _failed(search.error ?? 'Search failed.', widget.onRetry);
    }
    if (search.status != SearchStatus.loaded || !_waited) return [_loading];
    final singer = _singer;
    final albums = _query.length < 3
        ? const <AlbumRef>[]
        : ref.watch(albumsFoundProvider(_query)).valueOrNull ??
            const <AlbumRef>[];
    final own = _own;
    if (search.results.isEmpty && singer == null && own.isEmpty) {
      if (albums.isEmpty) return [_noMatch];
    }
    return [
      if (singer != null)
        _one(_Big(
          shape: NoorShape.wave,
          size: 112,
          gap: 10,
          url: singer.photoUrl,
          name: singer.name,
          isSinger: true,
          line: 'Artist',
          onTap: () => openSingerPage(context, artist: singer),
        )),
      ..._songs(search, most: 5),
      if (albums.isNotEmpty) ...[
        _one(const Padding(
          padding: EdgeInsets.fromLTRB(20, 22, 20, 10),
          child: NoorHeading('**Albums**'),
        )),
        _one(NoorStrip(shape: NoorShape.round, items: [
          for (final a in albums.take(12))
            NoorStripItem(
                name: a.title,
                url: a.coverUrl,
                onTap: () => openAlbumPage(context, a)),
        ])),
      ],
      if (own.isNotEmpty) ...[
        const SliverToBoxAdapter(child: SizedBox(height: 18)),
        _playlists(own),
      ],
    ];
  }

  List<Widget> _songs(SearchState search, {int? most}) {
    if (search.status == SearchStatus.error) {
      return _failed(search.error ?? 'Search failed.', widget.onRetry);
    }
    if (search.status != SearchStatus.loaded) return [_loading];
    if (search.results.isEmpty) return [if (most == null) _noMatch];
    final filter = ref.watch(searchFilterProvider);
    final songs = searchResultsFor(search, filter);
    return [
      _one(_SongsHead(filter)),
      if (songs.isEmpty)
        _one(Padding(
          padding: const EdgeInsets.fromLTRB(40, 24, 40, 20),
          child: Column(children: [
            Text('No official upload found for this search.',
                textAlign: TextAlign.center,
                style: NoorLook.body.copyWith(color: NoorLook.soft)),
            const SizedBox(height: 18),
            NoorPill('Show the other results',
                onTap: () => ref
                    .read(searchFilterProvider.notifier)
                    .set(SearchFilter.bestMatch)),
          ]),
        ))
      else
        NoorSongSliver(
            songs: most == null ? songs : songs.take(most).toList(),
            list: NoorSongList.other),
      if (most != null && songs.length > most)
        _one(Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: SizedBox(
            width: double.infinity,
            child: NoorPill('All ${songs.length} songs',
                onTap: () => widget.onKind(SearchKind.songs)),
          ),
        )),
    ];
  }

  List<Widget> _found<T>(
      AsyncValue<List<T>> found, VoidCallback again, Widget Function(T) row) {
    final list = found.valueOrNull;
    if (list == null) {
      return found.hasError
          ? _failed('Could not reach the music server.', again)
          : [_loading];
    }
    if (list.isEmpty) return [_noMatch];
    return [
      SliverList.builder(
          itemCount: list.length, itemBuilder: (_, i) => row(list[i]))
    ];
  }

  List<Widget> _singers() => _found(
        ref.watch(singersFoundProvider(_query)),
        () => ref.invalidate(singersFoundProvider(_query)),
        (a) => _Big(
            shape: NoorShape.wave,
            url: a.photoUrl,
            name: a.name,
            line: 'Artist',
            onTap: () => openSingerPage(context, artist: a)),
      );

  List<Widget> _albums() => _found(
        ref.watch(albumsFoundProvider(_query)),
        () => ref.invalidate(albumsFoundProvider(_query)),
        (a) => _Big(
            shape: NoorShape.round,
            url: a.coverUrl,
            name: a.title,
            line: [
              if (a.artist.isNotEmpty) a.artist,
              if (albumLine(a).isNotEmpty) albumLine(a),
            ].join(', '),
            onTap: () => openAlbumPage(context, a)),
      );

  /// Without internet: the songs on the phone, and the playlists.
  List<Widget> _offline() {
    final words = _query.toLowerCase().split(' ');
    final songs = [
      for (final s in ref.watch(songsOnPhoneProvider))
        if (words.every('${s.title} ${s.artist}'.toLowerCase().contains)) s
    ];
    final own = _own;
    if (songs.isEmpty && own.isEmpty) {
      return [
        _none(
            'No match for “$_query” on this phone',
            "You're offline. Search again when you are back online.",
            NoorPill('Try again', onTap: widget.onRetry))
      ];
    }
    return [
      _one(Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
        child: Semantics(
          liveRegion: true,
          child: Text("You're offline. These are on this phone.",
              style: NoorLook.small.copyWith(fontSize: 13.5)),
        ),
      )),
      NoorSongSliver(songs: songs, list: NoorSongList.other),
      if (own.isNotEmpty) ...[
        const SliverToBoxAdapter(child: SizedBox(height: 18)),
        _playlists(own),
      ],
    ];
  }
}

class _Chips extends StatelessWidget {
  const _Chips({required this.kind, required this.onKind});
  final SearchKind kind;
  final void Function(SearchKind) onKind;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: Row(children: [
          for (final k in SearchKind.values) ...[
            if (k.index > 0) const SizedBox(width: 8),
            NoorChip(k.title, chosen: k == kind, onTap: () => onKind(k)),
          ],
        ]),
      );
}

/// A singer, an album or a playlist that was found.
class _Big extends StatelessWidget {
  const _Big({
    required this.shape,
    required this.url,
    required this.name,
    required this.line,
    required this.onTap,
    this.size = 76,
    this.gap = 7,
    this.isSinger = false,
  });
  final NoorShape shape;
  final String url, name, line;
  final double size, gap;
  final VoidCallback onTap;

  /// The one on top: larger, and like the heading of their page.
  final bool isSinger;

  @override
  Widget build(BuildContext context) => NoorTap(
        onTap: onTap,
        radius: 24,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
          child: Row(children: [
            NoorPicture(
                shape: shape,
                size: size,
                gap: gap,
                url: url,
                icon: shape == NoorShape.wave ? NoorGlyph.person : null),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isSinger)
                      NoorHeading.name(name,
                          align: TextAlign.start,
                          balanced: false,
                          style: NoorLook.section
                              .copyWith(fontSize: 25, height: 29 / 25))
                    else
                      Text(name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: NoorLook.section
                              .copyWith(fontSize: 19, height: 24 / 19)),
                    if (line.isNotEmpty)
                      Text(line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NoorLook.small),
                  ]),
            ),
            const SizedBox(width: 10),
            const NoorIcon(NoorGlyph.forward, size: 18, color: NoorLook.ink),
          ]),
        ),
      );
}

const _filters = [
  (SearchFilter.bestMatch, 'Best match', 'Noor’s ranking, best first'),
  (
    SearchFilter.officialOnly,
    'Official only',
    'Labels and artists’ own channels'
  ),
  (SearchFilter.all, 'All', 'Everything, in the server’s order'),
];

/// "**Songs**", and which of them.
class _SongsHead extends StatelessWidget {
  const _SongsHead(this.filter);
  final SearchFilter filter;

  @override
  Widget build(BuildContext context) {
    final now = _filters.firstWhere((f) => f.$1 == filter).$2;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 8, 2),
      child: Row(children: [
        const Expanded(child: NoorHeading('**Songs**')),
        NoorTap(
          onTap: () {
            HapticFeedback.selectionClick();
            FocusManager.instance.primaryFocus?.unfocus();
            (NoorStageScope.of(context) ?? NoorStageScope.showing)
                ?.showSheet('**Show**', (_) => const _FilterSheet());
          },
          label: 'Show: $now',
          radius: 14,
          child: ExcludeSemantics(
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(now, style: NoorLook.body.copyWith(fontSize: 14)),
                const SizedBox(width: 6),
                const NoorIcon(NoorGlyph.down, size: 15, color: NoorLook.ink),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _FilterSheet extends ConsumerWidget {
  const _FilterSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(searchFilterProvider);
    return Column(children: [
      for (final (filter, name, line) in _filters)
        NoorTap(
          radius: 14,
          selected: filter == now,
          onTap: () {
            HapticFeedback.selectionClick();
            ref.read(searchFilterProvider.notifier).set(filter);
            (NoorStageScope.of(context) ?? NoorStageScope.showing)
                ?.closeSheet();
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 68),
            margin: const EdgeInsets.symmetric(horizontal: 20),
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: NoorLook.line))),
            child: Row(children: [
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: NoorLook.row),
                      const SizedBox(height: 1),
                      Text(line, style: NoorLook.small),
                    ]),
              ),
              if (filter == now)
                const NoorIcon(NoorGlyph.check, size: 20, color: NoorLook.ink),
            ]),
          ),
        ),
    ]);
  }
}
