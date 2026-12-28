// Runs the app's own page reader over generated sheets and keeps what it saw.
//
//   DC_ORT=/path/libonnxruntime.so dart run research/handoffguard/ocr/read_sheets.dart SHEETS/dev OUT/dev [shard] [shards] [threads]
//
// Parsing is a separate step (score_sheets.dart), so rules can be tested
// against exactly the same readings.
import 'dart:convert';
import 'dart:io';

import 'package:doc_companion/features/scan/ocr.dart';
import 'package:image/image.dart' as img;

void main(List<String> a) {
  final shard = a.length > 2 ? int.parse(a[2]) : 0, shards = a.length > 3 ? int.parse(a[3]) : 1;
  final ocr = Ocr(
    detector: File('assets/models/ppocrv6_det_small.onnx').readAsBytesSync(),
    reader: File('assets/models/ppocrv6_rec_small.onnx').readAsBytesSync(),
    characters: File('assets/models/ppocrv6_chars.txt').readAsStringSync(),
    threads: a.length > 4 ? int.parse(a[4]) : 1,
  );
  Directory(a[1]).createSync(recursive: true);
  for (final (i, t) in (jsonDecode(File('${a[0]}/truth.json').readAsStringSync()) as List).indexed) {
    if (i % shards != shard) continue;
    final name = t['file'] as String;
    final im = img.decodeJpg(File('${a[0]}/$name').readAsBytesSync())!;
    final px = Pixels(im.getBytes(order: img.ChannelOrder.rgb), im.width, im.height);
    final w = Stopwatch()..start();
    final page = ocr.read(px);
    File('${a[1]}/${name.replaceAll('.jpg', '.json')}').writeAsStringSync(jsonEncode({'ms': w.elapsedMilliseconds, ...page.toJson()}));
  }
  ocr.close();
}
