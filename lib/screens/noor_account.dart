import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/account_provider.dart';
import '../services/account.dart';
import '../services/ytmusic_service.dart' show sizedImage;
import '../theme/noor_icons.dart';
import '../theme/noor_look.dart';
import '../theme/noor_shapes.dart';
import '../widgets/noor3/google_button.dart';
import '../widgets/noor3/noor_buttons.dart';
import '../widgets/noor3/noor_heading.dart';
import '../widgets/noor3/noor_picture.dart';
import '../widgets/noor3/noor_tap.dart';
import '../widgets/noor_toast.dart';
import 'noor_settings.dart';
import 'noor_stage_scope.dart';

/// How it stands with the account, in one line.
String accountLine(AccountStep step) => switch (step) {
      AccountStep.syncing => 'Comparing with your account…',
      AccountStep.upToDate => 'Everything is up to date',
      AccountStep.waiting => 'Goes on when there is internet',
      AccountStep.failed => 'Your account could not be reached',
      _ => '',
    };

/// Their photo, else the first letter of their name.
class _Face extends StatelessWidget {
  const _Face(this.who, {required this.size, this.gap});
  final AccountPerson who;
  final double size;
  final double? gap;

  @override
  Widget build(BuildContext context) {
    final photo = who.photo.isEmpty ? '' : sizedImage(who.photo, 400);
    return NoorPicture(
      shape: NoorShape.wave,
      size: size,
      gap: gap,
      fill: NoorLook.ink,
      icon: NoorGlyph.person,
      url: photo,
      child: photo.isNotEmpty || who.letter.isEmpty
          ? null
          : Text(who.letter,
              textScaler: TextScaler.noScaling,
              style: NoorLook.row.copyWith(
                  fontSize: size * .3, height: 1.1, color: NoorLook.onInk)),
    );
  }
}

/// The first box of Settings: who is signed in, or why to do it.
class NoorAccountBox extends ConsumerWidget {
  const NoorAccountBox({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(accountsProvider)) return const SizedBox.shrink();
    final account = ref.watch(accountProvider);
    if (account.step == AccountStep.unknown) return const SizedBox.shrink();
    final box = BoxDecoration(
        color: NoorLook.raised, borderRadius: BorderRadius.circular(28));
    final who = account.person;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: who == null
          ? Container(
              padding: const EdgeInsets.all(20),
              decoration: box,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    NoorHeading('**Log in** to keep your music on every phone',
                        style: NoorLook.section
                            .copyWith(fontSize: 22, height: 28 / 22)),
                    const SizedBox(height: 6),
                    const Text(
                        'Your liked songs, playlists, albums and artists are '
                        'only on this phone now.',
                        style: NoorLook.small),
                    const SizedBox(height: 16),
                    const NoorGoogleButton(),
                  ]),
            )
          : NoorTap(
              onTap: () {
                HapticFeedback.selectionClick();
                Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const NoorAccount()));
              },
              radius: 28,
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                decoration: box,
                child: Row(children: [
                  _Face(who, size: 58),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(who.name.isEmpty ? 'Your account' : who.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NoorLook.section.copyWith(
                                  fontSize: 22,
                                  height: 28 / 22,
                                  fontWeight: NoorLook.strong)),
                          Text(accountLine(account.step),
                              style: NoorLook.small),
                        ]),
                  ),
                  const NoorIcon(NoorGlyph.forward,
                      size: 18, color: NoorLook.ink),
                ]),
              ),
            ),
    );
  }
}

/// "Your account": what is kept with it, and how to leave.
class NoorAccount extends ConsumerWidget {
  const NoorAccount({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountProvider);
    // Signed out from here, or from another phone.
    ref.listen(accountProvider.select((a) => a.person == null), (_, gone) {
      final page = ModalRoute.of(context);
      if (gone && page != null && page.isActive) {
        page.isCurrent
            ? Navigator.pop(context)
            : Navigator.of(context).removeRoute(page);
      }
    });
    final who = account.person;
    if (who == null) {
      return const SettingsPage(title: 'Your account', children: []);
    }
    final stage = NoorStageScope.of(context) ?? NoorStageScope.showing;
    final stuck = account.step == AccountStep.failed ||
        account.step == AccountStep.waiting;
    return SettingsPage(title: 'Your account', children: [
      const SizedBox(height: 26),
      Center(child: _Face(who, size: 164, gap: 18)),
      const SizedBox(height: 14),
      if (who.name.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Semantics(
            header: true,
            child: Text(who.name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: NoorLook.message.copyWith(
                    fontSize: 32,
                    height: 38 / 32,
                    fontWeight: NoorLook.strong)),
          ),
        ),
      const SizedBox(height: 4),
      Semantics(
        liveRegion: true,
        child: Text(accountLine(account.step),
            textAlign: TextAlign.center,
            style: NoorLook.small.copyWith(fontSize: 13.5)),
      ),
      if (stuck)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Center(
              child: NoorPill('Try again',
                  onTap: () => ref.read(accountProvider.notifier).sync())),
        ),
      const SizedBox(height: 18),
      const SettingsRow(
          icon: NoorGlyph.heart,
          title: 'Liked songs and playlists',
          line: 'Kept in your account'),
      const SettingsRow(
          icon: NoorGlyph.singers,
          title: 'Artists and albums',
          line: 'Kept in your account'),
      const SettingsRow(
          icon: NoorGlyph.history,
          title: 'History',
          line: 'Stays on this phone'),
      SettingsRow(
        icon: NoorGlyph.trash,
        title: 'Delete my account',
        line: 'And everything that is kept in it',
        onTap: () => stage?.showSheet(
            '**Delete** your account?', (_) => const _Delete()),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
        child: NoorPill('Sign out',
            onTap: () => stage?.showSheet(
                '**Sign out** of Noor?', (_) => const _SignOut())),
      ),
    ]);
  }
}

class _SignOut extends ConsumerWidget {
  const _SignOut();

  Future<void> _go(BuildContext context, WidgetRef ref) async {
    HapticFeedback.mediumImpact();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final account = ref.read(accountProvider.notifier);
    NoorStageScope.showing?.closeSheet();
    await account.signOut();
    if (overlay != null && overlay.mounted) {
      NoorToast.showIn(overlay, 'Signed out');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SettingsNote(
            'Your music stays on this phone and in your account.',
            top: 0),
        SettingsButtons(
          first: ('Sign out', () => _go(context, ref)),
          second: ('Stay', () => NoorStageScope.showing?.closeSheet()),
        ),
      ]);
}

class _Delete extends ConsumerWidget {
  const _Delete();

  Future<void> _go(BuildContext context, WidgetRef ref) async {
    HapticFeedback.mediumImpact();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final account = ref.read(accountProvider.notifier);
    NoorStageScope.showing?.closeSheet();
    final done = await account.delete();
    if (overlay != null && overlay.mounted) {
      NoorToast.showIn(
          overlay,
          done
              ? 'Your account is deleted'
              : 'That did not work. Try again with internet');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SettingsNote(
            'What is kept in your account is deleted and cannot come back. '
            'Your music on this phone stays. Other phones are signed out and '
            'keep theirs.',
            top: 0),
        SettingsButtons(
          first: ('Delete it', () => _go(context, ref)),
          second: ('Keep it', () => NoorStageScope.showing?.closeSheet()),
        ),
      ]);
}
