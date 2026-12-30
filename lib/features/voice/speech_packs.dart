import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'transcriber.dart';

class PackFile {
  const PackFile(this.name, this.url, this.bytes, this.sha256);
  final String name, url, sha256;
  final int bytes;
}

class SpeechPack {
  const SpeechPack(this.id, this.name, this.about, this.engine, this.files, {this.multilingual = false});
  final String id, name, about;
  final Engine engine;
  final List<PackFile> files;
  final bool multilingual;
  int get bytes => files.fold(0, (n, f) => n + f.bytes);
}

const _hf = 'https://huggingface.co/csukuangfj';

/// Downloaded once, then used offline. Hashes are pinned, so a file that isn't
/// byte-for-byte the one this app was tested with is refused.
const speechPacks = [
  SpeechPack('medasr', 'Medical dictation', 'English. Trained on clinical dictation; formats headings and punctuation you speak.', Engine.medasr, [
    PackFile('model.int8.onnx', '$_hf/sherpa-onnx-medasr-ctc-en-int8-2025-12-25/resolve/main/model.int8.onnx', 154106419,
        '2c20f03265ee6144c566fd18b0f7bbb4f0d005d11ce9440dd641920210f4c33a'),
    PackFile('tokens.txt', '$_hf/sherpa-onnx-medasr-ctc-en-int8-2025-12-25/resolve/main/tokens.txt', 4712,
        'b43987c0f8f660068a166d155f02b1e439d1f03dda36d50759b4e282e98814f2'),
  ]),
  SpeechPack('base.en', 'Conversation', 'English. Best for consultations with more than one voice.', Engine.whisper, [
    PackFile('base.en-encoder.int8.onnx', '$_hf/sherpa-onnx-whisper-base.en/resolve/main/base.en-encoder.int8.onnx', 29120534,
        'ef6b936f4c9b1d90a3b68634b60c4ed8576b26172b33c2535ec0e933c9edb823'),
    PackFile('base.en-decoder.int8.onnx', '$_hf/sherpa-onnx-whisper-base.en/resolve/main/base.en-decoder.int8.onnx', 130669978,
        'f7162ad6db2dbef16cfaeaa7f945b9d7dd9c1b8d472f6aca82f2273d185e4d41'),
    PackFile('base.en-tokens.txt', '$_hf/sherpa-onnx-whisper-base.en/resolve/main/base.en-tokens.txt', 835554,
        '306cd27f03c1a714eca7108e03d66b7dc042abe8c258b44c199a7ed9838dd930'),
  ]),
  SpeechPack('small', 'Many languages', 'Hindi, Urdu, Bengali, Tamil, Arabic, Spanish and 90 more. Can write the transcript in English. Slower.', Engine.whisper, [
    PackFile('small-encoder.int8.onnx', '$_hf/sherpa-onnx-whisper-small/resolve/main/small-encoder.int8.onnx', 112442483,
        '4cbe7b22fa9026b843b60a68640c747de05bafb1a11b57edc0e66c232d9f33a9'),
    PackFile('small-decoder.int8.onnx', '$_hf/sherpa-onnx-whisper-small/resolve/main/small-decoder.int8.onnx', 262226114,
        'acad50b5c782696e91b55914cc5ab4f756f1532f76e22aa6fc615f39fb69a8ee'),
    PackFile('small-tokens.txt', '$_hf/sherpa-onnx-whisper-small/resolve/main/small-tokens.txt', 816730,
        'b34b360dbb493e781e479794586d661700670d65564001f23024971d1f2fa126'),
  ], multilingual: true),
];

/// Tells voices apart. Fetched alongside the first conversation pack.
const speakerPack = SpeechPack('speakers', 'Speaker separation', 'Labels who said what.', Engine.whisper, [
  PackFile('wespeaker_en_voxceleb_resnet34_LM.onnx', '$_hf/speaker-embedding-models/resolve/main/wespeaker_en_voxceleb_resnet34_LM.onnx',
      26530589, 'ce2c5db3fb2c438f1d58de35577c951bc27ea0d41ef74968de4a480a1a59e39b'),
]);

SpeechPack packById(String id) => speechPacks.firstWhere((x) => x.id == id, orElse: () => speechPacks[1]);

const languages = {
  '': 'Detect', 'en': 'English', 'hi': 'Hindi', 'ur': 'Urdu', 'bn': 'Bengali', 'ta': 'Tamil', 'te': 'Telugu', 'mr': 'Marathi', //
  'gu': 'Gujarati', 'pa': 'Punjabi', 'ml': 'Malayalam', 'kn': 'Kannada', 'ar': 'Arabic', 'es': 'Spanish', 'fr': 'French',
  'pt': 'Portuguese', 'de': 'German', 'zh': 'Chinese', 'sw': 'Swahili', 'tr': 'Turkish', 'ru': 'Russian',
};

