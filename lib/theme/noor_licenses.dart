import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The typefaces and icons Noor did not draw itself, and the file with the
/// licence of each. The licences ask for their text to travel with the app.
const noorLicenses = {
  'Inter': 'assets/licenses/inter.txt',
  'Fascinate': 'assets/licenses/fascinate.txt',
  'Lucide': 'assets/licenses/lucide.txt',
};

/// Puts them on Flutter's licence page. The files are read only when someone
/// opens that page, so the start of the app does not wait for them.
void addNoorLicenses() => LicenseRegistry.addLicense(() async* {
      for (final MapEntry(key: name, value: file) in noorLicenses.entries) {
        yield LicenseEntryWithLineBreaks(
            [name], await rootBundle.loadString(file));
      }
    });
