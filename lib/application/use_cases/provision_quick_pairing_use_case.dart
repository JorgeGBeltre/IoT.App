import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../core/validators/provisioning_validators.dart';
import '../../domain/entities/discovered_candidate.dart';
import '../../domain/entities/provisioning_credentials.dart';
import '../../domain/entities/provisioning_mode.dart';
import '../../domain/entities/provisioning_state_step.dart';
import '../../domain/entities/switch_device.dart';
import '../../domain/repositories/i_ble_provisioning_repository.dart';
import '../../domain/repositories/i_device_vault_repository.dart';
import '../../domain/repositories/i_lan_switch_repository.dart';
import '../../domain/repositories/i_smartconfig_repository.dart';

typedef ProgressCallback = void Function(ProvisioningProgress progress);

/// Implements Quick Pairing (BLE proximity + SmartConfig broadcast + local
/// network verification) as well as standalone proximity and Wi-Fi modes.
final class ProvisionQuickPairingUseCase {
  const ProvisionQuickPairingUseCase({
    required IBleProvisioningRepository bleRepository,
    required ISmartConfigRepository smartConfigRepository,
    required ILanSwitchRepository lanRepository,
    required IDeviceVaultRepository vaultRepository,
  })  : _bleRepository = bleRepository,
        _smartConfigRepository = smartConfigRepository,
        _lanRepository = lanRepository,
        _vaultRepository = vaultRepository;

  final IBleProvisioningRepository _bleRepository;
  final ISmartConfigRepository _smartConfigRepository;
  final ILanSwitchRepository _lanRepository;
  final IDeviceVaultRepository _vaultRepository;

  Future<Result<List<DiscoveredCandidate>>> scanBleCandidates() {
    return _bleRepository.scanProvisionableDevices();
  }

  Future<Result<SwitchDevice>> execute({
    required ProvisioningMode mode,
    required String ssid,
    required String password,
    String? customDeviceKey,
    String? apn,
    String? mqttHost,
    int? mqttPort,
    DiscoveredCandidate? preferredBleCandidate,
    required ProgressCallback onProgress,
  }) async {
    onProgress(
      const ProvisioningProgress(
        stage: ProvisioningStage.validatingInput,
        message: 'Validating 2.4 GHz Wi-Fi credentials...',
        progressFraction: 0.08,
      ),
    );

    final ssidCheck = ProvisioningValidators.validateSsid(ssid);
    if (ssidCheck case Err(:final failure)) {
      return Err(failure);
    }
    final pwdCheck = ProvisioningValidators.validateWifiPassword(password);
    if (pwdCheck case Err(:final failure)) {
      return Err(failure);
    }

    final wifiCtxResult = await _smartConfigRepository.readActiveWifiContext();
    final wifiCtx = wifiCtxResult.valueOrNull;

    final deviceKey = (customDeviceKey != null && customDeviceKey.trim().isNotEmpty)
        ? customDeviceKey.trim()
        : ProvisioningValidators.generateUuidV4();
    final selfApiKey = ProvisioningValidators.generateUuidV4();

    final credentials = ProvisioningCredentials(
      ssid: ssidCheck.valueOrNull!,
      password: pwdCheck.valueOrNull!,
      bssid: wifiCtx?.bssid,
      deviceKey: deviceKey,
      selfApiKey: selfApiKey,
      apn: apn,
      mqttHost: mqttHost,
      mqttPort: mqttPort,
    );

    DiscoveredCandidate? provisionedCandidate;

    // 1. Proximity Bluetooth phase (for quickPairingFused and bleGattOnly)
    if (mode == ProvisioningMode.quickPairingFused ||
        mode == ProvisioningMode.bleGattOnly) {
      onProgress(
        const ProvisioningProgress(
          stage: ProvisioningStage.scanningBle,
          message: 'Buscando dispositivos cercanos...',
          progressFraction: 0.22,
        ),
      );

      final Result<List<DiscoveredCandidate>> scanRes =
          preferredBleCandidate != null
              ? Ok(<DiscoveredCandidate>[preferredBleCandidate])
              : await _bleRepository.scanProvisionableDevices();
      if (scanRes case Ok(:final value) when value.isNotEmpty) {
        final target = value.first;
        onProgress(
          ProvisioningProgress(
            stage: ProvisioningStage.connectingBle,
            message: 'Conectando con ${target.displayName}...',
            progressFraction: 0.42,
            deviceId: target.id,
            model: target.model,
          ),
        );

        final bleProvRes = await _bleRepository.provisionOverBleGatt(
          candidate: target,
          credentials: credentials,
        );
        if (bleProvRes case Ok(:final value)) {
          provisionedCandidate = value;
        } else if (mode == ProvisioningMode.bleGattOnly) {
          return Err(bleProvRes.failureOrNull!);
        }
      } else if (mode == ProvisioningMode.bleGattOnly) {
        return Err(
          scanRes.failureOrNull ??
              const TimeoutFailure(
                'No se detectaron dispositivos cercanos en modo emparejamiento.',
              ),
        );
      }
    }

    // 2. Wireless broadcast phase (when proximity is not matched)
    if (provisionedCandidate == null &&
        (mode == ProvisioningMode.quickPairingFused ||
            mode == ProvisioningMode.espTouchSmartConfig)) {
      onProgress(
        const ProvisioningProgress(
          stage: ProvisioningStage.broadcastingSmartConfig,
          message: 'Enviando configuración Wi-Fi a dispositivos cercanos...',
          progressFraction: 0.55,
        ),
      );

      final scRes = await _smartConfigRepository.broadcastSmartConfig(
        credentials: credentials,
        localIpv4: wifiCtx?.localIpv4,
      );
      if (scRes case Ok(:final value)) {
        provisionedCandidate = value;
      } else {
        onProgress(
          const ProvisioningProgress(
            stage: ProvisioningStage.failedRecommendCompatibleAp,
            message:
                'Tiempo de espera agotado. Mantén presionado el botón 5 segundos adicionales para usar el modo punto de acceso Wi-Fi.',
            progressFraction: 1.0,
          ),
        );
        return Err(
          scRes.failureOrNull ??
              const TimeoutFailure(
                'Tiempo de espera agotado — prueba el modo punto de acceso Wi-Fi.',
              ),
        );
      }
    }

    if (provisionedCandidate == null) {
      return const Err(
        TransportFailure('No fue posible completar el emparejamiento.'),
      );
    }

    // 3. Post-provisioning local network verification
    onProgress(
      ProvisioningProgress(
        stage: ProvisioningStage.awaitingLanMdns,
        message: 'Esperando que el dispositivo se conecte a "${credentials.ssid}"...',
        progressFraction: 0.82,
        deviceId: provisionedCandidate.id,
        assignedIp: provisionedCandidate.ipAddress,
        model: provisionedCandidate.model,
      ),
    );

    final switchDevice = await _resolveProvisionedSwitchOnLan(
      candidate: provisionedCandidate,
      credentials: credentials,
    );

    await _vaultRepository.upsertSwitch(switchDevice);

    onProgress(
      ProvisioningProgress(
        stage: ProvisioningStage.completed,
        message: 'Switch ${switchDevice.deviceId} (${switchDevice.model}) provisioned!',
        progressFraction: 1.0,
        deviceId: switchDevice.deviceId,
        assignedIp: switchDevice.hostIp,
        model: switchDevice.model,
        firmwareVersion: switchDevice.firmwareVersion,
      ),
    );

    return Ok(switchDevice);
  }

