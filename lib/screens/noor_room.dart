import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/connection_provider.dart';
import '../providers/room_provider.dart';
import '../services/rooms/room.dart';
import '../theme/noor_icons.dart';
import '../theme/noor_look.dart';
import '../theme/noor_shapes.dart';
import '../widgets/noor3/noor_buttons.dart';
import '../widgets/noor3/noor_field.dart';
import '../widgets/noor3/noor_heading.dart';
import '../widgets/noor3/noor_picture.dart';
import '../widgets/noor3/noor_tap.dart';
import '../widgets/noor_toast.dart';
import '../widgets/room_sheet.dart' show shareRoomInvite;
import 'noor_settings.dart' show SettingsNote, SettingsPage, SettingsRow;
import 'noor_stage_scope.dart';

NoorStageControl? _stage(BuildContext context) =>
    NoorStageScope.of(context) ?? NoorStageScope.showing;

/// The first letter of a name in a wave. Black for who leads.
Widget _face(String name, double size, {bool leads = false, Color? fill}) =>
    NoorPicture(
      shape: NoorShape.wave,
      size: size,
      fill: leads ? NoorLook.ink : fill ?? NoorLook.raised,
      child: Text(name.characters.firstOrNull?.toUpperCase() ?? '',
          textScaler: TextScaler.noScaling,
          style: NoorLook.body.copyWith(
              fontSize: size < 60 ? 14 : 22,
              fontWeight: FontWeight.w500,
              color: leads ? NoorLook.onInk : NoorLook.ink)),
    );

/// Listen together: your code, a friend's code, and who is in the room.
class NoorRoom extends ConsumerWidget {
  const NoorRoom({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(roomProvider);
    final room = state.room;
    if (state.role == RoomRole.knocking) {
      return _Asking(state.knockingName ?? 'your friend');
    }
    if (state.inRoom && room != null && room.members.length > 1) {
      return _Together(state: state, room: room);
    }
    return _Alone(state: state);
  }
}

// ── Alone ───────────────────────────────────────────────────────────────────

class _Alone extends ConsumerWidget {
  const _Alone({required this.state});
  final RoomState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rooms = ref.read(roomProvider.notifier);
    final room = state.room;
    return SettingsPage(
      title: 'Listen together',
      action: room == null
          ? null
          : NoorCircleButton(
              icon: NoorGlyph.sync,
              iconSize: 18,
              label: 'Get a new room code',
              onTap: () {
                HapticFeedback.selectionClick();
                rooms.leave();
              }),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 24, 20, 0),
          child: NoorHeading('**Same song,**\nsame moment',
              style: NoorLook.message, balanced: false),
        ),
        const SettingsNote(
            'Share your code. Everyone who joins hears your queue, can ask '
            'for songs, and you decide.',
            top: 10),
        if (!rooms.available)
          const SettingsNote('Rooms are not set up in this build.', top: 24)
        else ...[
          _Code(room: room, label: 'Your room code'),
          if (room != null) _Requests(room),
          const _Join(),
          const _YourName(),
        ],
      ],
    );
  }
}

