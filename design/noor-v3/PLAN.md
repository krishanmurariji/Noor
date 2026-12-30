# Building Noor version 3, step by step

Each step leaves an app that works. Do one step per session, tick it here, and
write under **Notes** what the next session has to know.

Branch: everything happens on `claude/noor-v3`, made from `master`. Nothing
goes to `master` before step 12 is done and the owner says so: a push to
`master` updates everyone's phone.

How it stays usable while it is half built: the new screens are new files. A
screen that is not built yet opens the old one, with the old bottom card
hidden. The old screens and their tests are deleted only in step 12.

- [x] **0. Safety net**
- [x] **1. Look**
- [x] **2. Frame**
- [x] **3. Home**
- [x] **4. Player**
- [x] **5. Queue, details, playlists**
- [x] **6. Library**
- [x] **7. Singers**
- [x] **8. Search**
- [x] **9. Settings**
- [x] **10. Listen together**
- [x] **11. Welcome, empty, offline, earbuds**
- [ ] **12. Tidy up and release**
- [x] **13. Google account** (built; the new database rules must be published)

---

## 0. Safety net

Nothing visible changes.

1. Flutter 3.47.9 works, `flutter pub get`, `flutter analyze
   --no-fatal-infos`, `flutter test`. Write the number of passing tests into
   the notes: it is the baseline.
2. `.github/workflows/android-release.yml`: builds that are not from `master`
   must not become the public download. In "Publish build release" use
   `--latest` only when `$GITHUB_REF_NAME` is `master`, else
   `--prerelease --latest=false`. The updater already ignores prereleases.
   Correct the comment at the top and `docs/RELEASING.md`.
3. `android/app/build.gradle` (the Groovy file is the one Gradle uses): a
   `debug` build type with `applicationIdSuffix ".dev"` and the name "Noor
   dev" (`resValue` or a manifest placeholder for the label). Then
   `flutter run` puts a second app beside the real one, and nobody has to
   uninstall Noor, which would delete their library.
4. A test that opens a library saved by today's version (liked, playlists,
   history, last played, saved albums and singers) and finds all of it. It
   has to stay green to the end.

Done when: the checks pass, and a push to `claude/noor-v3` gives a test build
marked "Pre-release" on GitHub while "Latest" stays the last master build.

## 1. Look

Spec 1, 12.

1. `pubspec.yaml`: the families `Inter` (300, 400, 500, 700) and `Fascinate`
   from `assets/fonts`. Font licences on the licence page
   (`LicenseRegistry`), texts in `design/noor-v3/LICENSES.md`.
2. `lib/theme/noor_look.dart`, `noor_shapes.dart`, `noor_icons.dart` and
   `test/noor_look_test.dart` are there: read them, run the test.
3. New `lib/widgets/noor3/`: small parts every screen uses, each with a
   test: `NoorPicture` (artwork in a shape, with or without ring,
   placeholder), `NoorCircleButton`, `NoorPill`, `NoorChip`, `NoorSwitch`,
   `NoorHeading` (`**bold**` light), `NoorEmpty`, `NoorTopRow`,
   `NoorPageHeader`, `NoorStrip`.
4. `tool/shots/noor_v3_shots_test.dart`: draws any screen at 393 × 852 with
   the real fonts and `NoorArtwork.debugImageFor` pictures into
   `build/shots/`. Every later step uses it to compare with `screens/`.

Done when: one picture with all parts looks like the prototype's.

## 2. Frame

Spec 2, 3 (dock and sheets), 12.

1. `lib/screens/noor_stage.dart`: layers, the controller `p`, dragging,
   Back, nested navigator, small sheet host, message host.
2. `lib/screens/noor_dock.dart`: bar, black button with all its states, song
   card, queue card.
3. The player and queue sheets with their real geometry and simple contents
   (cover, name, place; list of the queue). They are finished in 4 and 5.
4. `NebulaApp` starts `NoorStage`. Notices, room events, earbuds and update
   messages go to the new message host (`NoorToast.showIn` keeps working).
5. Until their step: Library and Singers open the old `HomeScreen` as a page,
   Search the old `SearchPage`, the gear the old `SettingsScreen`, the room
   button the old room sheet. An `InheritedWidget` hides the old
   `MiniPlayer` in them.

