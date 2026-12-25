import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'crypto.dart';

/// Where wrapped keys live. Android Keystore / iOS Keychain in the app,
/// a map in tests.
abstract class SecureStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);

  /// Store/read one value behind a hardware-enforced biometric check.
  Future<void> writeBiometric(String key, String value);
  Future<String?> readBiometric(String key);
  Future<void> deleteBiometric(String key);
}

class DeviceSecureStore implements SecureStore {
  // resetOnError defaults to true in the plugin, which would silently erase the
  // vault key (and so every photo) after a transient Keystore error.
  static const _plain = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device),
  );
  static const _bio = FlutterSecureStorage(
    aOptions: AndroidOptions.biometric(
      resetOnError: false,
      enforceBiometrics: true,
      biometricType: AndroidBiometricType.strongBiometricOnly,
      requireBiometricConfirmation: false,
      storageNamespace: 'dc_bio',
      biometricPromptTitle: 'Unlock DocCompanion',
      biometricPromptSubtitle: 'Confirm it’s you to open the vault',
      biometricPromptNegativeButton: 'Use PIN',
    ),
    iOptions: IOSOptions(
      accountName: 'dc_bio',
      accessibility: KeychainAccessibility.unlocked_this_device,
      accessControlFlags: [AccessControlFlag.biometryCurrentSet],
    ),
  );

  @override
  Future<String?> read(String key) => _plain.read(key: key);
  @override
  Future<void> write(String key, String value) => _plain.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _plain.delete(key: key);
  @override
  Future<String?> readBiometric(String key) => _bio.read(key: key);
  @override
  Future<void> writeBiometric(String key, String value) => _bio.write(key: key, value: value);
  @override
  Future<void> deleteBiometric(String key) => _bio.delete(key: key);
}

class MemorySecureStore implements SecureStore {
  final Map<String, String> data = {};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async => data[key] = value;
  @override
  Future<void> delete(String key) async => data.remove(key);
  @override
  Future<String?> readBiometric(String key) async => data['bio.$key'];
  @override
  Future<void> writeBiometric(String key, String value) async => data['bio.$key'] = value;
  @override
  Future<void> deleteBiometric(String key) async => data.remove('bio.$key');
}

class LockedOut implements Exception {
  LockedOut(this.until);
  final DateTime until;
}

/// One random 256-bit data key encrypts everything. It is never stored bare:
/// it is wrapped once by the PIN, once by the recovery code and, if the user
/// opts in, once behind the device's biometric hardware.
class KeyManager {
  KeyManager(this.store, {this.iterations = pbkdf2Iterations});

  final SecureStore store;
  final int iterations;

  static const _pin = 'dc.key.pin', _rec = 'dc.key.recovery', _bio = 'dc.key.bio';
  static const _bioFlag = 'dc.bio.on', _fails = 'dc.fails', _until = 'dc.until';

  /// Free attempts before each further miss costs time.
  static const freeAttempts = 5;
  static const _delays = [30, 60, 300, 900, 3600];

  Future<bool> get isSetUp async => await store.read(_pin) != null;
  Future<bool> get biometricsOn async => await store.read(_bioFlag) == '1';

  Future<void> _wrap(String slot, String secret, List<int> key) async {
    final salt = randomBytes(16);
    final kek = await stretch(secret, salt, iterations: iterations);
    final sealed = await seal(kek, key, aad: utf8.encode(slot));
    await store.write(slot, '1.$iterations.${base64.encode(salt)}.${base64.encode(sealed)}');
  }

  Future<Uint8List?> _unwrap(String slot, String secret) async {
    final v = await store.read(slot);
    if (v == null) return null;
    final p = v.split('.');
    final kek = await stretch(secret, base64.decode(p[2]), iterations: int.parse(p[1]));
    try {
      return await unseal(kek, base64.decode(p[3]), aad: utf8.encode(slot));
    } catch (_) {
      return null;
    }
  }

  /// Creates the vault key. Returns it with a recovery code to show once.
  Future<({Uint8List key, String recovery})> create(String pin) async {
    final key = randomBytes(32);
    final code = newRecoveryCode();
    await _wrap(_rec, normaliseCode(code), key);
    await _wrap(_pin, pin, key); // last: isSetUp keys off this slot
    return (key: key, recovery: code);
  }

  Future<DateTime?> get lockedUntil async {
    final v = await store.read(_until);
    if (v == null) return null;
    final t = DateTime.fromMillisecondsSinceEpoch(int.parse(v));
    return t.isAfter(DateTime.now()) ? t : null;
  }

  Future<Uint8List?> _attempt(String slot, String secret) async {
    final until = await lockedUntil;
    if (until != null) throw LockedOut(until);
    // Count the attempt before checking it, so killing the app can't refund it.
    final n = int.parse(await store.read(_fails) ?? '0') + 1;
    await store.write(_fails, '$n');
    final key = await _unwrap(slot, secret);
    if (key != null) {
      await store.delete(_fails);
      await store.delete(_until);
      return key;
    }
    if (n >= freeAttempts) {
      final s = _delays[min(n - freeAttempts, _delays.length - 1)];
      final t = DateTime.now().add(Duration(seconds: s));
      await store.write(_until, '${t.millisecondsSinceEpoch}');
      throw LockedOut(t);
    }
    return null;
  }

  Future<Uint8List?> unlockWithPin(String pin) => _attempt(_pin, pin);
  Future<Uint8List?> unlockWithRecovery(String code) => _attempt(_rec, normaliseCode(code));

  Future<Uint8List?> unlockWithBiometrics() async {
    if (!await biometricsOn) return null;
    final v = await store.readBiometric(_bio);
    return v == null ? null : base64.decode(v);
  }

  Future<void> changePin(Uint8List key, String pin) => _wrap(_pin, pin, key);

  Future<String> renewRecovery(Uint8List key) async {
    final code = newRecoveryCode();
    await _wrap(_rec, normaliseCode(code), key);
    return code;
  }

  Future<void> enableBiometrics(Uint8List key) async {
    await store.writeBiometric(_bio, base64.encode(key));
    await store.write(_bioFlag, '1');
  }

  Future<void> disableBiometrics() async {
    await store.delete(_bioFlag);
    try {
      await store.deleteBiometric(_bio);
    } catch (_) {
      // The flag is what gates use; a stale hardware entry is unreadable anyway.
    }
  }

  /// Destroying the wrapped keys makes every encrypted file unreadable.
  Future<void> destroy() async {
    await disableBiometrics();
    for (final k in [_pin, _rec, _fails, _until]) {
      await store.delete(k);
    }
  }

  // No I, L, O or U: a code read off paper can't be misread.
  static const _codeAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  static String newRecoveryCode() {
    final b = randomBytes(24);
    final s = b.map((x) => _codeAlphabet[x & 31]).join(); // 120 bits
    return [for (var i = 0; i < 24; i += 4) s.substring(i, i + 4)].join('-');
  }

  static String normaliseCode(String s) => s
      .toUpperCase()
      .replaceAll(RegExp('[^0-9A-Z]'), '')
      .replaceAll('O', '0')
      .replaceAll(RegExp('[IL]'), '1');
}
