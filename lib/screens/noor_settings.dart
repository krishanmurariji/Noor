import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_version.dart';
import '../platform.dart';
import '../providers/daily_provider.dart';
import '../providers/gesture_settings_provider.dart';
import '../providers/library_provider.dart';
import '../providers/library_shows_provider.dart';
import '../providers/listening_provider.dart';
import '../providers/suggestions_provider.dart';
import '../services/audio_quality.dart';
import '../services/backup_settings.dart';
import '../services/equalizer_settings.dart';
import '../services/fallback_sources.dart';
import '../services/updater.dart';
import '../theme/noor_icons.dart';
import '../theme/noor_look.dart';
import '../widgets/noor3/noor_buttons.dart';
import '../widgets/noor3/noor_field.dart';
import '../widgets/noor3/noor_heading.dart';
import '../widgets/noor3/noor_switch.dart';
import '../widgets/noor3/noor_tap.dart';
import '../widgets/noor3/noor_top.dart';
import '../widgets/noor_toast.dart';
import 'noor_account.dart';
import 'noor_equalizer.dart';
import 'noor_log.dart';
import 'noor_stage_scope.dart';
import 'noor_welcome.dart' show NoorWelcome;
import 'settings_screen.dart' show playOnOpenProvider, soundQualityProvider;

/// Opens a page of Settings. It keeps no name, so the frame still sees
/// Settings and leaves the bar away.
void _go(BuildContext context, Widget page) {
  HapticFeedback.selectionClick();
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
}

NoorStageControl? _stage(BuildContext context) =>
    NoorStageScope.of(context) ?? NoorStageScope.showing;

/// A page of Settings: Back and the name on top, everything else scrolls.
class SettingsPage extends StatelessWidget {
  const SettingsPage(
      {super.key, required this.title, required this.children, this.action});
  final String title;
  final List<Widget> children;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Material(
        color: NoorLook.page,
        child: Column(children: [
          NoorPageHeader(title: title, action: action),
          Expanded(
            child: ListView(
              padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom +
                      MediaQuery.viewInsetsOf(context).bottom +
                      40),
              children: children,
            ),
          ),
        ]),
      );
}

/// The heading of a part.
class SettingsPart extends StatelessWidget {
  const SettingsPart(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 6),
        child: NoorHeading(text),
      );
}

/// A line that explains something.
class SettingsNote extends StatelessWidget {
  const SettingsNote(this.text, {super.key, this.top = 16});
  final String text;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, top, 20, 0),
        child: Text(text,
            style: NoorLook.small.copyWith(fontSize: 13.5, height: 19 / 13.5)),
      );
}

/// One row: what it is, what it does, and a switch, an arrow or an action.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    required this.line,
    this.onTap,
    this.on,
    this.end,
    this.arrow = true,
    this.progress,
    this.live = false,
  });
  final NoorGlyph icon;
  final String title, line;
  final VoidCallback? onTap;

  /// Given: the row is a switch.
  final bool? on;

  /// In place of the arrow.
  final Widget? end;
  final bool arrow;

  /// How far something is, 0 to 1: the thin line under the row fills up.
  final double? progress;

  /// TalkBack says it when [line] changes.
  final bool live;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 340;
    final row = Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      constraints: const BoxConstraints(minHeight: 68),
      child: Row(children: [
        NoorIcon(icon, size: 20, color: NoorLook.ink),
        SizedBox(width: wide ? 18 : 14),
        Expanded(
          child: Stack(children: [
            Container(
              constraints: const BoxConstraints(minHeight: 68),
              padding: const EdgeInsets.symmetric(vertical: 11),
              decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: NoorLook.line))),
              child: Row(children: [
                Expanded(
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: NoorLook.row),
                        if (line.isNotEmpty) ...[
                          const SizedBox(height: 1),
                          Text(line, style: NoorLook.small),
                        ],
                      ]),
                ),
                if (on case final on?) ...[
                  const SizedBox(width: 12),
                  NoorSwitchPicture(on: on),
                ] else if (end case final end?) ...[
                  const SizedBox(width: 12),
                  end,
                ] else if (onTap != null && arrow) ...[
                  const SizedBox(width: 12),
                  const NoorIcon(NoorGlyph.forward,
                      size: 17, color: NoorLook.ink),
                ],
              ]),
            ),
            if (progress case final p?)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    key: const ValueKey('update-progress'),
                    widthFactor: p.clamp(0.0, 1.0),
                    child: Container(height: 2, color: NoorLook.ink),
                  ),
                ),
              ),
          ]),
        ),
      ]),
    );
    if (onTap == null) {
      return MergeSemantics(
          child: live ? Semantics(liveRegion: true, child: row) : row);
    }
    final tap = NoorTap(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap!();
      },
      toggled: on,
      radius: 14,
      child: row,
    );
    return live ? Semantics(liveRegion: true, child: tap) : tap;
  }
}

