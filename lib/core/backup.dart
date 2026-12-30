import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../data/db.dart';
import 'crypto.dart';
import 'session.dart';
import 'vault.dart';

class BackupError implements Exception {
  BackupError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One encrypted file holding every record, picture and recording.
///
/// `DCBK | version(1) | iterations(4) | salt(16)`, then a vault stream (see
/// [Vault]) under a key stretched from the passphrase. Inside it, entries of
/// `u32 length | JSON header | (u32 length | bytes)* | u32 0`, closed by an
/// `end` entry so a cut-short file is noticed.
abstract final class Backup {
  static const _magic = [0x44, 0x43, 0x42, 0x4B], _version = 1, _id = 'backup';
  static const minPassphrase = 12;

  static Future<File> create(Session s, String passphrase, {int iterations = pbkdf2Iterations, void Function(double)? onProgress}) async {
    final now = DateTime.now().toIso8601String().substring(0, 10);
    final out = File(p.join((await Session.scratch()).path, 'DocCompanion $now.dcbackup'));
    final f = await out.open(mode: FileMode.write);
    try {
      final salt = randomBytes(16);
      final head = Uint8List(9)..setAll(0, [..._magic, _version]);
      ByteData.sublistView(head).setUint32(5, iterations);
      await f.writeFrom([...head, ...salt]);
      final w = _Writer(await Vault.seal(f, await stretch(passphrase, salt, iterations: iterations), _id));

      for (final t in Db.tables) {
        final rows = s.db.all('SELECT * FROM $t');
        for (var i = 0; i < rows.length; i += 500) {
          await w.entry({'t': 'rows', 'table': t}, Stream.value(utf8.encode(jsonEncode(rows.sublist(i, (i + 500).clamp(0, rows.length))))));
        }
      }
      final ids = _blobs(s.db);
      for (final (i, id) in ids.indexed) {
        if (await s.vault.exists(id)) await w.entry({'t': 'blob', 'id': id}, s.vault.read(id, allowTruncated: true));
        onProgress?.call((i + 1) / ids.length);
      }
      await w.entry({'t': 'end'}, const Stream.empty());
      await w.close();
    } catch (_) {
      await f.close().then((_) {}, onError: (_) {});
      if (await out.exists()) await out.delete();
      rethrow;
    }
    return out;
  }

  static List<String> _blobs(Db db) => [
        for (final r in db.all('SELECT id FROM media')) ...['${r['id']}', '${r['id']}.t'],
        for (final r in db.all("SELECT id FROM recordings WHERE state != 'recording'")) '${r['id']}',
      ];

  /// Adds what's in the backup to what's here. Where both have a record, the
  /// one changed last wins. All or nothing: a bad file changes nothing.
  static Future<({int records, int files})> restore(Session s, File file, String passphrase, {void Function(double)? onProgress}) async {
    final total = await file.length();
    final f = await file.open();
    final head = await f.read(25);
    if (head.length < 25 || head[0] != _magic[0] || head[1] != _magic[1] || head[2] != _magic[2] || head[3] != _magic[3]) {
      await f.close();
      throw BackupError('That isn’t a DocCompanion backup.');
    }
    if (head[4] != _version) {
      await f.close();
      throw BackupError('This backup was made by a newer version of DocCompanion. Update the app first.');
    }
    final iterations = ByteData.sublistView(head).getUint32(5);
    if (iterations > 10000000) {
      await f.close();
      throw BackupError('That backup is damaged.');
    }
    final key = await stretch(passphrase, head.sublist(9), iterations: iterations);
    final r = _Reader(Vault.unseal(f, key, _id));
    final rows = <(String, Rec)>[];
    final added = <String>[];
    var opened = false, done = 0;
    try {
      while (true) {
        final h = jsonDecode(utf8.decode(await r.take(await r.u32()))) as Map<String, dynamic>;
        opened = true;
        if (h['t'] == 'end') break;
        if (h['t'] == 'rows' && Db.tables.contains(h['table'])) {
          final b = BytesBuilder(copy: false);
          await for (final c in r.payload()) {
            b.add(c);
          }
          for (final x in jsonDecode(utf8.decode(b.takeBytes())) as List) {
            rows.add((h['table'] as String, (x as Map).cast<String, Object?>()));
          }
        } else {
          final id = '${h['id']}';
          final safe = h['t'] == 'blob' && RegExp(r'^[0-9a-z]{8,40}(\.t)?$').hasMatch(id);
          final w = safe && !await s.vault.exists(id) ? await s.vault.openWrite(id) : null;
          if (w != null) added.add(id);
          await for (final c in r.payload()) {
            await w?.add(c);
            done += c.length;
            onProgress?.call((done / total).clamp(0, 1));
          }
          await w?.close();
        }
      }
      var n = 0;
      s.db.transaction(() {
        for (final (t, row) in rows) {
          final here = s.db.byId(t, row['id'] as String?);
          if (here != null && (here['updated'] as int) >= (row['updated'] as int)) continue;
          s.db.restoreRow(t, row);
          if (t != 'kv') n++;
        }
      });
      s.db.notifyAll();
      return (records: n, files: added.where((id) => !id.endsWith('.t')).length);
    } catch (e) {
      for (final id in added) {
        await s.vault.delete(id);
      }
      if (e is FileSystemException) rethrow;
      throw BackupError(opened ? 'This backup is damaged or incomplete. Nothing was changed.' : 'Wrong passphrase, or the file is damaged. Nothing was changed.');
    } finally {
      await r.cancel();
    }
  }
}

class _Writer {
  _Writer(this._w);
  final VaultWriter _w;
  final _b = BytesBuilder(copy: true);

  Future<void> _put(List<int> x) async {
    _b.add(x);
    if (_b.length >= Vault.frameSize) await _w.add(_b.takeBytes());
  }

  static Uint8List _u32(int n) => Uint8List(4)..buffer.asByteData().setUint32(0, n);

  Future<void> entry(Map<String, Object?> header, Stream<List<int>> payload) async {
    final h = utf8.encode(jsonEncode(header));
    await _put(_u32(h.length));
    await _put(h);
    await for (final c in payload) {
      if (c.isEmpty) continue; // zero length means "no more"
      await _put(_u32(c.length));
      await _put(c);
    }
    await _put(_u32(0));
  }

  Future<void> close() async {
    if (_b.isNotEmpty) await _w.add(_b.takeBytes());
    await _w.close();
  }
}

class _Reader {
  _Reader(Stream<Uint8List> s) : _it = StreamIterator(s);
  final StreamIterator<Uint8List> _it;
  Uint8List _buf = Uint8List(0);
  int _pos = 0;

  Future<Uint8List> take(int n) async {
    if (n > 64 * 1024 * 1024) throw const FormatException('Bad length');
    final out = Uint8List(n);
    var got = 0;
    while (got < n) {
      if (_pos == _buf.length) {
        if (!await _it.moveNext()) throw const FormatException('Ended early');
        _buf = _it.current;
        _pos = 0;
      }
      final k = (n - got).clamp(0, _buf.length - _pos);
      out.setRange(got, got + k, _buf, _pos);
      got += k;
      _pos += k;
    }
    return out;
  }

  Future<int> u32() async => ByteData.sublistView(await take(4)).getUint32(0);

  Stream<Uint8List> payload() async* {
    for (var n = await u32(); n != 0; n = await u32()) {
      yield await take(n);
    }
  }

  Future<void> cancel() => _it.cancel();
}
