import 'package:cached_network_image/cached_network_image.dart';
import '../widgets/noor_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../app_version.dart';
import '../platform.dart';
import '../services/launch_requests.dart';
import '../services/audio_handler.dart';
import '../services/audio_quality.dart';
import '../services/equalizer_settings.dart';
import '../services/updater.dart';
import '../widgets/equalizer_sheet.dart';
import '../widgets/settings_motion.dart';
import '../providers/daily_provider.dart';
import '../providers/listening_provider.dart';
import '../providers/gesture_settings_provider.dart';
import '../providers/library_provider.dart';
import '../theme/noor_palette.dart';
import '../theme/noor_search_button.dart';
import '../theme/noor_song_card.dart';
import 'mini_player.dart';
import 'playback_log_screen.dart';

/// Settings, in Noor's own look: a script title, sections between thin
/// lines that arrive one after another, and cards with a thin copper
/// outline.
///
///  * Sound: song quality (a gliding selector) and the equalizer.
///  * Gestures: switch off any gesture that has another way in; each glyph
///    acts its gesture out.
///  * Voice & launch, Library, Updates (Android), Support.
///  * About: the logo and the real version of this build.
///  * Crafted by: the developer.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key, this.soundOnly = false});

  /// Opened from the player: only what concerns the song playing (quality
  /// and equalizer). From Home: everything.
  final bool soundOnly;

  Future<void> _open(BuildContext context, String url) async {
    if (!await launchUrl(Uri.parse(url),
        mode: LaunchMode.externalApplication)) {
      if (context.mounted) {
        NoorToast.show(context, 'Could not open the link');
      }
    }
  }

  Future<void> _clearHistory(BuildContext context, WidgetRef ref) async {
    final t = NoorTheme.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: t.bg,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
            side: BorderSide(color: t.ac, width: 0.8)),
        title: Text('Clear your history?',
            style: noorSongTitleStyle(t.ac, size: 24)),
        content: Text(
            'Every song leaves My History. Your favorites, playlists and saved songs remain untouched.',
            style: TextStyle(color: t.mute)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Keep', style: TextStyle(color: t.mute))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Clear',
                  style: TextStyle(color: t.ac, fontWeight: FontWeight.w700))),
        ],
      ),
    );
    if (ok != true) return;
    // The message on Home comes from what was listened to: that goes too. All
    // three are at hand before the first wait, so leaving Settings meanwhile
    // does not keep any of it.
    final listening = ref.read(listeningProvider.notifier);
    final daily = ref.read(dailyProvider.notifier);
    await ref.read(historyProvider.notifier).clear();
    await listening.clear();
    await daily.clear();
    if (context.mounted) {
      NoorToast.show(context, 'History cleared');
    }
  }

  /// How to use Noor by voice: what to say, and the Bixby quick command.
  void _voiceHelp(BuildContext context) {
    final t = NoorTheme.of(context);
    Widget say(String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text('“$text”',
              style: TextStyle(
                  color: t.ac, fontSize: 14, fontWeight: FontWeight.w600)),
        );
    Widget note(String text) => Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: Text(text,
              style: TextStyle(color: t.mute, fontSize: 12.5, height: 1.35)),
        );
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: t.bg,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          side: BorderSide(color: t.ac, width: 0.8)),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(
                child: Text('Voice commands',
                    style: noorSongTitleStyle(t.ac, size: 26))),
            const SizedBox(height: 10),
            const _Section('Google Assistant or Gemini'),
            say('Play Kesariya on Noor'),
            say('Play my favorites on Noor'),
            say('Shuffle my Road Trip playlist on Noor'),
            say('Play my history on Noor'),
            say('Play music on Noor'),
            note(
                'Google Assistant sends these straight to Noor. Gemini only plays '
                'songs in its own partner apps, so with Gemini say “Open Noor”: with '
                '“$kResumeOnLaunch” on, Noor carries on playing. While a song '
                'plays, “pause”, “next song” and “previous song” work with any assistant.'),
            const SizedBox(height: 14),
            const _Section('Bixby'),
            note(
                'Bixby only plays music in its partner apps, so it asks for Spotify. '
                'Instead, make a quick command: Bixby settings → Quick commands → add '
                '“Noor” with the action “Open Noor”, and turn on “$kResumeOnLaunch” '
                'above. Saying “Noor” then opens Noor and carries on playing.'),
            const SizedBox(height: 14),
            const _Section('Shortcuts'),
            note(
                'Hold the Noor icon on the home screen for Play, Favorites and '
                'History. Drag one onto the home screen to keep it there.'),
          ]),
        ),
      ),
    );
  }

  @override
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NoorTheme.of(context);
    final on = ref.watch(gestureSettingsProvider);
    final top = MediaQuery.paddingOf(context).top;
    var step = 0;
    Widget reveal(Widget w) => SettingsReveal(index: step++, child: w);

    return Scaffold(
      backgroundColor: t.bg,
      body: Stack(
        children: [
          ListView(
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.fromLTRB(20, top + 14, 20, 140),
            children: [
              // ── Header ───────────────────────────────────────────────────
              SizedBox(
                height: kNoorHeaderSize,
                child: Row(children: [
                  NoorCircleIconButton(
                    icon: Icons.arrow_back_rounded,
                    label: 'Back',
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                      child: Text(soundOnly ? 'Sound' : 'Settings',
                          style: noorSongTitleStyle(t.ac, size: 32))),
                  const NoorLogo(),
                ]),
              ),
              const SizedBox(height: 26),

              // ── Sound ────────────────────────────────────────────────────
              reveal(Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!soundOnly) const _Section('Sound'),
                    const SoundSettingsCard(),
                  ])),
              const SizedBox(height: 26),

              if (!soundOnly) ...[
                // ── Gestures ─────────────────────────────────────────────────
                reveal(Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _Section('Gestures'),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
                        child: Text(
                            'Every gesture has a quieter alternative, a button or a tap. '
                            'Silence any you meet by accident.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: t.mute, fontSize: 12.5, height: 1.4)),
                      ),
                      _Card(children: [
                        for (final g in NoorGesture.values)
                          _Row(
                            key: ValueKey('gesture-${g.name}'),
                            leading: GestureGlyph(
                              icon: switch (g) {
                                NoorGesture.bottomCardSwipe =>
                                  Icons.swap_horiz_rounded,
                                NoorGesture.bottomCardSwipeUp =>
                                  Icons.north_rounded,
                                NoorGesture.homeSwipeDownSearch =>
                                  Icons.south_rounded,
                                NoorGesture.playerRecordSwipe =>
                                  Icons.album_outlined,
                                NoorGesture.songCardSwipe => Icons.west_rounded,
                              },
                              motion: switch (g) {
                                NoorGesture.bottomCardSwipe =>
                                  GlyphMotion.sideways,
                                NoorGesture.bottomCardSwipeUp => GlyphMotion.up,
                                NoorGesture.homeSwipeDownSearch =>
                                  GlyphMotion.down,
                                NoorGesture.playerRecordSwipe =>
                                  GlyphMotion.spin,
                                NoorGesture.songCardSwipe => GlyphMotion.left,
                              },
                              on: on.contains(g),
                              order: g.index,
                            ),
                            dim: !on.contains(g),
                            title: g.title,
                            subtitle: g.subtitle,
                            trailing: NoorToggle(
                              value: on.contains(g),
                              label: g.title,
                              onChanged: (v) => ref
                                  .read(gestureSettingsProvider.notifier)
                                  .set(g, v),
                            ),
                            onTap: () => ref
                                .read(gestureSettingsProvider.notifier)
                                .set(g, !on.contains(g)),
                          ),
                      ]),
                    ])),
                const SizedBox(height: 26),

                // ── Voice & launch ───────────────────────────────────────────
                reveal(Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _Section('Voice & launch'),
                      _Card(children: [
                        _Row(
                          icon: Icons.play_circle_outline_rounded,
                          title: kResumeOnLaunch,
                          subtitle:
                              'Your last song picks up the moment Noor opens',
                          trailing: NoorToggle(
                            value: ref.watch(playOnOpenProvider),
                            label: kResumeOnLaunch,
                            onChanged: (v) =>
                                ref.read(playOnOpenProvider.notifier).set(v),
                          ),
                          onTap: () => ref
                              .read(playOnOpenProvider.notifier)
                              .set(!ref.read(playOnOpenProvider)),
                        ),
                        if (isAndroid)
                          _Row(
                            icon: Icons.mic_none_rounded,
                            title: 'Voice control',
                            subtitle: 'Ask Google Assistant, Gemini or Bixby',
                            onTap: () => _voiceHelp(context),
                          ),
                      ]),
                    ])),
                const SizedBox(height: 26),

                // ── Library ──────────────────────────────────────────────────
                reveal(Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _Section('Library'),
                      _Card(children: [
                        _Row(
                          icon: Icons.history_rounded,
                          title: 'Clear listening history',
                          subtitle:
                              'A fresh start. Favorites and playlists remain',
                          onTap: () => _clearHistory(context, ref),
                        ),
                        _Row(
                          icon: Icons.shield_outlined,
                          title: 'Fallback sources',
                          subtitle:
                              'Your own servers, called upon if the music server falters',
                          onTap: () => showBackupSourcesDialog(context),
                        ),
                      ]),
                    ])),
                const SizedBox(height: 26),

                // ── Updates (Android: Noor installs its own new versions) ────
                if (isAndroid) ...[
                  reveal(Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _Section('Updates'),
                        _Card(children: [
                          const _UpdateRow(),
                          _Row(
                            icon: Icons.system_update_alt_rounded,
                            title: 'Automatic updates',
                            subtitle:
                                'New versions arrive quietly over Wi-Fi and install while the music rests',
                            trailing: NoorToggle(
                              value: ref.watch(updaterProvider).auto,
                              label: 'Automatic updates',
                              onChanged: (v) =>
                                  ref.read(updaterProvider.notifier).setAuto(v),
                            ),
                            onTap: () => ref
                                .read(updaterProvider.notifier)
                                .setAuto(!ref.read(updaterProvider).auto),
                          ),
                        ]),
                      ])),
                  const SizedBox(height: 26),
                ],

                // ── Support ──────────────────────────────────────────────────
                reveal(Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _Section('Support'),
                      _Card(children: [
                        _Row(
                          icon: Icons.receipt_long_outlined,
                          title: 'Playback log',
                          subtitle:
                              'A detailed record of the player, ready to share if something falters',
                          onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const PlaybackLogScreen())),
                        ),
                      ]),
                    ])),
                const SizedBox(height: 26),

                // ── About ────────────────────────────────────────────────────
                reveal(Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _Section('About'),
                      _Card(
                        padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
                        children: [
                          Column(children: [
                            const NoorLogo(size: 84),
                            const SizedBox(height: 8),
                            Text('Noor',
                                style: noorSongTitleStyle(t.ac, size: 34)),
                            const SizedBox(height: 2),
                            Text('Music in a warm light',
                                style:
                                    TextStyle(color: t.mute, fontSize: 12.5)),
                            const SizedBox(height: 12),
                            _BuildDetails(onCopy: () {
                              Clipboard.setData(
                                  ClipboardData(text: AppVersion.label));
                              NoorToast.show(context, 'Build details copied');
                            }),
                          ]),
                        ],
                      ),
                    ])),
                const SizedBox(height: 26),

                // ── The maker ────────────────────────────────────────────────
                reveal(Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _Section('Crafted by'),
                      _MakerCard(open: (url) => _open(context, url)),
                    ])),
              ],
            ],
          ),
          const Positioned(left: 0, right: 0, bottom: 0, child: MiniPlayer()),
        ],
      ),
    );
  }
}

