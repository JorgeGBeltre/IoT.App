import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

import '../../core/crypto/crc8_esptouch.dart';
import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/provisioning_credentials.dart';
import '../../domain/repositories/i_acoustic_pairing_repository.dart';

/// Synthesizes 16-bit 44.1 kHz mono PCM WAV FSK ultrasonic/near-ultrasonic frames
/// (`17,600 Hz` .. `19,850 Hz`) for acoustic `SoundWave` onboarding.
final class FskSoundWaveAdapter implements IAcousticPairingRepository {
  static const int sampleRate = 44100;
  static const int baseFreqHz = 17600;
  static const int freqStepHz = 150;
  static const double symbolDurationSec = 0.045;

  final AudioPlayer _player = AudioPlayer();

  @override
  Uint8List encodeCredentialsToWavPcm(ProvisioningCredentials credentials) {
    final ssidBytes = utf8.encode(credentials.ssid);
    final pwdBytes = utf8.encode(credentials.password);

    final body = <int>[
      ssidBytes.length & 0xFF,
      pwdBytes.length & 0xFF,
      ...ssidBytes,
      ...pwdBytes,
    ];
    final crc = ProvisioningCrc.crc16Xmodem(body);
    final packet = <int>[
      0xAA,
      0x55,
      ...body,
      (crc >> 8) & 0xFF,
      crc & 0xFF,
    ];

    final nibbles = <int>[];
    for (final b in packet) {
      nibbles.add((b >> 4) & 0x0F);
      nibbles.add(b & 0x0F);
    }

    final samplesPerSymbol = (sampleRate * symbolDurationSec).round();
    final totalSamples = nibbles.length * samplesPerSymbol;
    final wavBuffer = ByteData(44 + totalSamples * 2);

    // RIFF WAVE 44-byte header
    void writeAscii(int offset, String s) {
      for (var i = 0; i < s.length; i++) {
        wavBuffer.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    writeAscii(0, 'RIFF');
    wavBuffer.setUint32(4, 36 + totalSamples * 2, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    wavBuffer.setUint32(16, 16, Endian.little); // PCM chunk size
    wavBuffer.setUint16(20, 1, Endian.little); // AudioFormat = 1 (PCM)
    wavBuffer.setUint16(22, 1, Endian.little); // NumChannels = 1 (Mono)
    wavBuffer.setUint32(24, sampleRate, Endian.little);
    wavBuffer.setUint32(28, sampleRate * 2, Endian.little); // ByteRate
    wavBuffer.setUint16(32, 2, Endian.little); // BlockAlign
    wavBuffer.setUint16(34, 16, Endian.little); // BitsPerSample
    writeAscii(36, 'data');
    wavBuffer.setUint32(40, totalSamples * 2, Endian.little);

    var sampleIdx = 0;
    for (final nibble in nibbles) {
      final freq = baseFreqHz + nibble * freqStepHz;
      for (var n = 0; n < samplesPerSymbol; n++) {
        // Hanning window taper on first & last 10% of symbol to eliminate clicks
        var envelope = 1.0;
        final rampLen = samplesPerSymbol ~/ 10;
        if (n < rampLen) {
          envelope = 0.5 * (1.0 - cos(pi * n / rampLen));
        } else if (n > samplesPerSymbol - rampLen) {
          final rem = samplesPerSymbol - n;
          envelope = 0.5 * (1.0 - cos(pi * rem / rampLen));
        }
        final theta = 2.0 * pi * freq * (n / sampleRate);
        final pcm = (sin(theta) * envelope * 26000.0).round().clamp(-32767, 32767);
        wavBuffer.setInt16(44 + sampleIdx * 2, pcm, Endian.little);
        sampleIdx++;
      }
    }

    return wavBuffer.buffer.asUint8List();
  }

  @override
  Future<Result<void>> playSoundWaveCredentials({
    required ProvisioningCredentials credentials,
    int repeatCount = 3,
  }) async {
    try {
      final wavBytes = encodeCredentialsToWavPcm(credentials);
      for (var i = 0; i < repeatCount; i++) {
        await _player.play(BytesSource(wavBytes), volume: 1.0);
        await _player.onPlayerComplete.first.timeout(
          const Duration(seconds: 25),
          onTimeout: () {},
        );
        if (i + 1 < repeatCount) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
        }
      }
      return const Ok(null);
    } catch (e) {
      return Err(TransportFailure('SoundWave audio playback failed: $e'));
    }
  }

  @override
  Future<void> stopPlayback() async {
    try {
      await _player.stop();
    } catch (_) {}
  }
}
