# Noor test plan

How Noor is tested, by kind of testing: what each kind protects against,
where its tests live, and how they run. Everything in the "Automatic"
column runs on every push (GitHub Actions) with no phone needed, except
where noted.

Run it all locally:

```bash
flutter analyze && flutter test
```

Database rules (needs Java and Node):

```bash
npx firebase-tools emulators:exec --only database --project noor-rules-test "npm --prefix firebase/rules-test test"
```

## At a glance

| Kind | Protects against | Where | Automatic |
|---|---|---|---|
| Functional | Features doing the wrong thing | most of `test/` | every push (CI) |
| Security | Leaks, takeover, abuse of the room server | `security_audit_test`, `security_test`, `network_security_test`, `firebase/rules-test`, `tool/osv_check.py` | every push + weekly (Security) |
| Negative | Bad answers from servers, bad input | `fuzz_new_features_test`, `stream_failure_handling_test`, `playback_failure_test`, `robustness_search_test` | every push |
| Fuzz | Crashes on input nobody thought of | `fuzz_test`, `fuzz_new_features_test` | every push |
| Destructive | Corrupt saved data, storms of changes, things vanishing mid-use | `robustness_data_test`, `fuzz_new_features_test`, `room_queue_sheet_test`, `offline_test` | every push |
| Responsive | Overflow on small/large screens and large text | `responsive_test`, `new_screens_responsive_a11y_test` | every push |
| Accessibility | TalkBack users locked out | `accessibility_test`, `new_screens_responsive_a11y_test` | every push |
| Performance | Slowness with a big library | `performance_test`, `perf_new_features_test` | every push |
| Compatibility | Android versions and devices | `compatibility_test`, emulator runs | every push / when the phone side changes |
| End to end on Android | The real app on a real Android system | `integration_test/` | branch pushes that change `lib/services`, `android` or packages (Emulator tests); by hand before a release |
| Manual | Sound, Bluetooth, battery, several phones | `docs/ACCEPTANCE.md` | by hand, after big changes |

## Security

What a music app like Noor has to get right, and how each is checked:

| Risk | Check |
|---|---|
| Keys or passwords committed to the repository | `security_audit_test`: every tracked file scanned for Google/GitHub/AWS/Slack keys, private keys, a real database address, signing passwords; no key files tracked. Full history scanned by hand (clean). |
| Other apps driving Noor | `security_audit_test`: only the launcher screen, the media service and the headset-button receiver are open to other apps; noor:// links and voice requests are capped to a 200-character search; the update installer's receiver is private, checks it is Noor's own install, opens only a system screen and strips file access. |
| Data leaving the phone | No backups (`allowBackup=false`); plain HTTP only to the phone itself (`network_security_test`); permissions limited to a known list (no contacts, location, camera, microphone, SMS). |
| Malicious content from YouTube / YouTube Music | Images only from Google image hosts over https (look-alike hosts, user-info tricks and other schemes rejected); singer/album ids only in their real shapes; credit text stripped of invisible and direction-flipping characters; titles capped. |
| Room server abuse | Database rules tested in Firebase's emulator: who may read and write what, plus size and shape limits (no junk fields, names ≤ 24, song fields capped, queue ≤ 20, no phone files). |
| Tampered updates | `updater_test`: only releases from this repository, only with a checksum, a mismatching download is thrown away; Android itself refuses an APK signed with another key. |
| Vulnerable packages | `tool/osv_check.py` against the OSV database on every push and weekly. |
| Secrets in logs | `security_test`: query strings, tokens and passwords are redacted from the playback log. |

**Recommended, outside the code:** turn on Firebase App Check for the
database, and set a budget alert in the Firebase console. The rules stop
anyone writing junk, but anyone with the app could still create many empty
rooms. App Check plus an alert make that visible and expensive.

## Functional

Each feature has tests against real recorded answers where it talks to
YouTube Music (`test/fixtures/ytmusic`). The room in the Queue sheet is
covered by `room_queue_sheet_test`:
- the star's Now playing and Up next, including dragging songs, where the
  playing song is hidden and positions have to be mapped back;
- a listener tapping a song to ask the star for it;
- the empty states;
- the plain Queue when this phone is alone in its room.

## Negative, fuzz and destructive

