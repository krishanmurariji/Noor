// The animated Settings: the quality selector glides, the gesture glyphs act
// out their gesture and are crossed out when off, the update row walks
// through every stage, and reduced motion turns all of it off.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/providers/gesture_settings_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/screens/settings_screen.dart';
import 'package:noor/services/audio_quality.dart';
import 'package:noor/services/updater.dart';
import 'package:noor/widgets/settings_motion.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player extends StateNotifier<NebulaPlayerState>
    implements PlayerNotifier {
  _Player() : super(const NebulaPlayerState());
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Updater extends Updater {
  _Updater() : super(null, currentBuild: 240);
  int checks = 0, downloads = 0, installs = 0, allows = 0;
  void put(UpdateState s) => state = s;
  @override
  Future<UpdateInfo?> check({bool quiet = false}) async {
    checks++;
    return null;
  }

  @override
  Future<bool> download(UpdateInfo info) async {
    downloads++;
    return false;
  }

  @override
  Future<void> install() async => installs++;
  @override
  Future<void> allowInstalls() async => allows++;
}

Future<_Updater> _open(WidgetTester t, {bool still = false}) async {
  SharedPreferences.setMockInitialValues({});
  t.view.physicalSize = const Size(411, 3200);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  final u = _Updater();
  await t.pumpWidget(ProviderScope(
    overrides: [
      playerProvider.overrideWith((ref) => _Player()),
      updaterProvider.overrideWith((ref) => u),
    ],
    child: MaterialApp(
      builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(disableAnimations: still),
          child: child!),
      home: const SettingsScreen(),
    ),
  ));
  await t.pump(const Duration(milliseconds: 100));
  return u;
}

double _highlightX(WidgetTester t) => (t
        .widget<AnimatedAlign>(find.ancestor(
            of: find.byKey(const ValueKey('quality-highlight')),
            matching: find.byType(AnimatedAlign)))
        .alignment as Alignment)
    .x;

int _lit(WidgetTester t) => t
    .widgetList<AnimatedContainer>(find.descendant(
        of: find.byKey(const ValueKey('quality-bars')),
        matching: find.byType(AnimatedContainer)))
    .where((c) => (c.constraints?.maxHeight ?? 0) > 5)
    .length;

