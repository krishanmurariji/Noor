# Noor on iPhone

The iPhone app is built from the **ios** branch only (master is the Android
app). Every push to `ios` runs `.github/workflows/ios.yml`, which:

1. runs the real app on an **iPhone 16 Pro simulator** (first run, search,
   tap a song, playback, and a room through Firebase), and keeps the
   screenshots and logs as the `ios-simulator-results` artifact;
2. builds an unsigned **Noor.ipa** and publishes it as a pre-release named
   `ios-<number>` on the repository's Releases page.

## Installing on your iPhone (from a Windows PC, no Mac needed)

Apple only runs apps that are signed for your phone. Without a paid Apple
Developer account ($99/year), you sign Noor yourself with your free Apple ID
using **Sideloadly**:

1. On the PC, install **iTunes** (the version from apple.com, not the
   Microsoft Store one) and **Sideloadly** (sideloadly.io).
2. Download `Noor.ipa` from the newest `ios-<number>` release.
3. Connect the iPhone 16 Pro by cable, unlock it, and tap **Trust** on the
   phone.
4. Open Sideloadly, drag `Noor.ipa` in, enter your Apple ID, press
   **Start**. (Sideloadly asks Apple for a certificate for your own phone;
   an app-specific password works if your Apple ID asks for one.)
5. On the iPhone: **Settings → Privacy & Security → Developer Mode → On**,
   and restart when asked (only the first time).
6. **Settings → General → VPN & Device Management →** your Apple ID →
   **Trust**.
7. Open Noor.

With a free Apple ID the signature lasts **7 days**: after that iOS will
not open Noor until you install it again the same way (your library is kept
when you reinstall over it). Sideloadly can refresh it automatically while
the PC and phone are on the same Wi-Fi.

With a paid Apple Developer account the app lasts a year, and the workflow
can be extended to sign it and send it to TestFlight.

## What is different from Android

| Feature | iPhone |
|---|---|
| Search, play, queue, gestures, themes | Same as Android |
| Listening rooms | Same as Android. iOS's player can't change speed, so a listener keeps in step with small, precise jumps instead of speeding up or slowing down |
| Background playback and lock-screen controls | Yes |
| Equalizer | No (iOS gives apps no system equalizer) |
| My Music (songs saved on the phone) | No (iOS keeps its music library closed to apps like Noor) |
| Automatic updates | No (iOS only installs apps through a store or a signing tool) |
| Voice control (Google Assistant, Gemini, Bixby) | No |