Tests: `p` follows a drag and settles right for slow, fast and half drags;
Back in every state; no button points at the open page; the black button's
tap, double tap and hold; song card appears with the first song; sizes 280 ×
653 to 1280 × 800; text .85 to 1.35.

Done when: a song can be played, paused, opened, queued through and closed
with the new frame on a phone.

## 3. Home

Spec 4, 13 (log and message of the day), 14.

1. `listening_log.dart` + provider: fed by the player, cleared with History.
2. `daily_message.dart`, pure Dart, with a test for every kind, for ties, for
   too little data, for the same day twice, for the day after.
3. The provider that fetches singers' pages for kinds 0, 1, 2 and 4 when the
   app opens, at most six requests a day, silently giving up offline.
4. `lib/screens/noor_home.dart`: the message, the scatter, all states.
5. Compare with `screens/2-home-*.jpg`.

## 4. Player

Spec 5 (player), 3, 10 (what the player shows in a room).

Cover with the melting wave, ring with dot, sliding, double tap, hold, second
line for loading, waiting and errors, the 100 % layout, play mode chooser.
Remember the play mode. No turntable, no volume knob.

Port what these protect: `player_screen_test`, `upnext_and_player_route_test`,
`youtube_wait_test`, `equalizer_and_volume_test` (without the knob).

Check the frame time while a song plays: `flutter run --profile`, nothing may
repaint when the player is closed.

## 5. Queue, details, playlists

Spec 5 (queue and sheets), 13 (shuffle), 14, 3 (hold and drag).

1. Shuffle inside `NebulaAudioHandler` first, with tests in
   `audio_handler_test.dart`: the announced next song is the one that plays;
   queued songs stay in front; "In order" brings the order back; the list
   changes while shuffled; end of the list; one song.
2. `lib/widgets/noor3/song_row.dart`: the row for every list, with swipe,
   ⋯, actions, hold and drag, TalkBack actions. It takes over the logic of
   `NoorSongRow` (`_toggleQueue`, `_deleteEverywhere` …) unchanged.
3. Queue, song details, add to a playlist, new playlist.

Port: `reorder_and_swipe_test`, `song_row_test`, `song_info_*_test`,
`room_queue_sheet_test`, `settings_text_matches_app_test`.

## 6. Library

Spec 6. `lib/screens/noor_library.dart`, album page, playlist page. From here
"Library" opens the new page.

A list of 5,000 liked songs opens and scrolls without a hitch
(`performance_test.dart` has the pattern).

## 7. Singers

Spec 7. Singers, one singer, all songs. Port `singer_screens_test`. Loading,
failure and "no page found" as today.

## 8. Search

Spec 8. Field, recent, suggestions, results by kind, filter sheet, own
playlists, offline, voice through Android's window. Port
`search_suggestions_test`, `search_filter_test`, `search_singer_reveal_test`,
`offline_test`. `security_audit_test` must pass without a new permission.

## 9. Settings

Spec 9. Every row of today's Settings is there; go through
`settings_screen.dart` from top to bottom and tick them off. Port
`settings_and_gestures_test`, `settings_motion_test` (behaviour, not motion),
`windows_platform_test`.

## 10. Listen together

Spec 10. New page over `roomProvider`. Port `rooms_test`. Try it with two
phones, one with the old version: both must understand each other.

## 11. Welcome, empty, offline, earbuds

Spec 11. The welcome screens exactly as in `screens/1-sign-up-*.jpg`. Somebody
who already has a library never sees them.

## 12. Tidy up and release

1. Delete what spec 16 lists. For every deleted test, name the new one that
   protects the same thing in the notes.
2. Colours of the launch picture and system bars; `noor_palette` gone;
   README pictures (`tool/readme`), website text, `docs/TEST_PLAN.md`.
3. Full run: tests, analyzer, emulator workflow, `docs/ACCEPTANCE.md` on a
   real phone, update over the current version with a full library.
4. Ask the owner. Only after a clear yes: merge into `master`.

## 13. Google account

After the release, only when the owner wants it. Needs the owner in the
Firebase console: Google as a sign-in method, the SHA-1 of the release key, a
web client id. The app has no Firebase SDK and uses REST; keep it so
(`google_sign_in` for the token, `accounts:signInWithIdp` for the account).
Library under `users/<uid>` with rules that let only that user read and write,
tests in `firebase/rules-test`. Merge on first login, never overwrite. Then the
box in Settings, the account page, the account screen in Welcome. Say in the
README what is stored and how to delete it.

