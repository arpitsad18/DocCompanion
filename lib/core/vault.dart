import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:webcrypto/webcrypto.dart';

import 'crypto.dart';

/// Encrypted blobs: photos, thumbnails, audio.
///
/// File layout: `DCV1 | salt(16) | frame*`, frame = `last(1) | len(4) | AES-GCM`.
/// Each file has its own key, HKDF(vaultKey, salt). The nonce is the frame
/// counter and the blob id, counter and last-flag are authenticated, so frames
/// can't be reordered, dropped or moved between files unnoticed.
class Vault {
  Vault(this.dir, this._key);

  final Directory dir;
  final Uint8List _key;

  static const magic = [0x44, 0x43, 0x56, 0x31]; // DCV1
  static const frameSize = 256 * 1024;

  static Future<Vault> open(Directory root, Uint8List dataKey) async {
    final d = Directory(p.join(root.path, 'vault'));
    await d.create(recursive: true);
    return Vault(d, await subkey(dataKey, 'dc/files'));
  }

  File fileFor(String id) => File(p.join(dir.path, '$id.dcv'));

  static Future<AesGcmSecretKey> _fileKey(Uint8List master, List<int> salt) async =>
      AesGcmSecretKey.importRawKey(await subkey(master, 'dc/blob', salt: salt));

  static Uint8List _nonce(int counter) => Uint8List(12)..buffer.asByteData().setUint32(8, counter);

  static List<int> _aad(String id, int counter, bool last) => utf8.encode('$id:$counter:${last ? 1 : 0}');

  Future<VaultWriter> openWrite(String id) async => seal(await fileFor(id).open(mode: FileMode.write), _key, id);

  /// Starts an encrypted stream at the file's current position.
  static Future<VaultWriter> seal(RandomAccessFile f, Uint8List master, String id) async {
    final salt = randomBytes(16);
    await f.writeFrom([...magic, ...salt]);
    return VaultWriter._(id, f, await _fileKey(master, salt));
  }

  Future<void> write(String id, Uint8List bytes) async {
    final w = await openWrite(id);
    for (var i = 0; i < bytes.length; i += frameSize) {
      final end = i + frameSize < bytes.length ? i + frameSize : bytes.length;
      await w.add(Uint8List.sublistView(bytes, i, end));
    }
    await w.close();
  }

  /// Decrypted chunks. A file with no closing frame was cut short: that is an
  /// error unless [allowTruncated], used to rescue a recording after a crash.
  Stream<Uint8List> read(String id, {bool allowTruncated = false}) async* {
    yield* unseal(await fileFor(id).open(), _key, id, allowTruncated: allowTruncated);
  }

  /// Reads a stream written by [seal] from the file's current position, then closes the file.
  static Stream<Uint8List> unseal(RandomAccessFile f, Uint8List master, String id, {bool allowTruncated = false}) async* {
    try {
      final head = await f.read(20);
      if (head.length < 20 || !_startsWith(head, magic)) throw const FormatException('Not a vault file');
      final key = await _fileKey(master, head.sublist(4));
      for (var n = 0;; n++) {
        final h = await f.read(5);
        if (h.length < 5) {
          if (allowTruncated) return;
          throw const FormatException('Vault file is incomplete');
        }
        final last = h[0] == 1;
        final len = ByteData.sublistView(h, 1).getUint32(0);
        final c = await f.read(len);
        if (c.length < len) {
          if (allowTruncated) return;
          throw const FormatException('Vault file is incomplete');
        }
        final plain = await key.decryptBytes(c, _nonce(n), additionalData: _aad(id, n, last));
        if (plain.isNotEmpty) yield plain;
        if (last) return;
      }
    } finally {
      await f.close();
    }
  }

  Future<Uint8List> readAll(String id, {bool allowTruncated = false}) async {
    final b = BytesBuilder(copy: false);
    await for (final c in read(id, allowTruncated: allowTruncated)) {
      b.add(c);
    }
    return b.takeBytes();
  }

  Future<bool> exists(String id) => fileFor(id).exists();

  Future<void> delete(String id) async {
    final f = fileFor(id);
    if (await f.exists()) await f.delete();
  }

  Future<int> get totalBytes async {
    var n = 0;
    await for (final e in dir.list()) {
      if (e is File) n += await e.length();
    }
    return n;
  }

  static bool _startsWith(List<int> a, List<int> b) {
    for (var i = 0; i < b.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class VaultWriter {
  VaultWriter._(this.id, this._f, this._key);

  final String id;
  final RandomAccessFile _f;
  final AesGcmSecretKey _key;
  int _n = 0;
  Future<void> _tail = Future.value();

  /// Frames are written strictly in call order, even if callers don't await.
  Future<void> add(Uint8List chunk) => _tail = _tail.then((_) => _frame(chunk, false));

  Future<void> close() async {
    _tail = _tail.then((_) => _frame(Uint8List(0), true));
    await _tail;
    await _f.flush();
    await _f.close();
  }

  Future<void> _frame(Uint8List chunk, bool last) async {
    final n = _n++;
    final c = await _key.encryptBytes(chunk, Vault._nonce(n), additionalData: Vault._aad(id, n, last));
    final h = Uint8List(5)..[0] = last ? 1 : 0;
    ByteData.sublistView(h, 1).setUint32(0, c.length);
    await _f.writeFrom(h);
    await _f.writeFrom(c);
  }
}
