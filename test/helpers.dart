import 'dart:io';
import 'dart:typed_data';

import 'package:doc_companion/core/crypto.dart';
import 'package:doc_companion/core/keys.dart';
import 'package:doc_companion/core/session.dart';
import 'package:flutter_test/flutter_test.dart';

/// Enough stretching to be real, little enough to be quick.
const fastIterations = 1000;

Future<Session> testSession({Uint8List? key}) async {
  final dir = await Directory.systemTemp.createTemp('dc_test');
  final s = await Session.open(KeyManager(MemorySecureStore(), iterations: fastIterations), key ?? randomBytes(32), root: dir);
  addTearDown(() {
    s.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return s;
}