/// The name of the "play when Noor opens" setting, used in Settings and in
/// the voice help.
const kResumeOnLaunch = 'Resume on launch';

/// The version of this build, in a thin pill; a long press copies it (for a
/// bug report).
class _BuildDetails extends StatelessWidget {
  const _BuildDetails({required this.onCopy});
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return Semantics(
      hint: 'Long press to copy',
      child: GestureDetector(
        onLongPress: () {
          HapticFeedback.mediumImpact();
          onCopy();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: t.soft, width: 0.8),
          ),
          child: Text(AppVersion.label,
              key: const ValueKey('app-version'),
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: t.ac, fontSize: 12, fontWeight: FontWeight.w600)),
        ),
      ),
    );
  }
}

/// The developer: a portrait in a ring of light, the name in Noor's script,
/// the role, and the ways to reach them.
class _MakerCard extends StatelessWidget {
  const _MakerCard({required this.open});
  final void Function(String url) open;

  static const linkedIn = 'https://www.linkedin.com/in/krishan-murari/';
  static const gitHub = 'https://github.com/krishanmurariji';

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return _Card(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      children: [
        Column(key: const ValueKey('maker'), children: [
          const MakerPortrait(
            image: CachedNetworkImageProvider(
                'https://avatars.githubusercontent.com/Krishan-Vineforce?size=200'),
          ),
          const SizedBox(height: 12),
          Text('Krishan Murari',
              textAlign: TextAlign.center,
              style: noorSongTitleStyle(t.ac, size: 26)),
          const SizedBox(height: 2),
          Text('DESIGNER  ·  DEVELOPER',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: t.mute,
                  fontSize: 10.5,
                  letterSpacing: 2.2,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          Text(
              'Noor is designed and built with care, one detail at a time. '
              'Ideas and kind words are always welcome.',
              textAlign: TextAlign.center,
              style: TextStyle(color: t.mute, fontSize: 12.5, height: 1.45)),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              _LinkButton(
                  icon: FontAwesomeIcons.linkedinIn,
                  label: 'LinkedIn',
                  onTap: () => open(linkedIn)),
              _LinkButton(
                  icon: FontAwesomeIcons.github,
                  label: 'GitHub',
                  onTap: () => open(gitHub)),
            ],
          ),
        ]),
      ],
    );
  }
}

