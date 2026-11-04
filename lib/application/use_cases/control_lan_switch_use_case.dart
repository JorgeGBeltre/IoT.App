import '../../core/result/result.dart';
import '../../core/validators/provisioning_validators.dart';
import '../../domain/entities/local_scene.dart';
import '../../domain/entities/switch_device.dart';
import '../../domain/repositories/i_device_vault_repository.dart';
import '../../domain/repositories/i_lan_switch_repository.dart';

/// Executes verified local LAN commands on a smart switch and persists updated state.
final class ControlLanSwitchUseCase {
  const ControlLanSwitchUseCase({
    required ILanSwitchRepository lanRepository,
    required IDeviceVaultRepository vaultRepository,
  })  : _lanRepository = lanRepository,
        _vaultRepository = vaultRepository;

  final ILanSwitchRepository _lanRepository;
  final IDeviceVaultRepository _vaultRepository;

  Future<Result<SwitchDevice>> refresh(SwitchDevice device) async {
    final res = await _lanRepository.fetchSwitchInfo(device);
    if (res case Ok(:final value)) {
      await _vaultRepository.upsertSwitch(value);
    }
    return res;
  }

  Future<Result<SwitchDevice>> toggleRelay(
    SwitchDevice device, {
    required bool turnOn,
    int? channel,
    bool allChannels = false,
  }) async {
    final res = await _lanRepository.setRelayState(
      device,
      turnOn: turnOn,
      channel: channel,
      allChannels: allChannels,
    );
    if (res case Ok(:final value)) {
      await _vaultRepository.upsertSwitch(value);
    }
    return res;
  }

  Future<Result<SwitchDevice>> updateStartup(
    SwitchDevice device,
    StartupMode mode,
  ) async {
    final res = await _lanRepository.setStartupMode(device, mode);
    if (res case Ok(:final value)) {
      await _vaultRepository.upsertSwitch(value);
    }
    return res;
  }

  Future<Result<SwitchDevice>> updatePulse(
    SwitchDevice device,
    PulseConfig config,
  ) async {
    final check = ProvisioningValidators.validatePulseWidthMs(config.widthMs);
    if (check case Err(:final failure)) {
      return Err(failure);
    }
    final res = await _lanRepository.setPulseConfig(device, config);
    if (res case Ok(:final value)) {
      await _vaultRepository.upsertSwitch(value);
    }
    return res;
  }

  Future<Result<SwitchDevice>> updateStatusLed(
    SwitchDevice device, {
    required bool enabled,
  }) async {
    final res = await _lanRepository.setStatusLed(device, enabled: enabled);
    if (res case Ok(:final value)) {
      await _vaultRepository.upsertSwitch(value);
    }
    return res;
  }

  Future<Result<SwitchDevice>> updateTimers(
    SwitchDevice device,
    List<ScheduledTimer> timers,
  ) async {
    final capped = timers.length > 8 ? timers.sublist(0, 8) : timers;
    final res = await _lanRepository.setTimers(device, capped);
    if (res case Ok(:final value)) {
      await _vaultRepository.upsertSwitch(value);
    }
    return res;
  }

  Future<Result<void>> updateWifi(
    SwitchDevice device, {
    required String ssid,
    required String password,
  }) async {
    final ssidCheck = ProvisioningValidators.validateSsid(ssid);
    if (ssidCheck case Err(:final failure)) {
      return Err(failure);
    }
    final pwdCheck = ProvisioningValidators.validateWifiPassword(password);
    if (pwdCheck case Err(:final failure)) {
      return Err(failure);
    }
    return _lanRepository.updateSwitchWifi(
      device,
      ssid: ssidCheck.valueOrNull!,
      password: pwdCheck.valueOrNull!,
    );
  }

  Future<Result<void>> flashLocalOta(
    SwitchDevice device, {
    required String firmwareUrl,
    required String sha256Hex,
  }) async {
    final check = ProvisioningValidators.validateLocalOtaRequest(
      url: firmwareUrl,
      sha256Hex: sha256Hex,
    );
    return switch (check) {
      Err(:final failure) => Err(failure),
      Ok(:final value) => await _lanRepository.triggerVerifiedLocalOta(
          device,
          firmwareUrl: value,
          sha256Hex: sha256Hex.trim().toLowerCase(),
        ),
    };
  }

  Future<Result<void>> saveManualEndpoint(SwitchDevice device) async {
    return _vaultRepository.upsertSwitch(device);
  }

  Future<Result<void>> deleteSwitch(String deviceId) {
    return _vaultRepository.removeSwitch(deviceId);
  }

  Future<Result<List<LocalScene>>> loadScenes() {
    return _vaultRepository.loadSavedScenes();
  }

  Future<Result<void>> saveScenes(List<LocalScene> scenes) {
    return _vaultRepository.saveScenes(scenes);
  }
}

