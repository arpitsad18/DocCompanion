import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import 'session.dart';

/// Hands a decrypted copy to the system share sheet, then deletes it.
Future<void> shareBytes(Uint8List bytes, String name, String mime) => shareFiles([(bytes: bytes, name: name, mime: mime)]);

Future<void> shareFiles(List<({Uint8List bytes, String name, String mime})> items) async {
  final dir = Directory(p.join((await Session.scratch()).path, 'share'));
  await dir.create(recursive: true);
  final files = <XFile>[];
  for (final i in items) {
    final f = File(p.join(dir.path, i.name));
    await f.writeAsBytes(i.bytes, flush: true);
    files.add(XFile(f.path, mimeType: i.mime));
  }
  await SharePlus.instance.share(ShareParams(files: files));
  // The receiving app may still be copying when the sheet closes.
  Future.delayed(const Duration(minutes: 2), () => dir.delete(recursive: true).then((_) {}, onError: (_) {})).ignore();
}

Future<void> shareText(String text, {String? subject}) => SharePlus.instance.share(ShareParams(text: text, subject: subject));
