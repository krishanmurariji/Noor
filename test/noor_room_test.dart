import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/providers/room_provider.dart';
import 'package:noor/screens/noor_room.dart';
import 'package:noor/screens/noor_stage_scope.dart';
import 'package:noor/services/rooms/room.dart';

import 'support/noor_frame.dart';

/// Listen together in the new look: alone, asking, leading, listening.

const knocks = [RoomKnock('zara', 'Zara', 9), RoomKnock('kabir', 'Kabir', 9)];
final asks = [
  RoomAsk('a1', 'song', 'aisha', 'Aisha', song('Raataan'), 5),
  const RoomAsk('star-rohan', 'star', 'rohan', 'Rohan', null, 6),
];

RoomState lead(RoomSnapshot r, {Set<String> away = const {}}) =>
    RoomState(role: RoomRole.star, code: r.code, room: r, away: away);

Future<void> start(WidgetTester t, RoomState state,
    {String name = 'Krishan',
    bool offline = false,
    Size size = const Size(393, 852),
    double text = 1}) async {
  await startApp(t,
      realPages: true,
      still: true,
      roomState: state,
      offline: offline,
      size: size,
      text: text,
      prefs: {if (name.isNotEmpty) 'room_my_name': name});
  await box(t).read(roomNameProvider.notifier).loaded;
  await openPage(t, NoorPage.room);
}

final code = find.byType(TextField);
Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await rest(t, 2);
  await t.tap(f);
  await rest(t);
}