/// Two buttons side by side, or below each other when their words need it.
class SettingsButtons extends StatelessWidget {
  const SettingsButtons({super.key, required this.first, required this.second});
  final (String, VoidCallback) first, second;

  @override
  Widget build(BuildContext context) {
    final one = NoorPill(first.$1, filled: true, onTap: first.$2);
    final two = NoorPill(second.$1, onTap: second.$2);
    final narrow = MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        300;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
      child: narrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [one, const SizedBox(height: 10), two])
          : Row(children: [
              Expanded(child: one),
              const SizedBox(width: 10),
              Expanded(child: two),
            ]),
    );
  }
}

class NoorSettings extends ConsumerWidget {
  const NoorSettings({super.key});

  static const _quality = {
    SoundQuality.auto: 'Best on Wi-Fi, lighter on mobile data.',
    SoundQuality.high: 'Always the best sound. About 70 MB an hour.',
    SoundQuality.low: 'Uses the least data. About 22 MB an hour.',
  };

  Future<void> _equalizer(BuildContext context, WidgetRef ref) async {
    if (await openPhoneEqualizer(ref)) return;
    if (context.mounted) _go(context, const NoorEqualizer());
  }

  void _version(BuildContext context) {
    HapticFeedback.mediumImpact();
    Clipboard.setData(ClipboardData(text: AppVersion.label));
    NoorToast.show(context, 'Build details copied');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quality = ref.watch(soundQualityProvider);
    final eq = ref.watch(equalizerProvider);
    final phones = ref.watch(systemEqualizerProvider).valueOrNull ?? false;
    final suggests = ref.watch(suggestSwitchesProvider);
    final resume = ref.watch(playOnOpenProvider);
    final auto = ref.watch(updaterProvider.select((u) => u.auto));

    return SettingsPage(title: 'Settings', children: [
      const NoorAccountBox(),
      const SettingsPart('**You**'),
      SettingsRow(
        icon: NoorGlyph.singers,
        title: 'Set up Noor',
        line: 'Pick your artists and languages',
        onTap: () => _go(context, const NoorWelcome(again: true)),
      ),
      SettingsRow(
        icon: NoorGlyph.library,
        title: 'Library',
        line: 'Choose what it shows',
        onTap: () => _go(context, const NoorLibraryShows()),
      ),
      const SettingsPart('**Sound**'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Wrap(children: [
          for (final q in SoundQuality.values)
            NoorTap(
              key: ValueKey('quality-${q.name}'),
              onTap: () {
                HapticFeedback.selectionClick();
                ref.read(soundQualityProvider.notifier).set(q);
              },
              label: 'Sound quality ${q.label}',
              selected: q == quality,
              radius: 14,
              child: ExcludeSemantics(
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  child: Text(q.label,
                      style: NoorLook.section.copyWith(
                          fontSize: 27,
                          height: 35 / 27,
                          color: q == quality ? NoorLook.ink : NoorLook.soft,
                          fontWeight: q == quality ? NoorLook.strong : null)),
                ),
              ),
            ),
        ]),
      ),
      Semantics(
          liveRegion: true, child: SettingsNote(_quality[quality]!, top: 6)),
      const SizedBox(height: 10),
      if (isAndroid)
        SettingsRow(
          icon: NoorGlyph.equalizer,
          title: 'Equalizer',
          line: phones
              ? "Your phone's own"
              : eq.on
                  ? equalizerName(eq)
                  : 'Off',
          onTap: () => _equalizer(context, ref),
        ),
      const SettingsPart('**Playing**'),
      SettingsRow(
        icon: NoorGlyph.history,
        title: 'Resume on launch',
        line: 'Your last song starts when Noor opens',
        on: resume,
        onTap: () => ref.read(playOnOpenProvider.notifier).set(!resume),
      ),
      SettingsRow(
        icon: NoorGlyph.gestures,
        title: 'Gestures',
        line: 'Every tap, slide and hold',
        onTap: () => _go(context, const NoorGestures()),
      ),
      if (isAndroid)
        SettingsRow(
          icon: NoorGlyph.mic,
          title: 'Voice control',
          line: 'Google Assistant, Gemini or Bixby',
          onTap: () => _go(context, const NoorVoice()),
        ),
      const SettingsPart('**Suggestions**'),
      for (final (icon, s) in const [
        (NoorGlyph.music, Suggest.songs),
        (NoorGlyph.singers, Suggest.artists),
        (NoorGlyph.playlist, Suggest.playlists),
      ])
        SettingsRow(
          key: ValueKey('suggest-${s.name}'),
          icon: icon,
          title: s.title,
          line: s.line,
          on: suggests.contains(s),
          onTap: () => ref
              .read(suggestSwitchesProvider.notifier)
              .set(s, !suggests.contains(s)),
        ),
      const SettingsNote('These come from what you play. The list of what you '
          'played stays on this phone.'),
      const SettingsPart('**Your** data'),
      SettingsRow(
        icon: NoorGlyph.trash,
        title: 'Clear listening history',
        line: 'Liked songs and playlists stay',
        onTap: () => _stage(context)
            ?.showSheet('**Clear** your history?', (_) => const _Clear()),
      ),
      SettingsRow(
        icon: NoorGlyph.server,
        title: 'Fallback sources',
        line: 'Your own servers, if the music server fails',
        onTap: () => _go(context, const NoorServers()),
      ),
      const SettingsPart('**App**'),
      if (isAndroid) ...[
        SettingsRow(
          icon: NoorGlyph.update,
          title: 'Automatic updates',
          line: 'New versions install over Wi-Fi while nothing plays',
          on: auto,
          onTap: () => ref.read(updaterProvider.notifier).setAuto(!auto),
        ),
        const _Update(),
      ],
      SettingsRow(
        icon: NoorGlyph.log,
        title: 'Playback log',
        line: 'Share it if something goes wrong',
        onTap: () => _go(context, const NoorLog()),
      ),
      SettingsRow(
        icon: NoorGlyph.person,
        title: 'Made by Krishan Murari',
        line: 'Designer and developer',
        onTap: () => _stage(context)
            ?.showSheet('**Krishan** Murari', (_) => const _Maker()),
      ),
      const SizedBox(height: 14),
      Center(
        child: GestureDetector(
          onLongPress: () => _version(context),
          excludeFromSemantics: true,
          child: NoorTap(
            onTap: () => _version(context),
            radius: 14,
            child: Semantics(
              hint: 'Copies the build details',
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                child: Text(versionLine,
                    key: const ValueKey('app-version'),
                    textAlign: TextAlign.center,
                    style: NoorLook.small.copyWith(fontSize: 13)),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// "Version 1.0.0, build 251".
String get versionLine => AppVersion.version.isEmpty && AppVersion.build.isEmpty
    ? AppVersion.label
    : [
        if (AppVersion.version.isNotEmpty) 'Version ${AppVersion.version}',
        if (AppVersion.build.isNotEmpty) 'build ${AppVersion.build}',
      ].join(', ');

/// "Software update": which version this is, what there is, and the next step.
class _Update extends ConsumerWidget {
  const _Update();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(updaterProvider);
    final n = ref.read(updaterProvider.notifier);
    final mine =
        n.currentBuild > 0 ? 'Build ${n.currentBuild}' : 'Development build';
    final next = u.info?.build;
    void download() =>
        n.download(u.info!).then((ok) => ok ? n.install() : null);
    final (String line, String? step, VoidCallback? go) = switch (u.phase) {
      UpdatePhase.idle => ('$mine. Tap to check', null, n.check),
      UpdatePhase.checking => ('$mine, checking…', null, null),
      UpdatePhase.upToDate => ('$mine, you have the latest', null, n.check),
      UpdatePhase.available => ('Build $next is here', 'Download', download),
      UpdatePhase.downloading => (
          'Downloading build $next, ${(u.progress * 100).round()} %',
          null,
          null
        ),
      UpdatePhase.ready => (
          u.message ?? 'Build $next is ready',
          'Install',
          n.install
        ),
      UpdatePhase.installing => ('Installing build $next…', null, null),
      UpdatePhase.needsPermission => (
          'Allow Noor to install its updates, then come back',
          'Allow',
          n.allowInstalls
        ),
      UpdatePhase.failed => (
          u.message ?? 'Something went wrong.',
          'Try again',
          n.check
        ),
    };
    return SettingsRow(
      key: const ValueKey('check-updates'),
      icon: NoorGlyph.check,
      title: 'Software update',
      line: line,
      arrow: false,
      // Every percent would be too much to listen to.
      live: u.phase != UpdatePhase.downloading,
      progress: u.phase == UpdatePhase.downloading ? u.progress : null,
      onTap: go,
      end: step == null ? null : _Step(step),
    );
  }
}

/// The next step of an update. The whole row is the button.
class _Step extends StatelessWidget {
  const _Step(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
            color: NoorLook.ink, borderRadius: BorderRadius.circular(20)),
        child: Text(text,
            style: NoorLook.chip
                .copyWith(color: NoorLook.onInk, fontWeight: FontWeight.w500)),
      );
}

class _SheetText extends StatelessWidget {
  const _SheetText(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Text(text,
            style:
                NoorLook.body.copyWith(color: NoorLook.soft, height: 21 / 15)),
      );
}

class _Clear extends ConsumerWidget {
  const _Clear();

  Future<void> _wipe(BuildContext context, WidgetRef ref) async {
    HapticFeedback.mediumImpact();
    // All at hand before the first wait: the sheet closes meanwhile.
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final history = ref.read(historyProvider.notifier);
    final listening = ref.read(listeningProvider.notifier);
    final daily = ref.read(dailyProvider.notifier);
    final suggested = ref.read(suggestedProvider.notifier);
    _stage(context)?.closeSheet();
    await history.clear();
    await listening.clear();
    await daily.clear();
    await suggested.clear();
    if (overlay != null && overlay.mounted) {
      NoorToast.showIn(overlay, 'History cleared');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const _SheetText('Every song leaves History. Liked songs and '
            'playlists stay.'),
        SettingsButtons(
          first: ('Clear history', () => _wipe(context, ref)),
          second: ('Keep it', () => _stage(context)?.closeSheet()),
        ),
      ]);
}

class _Maker extends StatelessWidget {
  const _Maker();

  static const _gitHub = 'https://github.com/krishanmurariji';
  static const _linkedIn = 'https://www.linkedin.com/in/krishan-murari/';

  Future<void> _open(BuildContext context, String url) async {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    var opened = false;
    try {
      opened =
          await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {/* no browser */}
    if (!opened && overlay != null && overlay.mounted) {
      NoorToast.showIn(overlay, 'Could not open the link');
    }
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const _SheetText('Noor is designed and built with care, one detail '
            'at a time. Ideas and kind words are always welcome.'),
        SettingsButtons(
          first: ('GitHub', () => _open(context, _gitHub)),
          second: ('LinkedIn', () => _open(context, _linkedIn)),
        ),
      ]);
}

/// Every gesture there is, and a switch for the ones made by accident.
class NoorGestures extends ConsumerWidget {
  const NoorGestures({super.key});

  static const List<(String, List<(NoorGlyph, String, String, NoorGesture?)>)>
      _all = [
    (
      'Song card',
      [
        (
          NoorGlyph.up,
          'Swipe up',
          'Open the player',
          NoorGesture.bottomCardSwipeUp
        ),
        (
          NoorGlyph.shuffle,
          'Slide left or right',
          'Next or previous song',
          NoorGesture.bottomCardSwipe
        ),
      ]
    ),
    (
      'Player',
      [
        (
          NoorGlyph.shuffle,
          'Slide the cover',
          'Next or previous song',
          NoorGesture.playerRecordSwipe
        ),
        (NoorGlyph.pause, 'Tap the cover', 'Pause, and play on', null),
        (NoorGlyph.heart, 'Double tap the cover', 'Like the song', null),
        (
          NoorGlyph.info,
          'Hold the cover',
          'Song details. Hold it again to close them',
          null
        ),
        (NoorGlyph.down, 'Swipe down', 'Back to the page behind', null),
        (NoorGlyph.queue, 'Swipe up', 'Open the queue', null),
      ]
    ),
    (
      'Library',
      [
        (
          NoorGlyph.shuffle,
          'Tap, or slide left or right',
          'Open another list',
          null
        ),
        (
          NoorGlyph.gestures,
          'Hold a list, then drag',
          'Move it. At the top you can delete a playlist or an album',
          null
        ),
      ]
    ),
    (
      'Search',
      [
        (
          NoorGlyph.close,
          'Slide a recent search to the right',
          'Remove it',
          null
        ),
        (NoorGlyph.up, 'Swipe up', 'Close search', null),
      ]
    ),
    (
      'Songs in a list',
      [
        (NoorGlyph.info, 'Tap', 'Song details', null),
        (
          NoorGlyph.heart,
          'Double tap',
          'Like the song, or take it out of Liked songs',
          null
        ),
        (
          NoorGlyph.back,
          'Swipe left',
          'Queue, playlist and delete',
          NoorGesture.songCardSwipe
        ),
        (
          NoorGlyph.gestures,
          'Hold, then drag',
          'Move a song in the queue, Liked songs, History or a playlist',
          null
        ),
      ]
    ),
  ];

  /// What the page says a gesture does, for the test that compares it with
  /// what it really does.
  static String lineOf(NoorGesture g) =>
      _all.expand((part) => part.$2).firstWhere((row) => row.$4 == g).$3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(gestureSettingsProvider);
    return SettingsPage(title: 'Gestures', children: [
      const SettingsNote('Switch off any you make by accident. There is always '
          'another way to do the same.'),
      for (final (part, rows) in _all) ...[
        SettingsPart('**$part**'),
        for (final (icon, title, line, g) in rows)
          SettingsRow(
            key: g == null ? null : ValueKey('gesture-${g.name}'),
            icon: icon,
            title: title,
            line: line,
            on: g == null ? null : on.contains(g),
            onTap: g == null
                ? null
                : () => ref
                    .read(gestureSettingsProvider.notifier)
                    .set(g, !on.contains(g)),
          ),
      ],
    ]);
  }
}

/// Which lists the Library shows, a switch for each.
class NoorLibraryShows extends ConsumerWidget {
  const NoorLibraryShows({super.key});

  static const _icons = {
    LibraryPart.liked: NoorGlyph.heart,
    LibraryPart.playlists: NoorGlyph.playlist,
    LibraryPart.albums: NoorGlyph.album,
    LibraryPart.history: NoorGlyph.history,
    LibraryPart.phone: NoorGlyph.phone,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shows = ref.watch(libraryShowsProvider);
    return SettingsPage(title: 'Library', children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(20, 22, 20, 10),
        child: NoorHeading('What it **shows**', style: NoorLook.message),
      ),
      for (final part in LibraryPart.values)
        SettingsRow(
          key: ValueKey('shows-${part.name}'),
          icon: _icons[part]!,
          title: part.title,
          line: part.line,
          on: shows.contains(part),
          onTap: () => ref
              .read(libraryShowsProvider.notifier)
              .set(part, !shows.contains(part)),
        ),
      const SettingsNote('Switched off, a list only does not show. Nothing in '
          'it is lost.'),
    ]);
  }
}

/// What to say, to which assistant.
class NoorVoice extends StatelessWidget {
  const NoorVoice({super.key});

  static const _say = [
    'Play Kesariya on Noor',
    'Play my liked songs on Noor',
    'Shuffle my Road Trip on Noor',
    'Play my history on Noor',
    'Play music on Noor',
  ];

  @override
  Widget build(BuildContext context) =>
      SettingsPage(title: 'Voice control', children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 22, 20, 10),
          child: NoorHeading('**Just** say it', style: NoorLook.message),
        ),
        for (final words in _say)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 20),
            padding: const EdgeInsets.symmetric(vertical: 14),
            constraints: const BoxConstraints(minHeight: 58),
            alignment: Alignment.centerLeft,
            decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: NoorLook.line))),
            child: Text('“$words”',
                style: NoorLook.section.copyWith(fontSize: 18, height: 1.4)),
          ),
        const SettingsNote(
            'Google Assistant sends these straight to Noor. With Gemini, say '
            '“Open Noor”. With Resume on launch, your last song starts.',
            top: 18),
        const SettingsNote(
            'While a song plays, “pause”, “next song” and “previous song” work '
            'with any assistant.',
            top: 12),
        const SettingsPart('**Bixby**'),
        const SettingsNote(
            'Bixby plays music only in its partner apps. Make a quick command '
            'instead: Bixby settings, Quick commands, add “Noor” with the '
            'action “Open Noor”, and switch on Resume on launch. Saying “Noor” '
            'then opens Noor and your last song starts.',
            top: 2),
        const SettingsPart('**Shortcuts**'),
        const SettingsNote(
            'Hold the Noor icon on the home screen for Play, liked songs and '
            'History. Drag one onto the home screen to keep it there.',
            top: 2),
      ]);
}