/// The code in a box, with a button to send it.
class _Code extends ConsumerWidget {
  const _Code({required this.room, required this.label});
  final RoomSnapshot? room;
  final String label;

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final wrong = await ref.read(roomProvider.notifier).start();
    if (wrong != null && overlay != null && overlay.mounted) {
      NoorToast.showIn(overlay, wrong);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final room = this.room;
    final offline = ref.watch(connectionProvider) == Connection.offline;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
          color: NoorLook.raised, borderRadius: BorderRadius.circular(28)),
      child: Row(children: [
        Expanded(
          child: Semantics(
            liveRegion: true,
            // Letter by letter, or it would be read as a strange word.
            label:
                room == null ? null : '$label ${room.code.split('').join(' ')}',
            excludeSemantics: room != null,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: NoorLook.small),
              const SizedBox(height: 2),
              if (room != null)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(room.code,
                      style: NoorLook.message.copyWith(
                          fontSize: 34,
                          height: 41 / 34,
                          letterSpacing: 4,
                          fontWeight: NoorLook.strong)),
                )
              else
                Text(
                    offline
                        ? "You're offline. It shows when you are back "
                            'online.'
                        : 'One moment',
                    style: NoorLook.body),
            ]),
          ),
        ),
        const SizedBox(width: 16),
        if (room != null)
          NoorCircleButton(
              icon: NoorGlyph.share,
              iconSize: 19,
              label: 'Share the invitation',
              filled: true,
              onTap: () {
                HapticFeedback.selectionClick();
                shareRoomInvite(context, room);
              })
        else if (!offline)
          NoorCircleButton(
              icon: NoorGlyph.sync,
              iconSize: 18,
              label: 'Try again',
              onTap: () => _start(context, ref)),
      ]),
    );
  }
}

/// Six places for a friend's code. One field lies over them, so a code can be
/// pasted, also with the whole invitation around it.
class _Join extends ConsumerStatefulWidget {
  const _Join();

  @override
  ConsumerState<_Join> createState() => _JoinState();
}

class _JoinState extends ConsumerState<_Join> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _ask() {
    if (_busy) return;
    if (_code.text.length < 6) {
      setState(() => _error = 'A code has six letters and numbers.');
      _focus.requestFocus();
      return;
    }
    final code = cleanRoomCode(_code.text);
    if (code == null) {
      // They are left out of codes because they look alike.
      setState(() => _error = 'No code has a 0, O, 1, I or L. Look again.');
      return;
    }
    _focus.unfocus();
    // A friend should see who is asking.
    if (ref.read(roomNameProvider).isEmpty) {
      return _showName(context, then: () => _knock(code));
    }
    _knock(code);
  }

  Future<void> _knock(String code) async {
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    final wrong = await ref.read(roomProvider.notifier).knock(code);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = wrong;
    });
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _Label('Or type a friend’s code', top: 26),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: SizedBox(
            height: 52,
            child: Stack(children: [
              ListenableBuilder(
                listenable: Listenable.merge([_code, _focus]),
                builder: (context, _) => ExcludeSemantics(
                  child: Row(children: [
                    for (var i = 0; i < 6; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(child: _place(i)),
                    ],
                  ]),
                ),
              ),
              Positioned.fill(
                child: Semantics(
                  label: 'Friend’s code',
                  child: TextField(
                    controller: _code,
                    focusNode: _focus,
                    autocorrect: false,
                    enableSuggestions: false,
                    textCapitalization: TextCapitalization.characters,
                    keyboardType: TextInputType.visiblePassword,
                    textInputAction: TextInputAction.go,
                    inputFormatters: const [_CodeLetters()],
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    onSubmitted: (_) => _ask(),
                    // The places under it show what is typed.
                    showCursor: false,
                    style:
                        const TextStyle(color: Color(0x00000000), fontSize: 28),
                    expands: true,
                    maxLines: null,
                    decoration: const InputDecoration(
                        isCollapsed: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none),
                  ),
                ),
              ),
            ]),
          ),
        ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: Semantics(
              liveRegion: true,
              child: Text(error,
                  style: NoorLook.small
                      .copyWith(fontSize: 13.5, color: NoorLook.ink)),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
          child: NoorPill(_busy ? 'One moment' : 'Ask to join',
              onTap: _busy ? null : _ask),
        ),
      ]);

  Widget _place(int i) {
    final text = _code.text;
    final here = _focus.hasFocus && i == text.length.clamp(0, 5);
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
          border: Border(
              bottom: BorderSide(color: NoorLook.ink, width: here ? 3 : 1.5))),
      child: Text(i < text.length ? text[i] : '',
          textScaler: TextScaler.noScaling,
          style: NoorLook.message.copyWith(fontSize: 28)),
    );
  }
}

