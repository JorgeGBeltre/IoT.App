import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../core/validators/provisioning_validators.dart';
import '../../domain/entities/provisioning_credentials.dart';
import '../../domain/entities/provisioning_state_step.dart';
import '../../domain/entities/switch_device.dart';
import '../../domain/repositories/i_acoustic_pairing_repository.dart';
import '../../domain/repositories/i_device_vault_repository.dart';
import '../../domain/repositories/i_lan_switch_repository.dart';
import 'provision_quick_pairing_use_case.dart';

/// Implements near-ultrasonic FSK acoustic onboarding (`SoundWave`).
final class ProvisionSoundWaveUseCase {
  const ProvisionSoundWaveUseCase({
    required IAcousticPairingRepository acousticRepository,
    required ILanSwitchRepository lanRepository,
    required IDeviceVaultRepository vaultRepository,
  })  : _acousticRepository = acousticRepository,
        _lanRepository = lanRepository,
        _vaultRepository = vaultRepository;

  final IAcousticPairingRepository _acousticRepository;
  final ILanSwitchRepository _lanRepository;
  final IDeviceVaultRepository _vaultRepository;

  Future<Result<SwitchDevice>> execute({
    required String ssid,
    required String password,
    required ProgressCallback onProgress,
  }) async {
    final ssidCheck = ProvisioningValidators.validateSsid(ssid);
    if (ssidCheck case Err(:final failure)) {
      return Err(failure);
    }
    final pwdCheck = ProvisioningValidators.validateWifiPassword(password);
    if (pwdCheck case Err(:final failure)) {
      return Err(failure);
    }

    final deviceKey = ProvisioningValidators.generateUuidV4();
    final selfApiKey = ProvisioningValidators.generateUuidV4();
    final credentials = ProvisioningCredentials(
      ssid: ssidCheck.valueOrNull!,
      password: pwdCheck.valueOrNull!,
      deviceKey: deviceKey,
      selfApiKey: selfApiKey,
    );

    onProgress(
      const ProvisioningProgress(
        stage: ProvisioningStage.playingSoundWave,
        message: 'Playing 17.6–19.8 kHz FSK SoundWave burst (hold speaker near device)...',
        progressFraction: 0.45,
      ),
    );

    final playRes = await _acousticRepository.playSoundWaveCredentials(
      credentials: credentials,
    );
    if (playRes case Err(:final failure)) {
      return Err(failure);
    }

    onProgress(
      const ProvisioningProgress(
        stage: ProvisioningStage.awaitingLanMdns,
        message: 'Esperando confirmación del dispositivo en la red local...',
        progressFraction: 0.80,
      ),
    );

    final mdnsRes = await _lanRepository.discoverMdnsSwitches(
      knownKeysByDeviceId: const <String, String>{},
      timeout: const Duration(seconds: 6),
    );
    if (mdnsRes case Ok(:final value) when value.isNotEmpty) {
      final found = value.first;
      await _vaultRepository.upsertSwitch(found);
      onProgress(
        ProvisioningProgress(
          stage: ProvisioningStage.completed,
          message: 'Dispositivo vinculado en la red local.',
          progressFraction: 1.0,
          deviceId: found.deviceId,
          assignedIp: found.hostIp,
        ),
      );
      return Ok(found);
    }

    return const Err(
      TimeoutFailure(
        'La señal acústica finalizó sin recibir respuesta del dispositivo en la red.',
      ),
    );
  }

  Future<void> cancel() => _acousticRepository.stopPlayback();
}

