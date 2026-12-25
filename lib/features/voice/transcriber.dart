import 'dart:async';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as so;

import '../../data/models.dart';

const sampleRate = 16000;

enum Engine { medasr, whisper }

/// Everything the worker isolate needs. Paths only: no patient data on disk.
class TranscribeJob {
  const TranscribeJob({
    required this.engine,
    required this.modelDir,
    required this.files,
    required this.vad,
    this.segmentation,
    this.embedding,
    this.speakers = 0,
    this.language = '',
    this.translate = false,
    this.threads = 4,
  });

  final Engine engine;
  final String modelDir;

  /// medasr: [model, tokens]. whisper: [encoder, decoder, tokens].
  final List<String> files;
  final String vad;
  final String? segmentation, embedding;

  /// 0: don't separate speakers. -1: work out how many. n: exactly n.
  final int speakers;
  final String language;
  final bool translate;
  final int threads;
}

/// Diarisation holds the whole take in memory twice; past this it's skipped.
const maxDiarise = Duration(minutes: 30);

Float32List pcmToFloat(Uint8List pcm) {
  final n = pcm.length ~/ 2;
  final d = ByteData.sublistView(pcm);
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    out[i] = d.getInt16(i * 2, Endian.little) / 32768;
  }
  return out;
}

/// Runs entirely on this device, in a background isolate.
Future<List<Utterance>> transcribe(Uint8List pcm, TranscribeJob job, {void Function(double progress)? onProgress}) async {
  final port = ReceivePort();
  final done = Completer<List<Utterance>>();
  final iso = await Isolate.spawn(
    _worker,
    (port.sendPort, TransferableTypedData.fromList([pcm]), job),
    onError: port.sendPort,
    errorsAreFatal: true,
  );
  final sub = port.listen((m) {
    switch (m) {
      case double p:
        onProgress?.call(p);
      case List<Utterance> r:
        if (!done.isCompleted) done.complete(r);
      case List e:
        if (!done.isCompleted) done.completeError(StateError('${e.first}'));
    }
  });
  try {
    return await done.future;
  } finally {
    await sub.cancel();
    port.close();
    iso.kill();
  }
}

typedef _Span = ({int start, int end, int speaker});

void _worker((SendPort, TransferableTypedData, TranscribeJob) a) {
  final (out, data, job) = a;
  so.initBindings();
  final samples = pcmToFloat(data.materialize().asUint8List());
  final long = samples.length > maxDiarise.inSeconds * sampleRate;
  final split = job.speakers != 0 && job.segmentation != null && job.embedding != null && !long;

  var spans = split ? _diarise(samples, job, (p) => out.send(p * .4)) : _voiced(samples, job.vad);
  // A diariser that hears nothing (very short take) shouldn't lose the words.
  if (split && spans.isEmpty) spans = _voiced(samples, job.vad);

  final f = job.files.map((n) => '${job.modelDir}/$n').toList();
  final rec = so.OfflineRecognizer(so.OfflineRecognizerConfig(
    model: switch (job.engine) {
      Engine.medasr => so.OfflineModelConfig(
          medasr: so.OfflineMedAsrCtcModelConfig(model: f[0]), tokens: f[1], numThreads: job.threads, debug: false),
      Engine.whisper => so.OfflineModelConfig(
          whisper: so.OfflineWhisperModelConfig(
            encoder: f[0],
            decoder: f[1],
            language: job.language,
            task: job.translate ? 'translate' : 'transcribe',
          ),
          tokens: f[2],
          modelType: 'whisper',
          numThreads: job.threads,
          debug: false,
        ),
    },
  ));

  final result = <Utterance>[];
  final total = spans.fold<int>(0, (n, s) => n + s.end - s.start);
  var seen = 0;
  for (final s in spans) {
    final st = rec.createStream();
    st.acceptWaveform(samples: Float32List.sublistView(samples, s.start, s.end), sampleRate: sampleRate);
    rec.decode(st);
    final raw = rec.getResult(st).text;
    st.free();
    final text = job.engine == Engine.medasr ? tidyDictation(raw) : tidyWhisper(raw);
    if (text.isNotEmpty) result.add(Utterance(s.start / sampleRate, s.end / sampleRate, s.speaker, text));
    seen += s.end - s.start;
    out.send((split ? .4 : 0.0) + (split ? .6 : 1.0) * seen / max(1, total));
  }
  rec.free();
  out.send(joinUtterances(result));
}

const _maxSpan = 26 * sampleRate; // Whisper's window is 30 s

List<_Span> _voiced(Float32List x, String model) {
  final vad = so.VoiceActivityDetector(
    config: so.VadModelConfig(
      sileroVad: so.SileroVadModelConfig(model: model, threshold: .45, minSilenceDuration: .5, minSpeechDuration: .2, maxSpeechDuration: 22),
      sampleRate: sampleRate,
      debug: false,
    ),
    bufferSizeInSeconds: 60,
  );
  final spans = <_Span>[];
  void drain() {
    while (!vad.isEmpty()) {
      final s = vad.front();
      // Pad: the detector clips quiet first and last consonants.
      final a = max(0, s.start - 1600), b = min(x.length, s.start + s.samples.length + 1600);
      spans.add((start: spans.isEmpty ? a : max(a, spans.last.end), end: b, speaker: 0));
      vad.pop();
    }
  }

  const w = 512;
  for (var i = 0; i + w <= x.length; i += w) {
    vad.acceptWaveform(Float32List.sublistView(x, i, i + w));
    drain();
  }
  vad.flush();
  drain();
  vad.free();
  return spans;
}

