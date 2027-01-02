import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Noor's look: warm grey paper, black ink, one typeface, no shadows and no
/// gradients. Every colour, text style and movement of the screens comes from
/// here, so a change is made once. design/noor-v3/SPEC.md says where each one
/// is used.
abstract final class NoorLook {
  // ── Colours ───────────────────────────────────────────────────────────────

  /// The page.
  static const page = Color(0xFFDFDDD8);

  /// The Queue sheet, boxes, text fields, the circle with the initial.
  static const raised = Color(0xFFEAE8E3);

  /// The song card and the queue card that peek out above the bar.
  static const panel = Color(0xFFCCC9C1);

  /// The bottom bar.
  static const bar = Color(0xFFF6F5F2);

  /// Text, icons, filled buttons, the played part of the ring.
  static const ink = Color(0xFF0B0B0B);

  /// Text and icons on [ink].
  static const onInk = Color(0xFFFFFFFF);

  /// Second lines on [page], [raised] and [bar].
  static const soft = Color(0xFF605E58);

  /// Second lines on [panel], which needs a darker grey to stay readable.
  static const softOnPanel = Color(0xFF55534D);

  /// Hairlines, button outlines, the ring that has not been played.
  static const line = Color(0xFFB5B2AA);

  /// The same on [panel].
  static const lineOnPanel = Color(0xFFA3A097);

  /// The thin ring around what Noor suggests, and nothing else. Never for
  /// text.
  static const hint = Color(0xFFD9543A);

  /// A switch that is off.
  static const switchOff = Color(0xFF7A786F);

  /// Over the page while the player is open at 70 % (at full strength; it
  /// fades in with the sheet).
  static const veil = Color(0x6B4A473C);

  /// Over everything while a small sheet is open.
  static const scrim = Color(0x732E2C25);

  // ── Text ──────────────────────────────────────────────────────────────────

  // Every style names its letter spacing: left out, Flutter's own (a quarter of
  // a pixel between the letters) would come in.

  static const family = 'Inter';

  /// The word "Noor", and nothing else.
  static const logo = TextStyle(
      fontFamily: 'Fascinate',
      fontSize: 30,
      height: 1,
      letterSpacing: 0,
      fontWeight: FontWeight.w400,
      color: ink);

  /// What the page says: "Songs that match **your taste**".
  static const message = TextStyle(
      fontFamily: family,
      fontSize: 31,
      height: 37 / 31,
      letterSpacing: -.62,
      fontWeight: FontWeight.w300,
      color: ink);

  /// The Library's titles and the choices Auto / High / Low.
  static const slider = TextStyle(
      fontFamily: family,
      fontSize: 27,
      height: 1.3,
      letterSpacing: -.4,
      fontWeight: FontWeight.w300,
      color: soft);

  /// The title of a small sheet; the song in the player.
  static const sheetTitle = TextStyle(
      fontFamily: family,
      fontSize: 25,
      height: 30 / 25,
      letterSpacing: -.4,
      fontWeight: FontWeight.w300,
      color: ink);

  /// "**Top** songs", "**Sound**", "**Your** data".
  static const section = TextStyle(
      fontFamily: family,
      fontSize: 22,
      height: 1.3,
      letterSpacing: -.3,
      fontWeight: FontWeight.w300,
      color: ink);

  /// A song or a setting in a list.
  static const row = TextStyle(
      fontFamily: family,
      fontSize: 15,
      height: 1.3,
      letterSpacing: 0,
      fontWeight: FontWeight.w500,
      color: ink);

  static const body = TextStyle(
      fontFamily: family,
      fontSize: 15,
      height: 1.3,
      letterSpacing: 0,
      fontWeight: FontWeight.w400,
      color: ink);

  /// The singer under a song, the explanation under a setting.
  static const small = TextStyle(
      fontFamily: family,
      fontSize: 12.5,
      height: 1.3,
      letterSpacing: 0,
      fontWeight: FontWeight.w400,
      color: soft);

  static const button = TextStyle(
      fontFamily: family,
      fontSize: 14.5,
      height: 1.3,
      letterSpacing: 0,
      fontWeight: FontWeight.w500,
      color: ink);

  /// The words in a chip: "All", "Songs", "Most played".
  static const chip = TextStyle(
      fontFamily: family,
      fontSize: 14,
      height: 1.3,
      letterSpacing: 0,
      fontWeight: FontWeight.w400,
      color: ink);

  /// What an empty list says: "No albums yet".
  static const emptyTitle = TextStyle(
      fontFamily: family,
      fontSize: 20,
      height: 1.3,
      letterSpacing: 0,
      fontWeight: FontWeight.w400,
      color: ink);

  /// The words that carry the meaning are bold, the rest is light.
  static const strong = FontWeight.w700;

  /// Digits of one width, so times and counts do not wobble.
  static const digits = [FontFeature.tabularFigures()];

  // ── Movement ──────────────────────────────────────────────────────────────

  static const ease = Cubic(.2, .8, .2, 1);

  /// The player, the queue and every small sheet.
  static const sheet = Duration(milliseconds: 380);

  /// A new page fades in while it rises 14 px.
  static const pageIn = Duration(milliseconds: 300);

  /// A row that is swiped, the bar that leaves, the black button's size.
  static const quick = Duration(milliseconds: 250);

  /// The knob of a switch.
  static const switchTime = Duration(milliseconds: 200);

  /// The cover between wavy (playing) and round (paused).
  static const morph = Duration(milliseconds: 500);

  // ── Fingers ───────────────────────────────────────────────────────────────

  /// Hold the cover: the song's details.
  static const holdCover = Duration(milliseconds: 480);

  /// Hold the black button: search.
  static const holdButton = Duration(milliseconds: 520);

  /// Hold a song, then drag it.
  static const holdSong = Duration(milliseconds: 280);

  /// Two taps count as a double tap within this time.
  static const doubleTapButton = Duration(milliseconds: 260);
  static const doubleTapCover = Duration(milliseconds: 260);

  /// A sheet or cover follows through when dragged this far, or…
  static const dragFar = 70.0;

  /// …this far when let go within [flickTime].
  static const flickFar = 25.0;
  static const flickTime = Duration(milliseconds: 260);

  // ── Sizes ─────────────────────────────────────────────────────────────────

  /// The side of the page.
  static const gutter = 20.0;

  /// A row of a song.
  static const songRow = 70.0;

  /// The white bar at the bottom: 64 for the icons and their names, and the
  /// phone's own strip under them (20 at least).
  static double barHeight(double bottomInset) => 64 + math.max(20, bottomInset);

  /// What the song card (or the queue card) shows above the bar.
  static const cardPeek = 84.0;

  /// The black button: smaller on pages, full size in the player.
  static const blackButton = 66.0;
  static const blackButtonOnPages = 56.0;

  /// The player and the queue cover this much of the screen…
  static const sheetShare = .70;

  /// …but never less than this, or the player does not fit.
  static const sheetLeast = 516.0;

  /// Round corners of the player, the queue, the small sheets, the cards.
  static const sheetCorner = Radius.circular(30);

  /// How tall the player (at 70 %) and the queue are on this screen.
  static double sheetHeight(double screen) =>
      math.min(screen, math.max(screen * sheetShare, sheetLeast));
}