Set up by the owner on 2026-12-30, in the Firebase project of the rooms:
Google is on, Anonymous too (the rooms need it). The web client id, public like
the API key: `928553733032-fqdf0un4o819avju3q1ogijtmi47htjn.apps.googleusercontent.com`.
SHA-1 of the release key, read from build 282:
`39:C4:DB:EF:91:4A:BC:72:EA:CD:2A:64:3E:65:E3:8A:D0:DE:25:2A`. Not confirmed
yet: that it was added to the Android app `com.noor.music` there. Test builds
`com.noor.music.dev` would need their own.

---

## Notes

<!-- newest first: date, step, what the next session must know -->

### 2026-12-29, step 1

* Nothing uses the new parts yet: the app looks as before. 1,139 tests pass.
* `lib/widgets/noor3/`: `noor_buttons.dart` (round button, pill, chip),
  `noor_top.dart` (top row, page header), the others by their name.
  `noor_tap.dart` is under all of them: one TalkBack element, 48 px, a line for
  the keyboard. Use it for new things to tap.
* A `NoorCircleButton` of 44 takes 48 of the page and a chip 48 in height, for
  the finger. So leave 4 px less room around them than `app.css` says.
* `NoorHeading(balanced: true)` breaks lines as the prototype does; use it for
  what a page says in `NoorLook.message`. `NoorHeading.name` is for names of
  singers, albums and playlists.
* In a row of Settings the whole row is the switch and draws
  `NoorSwitchPicture`.
* Compare: `tool/shots/noor_v3_shots_test.dart` has `shot(...)`, and
  `stand_in_art.dart` draws the prototype's covers ('im/kesariya.jpg',
  'im/a-arijit-singh.jpg'), so both pictures can be laid on each other.
* The licences are in `assets/licenses` and on Flutter's licence page, but no
  button in the app opens that page. Ask the owner in step 9 whether Settings
  gets a "Licences" row.

### 2026-12-29, step 0

* Baseline: 1,101 tests pass, 1,106 with the 5 new ones in
  `test/saved_library_test.dart`. No errors or warnings from the analyzer.
* Proven on GitHub: build 274 from `claude/noor-v3` is marked "Pre-release", and
  "Latest" stayed build 273 from `master`.
* Emulator run 161 failed: search, play and offline passed, but the rooms test
  never started. The app of the test before it was still installed, because
  `flutter drive` tried to remove `com.noor.music`. The workflow now removes
  `com.noor.music.dev` itself, and run 162 passed with all three tests.
* The owner wants the design files kept on this branch for now and deleted later
  (ask before step 12 merges into `master`).
* `flutter run` and `flutter run --profile` install "Noor dev"
  (`com.noor.music.dev`). Its shortcuts are in `android/app/src/debug/res`: a
  change to the shortcuts in `src/main` has to be made there too. The emulator
  workflow uses the `.dev` name.
* Test versions from GitHub are release builds: they install over the real Noor
  and keep its library.
* Fixed on the way, found by tests that failed on Windows: two playlists made in
  the same instant could get the same id; the log test could not delete its
  open file.
* On the owner's computer Flutter 3.47.9 is in `D:\Projects\flutter-3.47.9`; the
  `flutter` in the PATH is 3.41.4, so use the full path. It changes line
  endings in `linux/`, `macos/`, `windows/` and adds to
  `android/gradle.properties`: restore those, do not commit them.
* Two test runs at once: only when `build/unit_test_assets` is already there.
  Else both write it and tests fail with "ink_sparkle.frag".

**Step 2 (29 December 2026).** 1,188 tests pass, no errors or warnings. Drawn
beside the prototype (page, player, queue, choosing a mode): the same. Not
tried on a phone yet, not pushed.

* `NoorStageScope.of(context)` is how a page talks to the frame: `open(page)`,
  `moveTo(0/1/2)`, `showSheet(title, body)`. It is null outside the frame. Old
  sheets above the frame open pages with `NoorStageScope.pages(context)`.
