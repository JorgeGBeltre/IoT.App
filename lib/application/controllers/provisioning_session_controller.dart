import 'package:flutter/foundation.dart';

import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/discovered_candidate.dart';
import '../../domain/entities/matter_setup_payload.dart';
import '../../domain/entities/provisioning_mode.dart';
import '../../domain/entities/provisioning_state_step.dart';
import '../../domain/entities/switch_device.dart';
import '../../domain/repositories/i_smartconfig_repository.dart';
import '../use_cases/parse_onboarding_payload_use_case.dart';
import '../use_cases/provision_compatible_softap_use_case.dart';
import '../use_cases/provision_quick_pairing_use_case.dart';
import '../use_cases/provision_soundwave_use_case.dart';

final class ProvisioningSessionController extends ChangeNotifier {
  ProvisioningSessionController({
    required ProvisionQuickPairingUseCase quickPairingUseCase,
    required ProvisionCompatibleSoftApUseCase softApUseCase,
    required ProvisionSoundWaveUseCase soundWaveUseCase,
    required ParseOnboardingPayloadUseCase onboardingUseCase,
    required ISmartConfigRepository smartConfigRepository,
  })  : _quickPairingUseCase = quickPairingUseCase,
        _softApUseCase = softApUseCase,
        _soundWaveUseCase = soundWaveUseCase,
        _onboardingUseCase = onboardingUseCase,
        _smartConfigRepository = smartConfigRepository;

  final ProvisionQuickPairingUseCase _quickPairingUseCase;
  final ProvisionCompatibleSoftApUseCase _softApUseCase;
  final ProvisionSoundWaveUseCase _soundWaveUseCase;
  final ParseOnboardingPayloadUseCase _onboardingUseCase;
  final ISmartConfigRepository _smartConfigRepository;

  ProvisioningProgress _progress = ProvisioningProgress.initial;
  AppFailure? _lastFailure;
  SwitchDevice? _lastProvisionedSwitch;
  OnboardingPayload? _parsedOnboarding;
  String? _detectedWifiSsid;
  List<DiscoveredCandidate> _bleCandidates = const <DiscoveredCandidate>[];
  bool _isScanningBleList = false;

  ProvisioningProgress get progress => _progress;
  AppFailure? get lastFailure => _lastFailure;
  SwitchDevice? get lastProvisionedSwitch => _lastProvisionedSwitch;
  OnboardingPayload? get parsedOnboarding => _parsedOnboarding;
  String? get detectedWifiSsid => _detectedWifiSsid;
  List<DiscoveredCandidate> get bleCandidates => _bleCandidates;
  bool get isScanningBleList => _isScanningBleList;

  Future<void> detectActiveWifi() async {
    final res = await _smartConfigRepository.readActiveWifiContext();
    if (res case Ok(:final value)) {
      _detectedWifiSsid = value.ssid;
      notifyListeners();
    }
  }

  void resetSession() {
    _progress = ProvisioningProgress.initial;
    _lastFailure = null;
    _lastProvisionedSwitch = null;
    _parsedOnboarding = null;
    _bleCandidates = const <DiscoveredCandidate>[];
    notifyListeners();
  }

  Future<Result<List<DiscoveredCandidate>>> scanBlePeripherals() async {
    if (_isScanningBleList) {
      return Ok(_bleCandidates);
    }
    _isScanningBleList = true;
    _lastFailure = null;
    notifyListeners();

    final res = await _quickPairingUseCase.scanBleCandidates();
    res.fold(
      onOk: (items) => _bleCandidates = items,
      onErr: (f) => _lastFailure = f,
    );

    _isScanningBleList = false;
    notifyListeners();
    return res;
  }

  Future<Result<SwitchDevice>> startQuickOrSubMode({
    required ProvisioningMode mode,
    required String ssid,
    required String password,
    String? customDeviceKey,
    String? apn,
    String? mqttHost,
    int? mqttPort,
    DiscoveredCandidate? preferredBleCandidate,
  }) async {
    _lastFailure = null;
    _lastProvisionedSwitch = null;
    notifyListeners();

    final result = await _quickPairingUseCase.execute(
      mode: mode,
      ssid: ssid,
      password: password,
      customDeviceKey: customDeviceKey,
      apn: apn,
      mqttHost: mqttHost,
      mqttPort: mqttPort,
      preferredBleCandidate: preferredBleCandidate,
      onProgress: _updateProgress,
    );

    _finalizeResult(result);
    return result;
  }

  Future<Result<SwitchDevice>> startCompatibleSoftAp({
    required String softApSsid,
    required String softApPassword,
    required String gatewayIp,
    required String targetHomeSsid,
    required String targetHomePassword,
    String? customDeviceKey,
    String? apn,
    String? mqttHost,
    int? mqttPort,
  }) async {
    _lastFailure = null;
    _lastProvisionedSwitch = null;
    notifyListeners();

    final result = await _softApUseCase.execute(
      softApSsid: softApSsid,
      softApPassword: softApPassword,
      gatewayIp: gatewayIp,
      targetHomeSsid: targetHomeSsid,
      targetHomePassword: targetHomePassword,
      customDeviceKey: customDeviceKey,
      apn: apn,
      mqttHost: mqttHost,
      mqttPort: mqttPort,
      onProgress: _updateProgress,
    );

    _finalizeResult(result);
    return result;
  }

  Future<Result<SwitchDevice>> startSoundWave({
    required String ssid,
    required String password,
  }) async {
    _lastFailure = null;
    _lastProvisionedSwitch = null;
    notifyListeners();

    final result = await _soundWaveUseCase.execute(
      ssid: ssid,
      password: password,
      onProgress: _updateProgress,
    );

    _finalizeResult(result);
    return result;
  }

  Result<OnboardingPayload> parseQrCodeString(String raw) {
    final res = _onboardingUseCase.parseRaw(raw);
    res.fold(
      onOk: (payload) {
        _parsedOnboarding = payload;
        _lastFailure = null;
      },
      onErr: (failure) {
        _lastFailure = failure;
      },
    );
    notifyListeners();
    return res;
  }

  Future<Result<OnboardingPayload>> scanSingleNfcTag() async {
    final res = await _onboardingUseCase.scanNfcTag();
    res.fold(
      onOk: (payload) {
        _parsedOnboarding = payload;
        _lastFailure = null;
      },
      onErr: (failure) {
        _lastFailure = failure;
      },
    );
    notifyListeners();
    return res;
  }

  Future<void> cancelActiveProvisioning() async {
    await _quickPairingUseCase.cancel();
    await _soundWaveUseCase.cancel();
    await _softApUseCase.releaseHotspotConnection();
    _progress = const ProvisioningProgress(
      stage: ProvisioningStage.idle,
      message: 'Provisioning cancelled.',
      progressFraction: 0.0,
    );
    notifyListeners();
  }

  Future<void> releaseTemporaryHotspot() async {
    await _softApUseCase.releaseHotspotConnection();
  }

  void _updateProgress(ProvisioningProgress next) {
    _progress = next;
    notifyListeners();
  }

  void _finalizeResult(Result<SwitchDevice> result) {
    result.fold(
      onOk: (device) {
        _lastProvisionedSwitch = device;
        _lastFailure = null;
      },
      onErr: (failure) {
        _lastFailure = failure;
        if (_progress.stage != ProvisioningStage.failedRecommendCompatibleAp) {
          _progress = ProvisioningProgress(
            stage: ProvisioningStage.failed,
            message: failure.toString(),
            progressFraction: _progress.progressFraction,
          );
        }
      },
    );
    notifyListeners();
  }
}