/// The song quality setting (kept on the phone, and told to the player).
class SoundQualityNotifier extends StateNotifier<SoundQuality> {
  SoundQualityNotifier(this._handler) : super(SoundQuality.auto) {
    SharedPreferences.getInstance().then((p) {
      final v = p.getString(kSoundQualityKey);
      if (mounted) {
        state = SoundQuality.values
            .firstWhere((q) => q.name == v, orElse: () => SoundQuality.auto);
      }
    }).catchError((_) {});
  }

  final NebulaAudioHandler? _handler;

  Future<void> set(SoundQuality q) async {
    state = q;
    final h = _handler;
    if (h != null) {
      await h.setSoundQuality(q);
      return;
    }
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(kSoundQualityKey, q.name);
    } catch (_) {}
  }
}

final soundQualityProvider =
    StateNotifierProvider<SoundQualityNotifier, SoundQuality>((ref) {
  NebulaAudioHandler? h;
  try {
    h = ref.read(audioHandlerProvider);
  } catch (_) {}
  return SoundQualityNotifier(h);
});

/// Song quality (a selector with a gliding highlight) and, on Android, the
/// equalizer: a section of Settings, and on its own the panel the player's
/// settings button opens.
class SoundSettingsCard extends ConsumerWidget {
  const SoundSettingsCard({super.key});

