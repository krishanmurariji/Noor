// Security audit: the Android app's attack surface, secrets in the
// repository, and hostile input to the places that take text or links from
// the internet. These guard decisions that are easy to undo by accident
// (a new exported screen, a debuggable build, a key pasted into a file).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/services/song_details.dart';
import 'package:noor/services/ytmusic_service.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  group('Android app surface', () {
    final manifest = _read('android/app/src/main/AndroidManifest.xml');
    final activity = _read(Directory('android/app/src/main')
        .listSync(recursive: true)
        .whereType<File>()
        .firstWhere((f) => f.path.endsWith('MainActivity.kt'))
        .path);

    test('no backups, not debuggable, no blanket plain http', () {
      expect(manifest, contains('android:allowBackup="false"'));
      expect(manifest, contains('android:fullBackupContent="false"'));
      expect(manifest, isNot(contains('android:debuggable')));
      expect(manifest, isNot(contains('usesCleartextTraffic="true"')));
      expect(
          manifest,
          contains(
              'android:networkSecurityConfig="@xml/network_security_config"'));
    });

    test('only the three expected parts are open to other apps', () {
      final exported = RegExp(
              r'<(activity|service|receiver|provider)\s[^>]*?android:name="([^"]+)"[^>]*?android:exported="true"',
              dotAll: true)
          .allMatches(manifest)
          .map((m) => m[2])
          .toSet();
      expect(exported, {
        '.MainActivity', // launcher, "play X on Noor", noor:// links
        'com.ryanheise.audioservice.AudioService', // media controls
        'com.ryanheise.audioservice.MediaButtonReceiver', // headset buttons
      });
      expect(manifest, isNot(contains('<provider')));
    });

    test('permissions: exactly the known list (a new one is a decision)', () {
      final perms = RegExp(r'uses-permission\s+android:name="([^"]+)"')
          .allMatches(manifest)
          .map((m) => m[1])
          .toSet();
      expect(perms, {
        'android.permission.INTERNET',
        'android.permission.ACCESS_NETWORK_STATE',
        'android.permission.REQUEST_INSTALL_PACKAGES',
        'android.permission.UPDATE_PACKAGES_WITHOUT_USER_ACTION',
        'android.permission.MODIFY_AUDIO_SETTINGS',
        'android.permission.FOREGROUND_SERVICE',
        'android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK',
        'android.permission.WAKE_LOCK',
        'android.permission.POST_NOTIFICATIONS',
        'android.permission.READ_MEDIA_AUDIO',
        'android.permission.READ_EXTERNAL_STORAGE',
      });
      // Brought by a package, and taken out again.
      for (final p in ['USE_BIOMETRIC', 'USE_FINGERPRINT']) {
        expect(
            manifest,
            contains('<uses-permission tools:node="remove" '
                'android:name="android.permission.$p"/>'));
      }
      expect('tools:node='.allMatches(manifest), hasLength(2));
      // Nothing that reads contacts, location, the camera, the microphone
      // or SMS.
      expect(
          manifest,
          isNot(matches(RegExp(
              r'CONTACTS|LOCATION|CAMERA|RECORD_AUDIO|SMS|CALL_LOG|PHONE_STATE'))));
    });

    test('noor:// links and voice requests are only ever a short search', () {
      // Any web page can open a noor:// link.
      expect(activity,
          contains('"play" -> (data.getQueryParameter("q") ?: "").take(200)'));
      expect(
          activity,
          contains(
              '(intent.getStringExtra(SearchManager.QUERY) ?: "").take(200)'));
      expect(activity, contains('if (data.scheme != "noor") return null'));
    });

    test('the update installer cannot be driven by another app', () {
      // Its status receiver is private, answers only Noor's own install,
      // only opens a system screen, and never passes on file access.
      expect(activity, contains('Context.RECEIVER_NOT_EXPORTED'));
      expect(activity,
          contains('if (session < 0 || session != installSession) return'));
      expect(activity, contains('isSystemScreen(confirm)'));
      expect(activity, contains('Intent.FLAG_GRANT_READ_URI_PERMISSION'));
      expect(activity, contains('.setPackage(packageName)'));
      expect(activity, contains('params.setAppPackageName(packageName)'));
    });
  });

  group('no secrets in the repository', () {
    // The signing key and the room server's address and key live in
    // GitHub's secrets; none of them may ever land in a file.
    final patterns = <String, RegExp>{
      'Google API key': RegExp(r'AIza[0-9A-Za-z_\-]{35}'),
      'private key': RegExp(r'-----BEGIN (RSA |EC |OPENSSH |DSA )?PRIVATE KEY'),
      'GitHub token':
          RegExp(r'gh[pousr]_[0-9A-Za-z]{36}|github_pat_[0-9A-Za-z_]{40,}'),
      'AWS key': RegExp(r'AKIA[0-9A-Z]{16}'),
      'Slack token': RegExp(r'xox[baprs]-[0-9A-Za-z-]{10,}'),
      'real Firebase database': RegExp(
          r'https://(?!noor-test)[a-z0-9-]+\.(firebaseio\.com|firebasedatabase\.app)'),
      'signing password': RegExp(
          r'(store|key)Password\s*=\s*(?!\.\.\.|keystoreProperties|System\.getenv)[^\s$"]{4,}'),
    };
    const keyFiles = [
      '.jks',
      '.keystore',
      '.p12',
      '.pem',
      'key.properties',
      'google-services.json',
      'GoogleService-Info.plist',
      '.env'
    ];

    List<String> tracked() {
      final r = Process.runSync('git', ['ls-files']);
      if (r.exitCode != 0) return const []; // not a git checkout
      return (r.stdout as String)
          .split('\n')
          .where((f) => f.isNotEmpty)
          .toList();
    }

    test('no key files are tracked', () {
      final bad = tracked().where((f) => keyFiles.any(f.endsWith)).toList();
      expect(bad, isEmpty);
    });

    test('no tracked file contains a secret', () {
      final found = <String>[];
      for (final f in tracked()) {
        if (f.startsWith('test/fixtures/') ||
            f.endsWith('.png') ||
            f.endsWith('.jpg') ||
            f.endsWith('.ttf') ||
            f.endsWith('.otf') ||
            f.endsWith('.webp') ||
            f.endsWith('.ico') ||
            f.endsWith('.jar')) {
          continue;
        }
        final file = File(f);
        if (!file.existsSync()) continue;
        String text;
        try {
          text = file.readAsStringSync();
        } catch (_) {
          continue; // binary
        }
        for (final p in patterns.entries) {
          if (p.value.hasMatch(text)) found.add('${p.key} in $f');
        }
      }
      expect(found, isEmpty);
    });
  });

  group('hostile input from the internet', () {
    test('credits never carry invisible or direction-flipping characters', () {
      final c = SongDetails.parseCredits(
          'Singer: Ari\u202Ejit\u202C Singh\nLyrics: Irshad\u200B Kamil\u0007');
      expect(c['Singer'], 'Arijit Singh');
      expect(c['Lyrics'], 'Irshad Kamil');
    });

    test('pictures only from Google image hosts, over https', () {
      for (final ok in [
        'https://i.ytimg.com/vi/x/hq.jpg',
        'https://lh3.googleusercontent.com/abc=w120',
        'https://yt3.ggpht.com/abc=s88',
      ]) {
        expect(safeImage(ok), ok);
      }
      for (final bad in [
        'http://i.ytimg.com/vi/x/hq.jpg', // not https
        'https://i.ytimg.com.evil.com/x.jpg', // look-alike host
        'https://evilggpht.com/x', // no dot before the real name
        'https://evil.com/i.ytimg.com/x.jpg',
        'https://evil.com#@i.ytimg.com/x.jpg',
        'https://i.ytimg.com@evil.com/x.jpg', // user-info trick
        'file:///data/data/com.noor.music/shared_prefs/x.xml',
        'javascript:alert(1)',
        'content://media/external/audio/1',
        '//i.ytimg.com/x.jpg',
        '',
        ' https://i.ytimg.com/x.jpg',
      ]) {
        expect(safeImage(bad), '', reason: bad);
        expect(sizedImage(bad, 120), '', reason: bad);
      }
    });

    test('singer and album ids: only the real shapes', () {
      expect(isArtistId('UCDxKh1gFWeYsqePvgVzmPoQ'), isTrue);
      expect(AlbumRef.isAlbumId('MPREb_gs8HE6WyYy0'), isTrue);
      for (final bad in [
        '',
        'UC',
        'UC../../etc/passwd',
        'UCabc def ghijk',
        'UCabcdefghijk\n',
        "UCabcdefghijk'; DROP",
        'UC${'a' * 200}',
        'MPRE',
        'MPREb_../x',
        'MPREb_abc?x=1',
        'VLPLsomething',
      ]) {
        expect(isArtistId(bad), isFalse, reason: bad);
        expect(AlbumRef.isAlbumId(bad), isFalse, reason: bad);
      }
    });

    test('credit lines from descriptions: names stay plain and few', () {
      final huge = List.filled(500, 'A').join(', ');
      expect(splitNames([huge]).length, lessThanOrEqualTo(4));
      final names = splitNames([
        'Singer: <script>x</script>',
        'Singer: \u202Eevil\u202C, \u0000zero',
        'Singer: ${'x' * 5000}',
      ]);
      expect(names.length, lessThanOrEqualTo(4));
      for (final n in names) {
        expect(n, isNot(contains('\u0000')));
        expect(n.length, lessThan(5000));
      }
    });
  });
}