/// The servers to ask when the usual one does not work.
class NoorServers extends StatefulWidget {
  const NoorServers({super.key});

  @override
  State<NoorServers> createState() => _NoorServersState();
}

class _NoorServersState extends State<NoorServers> {
  final _text = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final saved = await loadBackupInstances();
    if (mounted && _text.text.isEmpty) _text.text = saved.join('\n');
  }

  Future<void> _save() async {
    final good = <String>[], bad = <String>[];
    for (final line in _text.text.split(RegExp(r'\s+'))) {
      if (line.isEmpty) continue;
      final url = normalizeInstanceUrl(line);
      if (url == null) {
        bad.add(line);
      } else if (!good.contains(url)) {
        good.add(url);
      }
    }
    final wrong = bad.isNotEmpty
        ? 'Only https addresses of public servers work. Look at '
            '${bad.take(3).join(', ')}'
        : good.length > 8
            ? 'Eight servers is the most.'
            : null;
    setState(() => _error = wrong);
    if (wrong != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    await saveBackupInstances(good);
    if (!mounted) return;
    _text.text = good.join('\n');
    NoorToast.show(context, good.isEmpty ? 'Fallback is off' : 'Saved');
  }

  Future<void> _reset() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await resetBackupInstances();
    final saved = await loadBackupInstances();
    if (!mounted) return;
    setState(() => _error = null);
    _text.text = saved.join('\n');
    NoorToast.show(context, 'Back to the defaults');
  }

  @override
  Widget build(BuildContext context) =>
      SettingsPage(title: 'Fallback sources', children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 22, 20, 0),
          child: NoorHeading('Your own **server**', style: NoorLook.message),
        ),
        const SettingsNote(
            'Used only when the music server blocks or breaks: a Piped or '
            'Invidious server that works for you. One https address on each line. Leave '
            'it empty to turn this off.',
            top: 10),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
          child: NoorField(
            label: 'Server addresses',
            controller: _text,
            hint: 'https://pipedapi.example.com',
            error: _error,
            keyboard: TextInputType.multiline,
            action: TextInputAction.newline,
            lines: 8,
            correct: false,
          ),
        ),
        SettingsButtons(first: ('Save', _save), second: ('Reset', _reset)),
      ]);
}
