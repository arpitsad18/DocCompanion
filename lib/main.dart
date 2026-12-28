import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/keys.dart';
import 'core/session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Atkinson Hyperlegible Next, Mono'], await rootBundle.loadString('assets/fonts/OFL.txt'));
    yield LicenseEntryWithLineBreaks(['Silero VAD'], await rootBundle.loadString('assets/models/silero_LICENSE.txt'));
    yield LicenseEntryWithLineBreaks(['PP-OCRv6'], await rootBundle.loadString('assets/models/ppocrv6_LICENSE.txt'));
    yield LicenseEntryWithLineBreaks(['pyannote segmentation'], await rootBundle.loadString('assets/models/pyannote_LICENSE.txt'));
  });
  // Anything decrypted for sharing or playback last time is gone before the UI shows.
  await Session.clearScratch();
  runApp(DocCompanionApp(keys: KeyManager(DeviceSecureStore())));
}
