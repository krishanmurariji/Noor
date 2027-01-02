import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/app_log.dart';
import '../services/audio_handler.dart';
import '../services/network_diagnostics.dart';
import '../services/self_test.dart';
import '../theme/noor_icons.dart';
import '../theme/noor_look.dart';
import '../widgets/noor3/noor_buttons.dart';
import '../widgets/noor3/noor_heading.dart';
import '../widgets/noor3/noor_spinner.dart';
import '../widgets/noor3/noor_top.dart';
import '../widgets/noor_toast.dart';
import 'noor_stage_scope.dart';

/// What a check found: every step, and what it means in plain words.
typedef Checked = ({List<(bool ok, String line)> steps, String verdict});

/// Looks whether the phone reaches what Noor needs. Also written to the log,
/// so everything can be copied together.
final networkCheckProvider =
    Provider<Future<Checked> Function()>((ref) => () async {
          final found = await runNetworkDiagnostics();
          for (final r in found) {
            nlog('[N] netcheck $r');
          }
          final verdict = adviceFor(found);
          nlog('[N] netcheck verdict: $verdict');
          return (
            steps: [for (final r in found) (r.ok, plainServers('$r'))],
            verdict: verdict
          );
        });

/// Finds, downloads and saves a real song, step by step.
final selfTestProvider =
    Provider<Future<Checked> Function()>((ref) => () async {
          final found = await ref.read(audioHandlerProvider).selfTest();
          for (final s in found) {
            nlog('[N] selftest $s');
          }
          final verdict = selfTestVerdict(found);
          nlog('[N] selftest verdict: $verdict');
          return (
            steps: [for (final s in found) (s.ok, plainServers('$s'))],
            verdict: verdict
          );
        });

/// Whether a line of the log tells of a problem. ("offline" also appears in
/// good lines, such as "Saved for offline".)
bool isTrouble(String line) =>
    line.contains('✗') ||
    line.contains('failed') ||
    line.contains('error') ||
    line.contains('refused') ||
    line.contains('offline →');

final _time = RegExp(r'^(\d\d:\d\d:\d\d)\.\d{3}\s+(?:\[\w\]\s*)?');

/// What the player did, newest first, to find a problem without a cable.
class NoorLog extends ConsumerWidget {
  const NoorLog({super.key});

  void _check(BuildContext context, String title, String doing,
      Future<Checked> Function() run) {
    HapticFeedback.selectionClick();
    // Started here, so drawing the sheet again does not run it twice.
    final found = run();
    unawaited(found.then<void>((_) {}, onError: (_) {}));
    (NoorStageScope.of(context) ?? NoorStageScope.showing)
        ?.showSheet(title, (_) => _Found(found: found, doing: doing));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Material(
      color: NoorLook.page,
      child: Column(children: [
        NoorPageHeader(
          title: 'Playback log',
          action: NoorCircleButton(
            icon: NoorGlyph.copy,
            iconSize: 18,
            label: 'Copy the log',
            onTap: () {
              HapticFeedback.selectionClick();
              Clipboard.setData(ClipboardData(text: AppLog.instance.dump()));
              NoorToast.show(context, 'Log copied');
            },
          ),
        ),
        Expanded(
          child: ValueListenableBuilder<int>(
            valueListenable: AppLog.instance.revision,
            builder: (context, _, __) {
              final lines = AppLog.instance.lines;
              return CustomScrollView(slivers: [
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 22, 20, 0),
                    child: NoorHeading('What the **player** did',
                        style: NoorLook.message),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: Wrap(spacing: 8, runSpacing: 8, children: [
                      NoorChip('Check the network',
                          onTap: () => _check(
                              context,
                              '**Network** check',
                              'Looking for the servers Noor needs',
                              ref.read(networkCheckProvider))),
                      NoorChip('Test a song',
                          onTap: () => _check(
                              context,
                              '**Song** test',
                              'Finding, downloading and saving a real song',
                              ref.read(selfTestProvider))),
                      if (lines.isNotEmpty)
                        NoorChip('Clear', onTap: () {
                          HapticFeedback.selectionClick();
                          AppLog.instance.clear();
                        }),
                    ]),
                  ),
                ),
                if (lines.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                      child: Text('Nothing yet. Play a song.',
                          style: NoorLook.small.copyWith(fontSize: 13.5)),
                    ),
                  )
                else
                  SliverList.builder(
                    itemCount: lines.length,
                    itemBuilder: (_, i) => _Line(lines[lines.length - 1 - i]),
                  ),
                SliverToBoxAdapter(
                    child: SizedBox(
                        height: MediaQuery.paddingOf(context).bottom + 40)),
              ]);
            },
          ),
        ),
      ]),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.line);
  final String line;

  @override
  Widget build(BuildContext context) {
    final at = _time.firstMatch(line);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: NoorLook.line))),
      child: MergeSemantics(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (at != null) ...[
            Text(at.group(1)!,
                style: NoorLook.small.copyWith(
                    height: 21 / 12.5, fontFeatures: NoorLook.digits)),
            const SizedBox(width: 18),
          ],
          Expanded(
            child: Text(
                at == null
                    ? line.replaceAll('─', '').trim()
                    : line.substring(at.end),
                style: NoorLook.body.copyWith(
                    fontSize: 14,
                    height: 21 / 14,
                    // A problem stands out without a colour.
                    fontWeight: isTrouble(line) ? NoorLook.strong : null)),
          ),
        ]),
      ),
    );
  }
}

class _Found extends StatelessWidget {
  const _Found({required this.found, required this.doing});
  final Future<Checked> found;
  final String doing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: FutureBuilder<Checked>(
          future: found,
          builder: (context, now) {
            final done = now.data;
            if (now.hasError) {
              return Text('The check could not run.', style: NoorLook.body);
            }
            if (done == null) {
              return Row(children: [
                const NoorSpinner(size: 24, color: NoorLook.ink),
                const SizedBox(width: 16),
                Expanded(child: Text(doing, style: NoorLook.body)),
              ]);
            }
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                      liveRegion: true,
                      child: Text(done.verdict,
                          style: NoorLook.body.copyWith(
                              height: 1.4, fontWeight: FontWeight.w500))),
                  const SizedBox(height: 16),
                  for (final (ok, line) in done.steps)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(line,
                          style: NoorLook.small.copyWith(
                              color: ok ? NoorLook.soft : NoorLook.ink,
                              fontWeight: ok ? null : NoorLook.strong)),
                    ),
                ]);
          },
        ),
      );
}
