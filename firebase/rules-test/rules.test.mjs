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
  await assertSucceeds(as('aanya').ref(`${R}/queue`).set([song('x')]));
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
    as('rohan').ref(`${R}/asks/a1`).set(ask('rohan', 'x')),
  );
  await assertFails(
    as('rohan').ref(`${R}/asks/a1`).set(ask('rohan', 'y')),
  );
  await assertFails(
    as('rohan').ref(`${R}/asks/a2`).set(ask('aanya', 'x')),
  );
  await assertFails(
    as('zaid').ref(`${R}/asks/a3`).set(ask('zaid', 'x')),
  );
});

test('the star hands over, and can end the room', async () => {
  await assertSucceeds(as('aanya').ref(`${R}/info/star`).set('rohan'));
  await assertSucceeds(as('rohan').ref(`${R}/play/pos`).set(10));
  await assertFails(as('aanya').ref(`${R}/play/pos`).set(10));
  await assertSucceeds(as('rohan').ref(R).remove());
});

// What the app really sends: a song, and an ask for one.
const song = (id) => ({
  videoId: id, title: 'Tu Mil Jaaye', artist: 'T-Series',
  thumbnailUrl: 'https://i.ytimg.com/vi/x/hq.jpg', isOfficial: true,
});
function ask(uid, id) {
  return { kind: 'song', uid, name: 'Rohan', song: song(id), at: 5 };
}

test('knocks carry a name and a time, nothing else', async () => {
  await assertSucceeds(
    as('zaid').ref(`${R}/knocks/zaid`).set({ name: 'Zaid', at: 5 }));
  await assertFails(
    as('zaid').ref(`${R}/knocks/zaid`).set({ name: 'Zaid', at: 5, junk: 'x'.repeat(5000) }));
  await assertFails(
    as('zaid').ref(`${R}/knocks/zaid`).set({ name: 'x'.repeat(25), at: 5 }));
  await assertFails(
    as('zaid').ref(`${R}/knocks/zaid`).set({ name: 'Zaid', at: 'soon' }));
  // The star still answers.
  await assertSucceeds(as('aanya').ref(`${R}/knocks/zaid/answer`).set('no'));
});

test('a member stores only a name and two times', async () => {
  await assertSucceeds(as('rohan').ref(`${R}/members/rohan/seen`).set(9));
  await assertSucceeds(as('rohan').ref(`${R}/members/rohan/name`).set('Ro'));
  await assertFails(as('rohan').ref(`${R}/members/rohan/blob`).set('x'.repeat(5000)));
  await assertFails(as('rohan').ref(`${R}/members/rohan/seen`).set('later'));
});

test('asks: only the real shape, sizes capped', async () => {
  await assertSucceeds(as('rohan').ref(`${R}/asks/1-rohan`).set(ask('rohan', 'abc')));
  await assertSucceeds(as('rohan').ref(`${R}/asks/star-rohan`)
    .set({ kind: 'star', uid: 'rohan', name: 'Rohan', at: 5 }));
  const huge = ask('rohan', 'abc');
  huge.song.title = 'x'.repeat(501);
  await assertFails(as('rohan').ref(`${R}/asks/2-rohan`).set(huge));
  const extra = ask('rohan', 'abc');
  extra.payload = 'x'.repeat(5000);
  await assertFails(as('rohan').ref(`${R}/asks/3-rohan`).set(extra));
  const local = ask('rohan', 'abc');
  local.song.localUri = 'content://media/1';
  await assertFails(as('rohan').ref(`${R}/asks/4-rohan`).set(local));
  await assertFails(as('rohan').ref(`${R}/asks/5-rohan`)
    .set({ ...ask('rohan', 'abc'), kind: 'admin' }));
  await assertFails(as('rohan').ref(`${R}/asks/${'k'.repeat(65)}`).set(ask('rohan', 'abc')));
});

test('the shared queue: twenty songs at most, never a phone file', async () => {
  const twenty = Array.from({ length: 20 }, (_, i) => song(`v${i}`));
  await assertSucceeds(as('aanya').ref(`${R}/queue`).set(twenty));
  await assertFails(as('aanya').ref(`${R}/queue`).set([...twenty, song('v20')]));
  await assertFails(as('aanya').ref(`${R}/queue`)
    .set([{ ...song('a'), localUri: 'content://media/1' }]));
  await assertFails(as('rohan').ref(`${R}/queue`).set([song('a')]));
});

// ── The library of an account ───────────────────────────────────────────────

const google = (uid) =>
  env.authenticatedContext(uid, { firebase: { sign_in_provider: 'google.com' } })
    .database();
const library = (rev, was = '', more = {}) => ({
  v: 1, rev, was, at: { '.sv': 'timestamp' },
  liked: '[]', playlists: '[]', singers: '[]', albums: '[]', ...more,
});

test('a library: only its owner, signed in with Google', async () => {
  const L = 'users/meera/library';
  await assertSucceeds(google('meera').ref(L).set(library('a')));
  await assertSucceeds(google('meera').ref(L).get());
  await assertSucceeds(google('meera').ref(`${L}/rev`).get());
  for (const other of [google('zaid'), nobody(), as('meera')]) {
    await assertFails(other.ref(L).get());
    await assertFails(other.ref('users/meera').get());
    await assertFails(other.ref(L).set(library('b', 'a')));
    await assertFails(other.ref('users/meera').remove());
  }
  await assertFails(google('meera').ref('users').get());
});

test('a library: nobody writes over what another phone just wrote', async () => {
  const r = google('meera').ref('users/meera/library');
  await assertSucceeds(r.set(library('a')));
  await assertFails(r.set(library('b')));
  await assertFails(r.set(library('b', 'x')));
  await assertSucceeds(r.set(library('b', 'a')));
  await assertFails(r.set(library('c', 'a')));
});

test('a library: only its own fields, of a sane size', async () => {
  const r = google('meera').ref('users/meera/library');
  await assertFails(r.set(library('a', '', { extra: 'x' })));
  await assertFails(r.set(library('a', '', { liked: ['x'] })));
  await assertFails(r.set(library('a', '', { singers: 'x'.repeat(1000001) })));
  await assertFails(r.set(library('a', '', { at: 5 })));
  const { liked, ...without } = library('a');
  await assertFails(r.set(without));
  await assertFails(google('meera').ref('users/meera/photos').set('x'));
  await assertFails(google('meera').ref('users/meera').set('x'));
});

test('a library: its owner can delete it', async () => {
  await assertSucceeds(google('meera').ref('users/meera/library').set(library('a')));
  await assertSucceeds(google('meera').ref('users/meera').remove());
  await assertSucceeds(google('meera').ref('users/meera/library').set(library('b')));
});
