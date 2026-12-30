import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Just enough of ONNX Runtime's C API to run a model with one float input and
/// one float output. The runtime is the copy the speech engine already ships,
/// so reading text adds no native code. Everything stays in memory: models are
/// loaded from bytes and no path is ever handed over.
///
/// `OrtApi` is a table of function pointers that only ever grows at the end, so
/// a position is stable for good. Positions are from onnxruntime_c_api.h 1.28.
class OrtModel {
  OrtModel._(this._api, this._env, this._session, this._model, this._input, this._output);

  final _Api _api;
  final Pointer<Void> _env, _session;
  final Pointer<Uint8> _model;
  final Pointer<Pointer<Utf8>> _input, _output;
  bool _closed = false;

  static OrtModel load(Uint8List bytes, {required String input, required String output, int threads = 4}) {
    final api = _Api.open();
    final model = malloc<Uint8>(bytes.length)..asTypedList(bytes.length).setAll(0, bytes);
    return using((a) {
      final out = a<Pointer<Void>>();
      api.check(api.createEnv(3, 'doccompanion'.toNativeUtf8(allocator: a), out)); // 3: errors only
      final env = out.value;
      api.check(api.createOptions(out));
      final options = out.value;
      try {
        api.check(api.setIntraThreads(options, threads));
        api.check(api.setInterThreads(options, 1));
        // Every page and line has its own shape; planning memory per shape only hoards it.
        api.check(api.disableMemPattern(options));
        api.check(api.disableArena(options));
        api.check(api.createSession(env, model, bytes.length, options, out));
      } catch (_) {
        malloc.free(model);
        rethrow;
      } finally {
        api.releaseOptions(options);
      }
      Pointer<Pointer<Utf8>> name(String s) => malloc<Pointer<Utf8>>()..value = s.toNativeUtf8();
      return OrtModel._(api, env, out.value, model, name(input), name(output));
    });
  }

  /// Runs once. [use] sees the output while it is still native memory, so a
  /// large result is read in place rather than copied.
  T run<T>(Float32List data, List<int> shape, T Function(Float32List out, List<int> shape) use) => using((a) {
        final n = data.length;
        final buf = a<Float>(n)..asTypedList(n).setAll(0, data);
        final dims = a<Int64>(shape.length)..asTypedList(shape.length).setAll(0, shape);
        final out = a<Pointer<Void>>()..value = nullptr;
        _api.check(_api.cpuMemory(0, 0, out));
        final mem = out.value;
        out.value = nullptr;
        final inp = a<Pointer<Void>>();
        try {
          _api.check(_api.createTensor(mem, buf.cast(), n * 4, dims, shape.length, 1, inp)); // 1: float
        } finally {
          _api.releaseMemory(mem);
        }
        try {
          _api.check(_api.run(_session, nullptr, _input, inp, 1, _output, 1, out));
          final value = out.value;
          final info = a<Pointer<Void>>(), count = a<Size>(), ptr = a<Pointer<Void>>();
          try {
            _api.check(_api.shapeInfo(value, info));
            _api.check(_api.dimCount(info.value, count));
            final d = a<Int64>(count.value);
            _api.check(_api.getDims(info.value, d, count.value));
            _api.releaseShapeInfo(info.value);
            final s = d.asTypedList(count.value).toList();
            _api.check(_api.tensorData(value, ptr));
            return use(ptr.value.cast<Float>().asTypedList(s.fold(1, (x, y) => x * y)), s);
          } finally {
            _api.releaseValue(value);
          }
        } finally {
          _api.releaseValue(inp.value);
        }
      });

  void close() {
    if (_closed) return;
    _closed = true;
    _api.releaseSession(_session);
    _api.releaseEnv(_env);
    malloc.free(_model);
    for (final p in [_input, _output]) {
      malloc.free(p.value);
      malloc.free(p);
    }
  }
}

typedef _P = Pointer<Void>;
typedef _PP = Pointer<Pointer<Void>>;
typedef _ReleaseN = Void Function(_P);
typedef _ReleaseD = void Function(_P);
typedef _OptN = _P Function(_P);

