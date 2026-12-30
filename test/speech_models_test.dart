// Runs the real speech models. Needs DC_MODELS pointing at a folder with the
// sherpa-onnx packs; skipped otherwise (see README, "Speech model tests").
import 'dart:io';
import 'dart:typed_data';

import 'package:doc_companion/features/voice/transcriber.dart';
import 'package:flutter_test/flutter_test.dart';

/// 16 kHz mono PCM16 from a WAV, resampling by linear interpolation if needed.
Uint8List loadWav(String path) {
  final b = File(path).readAsBytesSync();
  final d = ByteData.sublistView(b);
  var p = 12, rate = 16000, ch = 1;
  while (p + 8 <= b.length) {
    final id = String.fromCharCodes(b.sublist(p, p + 4)), n = d.getUint32(p + 4, Endian.little);
    if (id == 'fmt ') {
      ch = d.getUint16(p + 10, Endian.little);
      rate = d.getUint32(p + 12, Endian.little);
    }
    if (id == 'data') {
      final x = ByteData.sublistView(b, p + 8, p + 8 + (n < b.length - p - 8 ? n : b.length - p - 8));
      final len = x.lengthInBytes ~/ (2 * ch);
      final m = (len * 16000 / rate).floor();
      final out = ByteData(m * 2);
      for (var i = 0; i < m; i++) {
        final s = i * rate / 16000, j = s.floor(), f = s - j;
        int at(int k) => x.getInt16((k < len ? k : len - 1) * 2 * ch, Endian.little);
        out.setInt16(i * 2, (at(j) * (1 - f) + at(j + 1) * f).round(), Endian.little);
      }
      return out.buffer.asUint8List();
    }
    p += 8 + n + (n & 1);
  }
  throw const FormatException('no data chunk');
}

List<String> words(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'(period|comma|colon|new paragraph)(?=[.\s]|$)'), ' ')
    .replaceAll(RegExp(r"[^a-z0-9' ]"), ' ')
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .toList();

double wer(List<String> ref, List<String> hyp) {
  var prev = List.generate(hyp.length + 1, (i) => i);
  for (var i = 1; i <= ref.length; i++) {
    final cur = [i, ...List.filled(hyp.length, 0)];
    for (var j = 1; j <= hyp.length; j++) {
      cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (ref[i - 1] == hyp[j - 1] ? 0 : 1)].reduce((a, b) => a < b ? a : b);
    }
    prev = cur;
  }
  return prev.last / ref.length;
}

void main() {
  final root = Platform.environment['DC_MODELS'];
  final skip = root == null ? 'set DC_MODELS to run' : null;
  final med = '$root/sherpa-onnx-medasr-ctc-en-int8-2025-12-25';
  final medJob = TranscribeJob(engine: Engine.medasr, modelDir: med, files: const ['model.int8.onnx', 'tokens.txt'], vad: 'assets/models/silero_vad.onnx');
  TranscribeJob whisper(String n, {int speakers = 0}) => TranscribeJob(
        engine: Engine.whisper,
        modelDir: '$root/sherpa-onnx-whisper-$n',
        files: ['$n-encoder.int8.onnx', '$n-decoder.int8.onnx', '$n-tokens.txt'],
        vad: 'assets/models/silero_vad.onnx',
        segmentation: 'assets/models/pyannote_segmentation.onnx',
        embedding: '$root/wespeaker_en_voxceleb_resnet34_LM.onnx',
        speakers: speakers,
      );

  test('medical dictation word error rate', () async {
    final refs = File('$med/test_wavs/transcript.txt').readAsStringSync().split(RegExp(r'# \d\.wav')).skip(1).toList();
    for (final (name, job) in [('medasr', medJob), ('whisper base.en', whisper('base.en'))]) {
      final sw = Stopwatch()..start();
      var sum = 0.0, secs = 0.0;
      for (var i = 0; i < refs.length; i++) {
        final pcm = loadWav('$med/test_wavs/$i.wav');
        secs += pcm.length / 32000;
        final text = (await transcribe(pcm, job)).map((u) => u.text).join(' ');
        final e = wer(words(refs[i]), words(text));
        sum += e;
        if (i < 2) printOnFailure(text);
        // ignore: avoid_print
        print('[$name] $i WER ${(e * 100).toStringAsFixed(1)}%  ${i == 1 ? '\nREF ${refs[i]}\nHYP $text' : ''}');
      }
      // ignore: avoid_print
      print('[$name] mean WER ${(sum / refs.length * 100).toStringAsFixed(1)}%, ${secs.toStringAsFixed(0)}s audio in ${sw.elapsedMilliseconds / 1000}s');
      if (job.engine == Engine.medasr) expect(sum / refs.length, lessThan(.15));
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));

  test('separates two speakers', () async {
    var last = 0.0;
    final r = await transcribe(loadWav('$root/1-two-speakers-en.wav'), whisper('base.en', speakers: 2), onProgress: (p) => last = p);
    // ignore: avoid_print
    print(r.map((u) => '${u.start.toStringAsFixed(1)}-${u.end.toStringAsFixed(1)} S${u.speaker + 1}: ${u.text}').join('\n'));
    expect(r.map((u) => u.speaker).toSet(), {0, 1});
    expect(last, closeTo(1, .01));
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));

  test('silence ends quickly, with no invented words', () async {
    final sw = Stopwatch()..start();
    expect(await transcribe(Uint8List(50 * 16000 * 2), medJob), isEmpty);
    expect(sw.elapsed, lessThan(const Duration(seconds: 30)));
  }, skip: skip);
}