* A new page goes into `_oldPage` in `noor_stage.dart` in place of the old one.
  A page pushed elsewhere needs `settings: NoorPage.x.route`, or it counts as
  the page under it. `NoorPull` around anything lets a finger pull the sheets
  (step 3: Home, swipe up; the old Home does not have it).
* `now_playing_provider.dart`: what plays, the line under the name, the play
  mode, what comes next, play / next / previous. Use these in the new screens.
* Not in the new player yet, but in the old one: moving inside the song,
  sliding the cover, like, details, volume, equalizer (step 4); moving songs
  and their actions in the queue (step 5).
* Shuffle still picks a random song each time, so in Shuffle the queue and its
  card show the list's order, not what really comes. Step 5 mends that.
* On Search the black button shows the search icon and brings back the
  keyboard. The microphone comes with the voice search in step 8.
* The room button opens today's room pill in a small sheet, not the old room
  sheet: that one cannot join a room.
* On a short phone the queue starts a little lower than 70 %, or it would cover
  the small cover.
* Messages are at the bottom now, so `home_empty_state_test` looks for "Undo"
  there. `island_glyphs.dart` and `main_shell.dart` are unused: step 12.

**Step 3 (29 December 2026).** 1,276 tests pass, no errors or warnings. Home
drawn beside the prototype: the same. Not tried on a phone yet, not pushed; the
emulator tests are changed for the new Home but have not run.

* `listening_provider.dart` keeps the log and counts the listens,
  `daily_provider.dart` makes and keeps the message; `homeViewProvider` is all
  that `noor_home.dart` shows. `clockProvider` is the time, for tests.
* "Clear history" in Settings also clears the log and the message.
* Six requests a day are few: finding a singer and their page takes two. The
  ids found are kept in `noor_daily`, so later days need fewer. "More of …" and
  "Because you played …" also ask for the singer's longer list, as a page has
  only five songs.
* Decided here, not in the spec (ask the owner):
  * A few songs played, but too few for any message: "Songs that match your
    taste", with "Play a few songs and this gets closer to you", songs of the
    same singers and what was played. "Nothing played yet" would not be true.
  * Offline with nothing saved: "**Offline.** Nothing saved yet".
  * While the message is worked out (10 s at most): blank shapes.
  * Names of labels ("T-Series") are never the singer in a message. Names over
    28 letters are cut in it.
  * On short phones the line under the covers goes first, then covers 3 and 4.
* "Pick singers" opens the Singers page until step 11 has the page to pick.
* `noor_suggest` works, but nothing sets it yet: the switch comes in step 9.
  With suggestions off and no liked songs Home says "Nothing played yet": step 9
  needs a better sentence.
* The hint "Slide the cover for the next song" goes with the sliding in step 4.
  "Swipe up to open the player" is there (`noor_hint_swipe_up`).
* Library opens the old Home on History, My Favorites and My Music, or they
  could not be reached. Its other sliders have the albums and playlists.
* `NoorPull` has `onDown` now; `NoorStageControl` has `place`.
* Tests that measure widths load the real letters (`noor_home_test.dart`): the
  test font is about twice as wide.

**Step 4 (29 December 2026).** `lib/screens/noor_cover.dart` is the cover with
its ring; `test/support/noor_frame.dart` starts the new app for tests.
* The dot stops at the top: past the end of a song is not its beginning. It
  lands at most one second before the end.
* The heart over the cover shows only for a like, not when it is taken back.
* More than two others in a room: the fourth place says "+2".
* The play mode is kept as `noor_play_mode`. A shuffle asked for by voice is
  not kept: it was for that list.
* Hints wait while another message shows.

**Step 5 (29 December 2026).** The new parts: `lib/services/mixed_queue.dart`
(shuffle), `lib/providers/song_actions_provider.dart` (everything that can be
done with a song, for every list), `lib/widgets/noor3/song_row.dart` (row and
`NoorSongSliver`), `playlist_sheets.dart`, `song_details_sheet.dart`,
`noor_field.dart`.
* Shuffle: a song that was played goes somewhere among those that had their
  turn, so the list never ends and what was announced keeps its order. This
  stands in for "at the end it shuffles again".
* The queue's head shows only the count: Noor does not know the length of a
  song before it plays.
* Play next, Play last and Delete in the queue turn it into a queue of its own
  (`UserQueue`), so a playlist never changes by them.
