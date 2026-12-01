import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

/// Salted PBKDF2-HMAC-SHA256 password hashing helper for local POS users.
class PasswordHasher {
  static const String _scheme = 'pbkdf2_sha256';
  static const int _iterations = 10000;
  static const int _saltBytes = 16;
  static const int _keyLength = 32;

  static bool isHashed(String value) => value.startsWith('$_scheme\$');

  static String hashPassword(String password) {
    final rng = Random.secure();
    final salt = Uint8List.fromList(
      List<int>.generate(_saltBytes, (_) => rng.nextInt(256)),
    );
    final saltB64 = base64UrlEncode(salt);
    final dk = _pbkdf2(utf8.encode(password), salt, _iterations, _keyLength);
    return '$_scheme\$$_iterations\$$saltB64\$${base64UrlEncode(dk)}';
  }

  static bool verifyPassword(String password, String stored) {
    if (!isHashed(stored)) {
      return _constantTimeEquals(utf8.encode(password), utf8.encode(stored));
    }

    final parts = stored.split('\$');
    if (parts.length != 4) return false;
    final iterations = int.tryParse(parts[1]);
    if (iterations == null || iterations <= 0) return false;

    try {
      final salt = base64Url.decode(parts[2]);
      final expected = base64Url.decode(parts[3]);
      final actual = _pbkdf2(utf8.encode(password), salt, iterations, expected.length);
      return _constantTimeEquals(actual, expected);
    } catch (_) {
      return false;
    }
  }

  static Uint8List _pbkdf2(
    List<int> password,
    List<int> salt,
    int iterations,
    int keyLength,
  ) {
    final hmac = Hmac(sha256, password);
    const hashLen = 32;
    final numBlocks = (keyLength + hashLen - 1) ~/ hashLen;
    final out = BytesBuilder(copy: false);

    for (var block = 1; block <= numBlocks; block++) {
      final blockInput = Uint8List(salt.length + 4)
        ..setAll(0, salt)
        ..[salt.length] = (block >> 24) & 0xff
        ..[salt.length + 1] = (block >> 16) & 0xff
        ..[salt.length + 2] = (block >> 8) & 0xff
        ..[salt.length + 3] = block & 0xff;

      var u = hmac.convert(blockInput).bytes;
      final t = Uint8List.fromList(u);

      for (var i = 1; i < iterations; i++) {
        u = hmac.convert(u).bytes;
        for (var j = 0; j < hashLen; j++) {
          t[j] ^= u[j];
        }
      }
      out.add(t);
    }

    return Uint8List.fromList(out.takeBytes().sublist(0, keyLength));
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