/// Capitals and numbers only, six of them. A pasted invitation gives its code.
class _CodeLetters extends TextInputFormatter {
  const _CodeLetters();

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    var text = newValue.text;
    if (text.length > 12) {
      for (final word in RegExp(r'\b[A-Z0-9]{6}\b').allMatches(text)) {
        if (cleanRoomCode(word.group(0)!) case final code?) {
          text = code;
          break;
        }
      }
    }
    text = text.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    if (text.length > 6) text = text.substring(0, 6);
    return TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text, {this.top = 22});
  final String text;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, top, 20, 8),
        child: Semantics(
            header: true,
            child: Text(text, style: NoorLook.small.copyWith(fontSize: 13.5))),
      );
}

// ── Your name ───────────────────────────────────────────────────────────────

class _YourName extends ConsumerWidget {
  const _YourName();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(roomNameProvider);
    final uid = ref.read(roomProvider.notifier).uid;
    return SettingsRow(
      icon: NoorGlyph.edit,
      title: 'Your name',
      line: name.isNotEmpty
          ? name
          : uid.isEmpty
              ? 'What friends see'
              : guestName(uid),
      onTap: () => _showName(context),
    );
  }
}

void _showName(BuildContext context, {VoidCallback? then}) => _stage(context)
    ?.showSheet('**Your** name in rooms', (_) => _Name(then: then));

class _Name extends ConsumerStatefulWidget {
  const _Name({this.then});
  final VoidCallback? then;

  @override
  ConsumerState<_Name> createState() => _NameState();
}

class _NameState extends ConsumerState<_Name> {
  late final _name = TextEditingController(text: ref.read(roomNameProvider));
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = cleanRoomName(_name.text);
    if (name.isEmpty) {
      return setState(() => _error = 'Type a name first.');
    }
    HapticFeedback.mediumImpact();
    final then = widget.then;
    final renamed = ref.read(roomProvider.notifier).rename(name);
    _stage(context)?.closeSheet();
    await renamed;
    then?.call();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: NoorField(
              label: 'Your name',
              controller: _name,
              hint: 'What friends see',
              error: _error,
              most: kRoomNameMax,
              autofocus: true,
              capitals: TextCapitalization.words,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onDone: (_) => _save(),
            ),
          ),
          const SizedBox(height: 20),
          NoorPill('Save', filled: true, onTap: _save),
        ]),
      );
}

// ── Asking ──────────────────────────────────────────────────────────────────

class _Asking extends ConsumerWidget {
  const _Asking(this.name);
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsPage(
        title: 'Listen together',
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
            child: NoorHeading('**Asking $name**\nto let you in',
                style: NoorLook.message, balanced: false),
          ),
          const SizedBox(height: 44),
          Center(child: _Beat(name)),
          const SizedBox(height: 34),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text('You join as soon as $name says yes.',
                textAlign: TextAlign.center,
                style: NoorLook.small.copyWith(fontSize: 13.5)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
            child: NoorPill('Stop asking', onTap: () {
              HapticFeedback.selectionClick();
              ref.read(roomProvider.notifier).cancelKnock();
            }),
          ),
        ],
      );
}

/// The friend's letter, with a ring that turns to and fro while they decide.
class _Beat extends StatefulWidget {
  const _Beat(this.name);
  final String name;

  @override
  State<_Beat> createState() => _BeatState();
}