* With the swipe switched off in Settings, the queue shows ⋯ too.
* Liking in the details is only there with TalkBack: two taps on the cover do
  it otherwise.

**Step 6 (29 December 2026).** `lib/screens/noor_library.dart` (Library, album
and playlist page), `lib/widgets/noor3/noor_grid.dart` (two columns, editing,
moving), `list_parts.dart` (head of an album, playlist or singer; loading;
failure).
* The song row is `NoorSongRow` of step 5, so `openSongRowProvider` is called
  `openRowProvider`.
* Play and Shuffle set shuffle on or off as well. `PlayingList` now also stands
  for History, Liked songs and Local songs; a playlist needs none, a song knows
  its playlist.
* Albums can be moved too; their order is in `noor_home_order` as before.
* While editing only the × removes, not a tap anywhere on the picture.
* The album page no longer names the singer (as in the design); the song
  details still lead there.

**Step 7 (29 December 2026).** `lib/screens/noor_singers.dart`: singers you
keep, one singer, all songs. Tested on the saved real answers of YouTube Music
(`test/support/youtube_music.dart`).
* Without any listens the middle one is the newest, and the line says only how
  many there are.
* "All songs" has no shuffle button any more (as in the design); Shuffle is on
  the singer's page.

**Step 8 (29 December 2026).** `lib/screens/noor_search.dart` and
`lib/services/speech.dart`. The phone's own speech window listens
(`noor/speech` in `MainActivity.kt`), so there is no microphone permission; the
security test passes.
* A singer who is found late stays off the top, so the songs do not move under
  a finger. The chip "Singers" always has them.
* "All" shows five songs, then a button for all of them.
* Not tried on a phone yet: the speech window, and the keyboard over the bar.

**Step 9 (29 December 2026).** `lib/screens/noor_settings.dart`,
`noor_equalizer.dart`, `noor_log.dart`. Every row of the old Settings is there,
plus "Suggest from what I play".
* The old page takes up to eight fallback servers, so the new one does too: one
  address on each line, not only one as in the prototype.
* The log has "Check the network", "Test a song" and "Clear" under its title.
  A problem is bold instead of red.
* The box to log in stays away until step 13.
* The song quality and "Resume on launch" still live in `settings_screen.dart`;
  move them in step 12 before that file goes.
* "5,000 liked songs" now compares with a list of 300 instead of the clock: it
  failed on a busy computer although both lists are equally fast.
* Open: a row "Licences" (the font Inter asks for its licence to come along).

* `lib/screens/noor_room.dart` (`NoorRoom`) is the page `NoorPage.room`,
  without the bottom bar like Settings. The player's round button and "See" in
  a message open it; from the player, Back brings the player back.
* It uses `roomProvider` as it is. Timing, syncing and what is stored did not
  change, so old and new versions can share a room.
* The words "star" became "lead" in every message. In the code and in the
  database it is still `star`: do not rename that, old versions read it.
* A pasted invitation gives its code. The invitation itself still speaks of
  the "room button on the player": right for both looks, look again in step 12.
* Without a name, "Ask to join" asks for the name first and then goes on.
* Different from the picture: a person's sheet has no letter beside the name.
* Tests: `noor_room_test.dart`. `rooms_test.dart` keeps testing the rooms
  themselves; its part "the room panel" is the old look's and goes with it in
  step 12.

* `lib/screens/noor_welcome.dart`: `NoorWelcomeGate` around the frame decides,
  `NoorWelcome` has the screens, `NoorPickSingers` (`NoorPage.pick`) is the
  same page of singers for "Pick singers" on Home.
* `lib/providers/welcome_provider.dart`: who sees it. Anything saved, also
  something broken, means somebody uses Noor already. New names in
  `SharedPreferences`: `noor_welcome_done`, `noor_languages`.
* The 20 singers are in the code with their ids (looked up with
  `searchArtists`), so picking needs no request and no internet. The first
  songs: up to 3 picked singers, then singers of the languages, inside the 6
  requests a day of `daily_provider.dart`.
* Different from the pictures, until there are accounts (step 13): no account
  screen, no "Log in", three bars instead of four, "Get started" instead of
  "Sign up", and no "follow you to any phone", which would not be true. Under
  the languages it says "Any or none".
