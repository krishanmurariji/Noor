import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/screens/noor_account.dart';
import 'package:noor/screens/noor_stage_scope.dart';
import 'package:noor/screens/noor_welcome.dart';
import 'package:noor/services/library_merge.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_account.dart';
import 'support/noor_frame.dart';
import 'support/youtube_music.dart';

/// The account in Settings and in the Welcome. It is always an offer.

late FakeFirebase firebase;
late FakeGoogle google;

Future<void> start(WidgetTester t,
    {bool accounts = true,
    bool welcome = false,
    bool offline = false,
    List<Song> liked = const [],
    Size size = const Size(393, 852),
    double text = 1}) async {
  await startApp(t,
      realPages: !welcome,
      still: true,
      offline: offline,
      size: size,
      text: text,
      prefs: liked.isEmpty ? {} : {'nebula_liked': saved(liked)},
      overrides: [
        if (accounts) ...accountOverrides(firebase, google),
        ytMusicProvider.overrideWithValue(FakeYtMusic().service),
      ],
      around: welcome ? (stage) => NoorWelcomeGate(child: stage) : null);
  if (!welcome) await openPage(t, NoorPage.settings);
}

Future<void> tap(WidgetTester t, Finder f) async {
  if (f.hitTestable().evaluate().isEmpty) await t.ensureVisible(f);
  await rest(t, 2);
  await t.tap(f);
  await rest(t);
  await rest(t);
}

/// Signs in from Settings, and goes back to its top.
Future<void> signIn(WidgetTester t) async {
  await tap(t, button);
  await t.drag(find.byType(ListView).last, const Offset(0, 900));
  await rest(t);
}

Finder rich(String text) => find.textContaining(text, findRichText: true);
final button = find.text('Continue with Google');

void main() {
  setUpAll(realLetters);
  setUp(() {
    firebase = FakeFirebase();
    google = FakeGoogle();
  });

  group('Settings', () {
    testWidgets('without accounts nothing speaks of one', (t) async {
      await start(t, accounts: false);
      expect(button, findsNothing);
      expect(rich('account'), findsNothing);
    });

    testWidgets('signs in, shows who, and signs out', (t) async {
      await start(t, liked: [song('Kesariya')]);
      expect(rich('Log in'), findsWidgets);
      await signIn(t);
      expect(button, findsNothing);
      expect(firebase.liked, ['Kesariya']);
      expect(find.text('Everything is up to date'), findsOneWidget);

      await tap(t, find.text('Meera Shah'));
      expect(find.byType(NoorAccount), findsOneWidget);
      expect(find.text('Stays on this phone'), findsOneWidget);
      await tap(t, find.text('Sign out'));
      await tap(t, find.text('Stay'));
      expect(find.byType(NoorAccount), findsOneWidget);
      await tap(t, find.text('Sign out'));
      await tap(t, find.text('Sign out').last);
      expect(find.byType(NoorAccount), findsNothing);
      expect(button, findsOneWidget);
      expect(firebase.liked, ['Kesariya'], reason: 'it stays there');
    });

    testWidgets('deletes the account only when asked twice', (t) async {
      await start(t, liked: [song('Kesariya')]);
      await signIn(t);
      await tap(t, find.text('Meera Shah'));
      await tap(t, find.text('Delete my account'));
      expect(rich('cannot come back'), findsOneWidget);
      await tap(t, find.text('Keep it'));
      expect(firebase.library, isNotNull);
      await tap(t, find.text('Delete my account'));
      await tap(t, find.text('Delete it'));
      expect(firebase.library, isNull);
      expect(button, findsOneWidget);
      expect((await SharedPreferences.getInstance()).getString('nebula_liked'),
          contains('Kesariya'));
    });

    testWidgets('a closed window and no internet say so', (t) async {
      await start(t);
      google.token = null;
      await tap(t, button);
      expect(find.text('Not signed in'), findsOneWidget);
      google.token = 'good';
      firebase.offline = true;
      await tap(t, button);
      expect(find.text('Signing in needs internet'), findsOneWidget);
      expect(button, findsOneWidget);
    });

    testWidgets('an account out of reach can be tried again', (t) async {
      await start(t);
      firebase.noRules = true;
      await signIn(t);
      expect(find.text('Your account could not be reached'), findsOneWidget);
      await tap(t, find.text('Meera Shah'));
      firebase.noRules = false;
      await tap(t, find.text('Try again'));
      expect(find.text('Everything is up to date'), findsWidgets);
      expect(find.text('Try again'), findsNothing);
    });
  });

  group('Welcome', () {
    testWidgets('a known account opens the app with its music', (t) async {
      firebase.put(LibraryCopy(liked: [song('Kesariya')]), 'r1');
      await start(t, welcome: true);
      await tap(t, rich('Already have an account?'));
      expect(find.bySemanticsLabel('Step 1 of 4'), findsOneWidget);
      await tap(t, button);
      expect(find.byType(NoorWelcome), findsNothing);
      final p = await SharedPreferences.getInstance();
      expect(p.getBool('noor_welcome_done'), isTrue);
      expect(p.getString('nebula_liked'), contains('Kesariya'));
    });

    testWidgets('a new one goes on to the singers', (t) async {
      await start(t, welcome: true);
      await tap(t, find.text('Sign up'));
      await tap(t, button);
      expect(find.text('Your artists'), findsOneWidget);
      expect(find.bySemanticsLabel('Step 2 of 4'), findsOneWidget);
    });

    testWidgets('without an account, and back again', (t) async {
      await start(t, welcome: true);
      await tap(t, find.text('Sign up'));
      await tap(t, find.text('Use Noor without an account'));
      expect(find.text('Your artists'), findsOneWidget);
      expect(google.asked, 0);
      expect(firebase.asked, isEmpty);
      await t.binding.handlePopRoute();
      await rest(t);
      expect(button, findsOneWidget);
      await t.binding.handlePopRoute();
      await rest(t);
      expect(find.text('Sign up'), findsOneWidget);
    });
  });

  for (final (size, text) in [
    (const Size(280, 600), 1.0),
    (const Size(320, 640), 2.0),
    (const Size(393, 852), 2.0),
    (const Size(800, 500), 1.0),
  ]) {
    testWidgets('fits ${size.width} at $text', (t) async {
      final handle = t.ensureSemantics();
      await start(t, size: size, text: text);
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await signIn(t);
      await tap(t, find.text('Meera Shah'));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      final delete = find.text('Delete my account');
      await t.scrollUntilVisible(delete, 100,
          scrollable: find.byType(Scrollable).last);
      await tap(t, delete);
      handle.dispose();
    });
    testWidgets('the Welcome fits ${size.width} at $text', (t) async {
      final handle = t.ensureSemantics();
      await start(t, welcome: true, size: size, text: text);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await tap(t, find.text('Sign up'));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      expect(button.hitTestable(), findsOneWidget);
      handle.dispose();
    });
  }
}
