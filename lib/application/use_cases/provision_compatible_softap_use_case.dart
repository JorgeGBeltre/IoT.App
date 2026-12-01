import '../../core/result/result.dart';
import '../../core/validators/provisioning_validators.dart';
import '../../domain/entities/provisioning_credentials.dart';
import '../../domain/entities/provisioning_state_step.dart';
import '../../domain/entities/switch_device.dart';
import '../../domain/repositories/i_device_vault_repository.dart';
import '../../domain/repositories/i_lan_switch_repository.dart';
import '../../domain/repositories/i_softap_provisioning_repository.dart';
import 'provision_quick_pairing_use_case.dart';

/// Implements temporary Wi-Fi hotspot (SoftAP) device onboarding and local
/// network verification.
final class ProvisionCompatibleSoftApUseCase {
  const ProvisionCompatibleSoftApUseCase({
    required ISoftApProvisioningRepository softApRepository,
    required ILanSwitchRepository lanRepository,
    required IDeviceVaultRepository vaultRepository,
  })  : _softApRepository = softApRepository,
        _lanRepository = lanRepository,
        _vaultRepository = vaultRepository;

  final ISoftApProvisioningRepository _softApRepository;
  final ILanSwitchRepository _lanRepository;
  final IDeviceVaultRepository _vaultRepository;

  Future<Result<void>> releaseHotspotConnection() {
    return _softApRepository.restoreHomeWifiConnection();
  }

  Future<Result<SwitchDevice>> execute({
    required String softApSsid,
    String softApPassword = '12345678',
    String gatewayIp = '10.10.7.1',
    required String targetHomeSsid,
    required String targetHomePassword,
    String? customDeviceKey,
    String? apn,
    String? mqttHost,
    int? mqttPort,
    required ProgressCallback onProgress,
  }) async {
    final apSsidCheck = ProvisioningValidators.validateSsid(softApSsid);
    if (apSsidCheck case Err(:final failure)) {
      return Err(failure);
    }
    final homeSsidCheck = ProvisioningValidators.validateSsid(targetHomeSsid);
    if (homeSsidCheck case Err(:final failure)) {
      return Err(failure);
    }
    final homePwdCheck = ProvisioningValidators.validateWifiPassword(targetHomePassword);
    if (homePwdCheck case Err(:final failure)) {
      return Err(failure);
    }

    onProgress(
      ProvisioningProgress(
        stage: ProvisioningStage.connectingSoftAp,
        message: 'Conectando a la red temporal "$softApSsid"...',
        progressFraction: 0.20,
      ),
    );

    final assocRes = await _softApRepository.connectToDeviceSoftAp(
      softApSsid: apSsidCheck.valueOrNull!,
      softApPassword: softApPassword,
    );
    if (assocRes case Err(:final failure)) {
      return Err(failure);
    }

    onProgress(
      const ProvisioningProgress(
        stage: ProvisioningStage.readingDeviceIdentity,
        message: 'Verificando identidad del dispositivo...',
        progressFraction: 0.45,
      ),
    );

    final idRes = await _softApRepository.fetchSoftApDeviceIdentity(
      gatewayIp: gatewayIp,
    );
    if (idRes case Err(:final failure)) {
      await _softApRepository.restoreHomeWifiConnection();
      return Err(failure);
    }
    final identity = idRes.valueOrNull!;

    final deviceKey = (customDeviceKey != null && customDeviceKey.trim().isNotEmpty)
        ? customDeviceKey.trim()
        : ProvisioningValidators.generateUuidV4();
    final selfApiKey = ProvisioningValidators.generateUuidV4();

    final credentials = ProvisioningCredentials(
      ssid: homeSsidCheck.valueOrNull!,
      password: homePwdCheck.valueOrNull!,
      deviceKey: deviceKey,
      selfApiKey: selfApiKey,
      apn: apn,
      mqttHost: mqttHost,
      mqttPort: mqttPort,
    );

    onProgress(
      ProvisioningProgress(
        stage: ProvisioningStage.sendingCredentials,
        message: 'Enviando configuración Wi-Fi al dispositivo...',
        progressFraction: 0.68,
        deviceId: identity.id,
      ),
    );

    final postRes = await _softApRepository.postSoftApCredentials(
      credentials: credentials,
      gatewayIp: gatewayIp,
    );
    if (postRes case Err(:final failure)) {
      await _softApRepository.restoreHomeWifiConnection();
      return Err(failure);
    }

    onProgress(
      ProvisioningProgress(
        stage: ProvisioningStage.restoringHomeWifi,
        message: 'Reconectando teléfono a "${credentials.ssid}"...',
        progressFraction: 0.80,
        deviceId: identity.id,
      ),
    );
    await _softApRepository.restoreHomeWifiConnection();

    onProgress(
      ProvisioningProgress(
        stage: ProvisioningStage.awaitingLanMdns,
        message: 'Esperando conexión del dispositivo en la red...',
        progressFraction: 0.90,
        deviceId: identity.id,
      ),
    );

    SwitchDevice provisioned = SwitchDevice(
      deviceId: identity.id,
      name: 'Interruptor ${identity.id.substring(identity.id.length >= 4 ? identity.id.length - 4 : 0)}',
      hostIp: '',
      model: identity.model ?? 'Smart Switch',
      firmwareVersion: identity.firmwareVersion ?? '3.7.1',
      deviceKey: deviceKey,
      selfApiKey: selfApiKey,
      encryptedLan: true,
      ssid: credentials.ssid,
    );

    await Future<void>.delayed(const Duration(seconds: 3));
    final mdnsRes = await _lanRepository.discoverMdnsSwitches(
      knownKeysByDeviceId: <String, String>{identity.id: deviceKey},
      timeout: const Duration(seconds: 4),
    );
    if (mdnsRes case Ok(:final value)) {
      for (final d in value) {
        if (d.deviceId == identity.id) {
          final infoRes = await _lanRepository.fetchSwitchInfo(
            d.copyWith(deviceKey: deviceKey, selfApiKey: selfApiKey),
          );
          provisioned = infoRes.valueOrNull ?? d;
          break;
        }
      }
    }

    await _vaultRepository.upsertSwitch(provisioned);

    onProgress(
      ProvisioningProgress(
        stage: ProvisioningStage.completed,
        message: 'Compatible SoftAP pairing completed for ${provisioned.deviceId}.',
        progressFraction: 1.0,
        deviceId: provisioned.deviceId,
        assignedIp: provisioned.hostIp,
        model: provisioned.model,
      ),
    );

    return Ok(provisioned);
  }
}

