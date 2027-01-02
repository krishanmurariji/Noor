# Building and releasing the Android app

Every push to `master` or a `claude/**` branch builds a release APK in GitHub
Actions and publishes it as its own release, `build-<number>`. A build from
`master` is marked **latest**: it is the public download and what phones update
to. A build from any other branch is a test version, marked **Pre-release**:
it is on the releases page, but it never becomes the download and no phone
updates to it. Pushing a tag like `v1.0.0` publishes a versioned release (also
marked latest). No release tag is ever reused, so this works with GitHub's
*immutable releases* setting on.

| What | Link (replace `OWNER/REPO`) |
|---|---|
| Newest `master` build | `https://github.com/OWNER/REPO/releases/latest/download/noor.apk` |
| Every build, test versions too | `https://github.com/OWNER/REPO/releases` |

Open the link on the phone, download, install. Or install
[Obtainium](https://github.com/ImranR98/Obtainium) and add the repo URL: it
watches the releases and offers every new `master` build as an update (test
versions only if you turn on "Include prereleases").

A test version is signed with the same key and has the same name, so it
installs over Noor and keeps your library.

## One-time setup: the signing key

Android only installs an update over an existing app when both are signed with
**the same key**. Without your own key, each CI run signs with a different
throwaway key and the phone refuses the update ("signature mismatch").

1. Create a key once (Windows PowerShell; `keytool` ships with Android Studio):

   ```powershell
   & "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkeypair -v `
     -keystore noor-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias noor
   ```

   Pick strong passwords and remember them.

2. **Back up `noor-release.jks` and the passwords somewhere safe** (not in the
   repo). If you lose them you can never publish an update that installs over
   the old app.

3. Put the file into a secret:

   ```powershell
   [Convert]::ToBase64String([IO.File]::ReadAllBytes("noor-release.jks")) | Set-Clipboard
   ```

4. GitHub → repo → **Settings → Secrets and variables → Actions → New
   repository secret**, add four secrets:

   | Name | Value |
   |---|---|
   | `ANDROID_KEYSTORE_BASE64` | the base64 text from step 3 |
   | `ANDROID_KEYSTORE_PASSWORD` | the keystore password |
   | `ANDROID_KEY_ALIAS` | `noor` |
   | `ANDROID_KEY_PASSWORD` | the key password |

Until the secrets exist, branch builds still work (debug key, with a warning in
the run log) but **tag builds refuse to publish**, so a versioned release can
never be signed with a throwaway key.

`flutter run` installs a second app, "Noor dev" (`com.noor.music.dev`), beside
the real Noor. It has its own, empty library. Never uninstall the real Noor to
try something: that deletes its library. (Copies that `flutter run` made
before "Noor dev" existed are signed with your local debug key; a CI build
cannot install over those.)

## Cutting a versioned release

```bash
git tag v1.0.0
git push origin v1.0.0
```

The app version comes from the tag; the Android version code is the workflow run
number, so it always increases.

## Local release build with the same key (optional)

Create `android/key.properties` (git-ignored) pointing at your `.jks`:

```properties
storePassword=...
keyPassword=...
keyAlias=noor
storeFile=C:/path/to/noor-release.jks
```

then `flutter build apk --release`.
