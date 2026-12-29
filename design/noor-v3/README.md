# Noor version 3

The new design and everything needed to build it into this app.

| | |
|---|---|
| `prototype/index.html` | the design, to try: open it with a double click |
| `screens/` | every screen as a picture |
| `SPEC.md` | what each screen does, with sizes and rules |
| `PLAN.md` | the steps, with ticks |
| `NEXT.md` | how Claude Code does a step |
| `LICENSES.md` | fonts and icons |

Already in the app's folders, not used by any screen yet: the fonts in
`assets/fonts`, and `noor_look.dart`, `noor_shapes.dart`, `noor_icons.dart` in
`lib/theme` with `test/noor_look_test.dart`.

## Build it

Open this folder in Claude Code and write:

```
Do the next step of design/noor-v3/PLAN.md
```

It does one step and stops, so each part can be tried on a phone before the
next begins. "Do step 6" does a certain one. How it works is in `NEXT.md`.

## Try it on a phone

* **With a cable:** `flutter run`. After step 0 it installs "Noor dev" beside
  the real Noor.
* **Without:** push the branch `claude/noor-v3`. GitHub builds a test version;
  it appears under Releases when the build is done and installs over Noor,
  with the library kept.

Do not uninstall Noor to try a build. That deletes the liked songs, playlists
and history on the phone.

## Pictures

Covers and photos here are drawn stand-ins, because this project is public.

| Picture | Shows, from left to right |
|---|---|
| `screens/1-sign-up-1.jpg` | Welcome, Google account, Choose singers |
| `screens/1-sign-up-2.jpg` | Choose languages, Ready |
| `screens/2-home-1.jpg` | Signed in, nothing playing, Not signed in: settings icon, Playing: the song card |
| `screens/2-home-2.jpg` | Another day’s message, Paused, After picking singers |
| `screens/2-home-3.jpg` | Nothing played yet, Offline, Earbuds connected |
| `screens/3-player-and-queue-1.jpg` | Player at 70%, Paused, Loading |
| `screens/3-player-and-queue-2.jpg` | Could not play, Choosing shuffle, Player at 100%, queue at 70% |
| `screens/3-player-and-queue-3.jpg` | Queue: song swiped left, Repeating one song, Song details |
| `screens/3-player-and-queue-4.jpg` | Add to a playlist, Name a playlist |
| `screens/4-library-1.jpg` | Albums, Playlists, History |
| `screens/4-library-2.jpg` | Liked songs, Local songs, Local songs, first visit |
| `screens/4-library-3.jpg` | Editing albums, Song swiped left, An album |
| `screens/4-library-4.jpg` | A playlist, Empty |
| `screens/5-singers-1.jpg` | Singers, One singer, All songs of a singer |
| `screens/5-singers-2.jpg` | Picked when you joined, No singers yet |
| `screens/6-search-1.jpg` | Recent, While typing, Results |
| `screens/6-search-2.jpg` | Only albums, Which songs to show, No match |
| `screens/6-search-3.jpg` | Voice |
| `screens/7-listen-together-1.jpg` | Your code, or a friend’s, A friend wants to join, Asking to join |
| `screens/7-listen-together-2.jpg` | You lead, A song request, One person |
| `screens/7-listen-together-3.jpg` | Your name, Player in a room, Someone else leads |
| `screens/8-settings-1.jpg` | Signed in, Not signed in, Equalizer |
| `screens/8-settings-2.jpg` | Gestures, Your account, Voice control |
| `screens/8-settings-3.jpg` | Clear history, Fallback sources, Playback log |
| `screens/8-settings-4.jpg` | Made by |
