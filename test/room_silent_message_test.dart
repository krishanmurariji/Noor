import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/app.dart';
import 'package:noor/providers/connection_provider.dart';
import 'package:noor/providers/player_provider.dart';
import 'package:noor/providers/room_provider.dart';
import 'package:noor/services/rooms/room.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/noor_frame.dart';

/// The whole app: the pop-up of a leader who does not answer leaves the room.
void main() {
  testWidgets('"Aisha isn\'t answering" has a Leave that works', (t) async {
    SharedPreferences.setMockInitialValues({'noor_welcome_seen': true});
    final r = room(['Aisha', 'Me']);
    late FakeRoom rooms;
    await t.pumpWidget(ProviderScope(overrides: [
      playerProvider
          .overrideWith((ref) => FakePlayer(const NebulaPlayerState())),
      connectionProvider.overrideWith((ref) => FakeNet(Connection.online)),
      roomProvider.overrideWith((ref) => rooms = FakeRoom(ref,
          RoomState(role: RoomRole.listener, code: r.code, room: r), 'me')),
    ], child: const NebulaApp()));
    await rest(t);
    rooms.noteSilence(true, 0);
    rooms.noteSilence(true, 8000);
    await rest(t, 5);
    expect(find.text("Aisha isn't answering"), findsOneWidget);
    await t.tap(find.text('Leave'));
    await rest(t);
    expect(rooms.did, ['leave']);
    expect(find.text("Aisha isn't answering"), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}
