import 'dart:typed_data';

import '../../core/result/result.dart';
import '../entities/provisioning_credentials.dart';

abstract interface class IAcousticPairingRepository {
  /// Synthesizes the 16-bit 44.1 kHz mono PCM WAV FSK buffer encoding `{ssid, password, crc16}`.
  Uint8List encodeCredentialsToWavPcm(ProvisioningCredentials credentials);

  /// Plays the modulated FSK audio frame sequence (`IotVoicePairMode`).
  Future<Result<void>> playSoundWaveCredentials({
    required ProvisioningCredentials credentials,
    int repeatCount = 3,
  });

  Future<void> stopPlayback();
}

