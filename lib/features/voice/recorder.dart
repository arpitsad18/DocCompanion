import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart' show AudioPlayer;
import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

import '../../core/crypto.dart';
import '../../core/platform.dart';
import '../../core/session.dart';
import '../../core/vault.dart';
import '../../data/models.dart';
import 'transcriber.dart' show sampleRate;

/// Where audio comes from. Swapped for a fake in tests.
abstract class MicSource {
  Future<bool> allowed();
  Future<Stream<Uint8List>> start();
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
}

class DeviceMic implements MicSource {
  AudioRecorder? _r;

  @override
  Future<bool> allowed() => (_r ??= AudioRecorder()).hasPermission();

  @override
  Future<Stream<Uint8List>> start() => (_r ??= AudioRecorder()).startStream(const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: sampleRate,
        numChannels: 1,
        autoGain: true,
        noiseSuppress: true,
        audioInterruption: AudioInterruptionMode.pauseResume,
        androidConfig: AndroidRecordConfig(audioSource: AndroidAudioSource.voiceRecognition),
      ));

  @override
  Future<void> pause() async => _r?.pause();
  @override
  Future<void> resume() async => _r?.resume();
  @override
  Future<void> stop() async {
    await _r?.stop();
    await _r?.dispose();
    _r = null;
  }
}

/// One recording at a time, app-wide, so it survives moving between screens and
/// locking. Each second of audio is encrypted before it is written; plain audio
/// never reaches storage.
class VoiceRecorder extends ChangeNotifier {
  VoiceRecorder._();
  static final instance = VoiceRecorder._();

  @visibleForTesting
  MicSource Function() micFactory = DeviceMic.new;

  MicSource? _mic;
  Session? _session;
  VaultWriter? _writer;
  StreamSubscription<Uint8List>? _sub;
  final _pending = BytesBuilder(copy: true);
  Completer<void>? _ended;
  int _bytes = 0;

  String? id;
  bool paused = false;
  Object? error;

  /// Loudness of recent slices, 0–1, newest last.
  final List<double> levels = [];

  bool get active => id != null;
  Duration get elapsed => Duration(milliseconds: _bytes * 1000 ~/ (sampleRate * 2));

  /// False if the microphone was refused.
  Future<bool> start(Session s, {required RecordingKind kind, String? patientId, bool consent = false}) async {
    if (active) return true;
    final mic = micFactory();
    if (!await mic.allowed()) {
      await mic.stop();
      return false;
    }
    final rid = newId();
    _session = s;
    _mic = mic;
    _bytes = 0;
    levels.clear();
    error = null;
    paused = false;
    _pending.clear();
    _writer = await s.vault.openWrite(rid);
    s.db.put('recordings', {
      'id': rid,
      'kind': kind.name,
      'patient_id': patientId,
      'consent': consent,
      'started': DateTime.now(),
      'state': 'recording',
    });
    id = rid;
    await Native.recordingService(true);
    try {
      final stream = await mic.start();
      _ended = Completer();
      _sub = stream.listen(_onAudio, onError: (Object e) {
        error = e;
        notifyListeners();
      }, onDone: () {
        if (!(_ended?.isCompleted ?? true)) _ended!.complete();
      });
    } catch (_) {
      await discard();
      rethrow;
    }
    notifyListeners();
    return true;
  }

  void _onAudio(Uint8List chunk) {
    _bytes += chunk.length;
    _pending.add(chunk);
    levels.add(_loudness(chunk));
    if (levels.length > 160) levels.removeRange(0, levels.length - 160);
    if (_pending.length >= sampleRate * 2) _writer?.add(_pending.takeBytes());
    notifyListeners();
  }

  static double _loudness(Uint8List c) {
    final n = c.length ~/ 2;
    if (n == 0) return 0;
    final d = ByteData.sublistView(c);
    var sum = 0.0, k = 0;
    for (var i = 0; i < n; i += 4) {
      final v = d.getInt16(i * 2, Endian.little) / 32768;
      sum += v * v;
      k++;
    }
    final db = 10 * log(max(sum / k, 1e-9)) / ln10;
    return ((db + 55) / 45).clamp(0.0, 1.0);
  }

  Future<void> pause() async {
    await _mic?.pause();
    paused = true;
    notifyListeners();
  }

  Future<void> resume() async {
    await _mic?.resume();
    paused = false;
    notifyListeners();
  }

  /// Finishes the file and returns the recording's id.
  Future<String?> stop() async {
    final rid = id;
    if (rid == null) return null;
    await _teardown();
    _session!.db.put('recordings', {'id': rid, 'duration_ms': elapsed.inMilliseconds, 'state': 'saved'});
    id = null;
    notifyListeners();
    return rid;
  }

  Future<void> discard() async {
    final rid = id;
    if (rid == null) return;
    await _teardown();
    await _session!.vault.delete(rid);
    _session!.db.delete('recordings', rid);
    id = null;
    notifyListeners();
  }

  Future<void> _teardown() async {
    await _mic?.stop();
    // Let the tail of the stream arrive before closing the file.
    await _ended?.future.timeout(const Duration(milliseconds: 800), onTimeout: () {});
    await _sub?.cancel();
    if (_pending.isNotEmpty) await _writer?.add(_pending.takeBytes());
    await _writer?.close();
    _writer = null;
    _mic = null;
    _ended = null;
    await Native.recordingService(false);
  }

  /// A crash or flat battery leaves a recording without its closing frame.
  /// Everything up to the last whole second is still there: keep it.
  static Future<void> rescue(Session s) async {
    for (final r in s.db.all("SELECT * FROM recordings WHERE state = 'recording'")) {
      final rid = r['id'] as String;
      if (rid == instance.id) continue;
      try {
        final pcm = await s.vault.readAll(rid, allowTruncated: true);
        if (pcm.length < sampleRate) throw const FormatException('empty');
        await s.vault.write(rid, pcm);
        s.db.put('recordings', {'id': rid, 'duration_ms': pcm.length * 1000 ~/ (sampleRate * 2), 'state': 'saved'});
      } catch (_) {
        await s.vault.delete(rid);
        s.db.delete('recordings', rid);
      }
    }
  }
}

/// 44-byte header so players accept the raw samples.
Uint8List wavFrom(Uint8List pcm) {
  final h = ByteData(44);
  void tag(int o, String s) {
    for (var i = 0; i < 4; i++) {
      h.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  h.setUint32(4, 36 + pcm.length, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  h.setUint32(16, 16, Endian.little);
  h.setUint16(20, 1, Endian.little);
  h.setUint16(22, 1, Endian.little);
  h.setUint32(24, sampleRate, Endian.little);
  h.setUint32(28, sampleRate * 2, Endian.little);
  h.setUint16(32, 2, Endian.little);
  h.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  h.setUint32(40, pcm.length, Endian.little);
  return (BytesBuilder(copy: false)
        ..add(h.buffer.asUint8List())
        ..add(pcm))
      .takeBytes();
}

typedef Player = AudioPlayer;
