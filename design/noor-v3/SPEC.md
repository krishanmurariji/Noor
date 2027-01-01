# Noor version 3: the specification

This is the design Noor changes to, screen by screen, written down so it can
be built in Flutter. Order of truth when something disagrees:

1. what the owner says in the session,
2. this file,
3. the prototype (`prototype/index.html`; its code in `app.js` and `app.css`
   has every number that is missing here),
4. the pictures in `screens/`.

Sizes are for a screen of 393 × 852. Section 12 says how they change on other
screens. Covers and photos in the prototype and the pictures are drawn
stand-ins; the app shows the real ones.

## Contents

1. Look
2. The frame: pages, sheets, bar, back
3. Fingers
4. Home
5. Player and queue
6. Library
7. Singers
8. Search
9. Settings
10. Listen together
11. Welcome, empty, offline, earbuds
12. Other screens, accessibility, battery
13. New logic: listening log, message of the day, shuffle
14. Rules that stay as they are
15. Words
16. What goes away
17. Decisions already taken
18. Changed by the owner after the first phone test

---

## 1. Look

Already in Dart, use these and never write a colour, text style, duration or
shape by hand:

| File | What it holds |
|---|---|
| `lib/theme/noor_look.dart` | colours, text styles, movement, hold times, sizes |
| `lib/theme/noor_shapes.dart` | wave, star, circle; the ring with progress; the bar |
| `lib/theme/noor_icons.dart` | 47 icons and the `NoorIcon` widget |
| `assets/fonts/` | Inter 300/400/500/700, Fascinate |

* Warm grey paper, black ink. No shadows, no gradients, no copper, no white
  cards. The one exception: a 62 px veil of the page's own colour behind the
  status bar, solid to 62 % and then fading, so scrolled content stays
  readable under the clock.
* Inter everywhere. "Noor" is written in Fascinate, nothing else is.
* In headings the words that carry the meaning are bold (700), the rest is
  light (300): "Songs that match **your taste**", "**Top** songs",
  "**3 people** listening".
* A shape says what a thing is: songs, singers and people are **waves**,
  playlists are **stars**, albums are **circles**. This holds for covers,
  placeholders and empty states.
* Around a large picture runs a thin ring in the same shape, `line` coloured.
* A picture is the middle square of its artwork (`NoorArtwork`,
  `BoxFit.cover`), clipped with `NoorShapeClipper`. YouTube's artwork is 16:9;
  never show its sides or black bars.
* Round buttons: 48 px (44 in tight rows), 1 px `line` outline, icon 18–20.
  Active or primary ones are filled with `ink`, icon white.
* Pills: 52 px high, corner 26, text 14.5/500. Primary filled with `ink`.
* Chips: 44 px high, corner 22, 14 px. Chosen: filled.
* Hairlines between rows start where the text starts, not at the edge.

## 2. The frame

One widget, `NoorStage` (`lib/screens/noor_stage.dart`, new), is the home of
the app and replaces `MainShell` + `HomeScreen` + the player route. From back
to front it stacks:

1. **pages**: a nested `Navigator` (Home, Library, an album, a playlist,
   Singers, a singer, all songs, Search, Settings and its pages, Listen
   together, Welcome);
2. the **veil** over the page (`NoorLook.veil`);
3. the **player** sheet;
4. the **queue** sheet;
5. the **dock**: song card or queue card, bar, black button;
6. the scrim and one **small sheet** (song details, add to a playlist, …);
7. the **message** (toast).

### One number moves the sheets

`p` is a single `AnimationController` from 0 to 2:

| p | What you see |
|---|---|
| 0 | the page |
| 1 | the player, 70 % of the screen, over the veiled page |
| 2 | the player fills the screen, the queue covers 70 % of it |

With `u = min(p, 1)`, `t = max(0, p − 1)`, `H` = screen height and
`S = NoorLook.sheetHeight(H)` (596 of 852):

* veil opacity = `u` (the colour already has its strength);
* player top = `H − S` at p = 1; off screen below at p = 0; `0` at p = 2;
* queue top = off screen until p = 1; `H − S` at p = 2;
* the player's round corners and its handle fade out with `t`;
* player header moves down by `t × (status bar inset + 14 − 22)`;
* cover: scale `1 → .42`, position from the middle to left 22, top 126;
* the big name fades out in the first half of `t`, the small name beside the
  cover fades in during the second half;
* dock card moves down by `t × 130`, so at p = 2 only the bar is left;
* song card ↔ queue card: cross-fade around `u = .5`.

Dragging sets `p` directly: `S` pixels of finger for 0 → 1, 380 for 1 → 2.
Letting go runs to the next whole number when dragged `NoorLook.dragFar`, or
`flickFar` within `flickTime`, else back. Movement: `NoorLook.sheet`,
`NoorLook.ease`. While `p > 0` the page takes no touches.
The player can only open while there is a song.

### The dock

Total height `barHeight + cardPeek`. Shown on Home, Library, album, playlist,
Singers, singer, all songs and Search. On every other page it slides off
below the screen (350 ms).

* **Bar**: `NoorBarPainter(NoorLook.bar)`. Left button centred at x = 78,
  right button at w − 78, icon 21 over a 12 px name, touch area 104 × 68.
* **A button never points at the open page.** Left is Library, right is
  Singers; on Library (and an album or playlist) the left one is Home, on
  Singers (and a singer, all songs) the right one is Home. On Search both are
  Library and Singers. At p ≥ 1 they behave the same and close the player.