class _BeatState extends State<_Beat> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1200));
  late final _at = CurvedAnimation(parent: _c, curve: Curves.easeInOut);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 0;
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _at.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: SizedBox.square(
          dimension: 200,
          child: Stack(alignment: Alignment.center, children: [
            RepaintBoundary(
              child: RotationTransition(
                turns: Tween(begin: 0.0, end: 14 / 360).animate(_at),
                child: ScaleTransition(
                  scale: Tween(begin: 1.0, end: 1.12).animate(_at),
                  child: const NoorPicture(
                      shape: NoorShape.wave,
                      size: 200,
                      gap: 0,
                      fill: Color(0x00000000),
                      line: NoorLook.ink,
                      child: SizedBox.shrink()),
                ),
              ),
            ),
            NoorPicture(
              shape: NoorShape.wave,
              size: 140,
              fill: NoorLook.ink,
              child: Text(
                  widget.name.characters.firstOrNull?.toUpperCase() ?? '',
                  textScaler: TextScaler.noScaling,
                  style: NoorLook.message.copyWith(
                      fontSize: 52,
                      fontWeight: FontWeight.w500,
                      color: NoorLook.onInk)),
            ),
          ]),
        ),
      );
}

// ── In a room ───────────────────────────────────────────────────────────────

class _Together extends ConsumerWidget {
  const _Together({required this.state, required this.room});
  final RoomState state;
  final RoomSnapshot room;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rooms = ref.read(roomProvider.notifier);
    final leader = room.starName;
    final asked = rooms.askedToBeStar;
    final silent = ref.watch(roomSilentProvider);
    return SettingsPage(
      title: 'Listen together',
      action: NoorCircleButton(
          icon: NoorGlyph.leave,
          iconSize: 18,
          label: 'Leave the room',
          onTap: () {
            HapticFeedback.mediumImpact();
            rooms.leave();
          }),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: NoorHeading('**${room.members.length} people** listening',
              style: NoorLook.message),
        ),
        _People(state: state, room: room),
        _Code(room: room, label: 'Room code'),
        if (state.isStar) ...[
          _Requests(room),
          const SizedBox(height: 12),
          SettingsRow(
            icon: NoorGlyph.sync,
            title: 'Sync everyone',
            line: 'If someone hears it early or late',
            arrow: false,
            onTap: rooms.syncEveryone,
          ),
        ] else if (silent) ...[
          // Syncing and asking need the leader's phone, so they are not here.
          Semantics(
            liveRegion: true,
            child: SettingsNote(
                "$leader isn't answering. Their phone may be asleep or "
                'without internet. The music goes on when it is back.',
                top: 22),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
            child: NoorPill('Leave the room', onTap: () {
              HapticFeedback.mediumImpact();
              rooms.leave();
            }),
          ),
        ] else ...[
          SettingsNote(
              '$leader picks the songs. Tap any song to ask for it. '
              'Pause only stops your phone.',
              top: 22),
          const SizedBox(height: 8),
          SettingsRow(
            icon: NoorGlyph.sync,
            title: 'Sync now',
            line: 'Get back in step with $leader',
            arrow: false,
            onTap: () {
              rooms.syncNow();
              NoorToast.show(context, 'Back in step with $leader');
            },
          ),
          SettingsRow(
            icon: NoorGlyph.star,
            title: 'Ask to lead',
            line: asked ? 'Asked, $leader decides' : '$leader decides',
            arrow: false,
            live: true,
            onTap: asked ? null : rooms.askToBeStar,
          ),
        ],
        const _YourName(),
      ],
    );
  }
}