* A song asked for by voice ends the Welcome.
* Earbuds: `lib/widgets/noor3/buds_sheet.dart`. While another sheet is open it
  is only a message, so nothing being typed is lost. `buds_popup.dart` is not
  used any more: delete in step 12, with its part of
  `reorder_and_swipe_test.dart`.
* Notifications are asked for when the first song plays.
* Offline and back online were right already (`offline_pill.dart`).
* The emulator tests skip the Welcome (`skipWelcome`); not run yet.

**After the first phone test (29 December 2026).** The owner's wishes are in
SPEC 18 and built.
* Search is a transparent route (`noor_top_card.dart`), so the page behind it
  stays drawn.
* `pill_slider.dart` is the old Home's slider in the new look, with the order
  still in `noor_home_order`. `playlist_ring.dart` is the old circle.
* `libraryOpenProvider` holds the id of the open list. The grid of step 6 is
  gone; `NoorAlbumPage` stays for albums opened from a singer or a song.
* "Suggest from what I play" is not in Settings while Home is set aside: it
  would do nothing. `noor_suggest` and the swipe "down for search" stay saved.
* `songSingerProvider` finds the photo in the player: kept singers first, else
  one question to YouTube Music, remembered until the app closes.
* Step 12: the pictures in `screens/` and the prototype show the older design.

**After the second phone test (29 December 2026).** SPEC 19, built.
* `noor_morph.dart` is every loading shape, `singer_group.dart` the singers in
  the player, `library_shows_provider.dart` the switches of the Library.
* `filledPlaylistsProvider` is what every screen shows; `playlistProvider`
  still holds the empty ones.
* A single tap on the cover waits 260 ms, so two taps can still like.
* The player asks for the details of the song (`songDetailsProvider`) while it
  is open and the song plays: that is where a second singer is named.
* Words about servers go through `plainServers` in `app_log.dart`. Hosts and
  addresses in the code stay as they are.

**After the third phone test.** SPEC 20, built. The server calls some singers
by a shorter name ("Diljit"): `findSinger` then believes only what their page
says of them. `singersWithPageProvider` leaves out who has no page. The owner's
idea of large cards in the Library is built too (`card_slider.dart`).
`NoorSoftArtwork` is a tiny picture drawn large, not a blur: a real blur would
be worked out again with every picture of the moving ring.

**Google account (30 December 2026).** SPEC 21, built before step 12.
* `account.dart` is Google and Firebase over REST, `account_provider.dart` who
  is signed in and when to compare, `library_merge.dart` the merging (no
  widgets, no network, tested with 400 made-up histories of two phones).
* `LibraryMark` is what phone and account had in common the last time. Without
  it nothing is ever removed. New names in `SharedPreferences`: `noor_account`,
  `noor_account_mark`, `noor_account_rev`.
* Each list is one JSON text in the database. A write names the version it
  replaces (`was`), and the rules refuse it when another phone was faster.
* A library that is gone from the account signs the phone out and is not sent
  again: it was deleted on another phone.
* **The owner must publish `firebase/database.rules.json`** before a build with
  this goes out, else signing in says "Your account could not be reached".
* Google's package brings two permissions (fingerprint). The manifest takes
  them out again.
* Signing in works on the owner's phone (build 283). Not tried yet: the library
  coming back on a second phone.

**After the fourth phone test (30 December 2026).** SPEC 22, built.
* `noor_page_route.dart`: a page knows where it was asked for (`from`). Singers
  lies under every page, so going there closes the others; `giveWay` lets them
  open as a hole from the Singers button instead.
* The card's shape and its button follow the place of the slider
  (`NoorCardShape`), no animation of their own: nothing runs at rest.
* `NoorSoftArtwork` is gone; the Library uses the picture itself in grey.

**After build 284 (30 December 2026).** SPEC 23, built.
* `noor_flight.dart`: both places of the name, time and singers stay laid out
  (`Offstage`); `_Places` is measured when the movement begins.
* `list_song_provider.dart`: which song each list played last. New name in
  `SharedPreferences`: `noor_list_songs`.
* Song rows (SPEC 24): `NoorSongSliver` opens a row in place, `NoorSongFacts` is
  what stands in it (the tiles of the song details). `playFrom` makes the
  tapped list the playing one; before, the playlist of a song always won.
  `noor_playing_list` in `SharedPreferences` keeps it over a restart.
