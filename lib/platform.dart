import 'package:flutter/foundation.dart';

/// Where Noor runs. Android is the home platform; Windows is the desktop
/// port, with the phone-only parts (the equalizer, self-updates, voice
/// assistants, the background media session) left out.
///
/// Read through [defaultTargetPlatform], so widget tests can switch it with
/// `debugDefaultTargetPlatformOverride`.
bool get isAndroid =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Windows (the desktop build).
bool get isWindows =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

/// Phones and tablets: Android and iOS.
bool get isMobile =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);