* **Black button**: circle, centre on the bar's top edge, in the dip.
  `blackButtonOnPages` on pages, `blackButton` when p ≥ 1.

  | Where | Icon | Tap | Double tap | Hold |
  |---|---|---|---|---|
  | page | search | open Search | – | – |
  | Search | microphone | voice search | – | – |
  | player or queue | play / pause / a turning arc while loading | play or pause | choose the play mode | open Search |

  Choosing the mode: the button turns light (`bar` fill, 2 px `ink` outline,
  scale 1.08) and shows the mode's icon with its name under it. One tap goes
  to the next (In order → Shuffle → Repeat song → …), double tap saves. It
  also saves itself after 6 s, and when the player closes. A message says
  what happened: "Plays in order", "Queue shuffled", "This song repeats".
* **Song card** (p < .5, only while there is a song): `panel` colour, corner
  30, 84 px above the bar. Cover Ø 42 in a ring Ø 52 that shows the progress;
  name 15/500, singer 12.5 in `softOnPanel`; round play button 44 on the
  right. The cover is a wave while playing and a circle while paused.
* **Queue card** (.5 ≤ p < 1.5): the same place. Cover Ø 46 of the next song,
  "Queue" 12.5, its name 15/500, the icon of the play mode on the right. In
  Repeat it says "Repeating" and shows the song itself. Tap or swipe up: the
  queue. It never shows more than one song.

### Small sheets

`page` colour, corner 30, handle 41 × 4, title in `sheetTitle` on the left,
a round × on the right, at most 720 high, scrim behind. Close: ×, tap the
scrim, drag down 70, Back. They ride up with the keyboard.

### Messages

A black pill, corner 26, at least 50 high, 14/500 white, at most 350 wide, one
at a time, 2.6 s, or 5 s with an action (bold, underlined). It sits above the
dock (y 612), and above the sheet (y 184) at p = 1. A page change removes it.
It replaces `NoorToast`'s look and place; keep `NoorToast.show/showIn`
as the way to call it, and keep it a live region for TalkBack.

### Back

One `PopScope` decides, in this order: small sheet → play mode being chosen
(saves) → p 2 → 1 → 0 → open row actions → edit mode → the page before (with
its scroll position, tab and p, so Back from Search opened in the player
returns to the player) → Home → leave the app. Pages keep Android's
predictive back.

A new page fades in while it rises 14 px (`pageIn`).

## 3. Fingers

Times are in `NoorLook`. "Switch" = can be switched off in Settings →
Gestures, with today's `NoorGesture` names so saved choices stay valid.

| Where | Gesture | Does | Another way | Switch |
|---|---|---|---|---|
| Home | swipe up anywhere | player | tap the song card | `bottomCardSwipeUp` |
| Home | swipe down | Search | black button | `homeSwipeDownSearch` |
| Song card | tap, swipe up | player | – | – |
| Song card | slide left / right | next / previous song | slide the cover | `bottomCardSwipe` |
| Cover | slide left / right | next / previous song | the notification, tap a song in the queue | `playerRecordSwipe` |
| Cover | double tap | like, with a heart over the cover | song details | – |
| Cover | hold 480 ms | song details | TalkBack action | – |
| Ring | drag the dot | another place in the song | TalkBack slider | – |
| Player | swipe up / down | queue / page | queue card / back button | – |
| Queue | drag its head down | player | Back | – |
| Black button | see section 2 | | TalkBack actions | – |
| Song in a list | swipe left | actions | the ⋯ button | `songCardSwipe` |
| Song in the queue, Liked songs, History, a playlist | hold 280 ms, then drag | move it | TalkBack "Move up / down" | – |
| Song in any other list | hold 480 ms | actions | the ⋯ button | – |
| Library | swipe sideways | next / previous title | tap a title | – |

* **There is no reorder symbol anywhere.** Hold, the row lifts (scale 1.03,
  corner 18, `selectionClick`), the others make room, near the ends the list
  rolls. Let go without moving: nothing happens. A quick drag still scrolls.
  In Flutter: `ReorderableListView.builder(buildDefaultDragHandles: false)`
  with a `ReorderableDragStartListener` subclass whose recognizer is
  `DelayedMultiDragGestureRecognizer(delay: NoorLook.holdSong)`.
* Double tap on the black button and the cover means a single tap waits
  260 ms. Do that with your own timer on those two widgets only, never with a
  `DoubleTapGestureRecognizer` over a larger area.
* After a page opens, the black button ignores taps for 350 ms, so a double
  tap cannot open Search and then start the microphone.

## 4. Home

`screens/2-home-*.jpg`. Nothing scrolls.

* Top row (52 high, 16 below the status bar): "Noor", and on the right a wave
  Ø 50 with the first letter of the name when signed in, else a round button
  with the settings icon. Both open Settings.
* The message of the day in `NoorLook.message`, two lines, balanced
  (y 142–216).
* Seven covers, scattered. Centres and diameters in the 393 × 852 frame, with
  the song card showing; without it everything sits 34 lower:

  | | x | y | Ø |
  |---|---|---|---|
  | middle, with a ring | 196.5 | 391.5 | 209 (picture 177) |
  | 1 | 62 | 298 | 88 |
  | 2 | 330 | 294 | 92 |
  | 3 | 50 | 432 | 72 |
  | 4 | 344 | 430 | 72 |
  | 5 | 72 | 550 | 84 |
  | 6 | 322 | 550 | 84 |

  Names 12.5 px, 6 under the cover, at most 108 wide, one line. The middle
  one has a black play button Ø 50 on the lower edge of its ring, its name
  17/500 and the first singer 13 under it. They appear one after another
  (50 ms apart, from scale .7). The playing song's name is bold.
* Under them, centred, why these songs: "9 times this week" (13, `soft`).
* Tap a cover: it plays, the seven become the queue (a `PlayingList` with the
  id `daily`), the song card appears, the page stays. Tap the playing one: the middle pauses / plays, the others
  open the player.