void main() {
  testWidgets('quality: the highlight glides to the choice, bars follow',
      (t) async {
    await _open(t);
    await t.pumpAndSettle();
    final c = ProviderScope.containerOf(t.element(find.byType(SettingsScreen)));
    expect(c.read(soundQualityProvider), SoundQuality.auto);
    expect(_highlightX(t), -1);
    expect(_lit(t), 4);
    expect(find.text(SoundQuality.auto.detail), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('quality-high')));
    await t.pump();
    expect(c.read(soundQualityProvider), SoundQuality.high);
    expect(_highlightX(t), 0);
    // Mid-way both descriptions are on screen (cross-fade)…
    await t.pump(const Duration(milliseconds: 150));
    expect(find.text(SoundQuality.auto.detail), findsOneWidget);
    expect(find.text(SoundQuality.high.detail), findsOneWidget);
    // …then only the new one.
    await t.pumpAndSettle();
    expect(find.text(SoundQuality.auto.detail), findsNothing);
    expect(_lit(t), 5);

    await t.tap(find.byKey(const ValueKey('quality-low')));
    await t.pumpAndSettle();
    expect(_highlightX(t), 1);
    expect(_lit(t), 2);
    expect(find.text(SoundQuality.low.detail), findsOneWidget);
  });

  testWidgets('quality choices are announced as selected buttons', (t) async {
    await _open(t);
    await t.pumpAndSettle();
    expect(
        t.getSemantics(find.byKey(const ValueKey('quality-auto'))),
        containsSemantics(
            label: 'Auto: ${SoundQuality.auto.detail}',
            isButton: true,
            isSelected: true));
    expect(t.getSemantics(find.byKey(const ValueKey('quality-high'))),
        containsSemantics(isButton: true, isSelected: false));
  });

  testWidgets('each gesture glyph acts its gesture out when Settings opens',
      (t) async {
    await _open(t);
    Offset at(NoorGesture g) => t.getCenter(find
        .descendant(
            of: find.byKey(ValueKey('gesture-${g.name}')),
            matching: find.byType(Icon))
        .first);
    // The second glyph is mid-way through its demonstration (rising)…
    await t.pump(const Duration(milliseconds: 720));
    final mid = at(NoorGesture.bottomCardSwipeUp);
    // …and settles back where it belongs.
    await t.pumpAndSettle();
    final rest = at(NoorGesture.bottomCardSwipeUp);
    expect(mid.dy, lessThan(rest.dy - 2));
    expect(mid.dx, rest.dx);
  });

  testWidgets(
      'a gesture switched off fades and is crossed out; on again it '
      'demonstrates', (t) async {
    await _open(t);
    await t.pumpAndSettle();
    final row = find.byKey(const ValueKey('gesture-songCardSwipe'));
    double opacity() => t
        .widget<AnimatedOpacity>(
            find.descendant(of: row, matching: find.byType(AnimatedOpacity)))
        .opacity;
    expect(opacity(), 1);
    await t.tap(find.descendant(of: row, matching: find.byType(NoorToggle)));
    await t.pumpAndSettle();
    expect(opacity(), lessThan(1));

    final c = ProviderScope.containerOf(t.element(find.byType(SettingsScreen)));
    expect(c.read(gestureOnProvider(NoorGesture.songCardSwipe)), isFalse);

    Offset icon() => t
        .getCenter(find.descendant(of: row, matching: find.byType(Icon)).first);
    final rest = icon();
    await t.tap(find.descendant(of: row, matching: find.byType(NoorToggle)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(icon().dx, lessThan(rest.dx - 2)); // sweeping left
    await t.pumpAndSettle();
    expect(opacity(), 1);
    expect(c.read(gestureOnProvider(NoorGesture.songCardSwipe)), isTrue);
  });

  group('software update walks through every stage', () {
    final info = UpdateInfo(
        build: 250,
        apkUrl: Uri.parse('https://github.com/x/noor.apk'),
        size: 1,
        sha256: 'a' * 64);
    Finder action(String l) =>
        find.descendant(of: find.byType(UpdateAction), matching: find.text(l));

    testWidgets('idle → checking → up to date', (t) async {
      final u = await _open(t);
      await t.pumpAndSettle();
      expect(find.text('Software update'), findsOneWidget);
      expect(find.text('Build #240'), findsOneWidget);
      await t.tap(action('Check'));
      expect(u.checks, 1);

      u.put(const UpdateState(phase: UpdatePhase.checking));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('looking for something new'), findsOneWidget);
      expect(find.byType(UpdateAction), findsOneWidget);
      expect(action('Check'), findsNothing);

      u.put(const UpdateState(phase: UpdatePhase.upToDate));
      await t.pumpAndSettle();
      expect(find.text('Build #240 · you have the latest'), findsOneWidget);
      expect(action('Check'), findsOneWidget);
    });

    testWidgets('available → downloading (bar fills) → ready → installing',
        (t) async {
      final u = await _open(t);
      u.put(UpdateState(phase: UpdatePhase.available, info: info));
      await t.pumpAndSettle();
      expect(find.text('Build #250 has arrived'), findsOneWidget);
      await t.tap(action('Download'));
      expect(u.downloads, 1);

      u.put(UpdateState(
          phase: UpdatePhase.downloading, info: info, progress: 0.4));
      await t.pumpAndSettle();
      expect(find.text('Downloading build #250 · 40%'), findsOneWidget);
      final bar = t.widget<LinearProgressIndicator>(
          find.byKey(const ValueKey('update-progress')));
      expect(bar.value, closeTo(0.4, 0.001));

      u.put(UpdateState(phase: UpdatePhase.ready, info: info));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('update-progress')), findsNothing);
      await t.tap(action('Install'));
      expect(u.installs, 1);

      u.put(UpdateState(phase: UpdatePhase.installing, info: info));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Installing build #250…'), findsOneWidget);
    });

    testWidgets('needs permission → allow; failed → retry', (t) async {
      final u = await _open(t);
      u.put(const UpdateState(phase: UpdatePhase.needsPermission));
      await t.pumpAndSettle();
      await t.tap(action('Allow'));
      expect(u.allows, 1);
      u.put(const UpdateState(
          phase: UpdatePhase.failed, message: 'No connection.'));
      await t.pumpAndSettle();
      expect(find.text('No connection.'), findsOneWidget);
      await t.tap(action('Retry'));
      expect(u.checks, 1);
    });
  });

  testWidgets('reduced motion: nothing animates, everything is in place',
      (t) async {
    await _open(t, still: true);
    // The page is final at once: settling takes a frame or two, not the
    // dozens an animation would.
    expect(await t.pumpAndSettle(), lessThanOrEqualTo(2));
    expect(find.byType(GestureGlyph), findsNWidgets(NoorGesture.values.length));
    await t.tap(find.byKey(const ValueKey('quality-low')));
    await t.pump();
    expect(_highlightX(t), 1);
    expect(find.text(SoundQuality.low.detail), findsOneWidget);
    expect(find.text(SoundQuality.auto.detail), findsNothing);
    expect(await t.pumpAndSettle(), lessThanOrEqualTo(2));
  });

  testWidgets('the maker card: name, role and both links', (t) async {
    await _open(t);
    await t.pumpAndSettle();
    expect(find.text('Crafted by'), findsOneWidget);
    expect(find.text('Krishan Murari'), findsOneWidget);
    expect(find.bySemanticsLabel('LinkedIn'), findsOneWidget);
    expect(find.bySemanticsLabel('GitHub'), findsOneWidget);
    expect(find.byType(MakerPortrait), findsOneWidget);
  });
}
