import 'dart:typed_data';

/// CRC primitives used by Espressif ESP-Touch v0.3.4.6 (`classes2.dex`)
/// and Acoustic SoundWave FSK framing.
final class ProvisioningCrc {
  const ProvisioningCrc._();

  static final Uint8List _espTouchTable = _buildEspTouchTable();

  static Uint8List _buildEspTouchTable() {
    // Reflected CRC-8 polynomial 0x8C (x^8 + x^5 + x^4 + 1) used in Esptouch Crc8.java
    const poly = 0x8C;
    final table = Uint8List(256);
    for (var dividend = 0; dividend < 256; dividend++) {
      var remainder = dividend;
      for (var bit = 0; bit < 8; bit++) {
        if ((remainder & 0x01) != 0) {
          remainder = (remainder >> 1) ^ poly;
        } else {
          remainder >>= 1;
        }
      }
      table[dividend] = remainder & 0xFF;
    }
    return table;
  }

  /// Computes Espressif ESP-Touch 8-bit CRC over [bytes].
  static int espTouchCrc8(List<int> bytes, {int initial = 0x00}) {
    var crc = initial & 0xFF;
    for (final b in bytes) {
      crc = _espTouchTable[(crc ^ (b & 0xFF)) & 0xFF];
    }
    return crc;
  }

  /// Computes AirKiss 8-bit CRC (same reflected 0x8C polynomial, initial 0x00).
  static int airKissCrc8(List<int> bytes) => espTouchCrc8(bytes);

  /// Computes CRC-16/XMODEM (poly 0x1021, init 0x0000) for SoundWave FSK frames.
  static int crc16Xmodem(List<int> bytes) {
    var crc = 0x0000;
    for (final b in bytes) {
      crc ^= (b & 0xFF) << 8;
      for (var i = 0; i < 8; i++) {
        if ((crc & 0x8000) != 0) {
          crc = ((crc << 1) ^ 0x1021) & 0xFFFF;
        } else {
          crc = (crc << 1) & 0xFFFF;
        }
      }
    }
    return crc;
  }
}