* The first time only, two hints as messages: after the first song starts
  "Swipe up to open the player", in the first opened player "Slide the cover
  for the next song".
* The message and the seven songs come from section 13. Other states:

  | State | Message | Songs | Why line |
  |---|---|---|---|
  | singers picked, nothing played yet | **Start** with singers you picked | their top songs | Play a few songs and this gets closer to you |
  | nothing at all | **Nothing** played yet | a large empty wave, "Pick singers" | Search for a song you love, or pick singers and Noor will suggest songs here. |
  | offline | **Offline.** These songs still play | saved and local songs | Saved on this phone |
  | suggestions off | **Liked songs** to play again | liked, the longest not heard first | Suggestions are off in Settings |

Uses: `historyProvider`, `likedSongsProvider`, `playlistProvider`,
`myMusicProvider`, `isOnDeviceProvider`, `connectionProvider`,
`savedSingersProvider`, `singerPageProvider`, `libraryReadyProvider` (say
nothing about "nothing played yet" before it is true).

## 5. Player and queue

`screens/3-player-and-queue-*.jpg`.

### Player at 70 % (positions inside the sheet)

* Handle 41 × 4 at y 9. Header at y 22: back (closes the player), "Now
  playing" 15, Listen together (filled when others are in the room; then the
  title says "You lead the room" or "Aisha leads").
* y 80: place and length, "02:46 | 04:28", 15, digits of one width, the
  length in `soft`. No download, volume, equalizer, share or arrow buttons.
* y 105: the cover box, 250 × 250. Ring radius 123, unplayed 1 px `line`,
  played 1.8 px `ink`, dot radius 6.5 (touch radius 22). Picture Ø 210. Both
  are waves while a song plays and melt into circles when paused
  (`NoorLook.morph`): change `wave` between .05 and 0. The ring does not
  turn. It repaints twice a second at most.
* y 361: name 25/400 with a filled heart (17) after it when liked, singer 14
  `soft`, one line each.
* Sliding the cover: it follows the finger and fades, the next one comes from
  the other side (190 + 280 ms). Next and previous follow the list as today
  and go round at its ends (the prototype stops at the first song; the app
  does not).
* Second line instead of the singer: "Loading…", "YouTube is busy, plays in
  12 s" (`cooldownSeconds`), "Could not play. Tap play to try again." (then
  the ring is empty and play calls `retryCurrentSong`).
* In a room: the others' initials as small waves Ø 40 on the ring, the leader
  black.

### Player at 100 %

Cover Ø 105 at left 22, top 126; name 22/700 at left 144, singer 13.5, place
and length under it. The queue covers the rest.

### Queue

* `raised` colour. Head: "**Queue**" 28, light "shuffled" or "on hold" after
  it; right "8 songs, 34 min" 13 (count without the length while a length is
  unknown), or "Kesariya repeats".
* It starts with the next song; the playing one is not in it. In Repeat the
  list is at half strength.
* Rows like everywhere, without the ⋯ button and **without a reorder
  symbol**. Tap: plays it, and the queue goes on from there.
* Swipe left: **Play next** (on the first row **Play last**), **Playlist**,
  **Delete** (only leaves the queue, with Undo). This is the answer to "what
  should Add to queue be inside the queue".
* After the last song of the list come its first ones, so the queue is empty
  only when the list has a single song. Then: "Swipe any song left to add it
  here."

### Song details (small sheet)

Views, likes, released, length in two columns, numbers 29/300; then rows
Album (opens it), Label, Lyrics, Sound ("High, 160 kbps"); the singers as
rows with photo that open their page; "Add to a playlist". Show only what
`songDetailsProvider`, `singersNamedProvider` and `albumNamedProvider` find.
For TalkBack it also has Like / Unlike.

### Add to a playlist, new playlist

Stars Ø 96, three in a row, the last is "New playlist". The one that has the
song wears a black tick: tap takes it out. A song lives in one playlist: tap
another and it moves ("Moved to Bollywood", Undo). At 10 playlists "New
playlist" is replaced by "10 is the most". New playlist: one field, "Create
and add Tum Hi Ho". Errors under the field: "Enter a name", "You already have
one with this name".

## 6. Library

`screens/4-library-*.jpg`. The sliding titles of today's Home, for five lists:
**Albums, Playlists, History, Liked songs, Local songs**.

* Top row: "Noor", and the pencil (Albums and Playlists only) → a black tick
  while editing.
* Five thin segments (2.5 px, the open one `ink`), touch 28 high.
* Titles 27 px, chosen 700 `ink`, others 300 `soft`; the row slides so the
  chosen one starts at x 20 (350 ms). Remember the open title while the app
  runs.
* Albums (`savedAlbumsProvider`) and Playlists (`playlistProvider`): two
  columns, Ø 158 with a ring, the right column 34 lower, name 14/500, second
  line 12.5 (year; "Single, 2023"; "6 songs"). Playlists end with "New
  playlist". Editing: a black × on each (Undo), and hold to move one
  (`homeOrderProvider` keeps the order of playlists).
* History, Liked songs, Local songs: "9 songs", Shuffle, Play (black), rows.
  Shuffle and Play, here and on album and playlist pages, play the list they
  stand on (`playingListProvider`). A tap on one song follows section 14.
* Song row, 70 high: cover Ø 46, name 15/500 (700 while it is the playing
  song), singer 12.5, ⋯ 44 × 52. Swiped left by 198: three round buttons Ø 42
  with 11.5 px names, the middle one black:
  **Queue** ("Queued" with a tick when it is; tap again takes it out),
  **Playlist**, and **Delete** in History, Liked songs and playlists, else
  **Like / Unlike**. Only one row is open at a time (`openSongRowProvider`).
* Local songs: before access "Play the music on this phone" + "Allow access"
  (`localMusicProvider.requestAccess`); blocked: the same with "Open
  settings".
