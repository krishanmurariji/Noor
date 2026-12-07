// Who may do what in a room, against the real database rules
// (firebase/database.rules.json) in Firebase's own emulator.
// Run: firebase emulators:exec --only database "npm --prefix firebase/rules-test test"
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';

let env;
const R = 'rooms/ABC123';

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'noor-rules-test',
    database: {
      rules: readFileSync(new URL('../database.rules.json', import.meta.url), 'utf8'),
      host: '127.0.0.1',
      port: 9000,
    },
  });
});
after(() => env.cleanup());

// A room: star Aanya, listener Rohan; Bilal is blocked; Zaid is a stranger.
beforeEach(async () => {
  await env.clearDatabase();
  await env.withSecurityRulesDisabled((ctx) =>
    ctx.database().ref(R).set({
      info: { star: 'aanya', starName: 'Aanya', name: 'Aanya', at: 1 },
      members: {
        aanya: { name: 'Aanya', at: 1, seen: 1 },
        rohan: { name: 'Rohan', at: 2, seen: 2 },
      },
      play: { pos: 0, playing: true, at: 1 },
      blocked: { bilal: 'Bilal' },
    }),
  );
});

const as = (uid) => env.authenticatedContext(uid).database();
const nobody = () => env.unauthenticatedContext().database();

test('signed out: nothing at all', async () => {
  await assertFails(nobody().ref(`${R}/info`).get());
  await assertFails(nobody().ref(R).get());
  await assertFails(nobody().ref('rooms/NEW111').set({ info: { star: 'x' } }));
});

test('anyone signed in sees a room name, only members see the room', async () => {
  await assertSucceeds(as('zaid').ref(`${R}/info`).get());
  await assertFails(as('zaid').ref(R).get());
  await assertFails(as('zaid').ref(`${R}/play`).get());
  await assertSucceeds(as('rohan').ref(R).get());
});

test('nothing lists all the rooms', async () => {
  await assertFails(as('zaid').ref('rooms').get());
  await assertFails(as('rohan').ref('rooms').get());
});

test('a new room only with yourself as the star', async () => {
  await assertSucceeds(
    as('zaid').ref('rooms/NEW111').set({ info: { star: 'zaid', name: 'Z' } }),
  );
  await assertFails(
    as('zaid').ref('rooms/NEW222').set({ info: { star: 'aanya', name: 'A' } }),
  );
});

test("nobody takes over someone else's room", async () => {
  await assertFails(as('zaid').ref(R).set({ info: { star: 'zaid' } }));
  await assertFails(as('zaid').ref(`${R}/info/star`).set('zaid'));
  await assertFails(as('rohan').ref(`${R}/info/star`).set('rohan'));
  await assertFails(as('rohan').ref(R).remove());
});

test('only the star sets what plays, the queue and the members', async () => {
  await assertSucceeds(as('aanya').ref(`${R}/play`).set({ pos: 5, playing: true, at: 2 }));
  await assertSucceeds(as('aanya').ref(`${R}/queue`).set([{ id: 'x' }]));
  await assertFails(as('rohan').ref(`${R}/play`).set({ pos: 99, playing: false, at: 3 }));
  await assertFails(as('rohan').ref(`${R}/queue`).set([]));
  await assertFails(as('rohan').ref(`${R}/members/aanya`).remove());
  await assertSucceeds(as('aanya').ref(`${R}/members/rohan`).remove());
});

test('nobody lets themselves in', async () => {
  await assertFails(
    as('zaid').ref(`${R}/members/zaid`).set({ name: 'Zaid', at: 3, seen: 3 }),
  );
});

test('a member: still-here time, own name, leaving', async () => {
  await assertSucceeds(as('rohan').ref(`${R}/members/rohan/seen`).set(99));
  await assertSucceeds(as('rohan').ref(`${R}/members/rohan/name`).set('Rohan K'));
  await assertFails(as('rohan').ref(`${R}/members/aanya/name`).set('Rohan'));
  await assertFails(as('rohan').ref(`${R}/members/aanya/seen`).set(99));
  await assertSucceeds(as('rohan').ref(`${R}/members/rohan`).remove());
});

test('names stay short', async () => {
  await assertFails(as('rohan').ref(`${R}/members/rohan/name`).set('x'.repeat(25)));
  await assertFails(as('rohan').ref(`${R}/members/rohan/name`).set(42));
  await assertFails(
    as('zaid').ref(`${R}/knocks/zaid`).set({ name: 'x'.repeat(25), at: 1 }),
  );
});

test('knocking: for yourself, not when blocked, never answering it', async () => {
  await assertSucceeds(as('zaid').ref(`${R}/knocks/zaid`).set({ name: 'Zaid', at: 1 }));
  await assertSucceeds(as('zaid').ref(`${R}/knocks/zaid`).get());
  // Members read the whole room (the knocker's name only); outsiders don't.
  await assertSucceeds(as('rohan').ref(`${R}/knocks/zaid`).get());
  await assertFails(as('omar').ref(`${R}/knocks/zaid`).get());
  await assertFails(as('zaid').ref(`${R}/knocks/omar`).set({ name: 'Omar', at: 1 }));
  await assertFails(
    as('zaid').ref(`${R}/knocks/zaid`).set({ name: 'Zaid', at: 1, answer: 'yes' }),
  );
  await assertFails(as('bilal').ref(`${R}/knocks/bilal`).set({ name: 'B', at: 1 }));
  await assertFails(as('zaid').ref(`rooms/NOROOM/knocks/zaid`).set({ name: 'Z', at: 1 }));
  await assertSucceeds(as('zaid').ref(`${R}/knocks/zaid`).remove());
});

test('the blocked learn they are blocked, nobody else reads the list', async () => {
  await assertSucceeds(as('bilal').ref(`${R}/blocked/bilal`).get());
  await assertFails(as('zaid').ref(`${R}/blocked`).get());
  await assertFails(as('bilal').ref(`${R}/blocked/bilal`).remove());
});

test('asking for a song: members, in their own name, once', async () => {
  await assertSucceeds(
    as('rohan').ref(`${R}/asks/a1`).set({ uid: 'rohan', song: { id: 'x' } }),
  );
  await assertFails(
    as('rohan').ref(`${R}/asks/a1`).set({ uid: 'rohan', song: { id: 'y' } }),
  );
  await assertFails(
    as('rohan').ref(`${R}/asks/a2`).set({ uid: 'aanya', song: { id: 'x' } }),
  );
  await assertFails(
    as('zaid').ref(`${R}/asks/a3`).set({ uid: 'zaid', song: { id: 'x' } }),
  );
});

test('the star hands over, and can end the room', async () => {
  await assertSucceeds(as('aanya').ref(`${R}/info/star`).set('rohan'));
  await assertSucceeds(as('rohan').ref(`${R}/play/pos`).set(10));
  await assertFails(as('aanya').ref(`${R}/play/pos`).set(10));
  await assertSucceeds(as('rohan').ref(R).remove());
});
