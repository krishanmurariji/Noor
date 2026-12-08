import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/room_provider.dart';
import '../services/rooms/room.dart';
import '../theme/noor_artwork.dart';
import '../theme/noor_palette.dart';
import '../theme/noor_song_card.dart';
import '../screens/upnext_screen.dart' show showQueueSheet;
import 'noor_toast.dart';
import 'room_capsule.dart';

/// The room, in the Queue sheet that rises from the bottom: the room's
/// name pill, everyone as circles, what plays now and what plays next.
/// (Starting and joining happen on the player's room pill itself; the
/// star's requests pop up in the middle of the screen.)
Future<void> showRoomSheet(BuildContext context) =>
    showQueueSheet(context, room: true);

const _share = MethodChannel('noor/share');

/// Sends the invite through the phone's share sheet (or copies it).
Future<void> shareRoomInvite(BuildContext context, RoomSnapshot room) async {
  final text = 'Listen with me on Noor · room ${room.code}\n'
      'Open Noor, tap the room button on the player and enter ${room.code}.';
  var shared = false;
  try {
    shared = await _share.invokeMethod<bool>(
            'text', {'text': text, 'title': 'Invite to ${room.name}'}) ??
        false;
  } catch (_) {}
  if (!shared) {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) NoorToast.show(context, 'Invite copied');
  }
}

// ── Pieces ────────────────────────────────────────────────────────────────

class _Grip extends StatelessWidget {
  const _Grip();
  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 40,
          height: 4,
          margin: const EdgeInsets.only(top: 10, bottom: 10),
          decoration: BoxDecoration(
              color: NoorTheme.of(context).soft,
              borderRadius: BorderRadius.circular(2)),
        ),
      );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(text,
      textAlign: TextAlign.center,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: noorSongTitleStyle(NoorTheme.of(context).ac, size: 28));
}

class _Button extends StatelessWidget {
  const _Button(this.label,
      {required this.onTap,
      this.filled = true,
      this.icon,
      this.danger = false});
  final String label;
  final VoidCallback? onTap;
  final bool filled;
  final bool danger;
  final IconData? icon;
  static const height = 48.0;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    final fg = danger
        ? const Color(0xFFB23A2E)
        : filled
            ? t.onAc
            : t.ac;
    return Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: Material(
        color: filled && !danger ? t.ac : Colors.transparent,
        shape: StadiumBorder(
            side: filled && !danger
                ? BorderSide.none
                : BorderSide(
                    color: danger ? fg.withValues(alpha: 0.6) : t.soft,
                    width: 0.8)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onTap!();
                },
          child: SizedBox(
            height: height,
            child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18, color: fg),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: fg,
                              fontSize: 14,
                              fontWeight: FontWeight.w600)),
                    ),
                  ),
                ]),
          ),
        ),
      ),
    );
  }
}

