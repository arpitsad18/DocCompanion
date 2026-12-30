import 'dart:ffi';
import 'dart:isolate';
import 'dart:ui' as ui;
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

import '../../core/session.dart';
import '../media/image_tools.dart';
import 'ocr.dart';

/// A page as read, and the photo itself, turned the right way up.
class ReadPage {
  ReadPage(this.text, this.image);
  final PageText text;
  final ui.Image image;
}

class ReadCancelled implements Exception {}

/// Reads one photo from the vault. The photo is decrypted into memory, read on
/// another thread by the engine inside the app, and never written out or sent.
class PageReader {
  Pointer<Uint8>? _stop;
  bool _cancelled = false;

  void cancel() {
    _cancelled = true;
    _stop?.value = 1;
  }

  Future<ReadPage> read(Session s, String mediaId, {void Function(double)? onProgress}) async {
    final im = await decodeBounded(await s.vault.readAll(mediaId), maxSide: 2600);
    if (_cancelled) throw ReadCancelled();
    final w = im.width, h = im.height;
    final rgba = TransferableTypedData.fromList([(await im.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List()]);
    TransferableTypedData model(ByteData d) => TransferableTypedData.fromList([d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes)]);
    final det = model(await rootBundle.load('assets/models/ppocrv6_det_small.onnx')), rec = model(await rootBundle.load('assets/models/ppocrv6_rec_small.onnx'));
    final chars = await rootBundle.loadString('assets/models/ppocrv6_chars.txt', cache: false);
    // One shared byte is enough to call it off: the reader looks between lines.
    final stop = _stop = calloc<Uint8>()..value = _cancelled ? 1 : 0;
    final port = ReceivePort();
    port.listen((m) => onProgress?.call(m as double));
    try {
      final send = port.sendPort, at = stop.address;
      final text = await _start(rgba, w, h, det, rec, chars, at, send);
      if (text == null || _cancelled) throw ReadCancelled();
      return ReadPage(text, await _upright(im, text.turned));
    } finally {
      _stop = null;
      calloc.free(stop);
      port.close();
    }
  }
}

/// On its own, so the other thread is handed these values and nothing else.
Future<PageText?> _start(TransferableTypedData rgba, int w, int h, TransferableTypedData det, TransferableTypedData rec, String chars, int stop, SendPort send) =>
    Isolate.run(() => _run(rgba, w, h, det, rec, chars, stop, send));

PageText? _run(TransferableTypedData rgba, int w, int h, TransferableTypedData det, TransferableTypedData rec, String chars, int stop, SendPort send) {
  final flag = Pointer<Uint8>.fromAddress(stop);
  final ocr = Ocr(detector: det.materialize().asUint8List(), reader: rec.materialize().asUint8List(), characters: chars, threads: 3);
  try {
    return ocr.read(Pixels.rgba(rgba.materialize().asUint8List(), w, h), onProgress: (p) {
      if (flag.value != 0) throw ReadCancelled();
      send.send(p);
    });
  } on ReadCancelled {
    return null;
  } finally {
    ocr.close();
  }
}

Future<ui.Image> _upright(ui.Image im, int quarters) async {
  final q = quarters % 4;
  if (q == 0) return im;
  final w = q.isOdd ? im.height : im.width, h = q.isOdd ? im.width : im.height;
  final r = ui.PictureRecorder();
  ui.Canvas(r)
    ..translate(w / 2, h / 2)
    ..rotate(q * 1.5707963267948966)
    ..drawImage(im, ui.Offset(-im.width / 2, -im.height / 2), ui.Paint());
  final p = r.endRecording();
  final out = await p.toImage(w, h);
  p.dispose();
  im.dispose();
  return out;
}

/// Swapped out in widget tests, which can't run the engine.
PageReader Function() newReader = PageReader.new;
