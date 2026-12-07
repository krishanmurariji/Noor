// Battery: what Noor does on its own while nobody is looking. Each of
// these once kept a phone busy in the background (and Android closed
// Noor for it); they must not come back.
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/services/rooms/room.dart';
import 'package:noor/services/rooms/room_store.dart';

/// Counts how often this phone tells the room it's still here.
class _CountingStore extends MemoryRoomStore {
  _CountingStore(super.db, super.uid);
  int beats = 0;
  @override
  Future<Object?> write(String path, Object? value) {
    if (path.endsWith('/seen')) beats++;
    return super.write(path, value);
  }
}

void main() {
  testWidgets('alone in its room, a phone checks in every 2 minutes, '
      'not every 15 seconds', (t) async {
    var now = 1000000;
    final store = _CountingStore(MemoryRoomDb(), 'aanya');
    final c = RoomController(store, clock: () => now);
    await c.start('Aanya');
    // The first readings (for the clock) at the start.
    await t.pump(const Duration(seconds: 1));
    final start = store.beats;
    for (var s = 0; s < 600; s += 15) {
      now += 15000;
      await t.pump(const Duration(seconds: 15));
    }
    // Ten minutes alone: about five check-ins, not forty.
    expect(store.beats - start, inInclusiveRange(4, 6));
    c.dispose();
  });

  testWidgets('with someone in the room: every 15 seconds, at once when they '
      'come in', (t) async {
    var now = 1000000;
    final db = MemoryRoomDb();
    final store = _CountingStore(db, 'aanya');
    final c = RoomController(store, clock: () => now);
    final code = await c.start('Aanya');
    await t.pump(const Duration(seconds: 1));
    for (var s = 0; s < 60; s += 15) {
      now += 15000;
      await t.pump(const Duration(seconds: 15));
    }
    final before = store.beats;
    await MemoryRoomStore(db, 'x').write(
        'rooms/$code/members/rohan',
        {'name': 'Rohan', 'at': 2, 'seen': RoomStore.serverTime});
    await t.pump(const Duration(milliseconds: 50));
    expect(store.beats, before + 1, reason: 'at once when someone comes in');
    for (var s = 0; s < 60; s += 15) {
      now += 15000;
      await t.pump(const Duration(seconds: 15));
    }
    expect(store.beats - before, inInclusiveRange(4, 6));
    c.dispose();
  });
}