class SpeechStore extends ChangeNotifier {
  SpeechStore(Directory root, {http.Client Function()? client})
      : dir = Directory(p.join(root.path, 'speech')),
        _client = client ?? http.Client.new;

  final Directory dir;
  final http.Client Function() _client;
  final progress = <String, double>{};
  final _cancelled = <String>{};

  String pathOf(SpeechPack k) => p.join(dir.path, k.id);

  /// Files are only given their final name after the hash check, so presence
  /// with the right length is enough here.
  bool ready(SpeechPack k) => k.files.every((f) {
        final x = File(p.join(pathOf(k), f.name));
        return x.existsSync() && x.lengthSync() == f.bytes;
      });

  bool downloading(SpeechPack k) => progress.containsKey(k.id);
  void cancel(SpeechPack k) => _cancelled.add(k.id);

  Future<void> download(SpeechPack k) async {
    if (downloading(k)) return;
    _cancelled.remove(k.id);
    progress[k.id] = 0;
    notifyListeners();
    final client = _client();
    var done = 0;
    try {
      await Directory(pathOf(k)).create(recursive: true);
      for (final f in k.files) {
        final target = File(p.join(pathOf(k), f.name));
        if (await target.exists() && await target.length() == f.bytes) {
          done += f.bytes;
          continue;
        }
        await _fetch(client, k, f, target, (n) {
          final v = (done + n) / k.bytes;
          if (v - (progress[k.id] ?? 0) > .005 || v >= 1) {
            progress[k.id] = v;
            notifyListeners();
          }
        });
        done += f.bytes;
      }
    } finally {
      client.close();
      progress.remove(k.id);
      notifyListeners();
    }
  }

  Future<void> _fetch(http.Client client, SpeechPack k, PackFile f, File target, void Function(int) onBytes) async {
    final part = File('${target.path}.part');
    var have = await part.exists() ? await part.length() : 0;
    if (have >= f.bytes) {
      await part.delete();
      have = 0;
    }
    final req = http.Request('GET', Uri.parse(f.url));
    if (have > 0) req.headers['Range'] = 'bytes=$have-';
    final res = await client.send(req).timeout(const Duration(seconds: 30));
    if (res.statusCode == 200) {
      have = 0; // server ignored the range
    } else if (res.statusCode != 206) {
      throw HttpException('The download server answered ${res.statusCode}');
    }
    final sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
    try {
      await for (final c in res.stream.timeout(const Duration(seconds: 45))) {
        if (_cancelled.contains(k.id)) throw const DownloadCancelled();
        sink.add(c);
        have += c.length;
        onBytes(have);
      }
    } finally {
      await sink.close();
    }
    final digest = await sha256.bind(part.openRead()).first;
    if (digest.toString() != f.sha256) {
      await part.delete();
      throw const FormatException('The downloaded file didn’t match its checksum, so it was thrown away');
    }
    await part.rename(target.path);
  }

  Future<void> remove(SpeechPack k) async {
    final d = Directory(pathOf(k));
    if (await d.exists()) await d.delete(recursive: true);
    notifyListeners();
  }

  /// sherpa-onnx opens models by path, so the two bundled ones are unpacked.
  Future<String> _asset(String name) async {
    final f = File(p.join(dir.path, 'bundled', name));
    final data = await rootBundle.load('assets/models/$name');
    if (!await f.exists() || await f.length() != data.lengthInBytes) {
      await f.parent.create(recursive: true);
      await f.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
    }
    return f.path;
  }

  Future<TranscribeJob> job(SpeechPack k, {int speakers = 0, String language = '', bool translate = false}) async {
    final split = speakers != 0 && ready(speakerPack);
    return TranscribeJob(
      engine: k.engine,
      modelDir: pathOf(k),
      files: [for (final f in k.files) f.name],
      vad: await _asset('silero_vad.onnx'),
      segmentation: split ? await _asset('pyannote_segmentation.onnx') : null,
      embedding: split ? p.join(pathOf(speakerPack), speakerPack.files.first.name) : null,
      speakers: split ? speakers : 0,
      language: k.multilingual ? language : '',
      translate: k.multilingual && translate,
      threads: (Platform.numberOfProcessors ~/ 2).clamp(1, 4),
    );
  }
}

class DownloadCancelled implements Exception {
  const DownloadCancelled();
}