class _People extends ConsumerWidget {
  const _People({required this.state, required this.room});
  final RoomState state;
  final RoomSnapshot room;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.read(roomProvider.notifier).uid;
    final silent = ref.watch(roomSilentProvider);
    final many = room.members.length > 3;
    // You in second place, so you are in the middle of three.
    final others = room.members.where((m) => m.uid != me).toList();
    final you = room.members.where((m) => m.uid == me);
    final all = [...others.take(1), ...you, ...others.skip(1)];
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: box.maxWidth),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  for (final (i, m) in all.indexed) ...[
                    if (i > 0) const SizedBox(width: 18),
                    _Person(
                      name: m.uid == me ? 'You' : m.name,
                      leads: m.uid == room.starUid,
                      away: state.away.contains(m.uid) ||
                          (silent && m.uid == room.starUid),
                      size: m.uid == room.starUid
                          ? (many ? 78 : 92)
                          : (many ? 62 : 72),
                      onTap: state.isStar && m.uid != me
                          ? () {
                              HapticFeedback.selectionClick();
                              _stage(context)?.showSheet(
                                  '**${m.name.replaceAll('**', '')}**',
                                  (_) => _PersonSheet(m));
                            }
                          : null,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Person extends StatelessWidget {
  const _Person(
      {required this.name,
      required this.leads,
      required this.away,
      required this.size,
      required this.onTap});
  final String name;
  final bool leads, away;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final person = Opacity(
      opacity: away ? .5 : 1,
      child: SizedBox(
        width: MediaQuery.textScalerOf(context)
            .scale(size)
            .clamp(size, size * 1.4),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ExcludeSemantics(child: _face(name, size, leads: leads)),
          const SizedBox(height: 8),
          Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: NoorLook.row.copyWith(fontSize: 14)),
          Text(away ? 'away' : (leads ? 'leading' : 'listening'),
              maxLines: 1, style: NoorLook.small),
        ]),
      ),
    );
    return onTap == null
        ? MergeSemantics(child: person)
        : NoorTap(onTap: onTap, radius: 20, child: person);
  }
}

// ── Requests ────────────────────────────────────────────────────────────────

/// Who wants in, a song someone would like, someone who wants to lead.
class _Requests extends ConsumerStatefulWidget {
  const _Requests(this.room);
  final RoomSnapshot room;

  @override
  ConsumerState<_Requests> createState() => _RequestsState();
}

class _RequestsState extends ConsumerState<_Requests> {
  /// Answered, but the room has not heard of it yet: not shown twice.
  final _answered = <String>{};

  RoomNotifier get _rooms => ref.read(roomProvider.notifier);

  Future<void> _answer(String id, Future<void> Function() does) async {
    if (!_answered.add(id)) return;
    HapticFeedback.mediumImpact();
    if (mounted) setState(() {});
    await does();
    // Still there: it did not reach the room. It can be tried again.
    if (mounted) setState(() => _answered.remove(id));
  }

  void _choices(String title, String line,
          List<(NoorGlyph, String, String, VoidCallback)> rows) =>
      _stage(context)?.showSheet('**${title.replaceAll('**', '')}**',
          (_) => _Choices(line: line, rows: rows));

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final rows = <Widget>[];

    void add({
      required String id,
      required Widget picture,
      required String title,
      required String line,
      required (String, Future<void> Function()) yes,
      required (String, Future<void> Function()) no,
      required List<(NoorGlyph, String, String, Future<void> Function())> all,
    }) {
      if (_answered.contains(id)) return;
      rows.add(_Request(
        key: ValueKey(id),
        picture: picture,
        title: title,
        line: line,
        yes: (yes.$1, () => _answer(id, yes.$2)),
        no: (no.$1, () => _answer(id, no.$2)),
        onTap: () {
          HapticFeedback.selectionClick();
          _choices(title, line, [
            for (final (icon, name, what, does) in all)
              (icon, name, what, () => _answer(id, does)),
          ]);
        },
      ));
    }