  static const _bars = {
    SoundQuality.auto: 4,
    SoundQuality.high: 5,
    SoundQuality.low: 2,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = ref.watch(soundQualityProvider);
    return _Card(children: [
      QualitySelector(
        key: const ValueKey('quality-selector'),
        choices: [
          for (final c in SoundQuality.values)
            QualityChoice(
              id: c.name,
              label: c.label,
              detail: c.detail,
              bars: _bars[c]!,
              adaptive: c == SoundQuality.auto,
            ),
        ],
        selected: q.index,
        onSelect: (i) =>
            ref.read(soundQualityProvider.notifier).set(SoundQuality.values[i]),
      ),
      if (isAndroid)
        _Row(
          icon: Icons.tune_rounded,
          title: 'Equalizer',
          subtitle: (ref.watch(systemEqualizerProvider).valueOrNull ?? false)
              ? 'Your phone\'s own equalizer · also on the record player\'s knob'
              : ref.watch(equalizerProvider).on
                  ? '${ref.watch(equalizerProvider).preset} · shape the sound to your taste'
                  : 'Off · shape the sound to your taste',
          onTap: () => showEqualizer(context),
        ),
    ]);
  }
}

/// The player's settings: a panel rising over the player with just what
/// concerns the song playing (quality, equalizer), not the whole Settings.
Future<void> showSoundSettings(BuildContext context) {
  final t = NoorTheme.of(context);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: t.bg,
    isScrollControlled: true,
    shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        side: BorderSide(color: t.ac, width: 0.8)),
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
                color: t.soft, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(height: 14),
          Text('Sound', style: noorSongTitleStyle(t.ac, size: 26)),
          const SizedBox(height: 12),
          const SoundSettingsCard(),
        ]),
      ),
    ),
  );
}