class _Api {
  _Api._(this._t);
  final Pointer<_P> _t;

  static final DynamicLibrary _lib = Platform.isIOS || Platform.isMacOS
      ? DynamicLibrary.process()
      : DynamicLibrary.open(Platform.environment['DC_ORT'] ?? (Platform.isWindows ? 'onnxruntime.dll' : 'libonnxruntime.so'));

  static const _version = 28;

  static _Api open() {
    final base = _lib.lookupFunction<Pointer<_P> Function(), Pointer<_P> Function()>('OrtGetApiBase')();
    final getApi = base[0].cast<NativeFunction<Pointer<_P> Function(Uint32)>>().asFunction<Pointer<_P> Function(int)>();
    final t = getApi(_version);
    if (t == nullptr) throw StateError('This ONNX Runtime is older than expected');
    return _Api._(t);
  }

  Pointer<NativeFunction<T>> _f<T extends Function>(int i) => _t[i].cast<NativeFunction<T>>();

  late final _message = _f<Pointer<Utf8> Function(_P)>(2).asFunction<Pointer<Utf8> Function(_P)>();
  late final _releaseStatus = _f<_ReleaseN>(93).asFunction<_ReleaseD>();

  void check(_P status) {
    if (status == nullptr) return;
    final m = _message(status).toDartString();
    _releaseStatus(status);
    throw StateError(m);
  }

  late final createEnv = _f<_P Function(Int32, Pointer<Utf8>, _PP)>(3).asFunction<_P Function(int, Pointer<Utf8>, _PP)>();
  late final createSession = _f<_P Function(_P, Pointer<Uint8>, Size, _P, _PP)>(8).asFunction<_P Function(_P, Pointer<Uint8>, int, _P, _PP)>();
  late final run = _f<_P Function(_P, _P, Pointer<Pointer<Utf8>>, _PP, Size, Pointer<Pointer<Utf8>>, Size, _PP)>(9)
      .asFunction<_P Function(_P, _P, Pointer<Pointer<Utf8>>, _PP, int, Pointer<Pointer<Utf8>>, int, _PP)>();
  late final createOptions = _f<_P Function(_PP)>(10).asFunction<_P Function(_PP)>();
  late final disableMemPattern = _f<_OptN>(17).asFunction<_OptN>();
  late final disableArena = _f<_OptN>(19).asFunction<_OptN>();
  late final setIntraThreads = _f<_P Function(_P, Int32)>(24).asFunction<_P Function(_P, int)>();
  late final setInterThreads = _f<_P Function(_P, Int32)>(25).asFunction<_P Function(_P, int)>();
  late final createTensor = _f<_P Function(_P, _P, Size, Pointer<Int64>, Size, Int32, _PP)>(49).asFunction<_P Function(_P, _P, int, Pointer<Int64>, int, int, _PP)>();
  late final tensorData = _f<_P Function(_P, _PP)>(51).asFunction<_P Function(_P, _PP)>();
  late final dimCount = _f<_P Function(_P, Pointer<Size>)>(61).asFunction<_P Function(_P, Pointer<Size>)>();
  late final getDims = _f<_P Function(_P, Pointer<Int64>, Size)>(62).asFunction<_P Function(_P, Pointer<Int64>, int)>();
  late final shapeInfo = _f<_P Function(_P, _PP)>(65).asFunction<_P Function(_P, _PP)>();
  late final cpuMemory = _f<_P Function(Int32, Int32, _PP)>(69).asFunction<_P Function(int, int, _PP)>();
  late final releaseEnv = _f<_ReleaseN>(92).asFunction<_ReleaseD>();
  late final releaseMemory = _f<_ReleaseN>(94).asFunction<_ReleaseD>();
  late final releaseSession = _f<_ReleaseN>(95).asFunction<_ReleaseD>();
  late final releaseValue = _f<_ReleaseN>(96).asFunction<_ReleaseD>();
  late final releaseShapeInfo = _f<_ReleaseN>(99).asFunction<_ReleaseD>();
  late final releaseOptions = _f<_ReleaseN>(100).asFunction<_ReleaseD>();
}
