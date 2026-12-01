import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../errors/app_failure.dart';
import '../result/result.dart';

/// Pure-Dart cryptographic engine implementing the local LAN switch cipher
/// specification (`MD5(UTF8(deviceKey))` + `AES-128-CBC` with PKCS#7 padding):
/// - `deriveLanKey(deviceKey)` = RFC 1321 MD5(UTF8(deviceKey)) -> 16 bytes
/// - `AES-128-CBC` (FIPS-197) with PKCS#7 padding
/// - Base64 `iv` (16 bytes -> 24 chars) and Base64 `data`
final class ZeroconfCrypto {
  const ZeroconfCrypto._();

  static const List<int> _md5K = <int>[
    0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee,
    0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
    0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be,
    0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
    0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa,
    0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
    0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed,
    0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
    0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c,
    0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
    0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05,
    0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
    0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039,
    0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
    0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1,
    0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
  ];

  static const List<int> _md5S = <int>[
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
    5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
    4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
    6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
  ];

  static const List<int> _sbox = <int>[
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
  ];

  static const List<int> _invSbox = <int>[
    0x52, 0x09, 0x6a, 0xd5, 0x30, 0x36, 0xa5, 0x38, 0xbf, 0x40, 0xa3, 0x9e, 0x81, 0xf3, 0xd7, 0xfb,
    0x7c, 0xe3, 0x39, 0x82, 0x9b, 0x2f, 0xff, 0x87, 0x34, 0x8e, 0x43, 0x44, 0xc4, 0xde, 0xe9, 0xcb,
    0x54, 0x7b, 0x94, 0x32, 0xa6, 0xc2, 0x23, 0x3d, 0xee, 0x4c, 0x95, 0x0b, 0x42, 0xfa, 0xc3, 0x4e,
    0x08, 0x2e, 0xa1, 0x66, 0x28, 0xd9, 0x24, 0xb2, 0x76, 0x5b, 0xa2, 0x49, 0x6d, 0x8b, 0xd1, 0x25,
    0x72, 0xf8, 0xf6, 0x64, 0x86, 0x68, 0x98, 0x16, 0xd4, 0xa4, 0x5c, 0xcc, 0x5d, 0x65, 0xb6, 0x92,
    0x6c, 0x70, 0x48, 0x50, 0xfd, 0xed, 0xb9, 0xda, 0x5e, 0x15, 0x46, 0x57, 0xa7, 0x8d, 0x9d, 0x84,
    0x90, 0xd8, 0xab, 0x00, 0x8c, 0xbc, 0xd3, 0x0a, 0xf7, 0xe4, 0x58, 0x05, 0xb8, 0xb3, 0x45, 0x06,
    0xd0, 0x2c, 0x1e, 0x8f, 0xca, 0x3f, 0x0f, 0x02, 0xc1, 0xaf, 0xbd, 0x03, 0x01, 0x13, 0x8a, 0x6b,
    0x3a, 0x91, 0x11, 0x41, 0x4f, 0x67, 0xdc, 0xea, 0x97, 0xf2, 0xcf, 0xce, 0xf0, 0xb4, 0xe6, 0x73,
    0x96, 0xac, 0x74, 0x22, 0xe7, 0xad, 0x35, 0x85, 0xe2, 0xf9, 0x37, 0xe8, 0x1c, 0x75, 0xdf, 0x6e,
    0x47, 0xf1, 0x1a, 0x71, 0x1d, 0x29, 0xc5, 0x89, 0x6f, 0xb7, 0x62, 0x0e, 0xaa, 0x18, 0xbe, 0x1b,
    0xfc, 0x56, 0x3e, 0x4b, 0xc6, 0xd2, 0x79, 0x20, 0x9a, 0xdb, 0xc0, 0xfe, 0x78, 0xcd, 0x5a, 0xf4,
    0x1f, 0xdd, 0xa8, 0x33, 0x88, 0x07, 0xc7, 0x31, 0xb1, 0x12, 0x10, 0x59, 0x27, 0x80, 0xec, 0x5f,
    0x60, 0x51, 0x7f, 0xa9, 0x19, 0xb5, 0x4a, 0x0d, 0x2d, 0xe5, 0x7a, 0x9f, 0x93, 0xc9, 0x9c, 0xef,
    0xa0, 0xe0, 0x3b, 0x4d, 0xae, 0x2a, 0xf5, 0xb0, 0xc8, 0xeb, 0xbb, 0x3c, 0x83, 0x53, 0x99, 0x61,
    0x17, 0x2b, 0x04, 0x7e, 0xba, 0x77, 0xd6, 0x26, 0xe1, 0x69, 0x14, 0x63, 0x55, 0x21, 0x0c, 0x7d,
  ];

