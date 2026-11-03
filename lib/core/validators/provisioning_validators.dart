import 'dart:convert';
import 'dart:math';

import '../errors/app_failure.dart';
import '../result/result.dart';

final class ProvisioningValidators {
  const ProvisioningValidators._();

  static final RegExp _fiveGhzHint = RegExp(
    r'(^|[-_ ])(5g|5ghz|5\.0g)($|[-_ ])',
    caseSensitive: false,
  );

  static final RegExp _sha256Hex = RegExp(r'^[0-9a-fA-F]{64}$');

  /// Validates IEEE 802.11 2.4 GHz SSID length bounds (1..32 UTF-8 octets).
  static Result<String> validateSsid(String ssid) {
    final trimmed = ssid.trim();
    if (trimmed.isEmpty) {
      return const Err(ValidationFailure('SSID must not be empty.'));
    }
    final byteLen = utf8.encode(trimmed).length;
    if (byteLen > 32) {
      return Err(
        ValidationFailure('SSID exceeds 32 UTF-8 bytes ($byteLen > 32).'),
      );
    }
    return Ok(trimmed);
  }

  /// Returns true when the SSID name strongly suggests a 5 GHz band network.
  static bool looksLikeFiveGhzSsid(String ssid) => _fiveGhzHint.hasMatch(ssid);

  /// Validates WPA/WPA2 passphrase (open = 0 bytes, or 8..64 UTF-8 octets).
  static Result<String> validateWifiPassword(String password) {
    if (password.isEmpty) {
      return const Ok('');
    }
    final byteLen = utf8.encode(password).length;
    if (byteLen < 8 || byteLen > 64) {
      return const Err(
        ValidationFailure(
          'Wi-Fi password must be empty (open network) or 8–64 UTF-8 bytes.',
        ),
      );
    }
    return Ok(password);
  }

  /// Validates pulse/inching duration for local relay control:
  /// 500 ms .. 36,000,000 ms (10 h), exact multiple of 500 ms.
  static Result<int> validatePulseWidthMs(int pulseWidthMs) {
    if (pulseWidthMs < 500 ||
        pulseWidthMs > 36000000 ||
        pulseWidthMs % 500 != 0) {
      return const Err(
        ValidationFailure(
          'Pulse width must be between 500 ms and 36,000,000 ms in 500 ms steps.',
        ),
      );
    }
    return Ok(pulseWidthMs);
  }

  /// Validates local OTA firmware URL and 64-character SHA-256 hex digest.
  static Result<Uri> validateLocalOtaRequest({
    required String url,
    required String sha256Hex,
  }) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !(uri.isScheme('http') || uri.isScheme('https')) ||
        uri.host.isEmpty) {
      return const Err(ValidationFailure('Firmware URL must be a valid HTTP/HTTPS URI.'));
    }
    if (!_sha256Hex.hasMatch(sha256Hex.trim())) {
      return const Err(
        ValidationFailure('SHA-256 digest must be exactly 64 hexadecimal characters.'),
      );
    }
    return Ok(uri);
  }

  /// Generates a cryptographically random RFC 4122 UUID v4 (36 chars) for
  /// `devicekey` / `selfApikey` shared secret provisioning.
  static String generateUuidV4() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0F) | 0x40; // version 4
    bytes[8] = (bytes[8] & 0x3F) | 0x80; // variant RFC 4122

    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    return '${hex(bytes[0])}${hex(bytes[1])}${hex(bytes[2])}${hex(bytes[3])}-'
        '${hex(bytes[4])}${hex(bytes[5])}-'
        '${hex(bytes[6])}${hex(bytes[7])}-'
        '${hex(bytes[8])}${hex(bytes[9])}-'
        '${hex(bytes[10])}${hex(bytes[11])}${hex(bytes[12])}'
        '${hex(bytes[13])}${hex(bytes[14])}${hex(bytes[15])}';
  }
}