/// A round icon-only button (its name is read out and shows on a long
/// press), with an optional count on its corner.
class _IconAction extends StatelessWidget {
  const _IconAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.filled = false,
    this.danger = false,
    this.size = 46,
  });
  final double size;
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool filled;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    const red = Color(0xFFB23A2E);
    final fg = danger
        ? red
        : filled
            ? t.onAc
            : t.ac;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        enabled: onTap != null,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onTap!();
                },
          child: Opacity(
            opacity: onTap == null ? 0.4 : 1,
            child: Stack(clipBehavior: Clip.none, children: [
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: filled && !danger ? t.ac : null,
                  shape: BoxShape.circle,
                  border: filled && !danger
                      ? null
                      : Border.all(
                          color: danger ? red.withValues(alpha: 0.6) : t.soft,
                          width: 0.8),
                ),
                child: Icon(icon, size: size * 0.44, color: fg),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The room's name in a round bordered pill: edit (the star) and leave on
/// the right. Editing turns them into save and cancel. Swiped right, it
/// shows Sync and Share (and, for a listener, asking to be the star).
class RoomNamePill extends ConsumerStatefulWidget {
  const RoomNamePill({required this.room, required this.star});
  final RoomSnapshot room;
  final bool star;
  @override
  ConsumerState<RoomNamePill> createState() => _RoomNamePillState();
}

class _RoomNamePillState extends ConsumerState<RoomNamePill> {
  TextEditingController? _edit;
  bool _actions = false;

  @override
  void dispose() {
    _edit?.dispose();
    super.dispose();
  }

  /// This phone's own name in the room (the star's is also the room's).
  String _myName() {
    final saved = ref.read(roomNameProvider);
    if (saved.isNotEmpty) return cleanRoomName(saved);
    final uid = ref.read(roomProvider.notifier).uid;
    for (final m in widget.room.members) {
      if (m.uid == uid && m.name.isNotEmpty) return cleanRoomName(m.name);
    }
    return uid.isEmpty ? '' : guestName(uid);
  }

  void _save() {
    final c = _edit;
    if (c == null) return;
    final name = cleanRoomName(c.text);
    if (name.isNotEmpty && name != _myName()) {
      ref.read(roomProvider.notifier).rename(name);
    }
    setState(() => _edit = null);
    c.dispose();
  }

  void _cancel() {
    final c = _edit;
    setState(() => _edit = null);
    c?.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    final room = widget.room;
    final n = ref.read(roomProvider.notifier);
    ref.watch(roomNameProvider);
    final me = _myName();
    Widget round(IconData icon, String label, VoidCallback? onTap,
            {Key? key, bool danger = false, bool filled = false}) =>
        Padding(
          padding: const EdgeInsets.only(left: 6),
          child: SizedBox(
            width: 40,
            height: 40,
            child: _IconAction(
                key: key,
                icon: icon,
                label: label,
                onTap: onTap,
                danger: danger,
                filled: filled,
                size: 40),
          ),
        );

    final Widget row;
    if (_edit != null) {
      row = Row(children: [
        Expanded(
          child: TextField(
            key: const ValueKey('room-rename'),
            controller: _edit,
            autofocus: true,
            maxLength: kRoomNameMax,
            textCapitalization: TextCapitalization.words,
            onSubmitted: (_) => _save(),
            style: noorSongTitleStyle(t.ac, size: 22),
            decoration: const InputDecoration(
                isDense: true, counterText: '', border: InputBorder.none),
          ),
        ),
        round(Icons.check_rounded, 'Save the name', _save,
            key: const ValueKey('room-rename-save'), filled: true),
        round(Icons.close_rounded, 'Cancel', _cancel,
            key: const ValueKey('room-rename-cancel')),
      ]);
    } else if (_actions) {
      final asked = n.askedToBeStar;
      row = Row(children: [
        Expanded(
          child: Text('Code ${room.code}',
              style: TextStyle(
                  color: t.mute,
                  fontSize: 12.5,
                  letterSpacing: 1.5,
                  fontWeight: FontWeight.w700)),
        ),
        round(Icons.sync_rounded, widget.star ? 'Sync everyone' : 'Sync now',
            () {
          if (widget.star) {
            n.syncEveryone();
          } else {
            n.syncNow();
            NoorToast.show(context, 'Back in step with ${room.starName}');
          }
        },
            key: ValueKey(widget.star ? 'room-sync-all' : 'room-sync'),
            filled: true),
        round(Icons.share_rounded, 'Share the room',
            () => shareRoomInvite(context, room),
            key: const ValueKey('room-share')),
        if (!widget.star)
          round(
              asked ? Icons.star_rounded : Icons.star_outline_rounded,
              asked ? 'Asked to be the star' : 'Ask to be the star',
              asked ? null : n.askToBeStar,
              key: const ValueKey('room-ask-star')),
      ]);
    } else {
      final alone = room.members.length <= 1;
      row = Row(children: [
        Expanded(
          child: Text(me,
              key: const ValueKey('room-my-name'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: noorSongTitleStyle(t.ac, size: 24)),
        ),
        round(Icons.edit_outlined, 'Change your name',
            () => setState(() => _edit = TextEditingController(text: me)),
            key: const ValueKey('room-rename-edit')),
        // Alone in this phone's own room: leaving gives a fresh code.
        round(
            widget.star && alone
                ? Icons.autorenew_rounded
                : Icons.logout_rounded,
            widget.star && alone ? 'Get a new room code' : 'Leave the room',
            () {
          Navigator.of(context).maybePop();
          n.leave();
        }, key: const ValueKey('room-leave'), danger: true),
      ]);
    }
    return GestureDetector(
      key: const ValueKey('room-name-pill'),
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: _edit != null
          ? null
          : (d) {
              final v = d.primaryVelocity ?? 0;
              if (v > 150 && !_actions) setState(() => _actions = true);
              if (v < -150 && _actions) setState(() => _actions = false);
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        height: 54,
        padding: const EdgeInsets.fromLTRB(18, 0, 7, 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(27),
          border: Border.all(color: t.ac, width: 1),
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(
                  position: Tween(
                          begin: Offset(_actions ? -0.15 : 0.15, 0),
                          end: Offset.zero)
                      .animate(a),
                  child: child)),
          child: KeyedSubtree(
              key: ValueKey('${_edit != null}-$_actions'), child: row),
        ),
      ),
    );
  }
}

/// Everyone in the room as circles, the star first (in a gold ring), in
/// a row that scrolls. Tap one for their name; the star holds someone's
/// circle to make them the star, remove or block them.
class RoomMembersRow extends ConsumerStatefulWidget {
  const RoomMembersRow({super.key, required this.room, required this.state});
  final RoomSnapshot room;
  final RoomState state;

  @override
  ConsumerState<RoomMembersRow> createState() => _RoomMembersRowState();
}

class _RoomMembersRowState extends ConsumerState<RoomMembersRow> {
  String? _named;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    final room = widget.room;
    final s = widget.state;
    final me = ref.read(roomProvider.notifier).uid;
    final all = [
      ...room.members.where((m) => m.uid == room.starUid),
      ...room.members.where((m) => m.uid != room.starUid),
    ];
    return SizedBox(
      height: 44,
      child: ListView.separated(
        key: const ValueKey('room-members-row'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: all.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final m = all[i];
          final star = m.uid == room.starUid;
          final away = s.away.contains(m.uid);
          final open = _named == m.uid;
          final name = m.uid == me ? 'You' : m.name;
          return Center(
            child: GestureDetector(
              key: ValueKey('room-member-${m.uid}'),
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _named = open ? null : m.uid);
              },
              onLongPress: s.isStar && m.uid != me
                  ? () => showMemberActions(context, ref, m)
                  : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                height: 40,
                padding: EdgeInsets.fromLTRB(2, 2, open ? 12 : 2, 2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: t.faint, width: 1),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Opacity(
                      opacity: away ? 0.4 : 1,
                      child: RoomAvatar(member: m, size: 34, star: star)),
                  if (open) ...[
                    const SizedBox(width: 8),
                    Text('$name${star ? ' ★' : ''}${away ? ' · away' : ''}',
                        style: TextStyle(
                            color: t.ac,
                            fontSize: 13,
                            fontWeight: FontWeight.w600)),
                  ],
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Make the star, remove or block someone (the star, from a circle on the
/// player's room pill).
void showMemberActions(BuildContext context, WidgetRef ref, RoomMember m) {
  final t = NoorTheme.of(context);
  final n = ref.read(roomProvider.notifier);
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: t.bg,
    shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: t.ac, width: 0.8)),
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Grip(),
              _Heading(m.name),
              const SizedBox(height: 16),
              _Button('Make ${m.name} the star', icon: Icons.star_rounded,
                  onTap: () {
                Navigator.pop(c);
                n.handOver(m);
              }),
              const SizedBox(height: 10),
              _Button('Remove from the room', filled: false, onTap: () {
                Navigator.pop(c);
                n.remove(m.uid);
              }),
              const SizedBox(height: 10),
              _Button('Block', danger: true, filled: false, onTap: () {
                Navigator.pop(c);
                n.block(m.uid, m.name);
              }),
            ]),
      ),
    ),
  );
}