  Future<void> cancel() async {
    await _bleRepository.stopScan();
    await _smartConfigRepository.stopSmartConfig();
  }

  Future<SwitchDevice> _resolveProvisionedSwitchOnLan({
    required DiscoveredCandidate candidate,
    required ProvisioningCredentials credentials,
  }) async {
    final knownKeys = <String, String>{candidate.id: credentials.deviceKey};

    for (var attempt = 0; attempt < 3; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      final mdnsRes = await _lanRepository.discoverMdnsSwitches(
        knownKeysByDeviceId: knownKeys,
        timeout: const Duration(seconds: 3),
      );
      if (mdnsRes case Ok(:final value) when value.isNotEmpty) {
        final match = value.firstWhere(
          (d) => d.deviceId == candidate.id,
          orElse: () => value.first,
        );
        final enriched = await _lanRepository.fetchSwitchInfo(
          match.copyWith(
            deviceKey: credentials.deviceKey,
            selfApiKey: credentials.selfApiKey,
          ),
        );
        if (enriched case Ok(:final value)) {
          return value;
        }
        return match;
      }
    }

    final fallbackDevice = SwitchDevice(
      deviceId: candidate.id,
      name: 'Smart Switch ${candidate.id.substring(candidate.id.length >= 4 ? candidate.id.length - 4 : 0)}',
      hostIp: candidate.ipAddress ?? '',
      model: candidate.model ?? 'Smart Switch',
      firmwareVersion: candidate.firmwareVersion ?? '3.7.1',
      deviceKey: credentials.deviceKey,
      selfApiKey: credentials.selfApiKey,
      encryptedLan: credentials.deviceKey.isNotEmpty,
      ssid: credentials.ssid,
      onlineLan: candidate.ipAddress != null && candidate.ipAddress!.isNotEmpty,
    );

    if (fallbackDevice.hostIp.isNotEmpty) {
      final infoRes = await _lanRepository.fetchSwitchInfo(fallbackDevice);
      if (infoRes case Ok(:final value)) {
        return value;
      }
    }
    return fallbackDevice;
  }
}