- 1,250 randomly damaged real YouTube Music answers go through every
  parser. Ids, images and titles must come out clean.
- 2,000 random descriptions go through the credit and name readers.
- Nine kinds of misbehaving server: 500, 429, an HTML page, an empty
  answer, cut-off JSON, broken text, no connection, a bad certificate.
- Eight kinds of corrupt saved singers and albums.
- A 5,000-step random storm of add, remove and move on the queue.
- The room vanishing while its sheet is open, and members churning fast.

## Responsive and accessibility

Screens are checked at 280×653 (foldable cover), 320×480, 360×640,
411×915 (Galaxy S24) and 1280×800, with normal and the largest text Noor
allows, for overflow and errors. Android's accessibility checks run on
each screen:
- touch targets at least 48 px;
- every button named for TalkBack;
- readable contrast.

## Performance (measured on a CI-class machine)

| Scenario | Result |
|---|---|
| Delete everywhere + Undo, 200 playlists × 100 songs | ~50 ms per delete |
| 1,000 Add to queue on a 5,000-song list | 0.2 s total |
| 2,000 "what plays next" lookups, 5,000 favourites, 100 playlists | 0.4 s total |
| 400 YouTube Music page reads | 0.5 s total |
| Room sheet, 20 people, 5,000-song list | 8 song rows built |
| Room zoom effect | 0 rebuilds of the app while it plays |
| Home with 5,000 favourites | only visible rows built (`performance_test`) |

## What only a person can check

See `docs/ACCEPTANCE.md`: sound actually playing, Bluetooth and headphones,
screen off for minutes, battery, the lock screen, and rooms across several
real phones (your S24, Oppo and vivo). Re-run it after big changes.

## Findings from the December 2026 round (all fixed)

1. **Invisible and direction-flipping characters** in credits from video
   descriptions reached the screen. A name could display as something it
   is not.
2. **The room database accepted any extra data** in knocks, members and
   song asks, and any size of shared queue. It is now limited to the exact
   fields Noor writes, with sizes capped. *The updated rules must be
   published in the Firebase console.*
3. **YouTube Music answering with a page that is not JSON** (an error
   page, an empty or cut-off answer) showed a raw error instead of the
   friendly message.
4. **A Wi-Fi login page** (hotels, trains) answering instead of the room
   server caused an unhandled error. It is now a normal "couldn't reach
   the room".
5. **Overflow on narrow phones and large text** in:
   - the singer and album pills;
   - the room pill's star name;
   - the numbers in the song details.
6. **Accessibility:**
   - the Queue sheet's handle was 40×30 px and unnamed;
   - the song details handle was too short;
   - both "tap outside to close" areas were unnamed for TalkBack.

## Why a stale label got through, and what changed

The Settings row said a left swipe on a song offers **Like**; the swipe
really offers **Add to queue**, **Playlist** and **Delete**. Over a thousand
tests passed the whole time. Why:

1. **The tests checked the code, not the promise.** Every test was written
   alongside the code by the same author, so each one checked what the code
   did, never what the app *says* it does. Nothing compared the Settings text
   with the swipe.
2. **Nobody looked at the screens.** Widget tests find widgets by key; they
   do not read a screen the way a person does.
3. **"Green" was the finish line.** A passing suite was reported as "done",
   when it only means "nothing we thought to check broke".

What the process is now:

| Step | What it catches |
|------|-----------------|
| **Text matches behaviour.** Every sentence the app shows about what a gesture or button does gets a test that performs the action and compares (`settings_text_matches_app_test.dart`). | Stale labels and help text |
| **Red first.** A new test is run once against the old code and must fail there (the Settings test failed on "Like"; the Windows test failed before the rows were hidden). A test that cannot fail proves nothing. | Tests that pass by accident |
| **Screenshots before pushing.** Changed screens are rendered (`tool/readme/screens_test.dart`) and looked at, and sent along with the change. | Overlaps, wrong wording, odd spacing |
| **Real-device flows in CI.** The emulator workflow drives the real APK on Android; the Windows workflow starts the real `noor.exe`. | Crashes that mocks hide |
| **An honest split.** Each report says what was checked by a machine and what still needs a person (sound, feel, real networks; see above). | Over-claiming |

The Windows build is checked by CI to **build** and to **start and stay
up**. Playing sound on Windows needs a person to listen.
