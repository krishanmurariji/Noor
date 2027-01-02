# Build one step of Noor version 3

For Claude Code. Do the step the owner names, else the first one without a tick
in `PLAN.md`.

The owner designs Noor and is not a Flutter developer. Say in one sentence
which step this is and what will be different in the app afterwards, then
start. Ask only about things that change what the app does and that neither
SPEC.md nor the prototype answers.

## 1. Get ready

1. `git status`. Changes that are not yours: leave them alone and ask.
2. Branch: work on `claude/noor-v3`. If it does not exist, make it from the
   newest `master`. In a cloud session you already have a branch of your own:
   make sure it contains `claude/noor-v3`. Never commit to `master`.
3. `flutter --version` has to say 3.47.9.
   * Cloud session: `bash tool/claude/flutter.sh`.
   * The owner's computer, not installed: say that Flutter is missing and
     that it needs about 3 GB, ask, then clone
     `https://github.com/flutter/flutter.git` at the tag `3.47.9` next to
     the project (not inside it) and run `flutter doctor`. Another version is
     installed: do not touch it, put 3.47.9 beside it and call it by its full
     path.
4. `flutter pub get`, `flutter analyze --no-fatal-infos`, `flutter test`.
   Something fails before you changed anything: note it, tell the owner, do
   not hide it.

## 2. Read before writing

* The step in `design/noor-v3/PLAN.md` and its notes.
* The sections of `design/noor-v3/SPEC.md` the step names, and section 17.
* The pictures of the step in `design/noor-v3/screens/` (open them).
* The same screen in `design/noor-v3/prototype/app.js` (`p_home`,
  `drawPlayer`, `drawDock` …) and `app.css` for exact numbers. If a browser is
  at hand, open `prototype/index.html` and use it.
* The old screen in `lib/screens` and the tests that name it: they hold rules
  that nobody wrote down elsewhere. Make a list of what they do. Each entry is
  either in the new screen, or in section 16 of the spec, or a question to the
  owner.

## 3. Build

* New files; old screens stay until step 12.
* Colours, text, times and shapes only from `NoorLook`, `noor_shapes.dart` and
  `noor_icons.dart`.
* Use the providers that exist. Do not write a second version of a rule that
  `lib/providers` or `lib/services` already has.
* Every visible sentence is the one in the prototype.
* Small commits with a plain sentence as the message.

## 4. Check

1. Tests for what the step adds: behaviour, all its states, the smallest and
   the largest screen, text at 1.35, touch sizes, names for TalkBack.
2. Port the old tests the step names. A test that fails because of your
   change is right until proven wrong; never loosen it to make it pass.
3. `dart format` on the files you touched, `flutter analyze
   --no-fatal-infos`, `flutter test`.
4. Draw the screens (`tool/shots/noor_v3_shots_test.dart`) and look at them
   beside `design/noor-v3/screens/`. List the differences, fix them, look
   again.
5. Read your own diff once as a stranger would.

## 5. Finish

1. Tick the step in PLAN.md and add a note of a few lines: decisions, things
   left out, what the next step should know. If the owner decided something,
   put it into SPEC.md too.
2. Commit. Do not push without asking: a push to `claude/**` makes a test
   version on GitHub, which is public.
3. Tell the owner, short and in plain words:
   * what is new, and what still looks old;
   * how to try it: cable and `flutter run`, or a push and the test version
     under Releases;
   * three to five things to try with their fingers;
   * what you were not sure about;
   * the next step in one line.

Then stop. One step at a time.
