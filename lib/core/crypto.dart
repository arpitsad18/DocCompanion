import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:webcrypto/webcrypto.dart';

/// Thin helpers over BoringSSL (via `webcrypto`). Nothing here is home-made
/// cryptography: AES-256-GCM, PBKDF2-HMAC-SHA256 and HKDF-SHA256 only.
final _rng = Random.secure();

Uint8List randomBytes(int n) {
  final b = Uint8List(n);
  for (var i = 0; i < n; i++) {
    b[i] = _rng.nextInt(256);
  }
  return b;
}

/// OWASP's 2023+ floor for PBKDF2-HMAC-SHA256.
const pbkdf2Iterations = 600000;

Future<Uint8List> stretch(String secret, List<int> salt, {int iterations = pbkdf2Iterations}) async {
  final k = await Pbkdf2SecretKey.importRawKey(utf8.encode(secret));
  return k.deriveBits(256, Hash.sha256, salt, iterations);
}

Future<Uint8List> subkey(List<int> key, String info, {List<int> salt = const []}) async {
  final k = await HkdfSecretKey.importRawKey(key);
  return k.deriveBits(256, Hash.sha256, salt, utf8.encode(info));
}

/// `nonce(12) || ciphertext || tag(16)`
Future<Uint8List> seal(List<int> key, List<int> plain, {List<int> aad = const []}) async {
  final k = await AesGcmSecretKey.importRawKey(key);
  final nonce = randomBytes(12);
  final c = await k.encryptBytes(plain, nonce, additionalData: aad);
  return (BytesBuilder(copy: false)
        ..add(nonce)
        ..add(c))
      .takeBytes();
}

/// Throws if the key is wrong or the data was changed.
Future<Uint8List> unseal(List<int> key, Uint8List sealed, {List<int> aad = const []}) async {
  final k = await AesGcmSecretKey.importRawKey(key);
  return k.decryptBytes(Uint8List.sublistView(sealed, 12), Uint8List.sublistView(sealed, 0, 12), additionalData: aad);
}

String hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

final _idAlphabet = '0123456789abcdefghjkmnpqrstvwxyz'.split('');

/// Sortable-by-time, collision-safe ids.
String newId() {
  final ms = DateTime.now().millisecondsSinceEpoch.toRadixString(36).padLeft(9, '0');
  return '$ms${List.generate(12, (_) => _idAlphabet[_rng.nextInt(32)]).join()}';
}