/// "Software update": what this build is, what is on offer, and the one
/// action for the next step, with the halo acting out each stage (checking,
/// downloading, ready, done) and a bar filling while a download runs.
class _UpdateRow extends ConsumerWidget {
  const _UpdateRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NoorTheme.of(context);
    final u = ref.watch(updaterProvider);
    final n = ref.read(updaterProvider.notifier);
    final mine =
        n.currentBuild > 0 ? 'Build #${n.currentBuild}' : 'Development build';
    final next = u.info?.build;
    void download() =>
        n.download(u.info!).then((ok) => ok ? n.install() : null);
    final (HaloState halo, String subtitle, String? action, VoidCallback? go) =
        switch (u.phase) {
      UpdatePhase.idle => (HaloState.idle, mine, 'Check', n.check),
      UpdatePhase.checking => (
          HaloState.busy,
          '$mine · looking for something new…',
          null,
          null
        ),
      UpdatePhase.upToDate => (
          HaloState.done,
          '$mine · you have the latest',
          'Check',
          n.check
        ),
      UpdatePhase.available => (
          HaloState.offer,
          'Build #$next has arrived',
          'Download',
          download
        ),
      UpdatePhase.downloading => (
          HaloState.progress,
          'Downloading build #$next · ${(u.progress * 100).round()}%',
          null,
          null
        ),
      UpdatePhase.ready => (
          HaloState.offer,
          u.message ?? 'Build #$next is ready to install',
          'Install',
          n.install
        ),
      UpdatePhase.installing => (
          HaloState.busy,
          'Installing build #$next…',
          null,
          null
        ),
      UpdatePhase.needsPermission => (
          HaloState.problem,
          'Allow Noor to install its updates, then return here',
          'Allow',
          n.allowInstalls
        ),
      UpdatePhase.failed => (
          HaloState.problem,
          u.message ?? 'Something went wrong.',
          'Retry',
          n.check
        ),
    };
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final d = Duration(milliseconds: still ? 0 : 300);
    return Column(key: const ValueKey('check-updates'), children: [
      _Row(
        leading: UpdateHalo(state: halo, progress: u.progress),
        title: 'Software update',
        subtitle: subtitle,
        animateSubtitle: true,
        trailing: UpdateAction(label: action, onTap: go),
        onTap: go ?? () {},
      ),
      AnimatedSize(
        duration: d,
        curve: Curves.easeOutCubic,
        child: u.phase == UpdatePhase.downloading
            ? Padding(
                padding: const EdgeInsets.fromLTRB(64, 0, 18, 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: u.progress.clamp(0.0, 1.0)),
                    duration: d,
                    builder: (_, v, __) => LinearProgressIndicator(
                      key: const ValueKey('update-progress'),
                      value: v,
                      minHeight: 3,
                      color: t.ac,
                      backgroundColor: t.faint,
                    ),
                  ),
                ),
              )
            : const SizedBox(width: double.infinity),
      ),
    ]);
  }
}

/// "Resume on launch" (kept on the phone).
class PlayOnOpenNotifier extends StateNotifier<bool> {
  PlayOnOpenNotifier() : super(false) {
    SharedPreferences.getInstance()
        .then((p) => state = p.getBool(kPlayOnOpenKey) ?? false)
        .catchError((_) => false);
  }