// ── Requests: a pop-up in the middle of the screen ─────────────────────────

/// The star's waiting requests (someone wants in, a song, the star) in a
/// pop-up in the middle of the screen, to approve or turn down there and
/// then. Closes by itself once nothing is left.
Future<void> showRoomRequests(BuildContext context) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close the requests',
    barrierColor: Colors.black.withValues(alpha: 0.35),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (context, _, __) => const _RequestsDialog(),
    transitionBuilder: (context, a, _, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(
          scale: Tween(begin: 0.92, end: 1.0)
              .animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)),
          child: child),
    ),
  );
}

class _RequestsDialog extends ConsumerWidget {
  const _RequestsDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NoorTheme.of(context);
    final s = ref.watch(roomProvider);
    final room = s.room;
    final n = ref.read(roomProvider.notifier);
    final empty =
        room == null || !s.isStar || (room.knocks.isEmpty && room.asks.isEmpty);
    if (empty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Navigator.of(context).maybePop();
      });
      return const SizedBox.shrink();
    }

    Widget item({
      required Widget lead,
      required String title,
      required String sub,
      required List<Widget> actions,
      bool script = false,
    }) =>
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: t.ac, width: 1)),
          child: Row(children: [
            lead,
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: script
                            ? noorSongTitleStyle(t.ac, size: 18)
                            : TextStyle(
                                color: t.ac,
                                fontSize: 14,
                                fontWeight: FontWeight.w600)),
                    Text(sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: t.mute, fontSize: 11.5)),
                  ]),
            ),
            ...actions,
          ]),
        );
    Widget act(IconData icon, String label, VoidCallback onTap,
            {bool filled = false, bool danger = false}) =>
        Padding(
          padding: const EdgeInsets.only(left: 6),
          child: _IconAction(
              icon: icon,
              label: label,
              onTap: onTap,
              filled: filled,
              danger: danger,
              size: 38),
        );

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Material(
          color: t.bg,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
              side: BorderSide(color: t.ac, width: 1)),
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth: 520,
                maxHeight: MediaQuery.sizeOf(context).height * 0.7),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Requests',
                        textAlign: TextAlign.center,
                        style: noorSongTitleStyle(t.ac, size: 28)),
                    const SizedBox(height: 14),
                    for (final k in room.knocks)
                      item(
                        lead: RoomAvatar(
                            member: RoomMember(k.uid, k.name, k.at, k.at),
                            size: 40),
                        title: k.name,
                        sub: 'wants to join',
                        actions: [
                          act(Icons.block_rounded, 'Block this phone',
                              () => n.block(k.uid, k.name),
                              danger: true),
                          act(Icons.close_rounded, 'Not now',
                              () => n.notNow(k)),
                          act(Icons.check_rounded, 'Let in', () => n.letIn(k),
                              filled: true),
                        ],
                      ),
                    for (final a in room.asks.where((a) => a.isSong))
                      item(
                        script: true,
                        lead: ClipOval(
                            child: SizedBox(
                                width: 40,
                                height: 40,
                                child: NoorArtwork(url: a.song!.thumbnailUrl))),
                        title: a.song!.title,
                        sub: '${a.name} would like this',
                        actions: [
                          act(Icons.close_rounded, 'Decline',
                              () => n.decline(a)),
                          act(Icons.playlist_add_rounded, 'Add to the end',
                              () => n.acceptSong(a, next: false)),
                          act(Icons.playlist_play_rounded, 'Play next',
                              () => n.acceptSong(a, next: true),
                              filled: true),
                        ],
                      ),
                    for (final a in room.asks.where((a) => !a.isSong))
                      item(
                        lead: RoomAvatar(
                            member: RoomMember(a.uid, a.name, a.at, a.at),
                            size: 40),
                        title: '${a.name} asks to be the star',
                        sub: "You'd become a listener",
                        actions: [
                          act(Icons.close_rounded, 'Decline',
                              () => n.decline(a)),
                          act(Icons.star_rounded, 'Hand over', () {
                            final m = room.members.where((m) => m.uid == a.uid);
                            if (m.isNotEmpty) n.handOver(m.first);
                            n.decline(a);
                          }, filled: true),
                        ],
                      ),
                    TextButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        child: Text('Later',
                            style: TextStyle(color: t.mute, fontSize: 13))),
                  ]),
            ),
          ),
        ),
      ),
    );
  }
}