* Empty lists: the shape in `raised`, an icon, a title, one line. The texts
  are in `tabBody()` of the prototype.
* Album page: circle Ø 224, name (last word light), "2016, 6 songs", Play and
  Shuffle side by side, rows, a heart to save it. Playlist page: the same
  with a star and no heart.

Uses: today's providers unchanged. Album songs: `albumPageProvider`.

## 7. Singers

`screens/5-singers-*.jpg`.

* "**Singers** you keep": `savedSingersProvider`, scattered. Middle (196, 330)
  Ø 150 with a ring is the one you play most; the other places are in
  `p_singers()`. After 11, three in a row. Pencil → × to remove, with Undo.
* A singer: wave Ø 268 with a ring, name, "2 albums, 2 singles", Play all and
  Shuffle, "**Top** songs" with "See all", four songs, Albums, Singles, "Fans
  also like" as strips Ø 92, a heart to keep the singer. The bio, when there
  is one, as three lines with "More" under the numbers.
* All songs: Most played / A to Z, loads more while scrolling (as
  `SingerSongsScreen` does today).

Uses `singerPageProvider`, `YtMusicService.songs`. Loading: the wave in
`raised` breathing; failure: "Could not reach YouTube Music." + "Try again".

## 8. Search

`screens/6-search-*.jpg`. A page, not a panel. The bar stays, the black button
is the microphone.

* Field: 54 high, corner 27, back arrow inside on the left, × on the right.
  The keyboard opens with it.
* Nothing typed: Recent (× removes one), "Singers you play most" (Ø 76).
* Typing: suggestions, two weights (what you typed 500, the rest 300), ↖ puts
  one in the field. `mergeSuggestions` + `youtubeSuggestionsProvider`, as now.
* Results after the keyboard's search key, a suggestion or voice:
  chips All, Songs, Singers, Albums, Playlists; the singer large when
  `singerForQueryProvider` is sure; "**Songs**" with the filter on its right
  ("Best match ⌄" opens a small sheet: Best match, Official only, All =
  `searchFilterProvider`); albums as a strip in All, as a list alone
  (`YtMusicService.searchAlbums`, new use); your own playlists by name.