  Future<void> set(bool on) async {
    state = on;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(kPlayOnOpenKey, on);
    } catch (_) {}
  }
}

final playOnOpenProvider = StateNotifierProvider<PlayOnOpenNotifier, bool>(
    (ref) => PlayOnOpenNotifier());

/// A section title between two thin lines.
class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: NoorLinedLabel(text),
      );
}

/// A card with a thin copper outline holding rows, with faint lines
/// between them.
class _Card extends StatelessWidget {
  const _Card({required this.children, this.padding});
  final List<Widget> children;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return Container(
      padding: padding ?? const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: t.bg,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: t.ac, width: 0.8),
      ),
      child: Column(children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0)
            Divider(color: t.faint, height: 1, indent: 64, endIndent: 18),
          children[i],
        ]
      ]),
    );
  }
}

/// One setting: an icon in a thin ring (or a moving [leading]), a title and
/// a line under it, and a switch or an arrow. [dim] fades the words (a
/// gesture switched off).
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
    this.dim = false,
    this.animateSubtitle = false,
  }) : assert(icon != null || leading != null);

  final IconData? icon;
  final Widget? leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool dim;
  final bool animateSubtitle;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final d = Duration(milliseconds: still ? 0 : 260);
    final sub = Text(subtitle,
        key: ValueKey(subtitle),
        style: TextStyle(color: t.mute, fontSize: 12, height: 1.3));
    return InkWell(
      borderRadius: BorderRadius.circular(26),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(children: [
          leading ??
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: t.ac, width: 0.8)),
                child: Icon(icon, size: 18, color: t.ac),
              ),
          const SizedBox(width: 14),
          Expanded(
            child: AnimatedOpacity(
              duration: d,
              opacity: dim ? 0.55 : 1,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          color: t.ac,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.1)),
                  const SizedBox(height: 2),
                  if (!animateSubtitle)
                    sub
                  else
                    AnimatedSwitcher(
                      duration: d,
                      transitionBuilder: (c, a) => FadeTransition(
                        opacity: a,
                        child: SlideTransition(
                          position: Tween(
                                  begin: const Offset(0, 0.4), end: Offset.zero)
                              .animate(a),
                          child: c,
                        ),
                      ),
                      layoutBuilder: (cur, prev) => Stack(
                          alignment: Alignment.centerLeft,
                          children: [...prev, if (cur != null) cur]),
                      child: sub,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          trailing ?? Icon(Icons.chevron_right_rounded, color: t.mute),
        ]),
      ),
    );
  }
}

/// A link to the developer: the brand's icon and its name in an outlined
/// pill.
class _LinkButton extends StatelessWidget {
  const _LinkButton(
      {required this.icon, required this.label, required this.onTap});
  final FaIconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: t.ac, width: 0.8)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            FaIcon(icon, size: 15, color: t.ac),
            const SizedBox(width: 10),
            Text(label,
                style: TextStyle(
                    color: t.ac,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3)),
          ]),
        ),
      ),
    );
  }
}

/// Noor's on / off switch: a thin pill; when on it fills with the accent
/// and the dot springs to the right (a touch past, then settles), with a
/// tiny check inside it.
class NoorToggle extends StatelessWidget {
  const NoorToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.label,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final t = NoorTheme.of(context);
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final d = Duration(milliseconds: still ? 0 : 340);
    return Semantics(
      toggled: value,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onChanged(!value);
        },
        child: AnimatedContainer(
          duration: d,
          curve: Curves.easeOutCubic,
          width: 48,
          height: 28,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: value ? t.ac : t.bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: t.ac, width: 1),
          ),
          child: AnimatedAlign(
            duration: d,
            curve: Curves.easeOutBack,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: AnimatedContainer(
              duration: d,
              curve: Curves.easeOutCubic,
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                  shape: BoxShape.circle, color: value ? t.bg : t.ac),
              child: AnimatedScale(
                duration: d,
                curve: Curves.easeOutBack,
                scale: value ? 1 : 0,
                child: Icon(Icons.check_rounded, size: 13, color: t.ac),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
