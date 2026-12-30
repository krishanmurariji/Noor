# Noor

A music app for Android, made with Flutter. It plays songs from YouTube without
an account or an API key, keeps every song it plays for listening offline, and
lets friends listen together. It has no server of its own; rooms use a small
Firebase database.

**The app is being changed to a new design.** Everything about it is in
`design/noor-v3/`: `SPEC.md` (what), `PLAN.md` (steps), `prototype/` (try it in
a browser), `screens/` (pictures). When the owner asks for the next step, or for
a step or screen of the new design, follow `design/noor-v3/NEXT.md`.

## Commands

```
flutter pub get
flutter analyze --no-fatal-infos   # errors and warnings must be zero
flutter test                       # over 1,000 tests, no phone needed
flutter run                        # on a phone with a cable
flutter test tool/shots/<file> --update-goldens   # pictures in build/shots
```

* Flutter is pinned to **3.47.9** (newer versions need a newer Gradle). In a
  cloud session: `bash tool/claude/flutter.sh`.
* Run `dart format` only on files you changed. The style follows the `sdk` line
  in `pubspec.yaml`; leave that line alone.

## Where things are

* `lib/services`: playing, downloading, search, updates, rooms. No widgets.
* `lib/providers`: Riverpod 2 (`StateNotifier`). `queue_rules.dart` decides
  what plays next, `library_provider.dart` holds liked songs, playlists and
  history.
* `lib/screens`, `lib/widgets`: today's screens; the new ones are `noor_*.dart`
  in `lib/screens` and `lib/widgets/noor3/`.
* `lib/theme`: `noor_look.dart`, `noor_shapes.dart`, `noor_icons.dart` are the
  new look; `noor_palette.dart` and the rest are the old one.
* `android/.../MainActivity.kt`: channels `noor/local_music`, `noor/updater`,
  `noor/share`, `noor/system_eq`, `noor/launch` and others.
* `docs/`: releasing, test plan, acceptance checklist, room set-up.

## Rules

* **A push is a release.** `master` updates the phone of everyone who has Noor.
  `claude/**` makes a public test version. Ask the owner before any push, and
  never merge into `master` without a clear yes.
* Never lose someone's library: keep the names and format of everything saved
  in `SharedPreferences`; read broken data without crashing.
* No new Android permission (`test/security_audit_test.dart` has the list), no
  new service that collects data, no key or secret in the code.
* A failing test is a finding. Fix the cause; do not delete or loosen the test.
* Playback, downloads, search ranking and room sync are tuned on real phones.
  Do not change them on the way to something else.
* Battery: nothing animates or polls while nothing changes on the screen.
* Everything works with TalkBack, from 280 px width, with large text.

## How it is written

* Comments say why, in short plain sentences, and what the user sees.
* Words in the app: simple, sentence case, no exclamation marks. Use "tap",
  "Liked songs", "artist".
* The owner is a designer. Explain in everyday words what changes for the
  person who uses the app, and how to try it.