* Tap a song: it plays (offline and not saved: today's message). Its details
  are in the player, so results no longer unfold.
* No match: "No match for “arjit sing”", "Check the spelling, or try a
  singer’s name." Offline: searches the songs on the phone, and says so.
* Voice: Android's own speech window through a `MethodChannel`
  (`RecognizerIntent.ACTION_RECOGNIZE_SPEECH`, language of the phone). No
  microphone permission: `test/security_audit_test.dart` keeps the list
  closed. No speech service: "This phone has no voice search". Declare the
  intent under `<queries>`.

## 9. Settings

`screens/8-settings-*.jpg`. Header with Back, sections 22 px, rows at least 68
high (icon 20, name 15/500, explanation 12.5, switch or arrow).

| Row | Today's code |
|---|---|
| box "**Log in** to keep your music on every phone" / your name | step 13; until then the box is not shown |
| Sound: Auto, High, Low as words 27 px, a line that explains the choice | `SoundQualityNotifier` |
| Equalizer | `equalizerProvider`; opens the phone's own when `systemEqualizerProvider` |
| Suggest from what I play | new, key `noor_suggest`, on |
| Resume on launch | as now |
| Gestures → page | `gestureSettingsProvider`, five switches + the full list |
| Voice control → page | today's text, all of it (Assistant, Gemini, Bixby, shortcuts) |
| Clear listening history | also clears the listening log |
| Fallback sources → page | `lib/services/backup_settings.dart`, same checks as `showBackupSourcesDialog` |
| Automatic updates, Software update | `updaterProvider`, every phase it has; hidden where updates are not supported |
| Playback log → page | with copy, network check and self-test, as now |
| Made by Krishan Murari → small sheet | text, GitHub, LinkedIn as now |
| Version 1.0.0, build 251 | tap or long press copies the build details |

Equalizer page: name of the preset large, five lines with dots (radius 11, 9
px per dB, ±10), a smooth curve through them, presets as chips, a switch on
top. `kEqPresets`, `kEqCustom` ("Your own").

## 10. Listen together

`screens/7-listen-together-*.jpg`. Same engine (`roomProvider` and
`lib/services/rooms`), new clothes. Opened from the player.

* **Alone**: "**Same song,** same moment"; your code (34/700, spaced 4) with
  share; requests if someone knocks; "Or type a friend’s code": six boxes,
  "Ask to join"; your name (at most 10 letters); a round arrow for a new code
  ("Get a new room code" does it today).
* **Asking**: "**Asking Aisha** to let you in", "Stop asking" (`cancelKnock`).
* **You lead**: people as waves (you Ø 92 black, others Ø 72; 78/62 above
  three), code, requests, "Sync everyone". A request row has × and ✓; tapping
  the row opens all choices:

  | Request | ✓ | All choices |
  |---|---|---|
  | wants to join | Let in | Let in, Not now, Block |
  | would like this song | Play next | Play next, Add to the end, Decline |
  | wants to lead | Hand over | Let Rohan lead, Decline |

  Tap a person: Let them lead, Remove from the room, Block.
* **Someone else leads**: "Aisha picks the songs. Tap any song to ask for it.
  Pause only stops your phone.", "Sync now", "Ask to lead". Tapping any song
  in the app: message "Ask Aisha to play Kesariya?" with **Ask**. Sliding the
  cover: "Aisha picks the songs in this room". Moving the dot: "Aisha decides
  where the song is".
* **The leader's phone is silent** (asleep, closed, no internet) and the song
  is over: once the message "Aisha isn't answering" with **Leave**. Until it is
  back the player says it on top, and the room page has the reason and "Leave
  the room" in place of "Sync now" and "Ask to lead". Then "Aisha is back".
  Not while this phone itself is offline.
* Requests reach you anywhere as a message with **See**, which opens this page
  (`openRequests`, `openRoom`).
* Keep all today's texts for problems: room full (20), wrong or own code, no
  internet, blocked, removed, a song from someone's own phone.
* "Star" becomes "lead" in what people read. Names in code and in the database
  stay (`star`, `starUid`), so old and new versions share rooms.

## 11. Welcome, empty, offline, earbuds

* **Welcome** (`screens/1-sign-up-*.jpg`, final, do not redesign): Welcome →
  Google account → choose singers → choose languages → ready. Shown once, on
  a phone with no saved library. People who already use Noor never see it.
  In a build that cannot sign in, the account screen is skipped and "Already
  have an account? Log in" is hidden (section 21). Picked singers go to
  `savedSingersProvider`, languages to `noor_languages` (used for the first
  songs). "Skip" works on every screen.
* Offline and back online: one message each, as now.
* Earbuds: small sheet with the name, today's pictures in a wave Ø 240,
  "Connected" / "Disconnected. The song is paused.", closes by itself.
* Notification permission: ask once, after Welcome, when the first song
  starts. Playing never waits for it.

## 12. Other screens, accessibility, battery

* Works from 280 × 653 to 1280 × 800 and with text from .85 to 1.35 (existing
  tests). Wider than 600: the app stays 600 wide in the middle.
* Side margin 20 everywhere. Home's scatter: scale positions and sizes by
  `min(w / 393, free height / 400)`; Singers the same by width. Below 320 wide
  the two smallest covers on Home (3 and 4) go.
* Cover box in the player: `min(250, S − dock − 178)`, at least 120. On tall
  screens up to 72 % of the width.
* Large text: rows grow, the message of the day may take three lines (the
  scatter moves down), names stay on one line.
* Touch areas at least 48 × 48 around smaller drawings. Contrast 4.5 for text
  (`test/noor_look_test.dart` guards the pairs).
* TalkBack: the cover is one element: "Cover of Kesariya", with the actions
  Like, Details, Next song, Previous song. The ring is a slider ("2 minutes
  46 of 4 minutes 28"). The black button: "Pause", actions "Play mode" and
  "Search". A row: name and singer, actions Queue, Playlist, Delete or Like,
  Move up, Move down. Decorations are excluded.
* Less motion asked by the system: no melting, no scatter, sheets jump.
* Battery: nothing animates by itself. The ring and the card repaint at most
  twice a second, only while visible and playing (`playbackProgressProvider`
  already stops in the background). Put the ring and the card's ring in
  `RepaintBoundary`. `test/battery_test.dart` stays green.
* Light only. The status bar icons are dark; over the welcome screens too.

## 13. New logic

### Listening log (new: `lib/services/listening_log.dart`)

History keeps 30 songs without times, which is not enough to say anything
about someone's taste.

* A listen counts after 30 s of sound, or half of a song shorter than a
  minute. Once per play.
* Stored under `noor_listening`: each song once, then pairs of song number and
  minute. At most 2,000 listens and 90 days; older ones fall out. Writing at
  most once per listen. Broken data: keep a copy as the other providers do
  (`_backupCorrupt`) and start empty.
* Never leaves the phone. "Clear listening history" empties it. The first time
  it is empty but History is not: History counts as one listen each,
  yesterday.

### Message of the day (new: `lib/services/daily_message.dart`, pure Dart)

`pickDailyMessage(now, listens, liked, playlists, singerPages, …)` gives the
message, the why line and seven songs. No network inside: what singers' pages
returned is handed in.

* One message per calendar day. It is worked out when the app is first opened
  that day and stored (`noor_daily`), so it stays the same all day.
* Start with kind number `day of the year % 7` and take the first that has at
  least seven different songs; never the same kind as yesterday unless it is
  the only one.
* Different songs means `Song.isSameSongAs` is false. No song that was in
  yesterday's seven, unless there are too few.

| # | Message | When it holds | Why line | Songs |
|---|---|---|---|---|
| 0 | Songs that match **your taste** | 10 listens in 14 days | From your last two weeks of listening | top songs of the 4 singers played most, not among the last 30 listens; the first is one they have not played |
| 1 | **New arrivals** from singers you play | a kept or often played singer (3 listens in 30 days) has a single or album of this year (January to March: or of last year) | You play Karan Aujla and AP Dhillon most days (names of the two played most) | those, newest first |
| 2 | Because you played **Satranga** a lot | one song has 4 listens in 7 days | 9 times this week | songs played within the same hour as it, then its singers' top songs; not the song itself |
| 3 | You have **not heard** these in a while | 7 songs with 2 listens between 15 and 60 days ago and none since | You played them a lot last month | those, most played first |
| 4 | More of **Arijit Singh** for you | one singer has 6 listens in 30 days | Your most played singer this month | their top songs, least played first |
| 5 | What you play **late at night** | 7 songs played between 22:00 and 04:00 | From songs you played after 10 pm | those, most played first |
| 6 | **Road Trip** is what you play lately | 8 of the last 30 listens are in one playlist | 14 of your last 30 songs are in it | that playlist, least recently played first |

  Nothing holds: "**Liked songs** to play again" with at least seven liked
  songs ("The ones you have not played for the longest"), else the state
  "singers picked" or "nothing" of section 4.
* The numbers in the texts are the real ones. A singer's name is the first of
  `splitNames([song.artist])` that is also a saved singer, else the first.
* Local music files count like any song.

### Shuffle that tells the truth

The queue card and the queue show what plays next, so the order has to be
decided when shuffle starts, not at each step.

* In `NebulaAudioHandler`: shuffle keeps the current song, then the songs the
  listener queued, then the rest in random order; `_advance` goes to the next
  index. At the end it shuffles again and never repeats the last song first.
  The original order is remembered; "In order" brings it back around the
  current song.
* `songQueue` and `songQueueIndex` are what the screens read, also for sliding
  the cover. `_target()` in `player_screen.dart`, which picks its own random
  song, goes.
* Voice ("shuffle my Road Trip") and Android's own shuffle button take the
  same road through `setPlayMode`.
* The next song is still fetched ahead (`_idx + 1`), now also in shuffle.
* `_queueContextKeyProvider` in `app.dart` (a playlist changed while it plays)
  must not undo a shuffle: added songs go in at random, removed ones leave.
* Remember the play mode (`noor_play_mode`).

## 14. Rules that stay as they are

Do not change these while changing screens. They are tested.

* A song lives in at most one playlist, 10 playlists at most, names at most 60
  characters and unique. History keeps 30. Different uploads of one song are
  one song (`isSameSongAs`).
* What plays next: `contextListFor` (queue, album or singer, playlist, Liked
  songs, Local songs, History).
* Queue: a song goes right after the playing one, behind those queued before
  (`UserQueue.add`). It lasts until a song outside it plays.
* Dragging in the queue rearranges the list it comes from, as today
  (`UpNextScreen._move`), except when it is shuffled or has queued songs: then
  only the queue. Play next, Play last and Delete in the queue never touch a
  playlist, Liked songs or History.
* Delete in History, Liked songs and playlists removes the song everywhere at
  once, with Undo; the playing song stops (`_deleteEverywhere`).
* Saved data keeps its keys and format: `nebula_liked`, `nebula_playlists`,
  `nebula_history`, `noor_last_played`, saved albums and singers, equalizer,
  quality, gestures, room name. An update must never lose anyone's library.
* Playback, downloads, cache, search ranking, room sync, updater, voice
  requests: not touched, except the shuffle above.

## 15. Words

| Today | From now on |
|---|---|
| My Favorites | Liked songs |
| My History | History |
| My Music | Local songs |
| Up next, Queue | Queue |
| Add to queue (label) | Queue (TalkBack: "Add to queue") |
| the star, be the star | leads, lead |
| Artist | Singer |

Sentence case, short, no exclamation marks, no emoji. "Tap", never "click".
Voice commands keep understanding the old words too ("play my favorites").

## 16. What goes away

After step 12 nothing uses these; delete them with their tests or move the
parts still needed: `home_screen`, `main_shell`, `mini_player`,
`player_screen`, `upnext_screen`, `search_screen`, `noor_turntable`,
`noor_disc`, `noor_record`, `noor_album_tile`, `noor_song_card`,
`noor_song_tile`, `noor_gap_border`, `noor_gooey_notch`, `noor_search_button`,
`noor_watermark`, `noor_like_burst`, `noor_widgets`, `ripple_ring_clipper`,
`album_sleeve`, `song_tile`, `song_info_sheet`, `song_details_panel`,
`search_filter_bar`, `search_filter_menu`, `search_suggestions`,
`settings_motion`, `room_capsule`, `island_glyphs`, `equalizer_sheet`,
`noor_palette`, the fonts Cormorant and Dancing Script, and the pictures only
they use. `phone_volume.dart` goes with the volume knob. `NoorArtwork` stays.

## 17. Decisions already taken

Follow these. If the owner says otherwise, change the table first.

| Question | Decision |
|---|---|
| Queue: Add to queue inside the queue? | Play next, and Play last on the first row |
| Delete outside the queue | everywhere at once, with Undo, as today |
| Reorder symbol | none; hold, then drag |
| Song card after a restart | shows the last song, paused, as today |
| Third play mode | In order, Shuffle, Repeat song |
| What plays after a song tapped in a list | as today: its own playlist first, then Liked songs (section 14). The prototype goes on in the list that was tapped; ask the owner in step 5 which one they like better |
| No previous and next buttons | slide the cover or the song card |
| Dark mode | not now |
| Google account | built, section 21 |
| App icon and launch picture | built, section 26 |

## 18. Changed by the owner after the first phone test

Written on 29 December 2026. Where this differs from anything above, from the
prototype or from the pictures, this counts.

* **Home is set aside.** No button leads there. The app opens with Singers
  (`kNoorFirstPage` in `noor_stage_scope.dart`; one word there makes it the
  Library). `noor_home.dart` and its tests stay for the new Home.
* **Bar:** Library is always left, Singers always right, the open one is
  marked. The black button is always search, also in the player and the queue;
  in Search it is the microphone. Nothing else is on it: no double tap, no
  holding.
* **Library:** "Noor" and the Settings button, under them tall pills side by
  side, the open one wide. A tap or a swipe opens another; its songs stand
  below. History and Liked songs are there once they have something in them,
  Local music always, then playlists and saved albums. Hold a pill to move it;
  dropped at the top a playlist or an album is deleted, with Undo.
* **Search** is a card from the top that ends above the bar, or above the
  keyboard. The keyboard comes with a tap on the field. Under "Recent" only
  searches; × or a swipe to the right removes one, it slides out and the lines
  close up.
* **Player:** room button left, play and pause right, "Now playing" and the
  time between. Under the cover the name left, one singer right as a pill with
  their photo. On the queue card a button changes the play mode with each tap.
* **Queue:** the cover left, the singer's photo right, name and time between.
  Pulling the list down from its top closes the queue.
* **Song details** are in the player: hold the cover and it goes to the corner,
  the name under the time, then views, likes, release, singers, album, label.
  No sound quality and no playlist button there.
* **Add to a playlist:** the playlists swing out of the button into a circle
  around "New playlist", as in the old app, in the new shapes.

## 19. Changed by the owner after the second phone test

Also 29 December 2026, after test build 279. This counts before section 18.

* **Set-up from Settings.** "Set up Noor" is the first row: singers and
  languages again, with what was picked before. There is no account yet, so
  nothing there says "Sign in" (step 13).
* **Picking singers:** each pick brings up to three who are like them, right
  behind it, and those bring more in turn; 90 at most. Offline nobody comes.
* **Loading:** a shape that melts from one form into the next until the page
  *and* the photo are there. The name and, if known, the small photo show at
  once, with grey rows where the songs come. The place never jumps.
* **Search** closes when it is pushed up: on the handle at its bottom, or
  anywhere once its list is at the end.
* **No three dots** beside a song. Swiping left shows what can be done. Only
  somebody who switches that swipe off in Settings gets the dots back.
* **Song details:** no ×. The numbers stand beside the small cover, singers,
  album and label on a card with a handle. A pull down, the handle, Back, or
  holding the cover again closes them.
* **Playlists without songs do not show** anywhere. They stay saved, so Undo
  brings one back with its song.
* **New playlist:** the round button grows into a field. Under it stands what
  is wrong (no name, fewer than 2 letters, a name that is taken); the tick
  comes only when all is right. × or Back folds it up again and drops the
  name. The tick ends in a thumb up.
* **Library** shows Liked songs, playlists and albums. History and Local music
  are off. Settings, Library has a switch for each of the five
  (`noor_library_shows`). Switched off, nothing is lost. Without Local music
  search leaves the songs on the phone out too.
* **The brand of the music service is named nowhere**, not in the log either:
  "music server", "player server", "audio server". `test/server_name_test.dart`
  looks after it.
* **Who sings, in the player:** one singer right of the name. More: under the
  name on the left, the first as a pill, the others as circles that overlap;
  five at most, then "+3". A tap opens the song details. In the queue view
  they stand one under the other on the right, three and then "+5": with
  more, no face could be told from the next.
* **Cover:** a tap pauses and plays on, two like the song, holding opens the
  details.

## 20. Changed by the owner after the third phone test

After test build 281. This counts before section 19.

* **Who sings, in the player:** always across from the name, on the right, one
  or many. At most a bit over half the width: the first name, as many photos as
  fit, then "+n". On a very narrow phone only photos.
* **Nobody without a page:** a singer who was looked for and has no page does
  not show, in the player or in the details. While that is not known, also
  offline, the name stays. The same person never shows twice.
* **Song details:** no second card. The cover goes to its corner with the name
  and the release beside it; under it tiles share all the room: views and
  likes, the singer (one takes the whole width, two share it, more slide
  sideways), album and label. The button top left becomes the back arrow.
* The player shows the name of a song without its decoration: "Channo", not
  "Channo | Punjab 1984 | …".
* **Singers:** "Singers" in the letters of the logo, Settings on the right, no
  heading. Holding one puts an × on each; × removes at once, with Undo. A tap
  anywhere else or Back ends it. More singers: Settings, Set up Noor.
* **Library:** large cards instead of pills, 190 high, corners of 28, at the
  left, with about a sixth of the screen for the next one. Each has the picture
  of its list, dark at the bottom, its name, "Playlist, 18 songs", Shuffle and
  Play. They follow the finger, and after the last comes the first. The songs
  of the open card stand below and change with it; a swipe on them slides too.
  Behind the top, up to the end of the cards, stands the same picture, soft and
  pale, and changes with the card. Holding a card makes all narrow, to move it
  or drag it to the top to delete it, with Undo, as before.

## 21. The Google account

Built 30 December 2026. The owner chose: sign in, and songs, playlists, albums
and singers return on a new phone.

* **Always an offer.** Noor works the same without it.
* **Kept:** liked songs, playlists, singers, albums. **Not kept:** history,
  saved audio, files of the phone, settings, languages. So the account page has
  no switches, and says "Stays on this phone" for the history.
* **It adds.** The first time, both sides are put together; the same playlist
  name is one playlist. After that a change on one phone, also a removal, goes
  to the others. A list that suddenly is empty or broken comes back.
* **When:** 10 seconds after a change, at the start, on coming back after 15
  minutes, and when there is internet again. Nothing asks in between.
* **Settings:** the first box. Signed out "**Log in** to keep your music on
  every phone"; signed in the shape with photo or first letter, the name, and
  how it stands.
* **Your account:** what is kept, Delete my account, Sign out. Both ask first,
  and both leave the music on the phone.
* **Welcome:** four bars. When the account brings music, the app opens at once;
  a new account goes on to the singers.

## 22. Changed by the owner after the fourth phone test

30 December 2026. This goes before what sections 18 and 20 say of the same parts.

* **Song details:** a card only shows with something in it. No card and no
  message for what could not be loaded; it is asked for again when the details
  open and when there is internet again. Across from the cover, right of the
  name: like, and add to a playlist. A small phone has no room for these two.
* **Singers:** the photos begin right under the title and stand closer and
  larger.
* **Library:** cards 86 % of the screen wide and about a third as high, corners
  of 22, with the edge of the next one on the screen. One text: the name.
  TalkBack still says how many songs. A round black Play sits in a gap in the
  lower edge, on the right. No Shuffle. A swipe closes the gap of the card that
  leaves and opens the one that comes; the picture moves slower than its card.
* Behind the top right of the Library stands the picture of the open card,
  black and white and faint. No Settings button there for now: Settings is on
  Singers.
* **Pages** come out of what was tapped as a growing circle with a darker wave
  ahead of it: Library and Singers out of their buttons, a singer out of the
  photo. Back goes into it again. Without movements they are just there.

## 23. Changed by the owner after build 284

30 December 2026. This goes before what sections 5 and 20 say of the same parts.

* **Queue, its head:** no number of songs. On the right one round button goes
  through the play modes. "Queue", "Queue shuffled" or "Queue on hold" says
  which; no message, and no "… repeats".
* **From the player to the queue** nothing disappears and comes back. The name
  (word by word), the time and the singers go to their new places together with
  the cover, and follow the finger. The pill of the first singer closes around
  the photo. The time stands over the name in the queue too, so the two do not
  cross.
* **Library cards** show the song that plays from the list, else the one that
  played from it last. A song in two lists counts for the one it plays in.
  Albums keep their cover.

## 24. Songs in a list, changed by the owner

30 December 2026. This goes before what earlier sections say of a song's row.
The same in the Library, albums, playlists, singers, search and the queue.

* **Cover:** the outline of a second wave lies under it, 10 to the right, so it
  shows on the right and hides on the left. Dark while the song plays.
* **Play** on the right, 40 round. Only it plays the song; on the song that
  plays it is black and pauses.
* **A tap on the rest** opens the row into a light card with what is known:
  views and likes, singers, album, label, when it came out. One at a time; a
  second tap closes it. Nothing known, nothing shown.
* **Swiped left:** its three actions, as before. In the Library a swipe on the
  songs no longer changes the list; only one on the cards does.
* **The queue follows the list the song was played from**, also when the song
  is in a playlist too, and after a restart.

## 25. Changed by the owner on 30 December 2026

* **Words:** the app says "artist" and "Artists", never "singer". Earlier
  sections still say singer. Names in the code and in what is saved stay.
* **Welcome:** "Start listening" opens the page of the artist whose song is in
  the middle, nothing else. Nothing plays by itself. Without songs (offline)
  only the app opens.
* **Song details**, in a row and in the player: a small circle turns until all
  of it is known, then every card shows at the same moment. The row grows once,
  smoothly. An artist's page that takes over 4 seconds is not waited for.

## 26. The logo, chosen by the owner on 30 December 2026

* The logo is the two o's of the word "Noor", in `ink` on `page`. Like the two
  reels of a cassette.
* **App icon:** the o's take 56 of the 72 parts of the width that a phone
  shows. Phones that colour their icons use the same drawing.
* **While the app opens:** `page` with the logo in the middle, 120 wide,
  instead of the white screen with the girl. Android draws it first and
  `NoorOpening` (`lib/widgets/noor3/noor_mark.dart`) after it, both the same.

## 27. Changed by the owner on 30 December 2026, evening

This goes before what earlier sections say of the same parts.

* **Play and pause** go over into each other as before version 3: the arrow
  opens, its two arms swing up and are the two bars, in 0.4 s, and back. In
  the rows the black grows from around the icon. While a song loads the icon
  stays and an arc runs along the edge of the button. Everywhere the same:
  rows, the song card, the player and Home.
* **Library:** the name and the cards stay where they are. Only the songs
  scroll, and go under the cards softly. On a very low screen all of it
  scrolls as before.
* **Song details in a list:** icons instead of words. In the first line views
  (eye), likes (heart) and when it came out (calendar), without boxes. Then the
  artists as pills with their photo, then album (record) and label (tag). A
  pill is something that opens; the rest has no box. TalkBack says the words.
  With large text or on a small phone the album and the label stand one under
  the other. The details in the player are as they were.
* **Two taps on a song in any list** like it, or take it out of Liked songs,
  as on the player's cover. A heart shows on its cover for a moment: whole for
  a like, empty when it is taken back, then with Undo. One tap waits 0.26 s for
  the second. TalkBack has Like and Unlike as actions of the row.

## 28. Suggestions, chosen by the owner on 30 December 2026

Three suggestions, each with its own switch in Settings under **Suggestions**
(key `noor_suggestions`). No page of their own, no filled areas and no words
why. A thin ring in `hint` (`#D9543A`) marks artists and the playlist check
and is used for nothing else; suggested songs have only a thumb (31 December).

* **Similar songs** (on): three songs behind the second one in Liked songs and
  in every playlist. The cover looks like all others; a thumbs up beside
  Play tells it is suggested. The thumb puts the song into the list and the next one takes its place; Undo. Swiped to the
  left, the third button is **Delete** in place of Like: the song goes and is
  not suggested again in any list; Undo. Two taps like it. Tapped to
  play, the queue is the whole list as it stands on the screen, with its
  suggested songs. Started with one of its own songs or with Play, the list
  plays without them. Not while offline, and not when somebody has scrolled down already.
* **Similar artists** (on): up to five after the own ones on the Artists page.
  The plus keeps the artist and the ring goes. While one is held, the x means
  "not again". An artist that was removed is not suggested either.
* **Playlist check** (off at first): the ring in Liked songs and in playlists
  (the line behind the cover) on a song that fits another playlist better, by its artists or by what it is
  played together with. In its details "Fits better in Punjabi" with **Move**
  (or **Add**, when it is in none) and an x for "not again". Noor never moves
  a song by itself. It works on the phone alone and rather says nothing than
  something wrong.
* **Which songs:** six songs of the list are asked about each day, the ones
  played most, lately more than long ago. First come artists the list has many
  songs of; every third one is by somebody new. An answer that knows other
  songs of the list counts more, so one odd song does not decide. Never what is
  in the library or was heard, nor another upload of it; no jukeboxes,
  karaoke, slowed copies, remixes or trailers unless the list has such songs.
  An artist whose songs were deleted falls back. Other songs every day.
* **Asking:** the music server is asked only for what is looked at, once a day
  for each list, at most 48 times a day (about 40 kB each). The answers are kept in
  `noor_suggested`, what was refused in `noor_suggestions_no`. "Clear listening
  history" forgets the answers.