    for (final k in room.knocks) {
      add(
        id: 'knock-${k.uid}',
        picture: _face(k.name, 46, fill: NoorLook.bar),
        title: k.name,
        line: 'wants to join',
        yes: ('Let ${k.name} in', () => _rooms.letIn(k)),
        no: ('Not now, ${k.name}', () => _rooms.notNow(k)),
        all: [
          (NoorGlyph.check, 'Let in', '', () => _rooms.letIn(k)),
          (NoorGlyph.close, 'Not now', '', () => _rooms.notNow(k)),
          (NoorGlyph.block, 'Block', '', () => _rooms.block(k.uid, k.name)),
        ],
      );
    }
    for (final a in room.asks) {
      final song = a.song;
      if (song != null && a.isSong) {
        add(
          id: a.id,
          picture: NoorSongPicture(url: song.thumbnailUrl),
          title: song.title,
          line: '${a.name} would like this',
          yes: (
            'Play ${song.title} next',
            () => _rooms.acceptSong(a, next: true)
          ),
          no: ('Decline ${song.title}', () => _rooms.decline(a)),
          all: [
            (
              NoorGlyph.playNext,
              'Play next',
              '',
              () => _rooms.acceptSong(a, next: true)
            ),
            (
              NoorGlyph.playLast,
              'Add to the end',
              '',
              () => _rooms.acceptSong(a, next: false)
            ),
            (NoorGlyph.close, 'Decline', '', () => _rooms.decline(a)),
          ],
        );
      } else if (!a.isSong) {
        // Handing over also takes the request away. Someone who left
        // meanwhile cannot lead: then only the request goes.
        Future<void> handOver() async {
          final them = room.members.where((m) => m.uid == a.uid).firstOrNull;
          if (them != null) await _rooms.handOver(them);
          await _rooms.decline(a);
        }

        add(
          id: a.id,
          picture: _face(a.name, 46, fill: NoorLook.bar),
          title: a.name,
          line: 'wants to lead',
          yes: ('Hand over to ${a.name}', handOver),
          no: ('Decline ${a.name}', () => _rooms.decline(a)),
          all: [
            (
              NoorGlyph.star,
              'Let ${a.name} lead',
              'You become a listener',
              handOver
            ),
            (NoorGlyph.close, 'Decline', '', () => _rooms.decline(a)),
          ],
        );
      }
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [const _Label('Requests'), ...rows]);
  }
}

class _Request extends StatelessWidget {
  const _Request({
    super.key,
    required this.picture,
    required this.title,
    required this.line,
    required this.yes,
    required this.no,
    required this.onTap,
  });
  final Widget picture;
  final String title, line;
  final (String, VoidCallback) yes, no;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 20),
        decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: NoorLook.line))),
        child: Row(children: [
          Expanded(
            child: NoorTap(
              onTap: onTap,
              radius: 14,
              child: Container(
                constraints: const BoxConstraints(minHeight: 73),
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  ExcludeSemantics(child: picture),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: NoorLook.row),
                          Text(line,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: NoorLook.small),
                        ]),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 8),
          NoorCircleButton(
              icon: NoorGlyph.close,
              iconSize: 18,
              size: 44,
              label: no.$1,
              onTap: no.$2),
          const SizedBox(width: 8),
          NoorCircleButton(
              icon: NoorGlyph.check,
              iconSize: 18,
              size: 44,
              label: yes.$1,
              filled: true,
              onTap: yes.$2),
        ]),
      );
}

class _Choices extends StatelessWidget {
  const _Choices({required this.line, required this.rows});
  final String line;
  final List<(NoorGlyph, String, String, VoidCallback)> rows;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child:
              Text(line, style: NoorLook.body.copyWith(color: NoorLook.soft)),
        ),
        for (final (icon, name, what, does) in rows)
          SettingsRow(
            icon: icon,
            title: name,
            line: what,
            arrow: false,
            onTap: () {
              _stage(context)?.closeSheet();
              does();
            },
          ),
      ]);
}

/// What whoever leads can do about someone.
class _PersonSheet extends ConsumerWidget {
  const _PersonSheet(this.person);
  final RoomMember person;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rooms = ref.read(roomProvider.notifier);
    return _Choices(line: 'Listening with you', rows: [
      (
        NoorGlyph.star,
        'Let ${person.name} lead',
        'You become a listener',
        () => unawaited(rooms.handOver(person))
      ),
      (
        NoorGlyph.leave,
        'Remove from the room',
        '',
        () => unawaited(rooms.remove(person.uid))
      ),
      (
        NoorGlyph.block,
        'Block',
        '',
        () => unawaited(rooms.block(person.uid, person.name))
      ),
    ]);
  }
}