  static const List<int> _rcon = <int>[
    0x8d, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36,
  ];

  static const List<int> _sha256K = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  static int _rotl32(int x, int n) {
    final u = x & 0xFFFFFFFF;
    return ((u << n) | (u >>> (32 - n))) & 0xFFFFFFFF;
  }

  static int _rotr32(int x, int n) {
    final u = x & 0xFFFFFFFF;
    return ((u >>> n) | (u << (32 - n))) & 0xFFFFFFFF;
  }

  /// RFC 1321 MD5 digest (16 bytes).
  static Uint8List computeMd5(List<int> input) {
    var a0 = 0x67452301;
    var b0 = 0xefcdab89;
    var c0 = 0x98badcfe;
    var d0 = 0x10325476;

    final len = input.length;
    final totalLen = (((len + 8) ~/ 64) + 1) * 64;
    final msg = Uint8List(totalLen);
    msg.setRange(0, len, input);
    msg[len] = 0x80;

    final bitsLen = len * 8;
    for (var i = 0; i < 8; i++) {
      msg[totalLen - 8 + i] = (bitsLen >>> (i * 8)) & 0xFF;
    }

    final m = Uint32List(16);
    for (var offset = 0; offset < totalLen; offset += 64) {
      for (var j = 0; j < 16; j++) {
        final k = offset + j * 4;
        m[j] = msg[k] |
            (msg[k + 1] << 8) |
            (msg[k + 2] << 16) |
            (msg[k + 3] << 24);
      }

      var a = a0;
      var b = b0;
      var c = c0;
      var d = d0;

      for (var i = 0; i < 64; i++) {
        int f;
        int g;
        if (i < 16) {
          f = (b & c) | ((~b & 0xFFFFFFFF) & d);
          g = i;
        } else if (i < 32) {
          f = (d & b) | ((~d & 0xFFFFFFFF) & c);
          g = (5 * i + 1) % 16;
        } else if (i < 48) {
          f = b ^ c ^ d;
          g = (3 * i + 5) % 16;
        } else {
          f = c ^ (b | (~d & 0xFFFFFFFF));
          g = (7 * i) % 16;
        }
        final sum = (f + a + _md5K[i] + m[g]) & 0xFFFFFFFF;
        a = d;
        d = c;
        c = b;
        b = (b + _rotl32(sum, _md5S[i])) & 0xFFFFFFFF;
      }

      a0 = (a0 + a) & 0xFFFFFFFF;
      b0 = (b0 + b) & 0xFFFFFFFF;
      c0 = (c0 + c) & 0xFFFFFFFF;
      d0 = (d0 + d) & 0xFFFFFFFF;
    }

    final out = Uint8List(16);
    final words = <int>[a0, b0, c0, d0];
    for (var i = 0; i < 4; i++) {
      out[i * 4] = words[i] & 0xFF;
      out[i * 4 + 1] = (words[i] >>> 8) & 0xFF;
      out[i * 4 + 2] = (words[i] >>> 16) & 0xFF;
      out[i * 4 + 3] = (words[i] >>> 24) & 0xFF;
    }
    return out;
  }