void main() {
  setUpAll(realLetters);

  group('alone', () {
    testWidgets('my code, a new one, sharing it', (t) async {
      final view = t.ensureSemantics();
      final sent = <Object?>[];
      const channel = MethodChannel('noor/share');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
          (call) async {
        sent.add((call.arguments as Map)['text']);
        return true;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));
      await start(t, lead(room(['Me'])));
      expect(find.text('K7QM2X'), findsOneWidget);
      // TalkBack spells it.
      expect(
          find.semantics.byLabel('Your room code K 7 Q M 2 X'), findsOneWidget);
      await tap(t, labelled('Share the invitation'));
      expect('${sent.single}', contains('K7QM2X'));
      await tap(t, labelled('Get a new room code'));
      expect(rooms.did, ['leave']);
      view.dispose();
    });

    testWidgets('no code yet: try again, or wait for the internet', (t) async {
      await start(t, const RoomState());
      rooms.wrong = "Couldn't start a room · check the internet";
      await t.tap(labelled('Try again'));
      await rest(t, 3);
      expect(rooms.did, ['start']);
      expect(find.text(rooms.wrong!), findsOneWidget);
      await rest(t);
      await t.pumpWidget(const SizedBox());
      await start(t, const RoomState(), offline: true);
      expect(find.textContaining("You're offline."), findsOneWidget);
    });

    testWidgets('a friend\'s code is typed or pasted, then asked', (t) async {
      await start(t, lead(room(['Me'])));
      await t.enterText(code, 'ab');
      await tap(t, find.text('Ask to join'));
      expect(find.text('A code has six letters and numbers.'), findsOneWidget);
      await t.enterText(code, 'abcde0');
      await tap(t, find.text('Ask to join'));
      expect(find.textContaining('No code has a 0'), findsOneWidget);
      expect(rooms.did, isEmpty);
      await t.enterText(code, 'p4rt yz');
      await rest(t, 2);
      expect(find.text('P'), findsOneWidget);
      await tap(t, find.text('Ask to join'));
      expect(rooms.did, ['knock P4RTYZ']);
      // The whole invitation, as it was sent.
      await t.enterText(
          code,
          'Listen with me on Noor · room HJK234\nOpen Noor, tap the room '
          'button on the player and enter HJK234.');
      await tap(t, find.text('Ask to join'));
      expect(rooms.did.last, 'knock HJK234');
    });

    testWidgets('what goes wrong is said under the code', (t) async {
      await start(t, lead(room(['Me'])));
      rooms.wrong = 'No room with that code';
      await t.enterText(code, 'p4rtyz');
      await tap(t, find.text('Ask to join'));
      expect(find.text('No room with that code'), findsOneWidget);
      await t.enterText(code, 'p4rty');
      await rest(t, 2);
      expect(find.text('No room with that code'), findsNothing);
    });

    testWidgets('without a name it is asked first, then it goes on', (t) async {
      await start(t, lead(room(['Me'])), name: '');
      expect(find.text(guestName('me')), findsOneWidget);
      await t.enterText(code, 'p4rtyz');
      await tap(t, find.text('Ask to join'));
      expect(rooms.did, isEmpty);
      expect(
          find.text('Your name in rooms', findRichText: true), findsOneWidget);
      await t.enterText(find.byType(TextField).last, 'Krishan the first');
      await t.tap(find.text('Save'));
      await rest(t);
      expect(box(t).read(roomNameProvider), 'Krishan th'); // ten letters
      expect(rooms.did, ['knock P4RTYZ']);
    });

    testWidgets('a friend wants in: ✓, × and all choices', (t) async {
      await start(t, lead(room(['Me'], knocks: knocks)));
      await tap(t, labelled('Let Zara in'));
      await tap(t, labelled('Not now, Kabir'));
      expect(rooms.did, ['let in Zara', 'not now Kabir']);
      await tap(t, find.text('Kabir'));
      await tap(t, find.text('Block'));
      expect(rooms.did.last, 'block Kabir');
    });
  });

  testWidgets('asking: who, and stopping', (t) async {
    await start(
        t,
        const RoomState(
            role: RoomRole.knocking, code: 'P4RTYZ', knockingName: 'Aisha'));
    expect(find.text('You join as soon as Aisha says yes.'), findsOneWidget);
    await tap(t, find.text('Stop asking'));
    expect(rooms.did, ['stop asking']);
  });

  group('I lead', () {
    testWidgets('songs and leading are asked for', (t) async {
      await start(t, lead(room(['Me', 'Aisha', 'Rohan'], asks: asks)));
      expect(
          find.text('3 people listening', findRichText: true), findsOneWidget);
      expect(find.text('Aisha would like this'), findsOneWidget);
      await tap(t, labelled('Play Raataan next'));
      await tap(t, find.text('Raataan'));
      await tap(t, find.text('Add to the end'));
      await tap(t, labelled('Decline Raataan'));
      expect(rooms.did, ['next Raataan', 'last Raataan', 'decline a1']);
      rooms.did.clear();
      expect(find.text('wants to lead'), findsOneWidget);
      await tap(t, labelled('Hand over to Rohan'));
      expect(rooms.did, ['hand over Rohan', 'decline star-rohan']);
    });

    testWidgets('someone who left cannot be handed the room', (t) async {
      await start(t, lead(room(['Me', 'Aisha'], asks: asks)));
      await tap(t, labelled('Hand over to Rohan'));
      expect(rooms.did, ['decline star-rohan']);
    });

    testWidgets('a person: lead, remove, block', (t) async {
      await start(t, lead(room(['Me', 'Aisha', 'Rohan']), away: {'rohan'}));
      expect(find.text('away'), findsOneWidget);
      for (final (row, did) in const [
        ('Let Aisha lead', 'hand over Aisha'),
        ('Remove from the room', 'remove aisha'),
        ('Block', 'block Aisha'),
      ]) {
        await tap(t, find.text('Aisha').first);
        await tap(t, find.text(row));
        expect(rooms.did.last, did);
      }
    });

    testWidgets('sync everyone, leave', (t) async {
      await start(t, lead(room(['Me', 'Aisha'])));
      await tap(t, find.text('Sync everyone'));
      await tap(t, labelled('Leave the room'));
      expect(rooms.did, ['sync everyone', 'leave']);
    });
  });

  group('someone else leads', () {
    testWidgets('sync, ask to lead once, no power over people', (t) async {
      final r = room(['Aisha', 'Me', 'Rohan']);
      await start(t, RoomState(role: RoomRole.listener, code: r.code, room: r));
      expect(find.textContaining('Aisha picks the songs.'), findsOneWidget);
      expect(find.text('Requests'), findsNothing);
      await tap(t, find.text('Sync now'));
      expect(find.text('Back in step with Aisha'), findsOneWidget);
      await tap(t, find.text('Ask to lead'));
      expect(find.text('Asked, Aisha decides'), findsOneWidget);
      await tap(t, find.text('Ask to lead'));
      expect(rooms.did, ['sync', 'ask to lead']);
      await tap(t, find.text('Rohan'));
      expect(find.text('Block'), findsNothing);
    });
  });

  group('the leader does not answer', () {
    final r = room(['Aisha', 'Me', 'Rohan']);
    final listening = RoomState(role: RoomRole.listener, code: r.code, room: r);

    testWidgets('said after a few seconds, with Leave, and gone when back',
        (t) async {
      await start(t, listening);
      final said = <String>[];
      final sub = rooms.events
          .listen((e) => said.add('${e.text}${e.leave ? ' + Leave' : ''}'));
      addTearDown(sub.cancel);
      rooms.noteSilence(true, 0);
      rooms.noteSilence(true, 7000);
      await rest(t, 3);
      expect(said, isEmpty);
      rooms.noteSilence(true, 8000);
      rooms.noteSilence(true, 60000);
      await rest(t, 3);
      expect(said, ["Aisha isn't answering + Leave"]);
      expect(find.text('leading'), findsNothing);
      expect(find.text('away'), findsOneWidget);
      // Nothing that needs Aisha's phone.
      expect(find.textContaining('Their phone may be asleep'), findsOneWidget);
      expect(find.text('Sync now'), findsNothing);
      expect(find.text('Ask to lead'), findsNothing);
      rooms.noteSilence(false, 9000);
      await rest(t, 3);
      expect(said.skip(1), ['Aisha is back']);
      expect(find.text('Sync now'), findsOneWidget);
      await rest(t);
    });

    testWidgets('leaving from the page', (t) async {
      await start(t, listening);
      rooms.noteSilence(true, 0);
      rooms.noteSilence(true, 8000);
      await rest(t, 3);
      await tap(t, find.text('Leave the room'));
      expect(rooms.did, ['leave']);
    });

    testWidgets('this phone is offline: Aisha is not blamed', (t) async {
      await start(t, listening, offline: true);
      rooms.noteSilence(true, 0);
      rooms.noteSilence(true, 60000);
      await rest(t, 3);
      expect(box(t).read(roomSilentProvider), isFalse);
      expect(find.text('Sync now'), findsOneWidget);
    });
  });

  testWidgets('the page follows the room by itself', (t) async {
    await start(t, lead(room(['Me'])));
    rooms.show(lead(room(['Me', 'Aisha'])));
    await rest(t, 3);
    expect(find.text('2 people listening', findRichText: true), findsOneWidget);
    rooms.show(const RoomState());
    await rest(t, 3);
    expect(find.text('Same song,\nsame moment', findRichText: true),
        findsOneWidget);
  });

  for (final size in const [Size(280, 653), Size(800, 1280)]) {
    testWidgets('fits ${size.width.round()} with large text', (t) async {
      final many = ['Me', for (var i = 0; i < 19; i++) 'Longname $i'];
      for (final s in [
        const RoomState(),
        lead(room(['Me'], knocks: knocks)),
        const RoomState(role: RoomRole.knocking, knockingName: 'Longername'),
        lead(room(many, knocks: knocks, asks: asks)),
        RoomState(
            role: RoomRole.listener,
            code: 'K7QM2X',
            room: room(['Longername', 'Me'])),
      ]) {
        await start(t, s, size: size, text: 1.35);
        await t.drag(find.byType(ListView), const Offset(0, -400));
        await rest(t, 3);
        expect(t.takeException(), isNull, reason: s.role.name);
        await t.pumpWidget(const SizedBox());
      }
    });
  }

  testWidgets('what TalkBack taps is big enough and has a name', (t) async {
    final view = t.ensureSemantics();
    for (final s in [
      lead(room(['Me'], knocks: knocks)),
      lead(room(['Me', 'Aisha', 'Rohan'], asks: asks)),
    ]) {
      await start(t, s, size: const Size(393, 1300));
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await t.pumpWidget(const SizedBox());
    }
    expect(find.byType(NoorRoom), findsNothing);
    view.dispose();
  });
}
