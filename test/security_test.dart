import 'dart:convert';
import 'dart:io';

import 'package:doc_companion/core/backup.dart';
import 'package:doc_companion/core/crypto.dart';
import 'package:doc_companion/core/keys.dart';
import 'package:doc_companion/core/vault.dart';
import 'package:doc_companion/data/db.dart';
import 'package:doc_companion/features/lock/onboarding.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('dc_sec');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => tmp.path);
  });
  tearDown(() => tmp.delete(recursive: true));

  KeyManager keys([MemorySecureStore? s]) => KeyManager(s ?? MemorySecureStore(), iterations: fastIterations);

  group('keys', () {
    test('PIN and recovery code both open the same key', () async {
      final k = keys();
      final (:key, :recovery) = await k.create('271828');
      expect(key.length, 32);
      expect(await k.unlockWithPin('271828'), key);
      expect(await k.unlockWithRecovery(recovery), key);
      expect(await k.unlockWithRecovery(recovery.toLowerCase().replaceAll('-', ' ')), key);
      expect(await k.unlockWithPin('271829'), null);
    });

    test('the key and the PIN are never stored in the clear', () async {
      final s = MemorySecureStore();
      final (:key, recovery: _) = await keys(s).create('271828');
      final everything = s.data.values.join('|');
      expect(everything, isNot(contains(base64.encode(key))));
      expect(everything, isNot(contains('271828')));
    });

    test('wrong tries lock out, and the lock survives a restart', () async {
      final s = MemorySecureStore();
      final k = keys(s);
      final made = await k.create('271828');
      for (var i = 1; i < KeyManager.freeAttempts; i++) {
        expect(await k.unlockWithPin('000001'), null);
      }
      await expectLater(k.unlockWithPin('000001'), throwsA(isA<LockedOut>()));
      await expectLater(keys(s).unlockWithPin('271828'), throwsA(isA<LockedOut>()));
      await expectLater(keys(s).unlockWithRecovery(made.recovery), throwsA(isA<LockedOut>()));
      s.data['dc.until'] = '${DateTime.now().subtract(const Duration(seconds: 1)).millisecondsSinceEpoch}';
      expect(await keys(s).unlockWithPin('271828'), made.key);
      expect(s.data.containsKey('dc.fails'), false);
    });

    test('changing the PIN keeps the key and retires the old PIN', () async {
      final k = keys();
      final (:key, :recovery) = await k.create('271828');
      await k.changePin(key, '314159');
      expect(await k.unlockWithPin('271828'), null);
      expect(await k.unlockWithPin('314159'), key);
      final fresh = await k.renewRecovery(key);
      expect(await k.unlockWithRecovery(recovery), null);
      expect(await k.unlockWithRecovery(fresh), key);
    });

    test('destroy leaves nothing behind', () async {
      final s = MemorySecureStore();
      final k = keys(s);
      final made = await k.create('271828');
      await k.enableBiometrics(made.key);
      expect(await k.unlockWithBiometrics(), made.key);
      await k.destroy();
      expect(s.data, isEmpty);
    });

    test('weak PINs', () {
      for (final p in ['000000', '123456', '654321', '121212']) {
        expect(isWeakPin(p), true, reason: p);
      }
      expect(isWeakPin('271828'), false);
    });
  });

  group('vault files', () {
    late Vault v;
    late Uint8List key;
    setUp(() async => v = await Vault.open(tmp, key = randomBytes(32)));

    Uint8List blob(int n) => Uint8List.fromList(List.generate(n, (i) => (i * 31 + i ~/ 251) & 0xFF));

    test('round trip at every awkward length', () async {
      for (final n in [0, 1, Vault.frameSize - 1, Vault.frameSize, Vault.frameSize + 1, Vault.frameSize * 2 + 7]) {
        await v.write('x$n', blob(n));
        expect(await v.readAll('x$n'), blob(n), reason: '$n bytes');
      }
    });

    test('nothing readable on disk', () async {
      final secret = utf8.encode('PATIENT NAME ' * 50);
      await v.write('a', Uint8List.fromList(secret));
      expect(latin1.decode(await v.fileFor('a').readAsBytes()), isNot(contains('PATIENT')));
    });

    test('a changed byte, a cut file, a swapped file and the wrong key all fail', () async {
      await v.write('a', blob(Vault.frameSize * 2));
      await v.write('b', blob(10));
      final good = await v.fileFor('a').readAsBytes();
      final bad = Uint8List.fromList(good)..[good.length ~/ 2] ^= 1;
      await v.fileFor('a').writeAsBytes(bad);
      await expectLater(v.readAll('a'), throwsA(anything));
      await v.fileFor('a').writeAsBytes(good.sublist(0, good.length - 40));
      await expectLater(v.readAll('a'), throwsA(anything));
      await v.fileFor('a').writeAsBytes(await v.fileFor('b').readAsBytes());
      await expectLater(v.readAll('a'), throwsA(anything));
      await v.fileFor('a').writeAsBytes(good);
      expect((await v.readAll('a')).length, Vault.frameSize * 2);
      final other = await Vault.open(tmp, randomBytes(32));
      await expectLater(other.readAll('a'), throwsA(anything));
    });

    test('a recording cut short by a crash is still readable up to there', () async {
      final w = await v.openWrite('r');
      await w.add(blob(1000));
      await w.add(blob(500));
      expect((await v.readAll('r', allowTruncated: true)).length, 1500);
      await expectLater(v.readAll('r'), throwsA(anything));
      await w.close();
      expect((await v.readAll('r')).length, 1500);
      expect(key.length, 32);
    });
  });

  group('database', () {
    test('is encrypted and refuses another key', () async {
      final k = randomBytes(32);
      final db = await Db.open(tmp, k);
      db.put('patients', {'name': 'Zebedee Quillfeather'});
      db.close();
      for (final f in tmp.listSync(recursive: true).whereType<File>()) {
        final raw = latin1.decode(f.readAsBytesSync());
        expect(raw, isNot(contains('Zebedee')), reason: f.path);
        expect(raw, isNot(contains('SQLite format')), reason: f.path);
      }
      await expectLater(Db.open(tmp, randomBytes(32)), throwsA(anything));
      final again = await Db.open(tmp, k);
      expect(again.count('SELECT count(*) FROM patients'), 1);
      again.close();
    });
  });

  group('backup', () {
    test('round trip into an empty app', () async {
      final a = await testSession();
      a.db.put('patients', {'id': 'p1', 'name': 'Asha Sample', 'diagnosis': 'Asthma'});
      a.db.put('media', {'id': 'abcdefgh12345678', 'patient_id': 'p1', 'category': 'xray', 'taken': DateTime(2026)});
      await a.vault.write('abcdefgh12345678', Uint8List.fromList(List.filled(700000, 7)));
      await a.vault.write('abcdefgh12345678.t', Uint8List.fromList([1, 2, 3]));
      a.settings.name = 'Dr Test';
      final f = await Backup.create(a, 'correct horse battery', iterations: fastIterations);
      expect(latin1.decode(await f.readAsBytes()), isNot(contains('Asha')));

      final b = await testSession();
      final r = await Backup.restore(b, f, 'correct horse battery');
      expect(r.files, 1);
      expect(b.db.byId('patients', 'p1')!['diagnosis'], 'Asthma');
      expect((await b.vault.readAll('abcdefgh12345678')).length, 700000);
      expect(await b.vault.readAll('abcdefgh12345678.t'), [1, 2, 3]);
      expect(b.settings.name, 'Dr Test');
    });

    test('the newer record wins', () async {
      final a = await testSession();
      a.db.put('patients', {'id': 'p1', 'name': 'Old', 'diagnosis': 'x'});
      final f = await Backup.create(a, 'correct horse battery', iterations: fastIterations);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      a.db.put('patients', {'id': 'p1', 'name': 'New'});
      await Backup.restore(a, f, 'correct horse battery');
      expect(a.db.byId('patients', 'p1')!['name'], 'New');
    });

    test('wrong passphrase, cut file, changed byte and stray file change nothing', () async {
      final a = await testSession();
      a.db.put('patients', {'id': 'p1', 'name': 'Asha Sample'});
      a.db.put('media', {'id': 'abcdefgh12345678', 'category': 'xray', 'taken': DateTime(2026)});
      await a.vault.write('abcdefgh12345678', Uint8List.fromList(List.filled(600000, 7)));
      final f = await Backup.create(a, 'correct horse battery', iterations: fastIterations);
      final good = await f.readAsBytes();
      final b = await testSession();
      Future<void> bad(List<int> bytes, String pass, String says) async {
        final x = File('${tmp.path}/x.dcbackup')..writeAsBytesSync(bytes);
        await expectLater(Backup.restore(b, x, pass), throwsA(isA<BackupError>().having((e) => e.message, 'message', contains(says))));
        expect(b.db.count('SELECT count(*) FROM patients'), 0);
        expect(await b.vault.exists('abcdefgh12345678'), false);
      }

      await bad(good, 'wrong horse battery', 'Wrong passphrase');
      await bad(good.sublist(0, good.length - 100), 'correct horse battery', 'damaged or incomplete');
      await bad([...good]..[good.length - 5000] ^= 1, 'correct horse battery', 'damaged or incomplete');
      await bad(utf8.encode('hello there, this is not a backup file'), 'correct horse battery', 'isn’t a DocCompanion backup');
    });
  });
}