  /// Derives the 16-byte LAN key `MD5(UTF8(deviceKey.trim()))`.
  static Uint8List deriveLanKey(String deviceKey) {
    return computeMd5(utf8.encode(deviceKey.trim()));
  }

  /// FIPS 180-4 SHA-256 digest (32 bytes).
  static Uint8List computeSha256(List<int> input) {
    var h0 = 0x6a09e667;
    var h1 = 0xbb67ae85;
    var h2 = 0x3c6ef372;
    var h3 = 0xa54ff53a;
    var h4 = 0x510e527f;
    var h5 = 0x9b05688c;
    var h6 = 0x1f83d9ab;
    var h7 = 0x5be0cd19;

    final len = input.length;
    final totalLen = (((len + 8) ~/ 64) + 1) * 64;
    final msg = Uint8List(totalLen);
    msg.setRange(0, len, input);
    msg[len] = 0x80;

    final bitsLen = len * 8;
    for (var i = 0; i < 8; i++) {
      msg[totalLen - 1 - i] = (bitsLen >>> (i * 8)) & 0xFF;
    }

    final w = Uint32List(64);
    for (var offset = 0; offset < totalLen; offset += 64) {
      for (var i = 0; i < 16; i++) {
        final k = offset + i * 4;
        w[i] = ((msg[k] << 24) |
                (msg[k + 1] << 16) |
                (msg[k + 2] << 8) |
                msg[k + 3]) &
            0xFFFFFFFF;
      }
      for (var i = 16; i < 64; i++) {
        final v15 = w[i - 15] & 0xFFFFFFFF;
        final v2 = w[i - 2] & 0xFFFFFFFF;
        final s0 = _rotr32(v15, 7) ^ _rotr32(v15, 18) ^ (v15 >>> 3);
        final s1 = _rotr32(v2, 17) ^ _rotr32(v2, 19) ^ (v2 >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
      }

      var a = h0;
      var b = h1;
      var c = h2;
      var d = h3;
      var e = h4;
      var f = h5;
      var g = h6;
      var h = h7;

      for (var i = 0; i < 64; i++) {
        final s1 = _rotr32(e, 6) ^ _rotr32(e, 11) ^ _rotr32(e, 25);
        final ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
        final temp1 = (h + s1 + ch + _sha256K[i] + w[i]) & 0xFFFFFFFF;
        final s0 = _rotr32(a, 2) ^ _rotr32(a, 13) ^ _rotr32(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xFFFFFFFF;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xFFFFFFFF;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xFFFFFFFF;
      }

      h0 = (h0 + a) & 0xFFFFFFFF;
      h1 = (h1 + b) & 0xFFFFFFFF;
      h2 = (h2 + c) & 0xFFFFFFFF;
      h3 = (h3 + d) & 0xFFFFFFFF;
      h4 = (h4 + e) & 0xFFFFFFFF;
      h5 = (h5 + f) & 0xFFFFFFFF;
      h6 = (h6 + g) & 0xFFFFFFFF;
      h7 = (h7 + h) & 0xFFFFFFFF;
    }

    final out = Uint8List(32);
    final words = <int>[h0, h1, h2, h3, h4, h5, h6, h7];
    for (var i = 0; i < 8; i++) {
      out[i * 4] = (words[i] >>> 24) & 0xFF;
      out[i * 4 + 1] = (words[i] >>> 16) & 0xFF;
      out[i * 4 + 2] = (words[i] >>> 8) & 0xFF;
      out[i * 4 + 3] = words[i] & 0xFF;
    }
    return out;
  }

  /// RFC 2104 HMAC-SHA256 (32 bytes).
  static Uint8List computeHmacSha256(List<int> key, List<int> message) {
    final keyBytes = key.length > 64 ? computeSha256(key) : key;
    final keyBlock = Uint8List(64);
    keyBlock.setRange(0, keyBytes.length, keyBytes);

    final inner = Uint8List(64 + message.length);
    final outer = Uint8List(64 + 32);
    for (var i = 0; i < 64; i++) {
      inner[i] = keyBlock[i] ^ 0x36;
      outer[i] = keyBlock[i] ^ 0x5c;
    }
    inner.setRange(64, inner.length, message);
    final innerDigest = computeSha256(inner);
    outer.setRange(64, outer.length, innerDigest);
    return computeSha256(outer);
  }

  /// Derives the independent 256-bit Zeroconf v2 MAC key
  /// `SHA256(UTF8("zeroconf-mac-v2:" + deviceKey.trim()))`.
  static Uint8List deriveLanMacKey(String deviceKey) {
    return computeSha256(utf8.encode('zeroconf-mac-v2:${deviceKey.trim()}'));
  }

  /// Normalizes Zeroconf endpoint paths to lowercase `/zeroconf/...`.
  static String normalizeZeroconfEndpoint(String? endpoint) {
    var raw = (endpoint == null || endpoint.trim().isEmpty)
        ? '/zeroconf/config'
        : endpoint.trim();
    if (!raw.startsWith('/')) {
      raw = raw.toLowerCase().startsWith('zeroconf/')
          ? '/$raw'
          : '/zeroconf/$raw';
    }
    return raw.toLowerCase();
  }

  /// Computes the 64-character lowercase hex HMAC-SHA256 `"sig"` over
  /// `"{endpointLower}\n{sequenceTrimmed}\n{ivB64Trimmed}\n{dataB64Trimmed}"`.
  static String computeZeroconfSigHex({
    required String deviceKey,
    required String endpointPath,
    required String sequence,
    required String ivBase64,
    required String dataBase64,
  }) {
    final macKey = deriveLanMacKey(deviceKey);
    final canonical =
        '${normalizeZeroconfEndpoint(endpointPath)}\n${sequence.trim()}\n${ivBase64.trim()}\n${dataBase64.trim()}';
    final tag = computeHmacSha256(macKey, utf8.encode(canonical));
    final sb = StringBuffer();
    for (final byte in tag) {
      sb.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  /// Constant-time verification of a Zeroconf v2 `"sig"` hex tag.
  static bool verifyZeroconfHmac({
    required String deviceKey,
    required String endpointPath,
    required String sequence,
    required String ivBase64,
    required String dataBase64,
    required String providedSigHex,
  }) {
    final cleanSig = providedSigHex.trim().toLowerCase();
    if (cleanSig.length != 64) return false;
    final expected = computeZeroconfSigHex(
      deviceKey: deviceKey,
      endpointPath: endpointPath,
      sequence: sequence,
      ivBase64: ivBase64,
      dataBase64: dataBase64,
    );
    var diff = cleanSig.length ^ expected.length;
    final len = min(cleanSig.length, expected.length);
    for (var i = 0; i < len; i++) {
      diff |= cleanSig.codeUnitAt(i) ^ expected.codeUnitAt(i);
    }
    return diff == 0;
  }

  /// Generates a fresh 16-byte random IV encoded as Base64 (24 chars).
  static String generateRandomIvBase64() {
    final rng = Random.secure();
    final iv = Uint8List.fromList(List<int>.generate(16, (_) => rng.nextInt(256)));
    return base64Encode(iv);
  }

  static int _xtime(int x) => ((x << 1) ^ (((x >> 7) & 1) * 0x1b)) & 0xFF;

  static int _gmul(int x, int y) {
    return (((y & 1) * x) ^
            (((y >> 1) & 1) * _xtime(x)) ^
            (((y >> 2) & 1) * _xtime(_xtime(x))) ^
            (((y >> 3) & 1) * _xtime(_xtime(_xtime(x))))) &
        0xFF;
  }

  static Uint8List _expandKey(Uint8List key) {
    final rk = Uint8List(176);
    rk.setRange(0, 16, key);
    final temp = Uint8List(4);
    for (var i = 4; i < 44; i++) {
      for (var j = 0; j < 4; j++) {
        temp[j] = rk[(i - 1) * 4 + j];
      }
      if (i % 4 == 0) {
        final k = temp[0];
        temp[0] = _sbox[temp[1]] ^ _rcon[i ~/ 4];
        temp[1] = _sbox[temp[2]];
        temp[2] = _sbox[temp[3]];
        temp[3] = _sbox[k];
      }
      for (var j = 0; j < 4; j++) {
        rk[i * 4 + j] = rk[(i - 4) * 4 + j] ^ temp[j];
      }
    }
    return rk;
  }

  static void _addRoundKey(Uint8List state, Uint8List rk, int rkOffset) {
    for (var i = 0; i < 16; i++) {
      state[i] ^= rk[rkOffset + i];
    }
  }

  static void _aesEncryptBlock(Uint8List state, Uint8List rk) {
    _addRoundKey(state, rk, 0);
    for (var round = 1; round <= 10; round++) {
      for (var i = 0; i < 16; i++) {
        state[i] = _sbox[state[i]];
      }
      var t = state[1];
      state[1] = state[5];
      state[5] = state[9];
      state[9] = state[13];
      state[13] = t;

      t = state[2];
      state[2] = state[10];
      state[10] = t;
      t = state[6];
      state[6] = state[14];
      state[14] = t;

      t = state[15];
      state[15] = state[11];
      state[11] = state[7];
      state[7] = state[3];
      state[3] = t;

      if (round < 10) {
        for (var c = 0; c < 4; c++) {
          final i = c * 4;
          final a0 = state[i];
          final a1 = state[i + 1];
          final a2 = state[i + 2];
          final a3 = state[i + 3];
          final tm = a0 ^ a1 ^ a2 ^ a3;
          state[i] ^= tm ^ _xtime(a0 ^ a1);
          state[i + 1] ^= tm ^ _xtime(a1 ^ a2);
          state[i + 2] ^= tm ^ _xtime(a2 ^ a3);
          state[i + 3] ^= tm ^ _xtime(a3 ^ a0);
        }
      }
      _addRoundKey(state, rk, round * 16);
    }
  }

  static void _aesDecryptBlock(Uint8List state, Uint8List rk) {
    _addRoundKey(state, rk, 160);
    for (var round = 9; round >= 0; round--) {
      var t = state[13];
      state[13] = state[9];
      state[9] = state[5];
      state[5] = state[1];
      state[1] = t;

      t = state[2];
      state[2] = state[10];
      state[10] = t;
      t = state[6];
      state[6] = state[14];
      state[14] = t;

      t = state[3];
      state[3] = state[7];
      state[7] = state[11];
      state[11] = state[15];
      state[15] = t;

      for (var i = 0; i < 16; i++) {
        state[i] = _invSbox[state[i]];
      }
      _addRoundKey(state, rk, round * 16);

      if (round > 0) {
        for (var c = 0; c < 4; c++) {
          final i = c * 4;
          final a = state[i];
          final b = state[i + 1];
          final cb = state[i + 2];
          final d = state[i + 3];
          state[i] = _gmul(a, 0x0e) ^ _gmul(b, 0x0b) ^ _gmul(cb, 0x0d) ^ _gmul(d, 0x09);
          state[i + 1] = _gmul(a, 0x09) ^ _gmul(b, 0x0e) ^ _gmul(cb, 0x0b) ^ _gmul(d, 0x0d);
          state[i + 2] = _gmul(a, 0x0d) ^ _gmul(b, 0x09) ^ _gmul(cb, 0x0e) ^ _gmul(d, 0x0b);
          state[i + 3] = _gmul(a, 0x0b) ^ _gmul(b, 0x0d) ^ _gmul(cb, 0x09) ^ _gmul(d, 0x0e);
        }
      }
    }
  }

  /// Encrypts [plaintext] using AES-128-CBC with PKCS#7 padding.
  static Uint8List aes128CbcEncryptPkcs7({
    required Uint8List key,
    required Uint8List iv,
    required List<int> plaintext,
  }) {
    if (key.length != 16 || iv.length != 16) {
      throw ArgumentError('AES-128 key and IV must be 16 bytes.');
    }
    final padLen = 16 - (plaintext.length % 16);
    final totalLen = plaintext.length + padLen;
    final out = Uint8List(totalLen);
    out.setRange(0, plaintext.length, plaintext);
    out.fillRange(plaintext.length, totalLen, padLen);

    final rk = _expandKey(key);
    final prev = Uint8List.fromList(iv);
    final block = Uint8List(16);

    for (var offset = 0; offset < totalLen; offset += 16) {
      for (var i = 0; i < 16; i++) {
        block[i] = out[offset + i] ^ prev[i];
      }
      _aesEncryptBlock(block, rk);
      out.setRange(offset, offset + 16, block);
      prev.setRange(0, 16, block);
    }
    return out;
  }

  /// Decrypts [ciphertext] using AES-128-CBC and validates PKCS#7 padding.
  static Result<Uint8List> aes128CbcDecryptPkcs7({
    required Uint8List key,
    required Uint8List iv,
    required Uint8List ciphertext,
  }) {
    if (key.length != 16 || iv.length != 16) {
      return const Err(CryptoFailure('AES-128 key and IV must be 16 bytes.'));
    }
    if (ciphertext.isEmpty || ciphertext.length % 16 != 0) {
      return const Err(CryptoFailure('Ciphertext length must be a positive multiple of 16.'));
    }

    final rk = _expandKey(key);
    final prev = Uint8List.fromList(iv);
    final out = Uint8List(ciphertext.length);
    final block = Uint8List(16);

    for (var offset = 0; offset < ciphertext.length; offset += 16) {
      block.setRange(0, 16, ciphertext, offset);
      _aesDecryptBlock(block, rk);
      for (var i = 0; i < 16; i++) {
        out[offset + i] = block[i] ^ prev[i];
      }
      prev.setRange(0, 16, ciphertext, offset);
    }

    final padLen = out[out.length - 1];
    if (padLen < 1 || padLen > 16 || padLen > out.length) {
      return const Err(CryptoFailure('Invalid PKCS#7 padding length — check deviceKey.'));
    }
    for (var i = out.length - padLen; i < out.length; i++) {
      if (out[i] != padLen) {
        return const Err(CryptoFailure('Invalid PKCS#7 padding bytes — check deviceKey.'));
      }
    }
    return Ok(Uint8List.sublistView(out, 0, out.length - padLen));
  }

  /// High-level helper matching `CryptoUtils::encryptZeroconfPayload`.
  static Result<String> encryptZeroconfPayload({
    required String deviceKey,
    required String ivBase64,
    required String plainJson,
  }) {
    try {
      final iv = base64Decode(ivBase64);
      if (iv.length != 16) {
        return const Err(CryptoFailure('IV must decode to 16 bytes.'));
      }
      final key = deriveLanKey(deviceKey);
      final cipher = aes128CbcEncryptPkcs7(
        key: key,
        iv: iv,
        plaintext: utf8.encode(plainJson),
      );
      return Ok(base64Encode(cipher));
    } catch (_) {
      return const Err(CryptoFailure('Failed to encrypt Zeroconf LAN payload.'));
    }
  }

  /// High-level helper matching `CryptoUtils::decryptZeroconfPayload`.
  static Result<String> decryptZeroconfPayload({
    required String deviceKey,
    required String ivBase64,
    required String dataBase64,
  }) {
    try {
      final iv = base64Decode(ivBase64);
      final cipher = base64Decode(dataBase64);
      final key = deriveLanKey(deviceKey);
      return aes128CbcDecryptPkcs7(
        key: key,
        iv: iv,
        ciphertext: cipher,
      ).fold(
        onOk: (plainBytes) => Ok(utf8.decode(plainBytes)),
        onErr: Err.new,
      );
    } catch (_) {
      return const Err(CryptoFailure('Failed to decode Base64/UTF-8 Zeroconf LAN payload.'));
    }
  }
}