List<_Span> _diarise(Float32List x, TranscribeJob job, void Function(double) progress) {
  final d = so.OfflineSpeakerDiarization(so.OfflineSpeakerDiarizationConfig(
    segmentation: so.OfflineSpeakerSegmentationModelConfig(
        pyannote: so.OfflineSpeakerSegmentationPyannoteModelConfig(model: job.segmentation!), numThreads: job.threads, debug: false),
    embedding: so.SpeakerEmbeddingExtractorConfig(model: job.embedding!, numThreads: job.threads, debug: false),
    clustering: so.FastClusteringConfig(numClusters: job.speakers, threshold: .6),
    minDurationOn: .3,
    minDurationOff: .5,
  ));
  final segs = d.processWithCallback(
    samples: x,
    callback: (done, total) {
      progress(done / max(1, total));
      return 0;
    },
  );
  d.free();
  segs.sort((a, b) => a.start.compareTo(b.start));

  // Number speakers by who talks first, then join a speaker's neighbouring turns.
  final order = <int, int>{};
  final spans = <_Span>[];
  for (final s in segs) {
    final who = order.putIfAbsent(s.speaker, () => order.length);
    final a = max(0, ((s.start - .08) * sampleRate).round()), b = min(x.length, ((s.end + .08) * sampleRate).round());
    if (spans.isNotEmpty && spans.last.speaker == who && a - spans.last.end < sampleRate && b - spans.last.start < _maxSpan) {
      spans.last = (start: spans.last.start, end: max(b, spans.last.end), speaker: who);
      continue;
    }
    for (var p = a; p < b; p += _maxSpan) {
      spans.add((start: p, end: min(b, p + _maxSpan), speaker: who));
    }
  }
  return spans;
}

const _headings = [
  'impression', 'findings', 'indication', 'technique', 'exam type', 'comparison', 'history', 'assessment', 'plan', //
  'clinical history', 'conclusion', 'recommendations', 'medications', 'allergies', 'examination', 'procedure',
];

/// MedASR writes spoken punctuation as tokens, e.g. `{period}`, and headings
/// as `[FINDINGS]`. Turn that into ordinary text.
String tidyDictation(String s) {
  const marks = {
    'period': '.', 'full stop': '.', 'comma': ',', 'colon': ':', 'semicolon': ';', 'question mark': '?', //
    'exclamation point': '!', 'hyphen': '-', 'dash': ' - ', 'slash': '/', 'open paren': '(', 'close paren': ')',
    'open parenthesis': '(', 'close parenthesis': ')', 'quote': '"',
  };
  s = s.replaceAll('</s>', '').replaceAll('<s>', '').replaceAll('▁', ' ');
  s = s.replaceAllMapped(RegExp(r'\{([^}]*)\}'), (m) {
    final k = m[1]!.trim().toLowerCase();
    return k.contains('paragraph') || k.contains('new line') || k.contains('line') ? '\n' : marks[k] ?? '';
  });
  // A pause mid-heading can cost its first letters: "MPRESSION]".
  s = s.replaceAllMapped(RegExp(r'\s*(\[?)([A-Za-z /&-]+)\]\s*:?'), (m) {
    var h = m[2]!.trim().toLowerCase();
    if (m[1]!.isEmpty) {
      final words = h.split(' '), cut = words.last;
      final full = _headings.where((x) => x.endsWith(cut) || x.split(' ').last == cut);
      if (cut.length < 4 || full.isEmpty) return ' ${m[2]!.trim()}';
      final before = words.sublist(0, words.length - 1).join(' ');
      return '${before.isEmpty ? '' : ' $before'}\n${full.first[0].toUpperCase()}${full.first.substring(1)}: ';
    }
    return h.isEmpty ? '' : '\n${h[0].toUpperCase()}${h.substring(1)}: ';
  }).replaceAll('[', ' ');
  s = s
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAllMapped(RegExp(r' ([.,;:?!)])'), (m) => m[1]!)
      .replaceAll('( ', '(')
      .replaceAll(RegExp(r' *\n *'), '\n')
      .replaceAll(RegExp(r':\s*:'), ':');
  s = s.replaceAllMapped(RegExp(r'(^|[.?!]\s+|\n)([a-z])'), (m) => '${m[1]}${m[2]!.toUpperCase()}');
  return s.trim();
}

/// Whisper invents captions over silence; drop anything that's only that.
String tidyWhisper(String s) {
  final t = s.trim();
  final bare = t.toLowerCase().replaceAll(RegExp(r'[^a-z ]'), '').trim();
  const ghosts = {'', 'you', 'thank you', 'thanks for watching', 'thank you for watching', 'blankaudio', 'music', 'silence', 'inaudible'};
  if (RegExp(r'^[\[(].*[\])]$').hasMatch(t) || (ghosts.contains(bare) && bare != 'thank you')) return '';
  return t;
}

/// Consecutive chunks by one speaker read as one paragraph.
List<Utterance> joinUtterances(List<Utterance> u) {
  final out = <Utterance>[];
  for (final x in u) {
    if (out.isNotEmpty && out.last.speaker == x.speaker && x.start - out.last.end < 2 && x.end - out.last.start < 90) {
      final p = out.last;
      out.last = Utterance(p.start, x.end, p.speaker, '${p.text}${x.text.startsWith('\n') ? '' : ' '}${x.text}');
    } else {
      out.add(x);
    }
  }
  return out;
}
