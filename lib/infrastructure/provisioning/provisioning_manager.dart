import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../application/controllers/switch_fleet_controller.dart';
import '../../application/diagnostics/provisioning_diagnostic_logger.dart';
import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/device_configuration_state.dart';
import '../../domain/entities/discovered_candidate.dart';
import '../../domain/entities/platform_device.dart';
import '../../domain/entities/provisioning_credentials.dart';
import '../../domain/entities/provisioning_machine_state.dart';
import '../../domain/entities/switch_device.dart';
import '../../domain/entities/wifi_network_entities.dart';
import '../../domain/ports/provisioning_strategy.dart';
import '../../domain/repositories/i_ble_provisioning_repository.dart';
import '../../domain/repositories/i_device_vault_repository.dart';
import '../../domain/repositories/i_lan_switch_repository.dart';
import '../../domain/repositories/i_smartconfig_repository.dart';
import '../../domain/repositories/i_softap_provisioning_repository.dart';
import '../../presentation/l10n/presentation_labels.dart';
import '../api/iot_api_client.dart';
import '../ble/ble_gatt_provisioning_adapter.dart';
import '../lan/mdns_zeroconf_lan_adapter.dart';
import '../storage/saved_wifi_credential_store.dart';
import '../storage/secure_device_vault_adapter.dart';
import '../wifi/native_wifi_scanner_adapter.dart';

/// Strategy 1: BLE Proximity Provisioning (Schema A, Schema B, `0xFFF0`, `0xBBB0`).
final class BleProvisioningStrategy implements IProvisioningStrategy {
  BleProvisioningStrategy(this._bleRepository);

  final IBleProvisioningRepository _bleRepository;

  IBleProvisioningRepository get bleRepository => _bleRepository;

  @override
  ProvisioningMethodId get methodId => ProvisioningMethodId.bleQuickPair;

  @override
  bool get isSupportedOnCurrentPlatform => !kIsWeb;

  @override
  Future<Result<List<DiscoveredCandidate>>> discoverCandidates({
    Duration timeout = const Duration(seconds: 6),
  }) {
    return _bleRepository.scanProvisionableDevices(timeout: timeout);
  }

  @override
  Future<Result<DiscoveredCandidate>> transferCredentials({
    required ProvisioningRequestContext context,
    required Map<String, dynamic> transportBundle,
    required OnboardingStageCallback onStageChanged,
  }) async {
    var target = context.targetCandidate;
    if (target == null) {
      onStageChanged(OnboardingVisualStage.searching);
      final scanRes = await _bleRepository.scanProvisionableDevices(
        timeout: const Duration(seconds: 6),
      );
      if (scanRes case Err(:final failure)) {
        return Err(failure);
      }
      final list = scanRes.valueOrNull ?? const <DiscoveredCandidate>[];
      if (list.isEmpty) {
        return const Err(
          TimeoutFailure(
            'No se detectaron dispositivos cercanos.',
            recoveryHint:
                'Acerca tu teléfono al dispositivo y verifica que esté encendido.',
          ),
        );
      }
      target = list.first;
    }

    onStageChanged(OnboardingVisualStage.deviceFound, candidate: target);
    onStageChanged(OnboardingVisualStage.connecting, candidate: target);
    onStageChanged(OnboardingVisualStage.configuringWifi, candidate: target);

    final creds = ProvisioningCredentials(
      ssid: context.wifiSsid,
      password: context.wifiPassword,
      deviceKey: (transportBundle['devicekey'] ?? '').toString(),
      selfApiKey: (transportBundle['apikey'] ?? '').toString(),
      serverName: (transportBundle['server'] ?? '127.0.0.1').toString(),
      serverPort: (transportBundle['port'] is int)
          ? transportBundle['port'] as int
          : int.tryParse((transportBundle['port'] ?? '1883').toString()) ??
              1883,
      mqttHost: transportBundle['mqttHost']?.toString(),
      mqttPort: (transportBundle['mqttPort'] is int)
          ? transportBundle['mqttPort'] as int
          : null,
      bindToken:
          (transportBundle['bind_token'] ?? transportBundle['bindToken'])
              ?.toString(),
      apn: context.cellularApn,
      apnUser: context.cellularApnUser,
      apnPassword: context.cellularApnPassword,
      emergencyPhone: context.emergencyPhone,
    );

    onStageChanged(OnboardingVisualStage.sendingCredentials, candidate: target);

    final bleAdapter = _bleRepository;
    if (bleAdapter is BleGattProvisioningAdapter) {
      return bleAdapter.provisionOverBleWithCustomPayload(
        candidate: target,
        credentials: creds,
        prebuiltSchemaAJson: transportBundle['bleSchemaAJson']?.toString(),
        prebuiltSchemaBJson: transportBundle['bleSchemaBJson']?.toString(),
        onDeviceConnectingWifi: () {
          onStageChanged(
            OnboardingVisualStage.awaitingConnection,
            candidate: target,
          );
        },
      );
    }

    return _bleRepository.provisionOverBleGatt(
      candidate: target,
      credentials: creds,
    );
  }

  @override
  Future<void> cancel() => _bleRepository.stopScan();
}

/// Strategy 2: Wi-Fi Hotspot (SoftAP `192.168.4.1` & `10.10.7.1`).
final class SoftApProvisioningStrategy implements IProvisioningStrategy {
  SoftApProvisioningStrategy(this._softApRepository);

  final ISoftApProvisioningRepository _softApRepository;

  ISoftApProvisioningRepository get softApRepository => _softApRepository;

  @override
  ProvisioningMethodId get methodId => ProvisioningMethodId.wifiHotspot;

  @override
  bool get isSupportedOnCurrentPlatform => !kIsWeb;

  @override
  Future<Result<List<DiscoveredCandidate>>> discoverCandidates({
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final res = await _softApRepository.fetchSoftApDeviceIdentity();
    return res.fold(
      onOk: (c) => Ok(<DiscoveredCandidate>[c]),
      onErr: (f) => Err(f),
    );
  }

  @override
  Future<Result<DiscoveredCandidate>> transferCredentials({
    required ProvisioningRequestContext context,
    required Map<String, dynamic> transportBundle,
    required OnboardingStageCallback onStageChanged,
  }) async {
    onStageChanged(OnboardingVisualStage.connecting);
    if (context.hotspotSsid != null && context.hotspotSsid!.trim().isNotEmpty) {
      final assoc = await _softApRepository.connectToDeviceSoftAp(
        softApSsid: context.hotspotSsid!.trim(),
        softApPassword: context.hotspotPassword,
        hotspotSecurityType: context.hotspotSecurityType,
      );
      if (assoc case Err(:final failure)) {
        return Err(failure);
      }
    }

    final identityRes = await _softApRepository.fetchSoftApDeviceIdentity(
      gatewayIp: context.manualHost ?? '192.168.4.1',
    );
    if (identityRes case Err(:final failure)) {
      await _softApRepository.restoreHomeWifiConnection();
      return Err(failure);
    }
    final candidate = identityRes.valueOrNull!;
    onStageChanged(OnboardingVisualStage.deviceFound, candidate: candidate);
    onStageChanged(OnboardingVisualStage.configuringWifi, candidate: candidate);

    if (candidate.inspection?.credentialMode == DeviceCredentialMode.apn &&
        (context.cellularApn == null || context.cellularApn!.trim().isEmpty) &&
        context.wifiSsid.trim().isEmpty) {
      await _softApRepository.restoreHomeWifiConnection();
      return const Err(
        ValidationFailure(
          'Ingresa o selecciona el APN del operador celular para configurar este dispositivo.',
        ),
      );
    }

    final creds = ProvisioningCredentials(
      ssid: context.wifiSsid,
      password: context.wifiPassword,
      deviceKey: (transportBundle['devicekey'] ?? '').toString(),
      selfApiKey: (transportBundle['apikey'] ?? '').toString(),
      serverName: (transportBundle['server'] ?? '127.0.0.1').toString(),
      serverPort: (transportBundle['port'] is int)
          ? transportBundle['port'] as int
          : int.tryParse((transportBundle['port'] ?? '1883').toString()) ??
              1883,
      mqttHost: transportBundle['mqttHost']?.toString(),
      mqttPort: (transportBundle['mqttPort'] is int)
          ? transportBundle['mqttPort'] as int
          : null,
      bindToken:
          (transportBundle['bind_token'] ?? transportBundle['bindToken'])
              ?.toString(),
      apn: context.cellularApn,
      apnUser: context.cellularApnUser,
      apnPassword: context.cellularApnPassword,
      emergencyPhone: context.emergencyPhone,
    );

    onStageChanged(
      OnboardingVisualStage.sendingCredentials,
      candidate: candidate,
    );
    final postRes = await _softApRepository.postSoftApCredentials(
      credentials: creds,
      gatewayIp: candidate.ipAddress ?? '192.168.4.1',
    );
    await _softApRepository.restoreHomeWifiConnection();

    return postRes.fold(
      onOk: (_) => Ok(candidate),
      onErr: Err.new,
    );
  }

  @override
  Future<void> cancel() async {
    await _softApRepository.restoreHomeWifiConnection();
  }
}

/// Strategy 3: Wireless Broadcast (SmartConfig / AirKiss on 2.4 GHz Wi-Fi).
final class SmartConfigProvisioningStrategy implements IProvisioningStrategy {
  SmartConfigProvisioningStrategy(this._smartConfigRepository);

  final ISmartConfigRepository _smartConfigRepository;

  @override
  ProvisioningMethodId get methodId =>
      ProvisioningMethodId.smartConfigBroadcast;

  @override
  bool get isSupportedOnCurrentPlatform => !kIsWeb;

  @override
  Future<Result<List<DiscoveredCandidate>>> discoverCandidates({
    Duration timeout = const Duration(seconds: 6),
  }) async {
    return const Ok(<DiscoveredCandidate>[]);
  }

  @override
  Future<Result<DiscoveredCandidate>> transferCredentials({
    required ProvisioningRequestContext context,
    required Map<String, dynamic> transportBundle,
    required OnboardingStageCallback onStageChanged,
  }) async {
    onStageChanged(OnboardingVisualStage.connecting);
    onStageChanged(OnboardingVisualStage.configuringWifi);
    final wifiCtx = await _smartConfigRepository.readActiveWifiContext();
    final ctxVal = wifiCtx.valueOrNull;

    final creds = ProvisioningCredentials(
      ssid: context.wifiSsid,
      password: context.wifiPassword,
      bssid: context.wifiBssid ?? ctxVal?.bssid,
      deviceKey: (transportBundle['devicekey'] ?? '').toString(),
      selfApiKey: (transportBundle['apikey'] ?? '').toString(),
    );

    onStageChanged(OnboardingVisualStage.sendingCredentials);
    final broadcastRes = await _smartConfigRepository.broadcastSmartConfig(
      credentials: creds,
      localIpv4: ctxVal?.localIpv4,
      timeout: const Duration(seconds: 32),
    );

    return broadcastRes.fold(
      onOk: (c) {
        final sanitized = DiscoveredCandidate(
          id: c.id,
          displayName: PresentationLabels.sanitizeCandidateName(
            c.displayName,
            c.id,
          ),
          transport: c.transport,
          ipAddress: c.ipAddress,
          port: c.port ?? 8081,
          macOrBssid: c.macOrBssid,
          model: c.model == 'PSC-B67-GL' ? 'Smart Switch' : c.model,
          firmwareVersion: c.firmwareVersion,
        );
        onStageChanged(OnboardingVisualStage.deviceFound, candidate: sanitized);
        return Ok(sanitized);
      },
      onErr: Err.new,
    );
  }

  @override
  Future<void> cancel() => _smartConfigRepository.stopSmartConfig();
}

/// Strategy 4: Local Network Discovery & Adoption.
final class LocalNetworkProvisioningStrategy implements IProvisioningStrategy {
  LocalNetworkProvisioningStrategy(this._lanRepository);

  final ILanSwitchRepository _lanRepository;

  ILanSwitchRepository get lanRepository => _lanRepository;

  @override
  ProvisioningMethodId get methodId => ProvisioningMethodId.localNetworkSync;

  @override
  bool get isSupportedOnCurrentPlatform => !kIsWeb;

  @override
  Future<Result<List<DiscoveredCandidate>>> discoverCandidates({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final res = await _lanRepository.discoverMdnsSwitches(
      knownKeysByDeviceId: const <String, String>{},
      timeout: timeout,
    );
    final mdnsAdapter =
        _lanRepository is MdnsZeroconfLanAdapter ? _lanRepository : null;

    return res.fold(
      onOk: (switches) => Ok(
        switches
            .map(
              (sw) => DiscoveredCandidate(
                id: sw.deviceId,
                displayName: PresentationLabels.sanitizeCandidateName(
                  sw.name,
                  sw.deviceId,
                ),
                transport: CandidateTransport.mdnsLan,
                ipAddress: sw.hostIp,
                port: sw.port,
                model: sw.model == 'PSC-B67-GL' ? 'Smart Switch' : sw.model,
                firmwareVersion: sw.firmwareVersion,
                inspection: mdnsAdapter?.lastInspectionFor(sw.deviceId) ??
                    DeviceStateInspection(
                      status: DeviceConfigurationStatus.wifiConnected,
                      hasWifiCredentials: true,
                      wifiConnected: true,
                      configuredSsid: sw.ssid,
                      compatibleMethods:
                          DeviceStateInspection.resolveCompatibleMethods(
                        model: sw.model,
                      ),
                    ),
              ),
            )
            .toList(),
      ),
      onErr: Err.new,
    );
  }

  @override
  Future<Result<DiscoveredCandidate>> transferCredentials({
    required ProvisioningRequestContext context,
    required Map<String, dynamic> transportBundle,
    required OnboardingStageCallback onStageChanged,
  }) async {
    var target = context.targetCandidate;
    if (target == null) {
      onStageChanged(OnboardingVisualStage.searching);
      final foundRes = await discoverCandidates();
      if (foundRes case Err(:final failure)) return Err(failure);
      final list = foundRes.valueOrNull ?? const <DiscoveredCandidate>[];
      if (list.isEmpty) {
        return const Err(
          TimeoutFailure(
            'No se detectaron equipos disponibles en tu red local.',
          ),
        );
      }
      target = list.first;
    }

    onStageChanged(OnboardingVisualStage.deviceFound, candidate: target);
    onStageChanged(OnboardingVisualStage.connecting, candidate: target);
    onStageChanged(OnboardingVisualStage.configuringWifi, candidate: target);
    onStageChanged(OnboardingVisualStage.sendingCredentials, candidate: target);

    final lanAdapter = _lanRepository;
    if (lanAdapter is MdnsZeroconfLanAdapter &&
        target.ipAddress != null &&
        target.ipAddress!.isNotEmpty) {
      final serverHost =
          (transportBundle['mqttHost'] ?? transportBundle['server'] ?? '')
              .toString();
      if (serverHost.isNotEmpty) {
        await lanAdapter.pushBrokerConfigToLanDevice(
          hostIp: target.ipAddress!,
          port: target.port ?? 8081,
          deviceId: target.id,
          currentDeviceKey: (transportBundle['devicekey'] ?? '').toString(),
          selfApiKey: (transportBundle['apikey'] ?? '').toString(),
          configPayload: <String, dynamic>{
            'mqtt_broker': serverHost,
            'server': serverHost,
            'mqtt_port':
                transportBundle['mqttPort'] ?? transportBundle['port'] ?? 1883,
            'port':
                transportBundle['mqttPort'] ?? transportBundle['port'] ?? 1883,
            'apikey': transportBundle['apikey'] ?? '',
            'account': transportBundle['apikey'] ?? '',
            'devicekey': transportBundle['devicekey'] ?? '',
            if (transportBundle['bindToken'] != null)
              'bind_token': transportBundle['bindToken'],
            if (context.wifiSsid.trim().isNotEmpty) ...<String, dynamic>{
              'ssid': context.wifiSsid.trim(),
              'password': context.wifiPassword,
            },
          },
        );
      }
    }

    return Ok(target);
  }

  @override
  Future<void> cancel() async {}
}

/// Strategy 5: Manual Device ID / Security Claim Code (Cellular & Pre-flashed hardware).
final class ManualClaimProvisioningStrategy implements IProvisioningStrategy {
  const ManualClaimProvisioningStrategy();

  @override
  ProvisioningMethodId get methodId => ProvisioningMethodId.manualClaimCode;

  @override
  bool get isSupportedOnCurrentPlatform => true;

  @override
  Future<Result<List<DiscoveredCandidate>>> discoverCandidates({
    Duration timeout = const Duration(seconds: 2),
  }) async {
    return const Ok(<DiscoveredCandidate>[]);
  }

  @override
  Future<Result<DiscoveredCandidate>> transferCredentials({
    required ProvisioningRequestContext context,
    required Map<String, dynamic> transportBundle,
    required OnboardingStageCallback onStageChanged,
  }) async {
    final id = (context.manualDeviceId ?? '').trim();
    if (id.isEmpty) {
      return const Err(
        ValidationFailure('Ingresa el identificador del dispositivo.'),
      );
    }
    final candidate = DiscoveredCandidate(
      id: id,
      displayName: context.customDeviceName?.trim().isNotEmpty == true
          ? context.customDeviceName!.trim()
          : PresentationLabels.sanitizeCandidateName('', id),
      transport: CandidateTransport.qrOrNfc,
    );
    onStageChanged(OnboardingVisualStage.deviceFound, candidate: candidate);
    onStageChanged(OnboardingVisualStage.connecting, candidate: candidate);
    onStageChanged(OnboardingVisualStage.sendingCredentials,
        candidate: candidate);
    return Ok(candidate);
  }

  @override
  Future<void> cancel() async {}
}

final class _PendingCloudRegistration {
  const _PendingCloudRegistration({
    required this.candidate,
    required this.method,
    required this.wifiSsid,
    this.customDeviceName,
    this.roomName,
  });

  final DiscoveredCandidate candidate;
  final ProvisioningMethodId method;
  final String wifiSsid;
  final String? customDeviceName;
  final String? roomName;
}

/// Unified `ProvisioningManager` orchestrating all [IProvisioningStrategy] implementations,
/// native Wi-Fi scanning, encrypted per-account Wi-Fi credential persistence,
/// verifiable device configuration state detection, concurrency locking, and
/// both the 25-state `ProvisioningMachineState` and 11-state `OnboardingVisualStage`.
final class ProvisioningManager extends ChangeNotifier {
  ProvisioningManager({
    required IotApiClient apiClient,
    required List<IProvisioningStrategy> strategies,
    IWifiScannerService? wifiScanner,
    ISavedWifiCredentialStore? credentialStore,
    IDeviceVaultRepository? deviceVault,
    SwitchFleetController? localSwitchController,
    ProvisioningDiagnosticLogger? diagnosticLogger,
    this.onlinePollAttempts = 8,
    this.onlinePollInterval = const Duration(milliseconds: 1200),
  })  : _apiClient = apiClient,
        _strategiesByMethod = <ProvisioningMethodId, IProvisioningStrategy>{
          for (final s in strategies) s.methodId: s,
        },
        _wifiScanner = wifiScanner ?? NativeWifiScannerAdapter(),
        _credentialStore = credentialStore ?? SavedWifiCredentialStore(),
        _deviceVault = deviceVault,
        _localSwitchController = localSwitchController,
        _logger = diagnosticLogger ?? ProvisioningDiagnosticLogger() {
    final activeSession = _apiClient.activeSession;
    if (activeSession != null && activeSession.userId.isNotEmpty) {
      _credentialStore.bindAccountSession(
        tenantId: activeSession.tenantId,
        userId: activeSession.userId,
      );
      if (_deviceVault case final IAccountScopedDeviceVault scoped) {
        scoped.bindNamespace(
          '${activeSession.tenantId}_${activeSession.userId}',
        );
      }
    }
  }

  final IotApiClient _apiClient;
  final Map<ProvisioningMethodId, IProvisioningStrategy> _strategiesByMethod;
  final IWifiScannerService _wifiScanner;
  final ISavedWifiCredentialStore _credentialStore;
  final IDeviceVaultRepository? _deviceVault;
  final SwitchFleetController? _localSwitchController;
  final ProvisioningDiagnosticLogger _logger;
  final int onlinePollAttempts;
  final Duration onlinePollInterval;

  OnboardingVisualStage _stage = OnboardingVisualStage.idle;
  ProvisioningMachineState _machineState = ProvisioningMachineState.idle;
  final List<ProvisioningMachineState> _machineStateHistory =
      <ProvisioningMachineState>[ProvisioningMachineState.idle];

  List<DiscoveredCandidate> _candidates = const <DiscoveredCandidate>[];
  DiscoveredCandidate? _activeCandidate;
  DeviceStateInspection? _activeInspection;
  ProvisioningMethodId _recommendedMethod = ProvisioningMethodId.bleQuickPair;

  WifiEnvironmentSnapshot? _wifiEnvironment;
  List<ScannedWifiNetwork> _availableWifiNetworks =
      const <ScannedWifiNetwork>[];
  List<ScannedWifiNetwork> _detectedHotspotNetworks =
      const <ScannedWifiNetwork>[];
  List<SavedWifiProfile> _savedWifiProfiles = const <SavedWifiProfile>[];
  bool _wifiScanSupported = false;
  bool _wifiScanThrottled = false;
  bool _isScanningWifi = false;
  bool _isDiscoveringDevices = false;

  PlatformDevice? _lastAddedDevice;
  AppFailure? _lastFailure;
  _PendingCloudRegistration? _pendingCloudRegistration;

  bool _cancelled = false;
  bool _sessionInFlight = false;
  bool _discoveryInFlight = false;
  final Set<String> _provisioningChipIds = <String>{};

  OnboardingVisualStage get stage => _stage;
  ProvisioningMachineState get machineState => _machineState;
  List<ProvisioningMachineState> get machineStateHistory =>
      List<ProvisioningMachineState>.unmodifiable(_machineStateHistory);

  List<DiscoveredCandidate> get candidates => _candidates;
  DiscoveredCandidate? get activeCandidate => _activeCandidate;
  DeviceStateInspection? get activeInspection => _activeInspection;
  DeviceOnboardingCase? get activeOnboardingCase =>
      _activeInspection?.onboardingCase;
  ProvisioningMethodId get recommendedMethod => _recommendedMethod;

  WifiEnvironmentSnapshot? get wifiEnvironment => _wifiEnvironment;
  List<ScannedWifiNetwork> get availableWifiNetworks => _availableWifiNetworks;
  List<ScannedWifiNetwork> get detectedHotspotNetworks =>
      _detectedHotspotNetworks;
  List<SavedWifiProfile> get savedWifiProfiles => _savedWifiProfiles;
  bool get wifiScanSupported => _wifiScanSupported;
  bool get wifiScanThrottled => _wifiScanThrottled;
  bool get isScanningWifi => _isScanningWifi;
  bool get isDiscoveringDevices => _isDiscoveringDevices;
  bool get hasPendingBackendRegistration => _pendingCloudRegistration != null;

  PlatformDevice? get lastAddedDevice => _lastAddedDevice;
  AppFailure? get lastFailure => _lastFailure;
  List<ProvisioningDiagnosticEntry> get diagnosticLogs => _logger.entries;
  IWifiScannerService get wifiScanner => _wifiScanner;
  ISavedWifiCredentialStore get credentialStore => _credentialStore;

  bool get isBusy =>
      _sessionInFlight ||
      (_stage != OnboardingVisualStage.idle &&
          _stage != OnboardingVisualStage.deviceAdded &&
          _stage != OnboardingVisualStage.pairingError &&
          _stage != OnboardingVisualStage.timeout &&
          _stage != OnboardingVisualStage.alreadyBound);

  IProvisioningStrategy? strategyFor(ProvisioningMethodId method) =>
      _strategiesByMethod[method];

  /// Binds the encrypted Wi-Fi credential store to the currently authenticated user.
  Future<void> bindAccountSession({
    required String tenantId,
    required String userId,
  }) async {
    _credentialStore.bindAccountSession(tenantId: tenantId, userId: userId);
    if (_deviceVault case final IAccountScopedDeviceVault scoped) {
      scoped.bindNamespace('${tenantId}_$userId');
    }
    _savedWifiProfiles = await _credentialStore.listSavedProfiles();
    notifyListeners();
  }

  /// Isolates and unbinds saved Wi-Fi credentials when the user signs out.
  Future<void> unbindAccountSession({bool wipeStoredVault = false}) async {
    await _credentialStore.unbindAccountSession(
      wipeStoredVault: wipeStoredVault,
    );
    if (_deviceVault case final IAccountScopedDeviceVault scoped) {
      scoped.bindNamespace(null);
    }
    _savedWifiProfiles = const <SavedWifiProfile>[];
    _pendingCloudRegistration = null;
    notifyListeners();
  }

  void _syncSessionScopeFromApiClient() {
    final active = _apiClient.activeSession;
    if (active != null &&
        active.userId.isNotEmpty &&
        _credentialStore.activeScopeKey == null) {
      _credentialStore.bindAccountSession(
        tenantId: active.tenantId,
        userId: active.userId,
      );
    }
  }

  void reset() {
    if (_sessionInFlight) return;
    _cancelled = false;
    _stage = OnboardingVisualStage.idle;
    _machineState = ProvisioningMachineState.idle;
    _machineStateHistory
      ..clear()
      ..add(ProvisioningMachineState.idle);
    _candidates = const <DiscoveredCandidate>[];
    _activeCandidate = null;
    _activeInspection = null;
    _recommendedMethod = ProvisioningMethodId.bleQuickPair;
    _lastAddedDevice = null;
    _lastFailure = null;
    notifyListeners();
  }

  /// Scans available Wi-Fi networks, separates temporary device hotspots (`VESIS-*`),
  /// respects Android scan throttling, and reloads saved Wi-Fi profiles.
  Future<WifiScanOutcome> refreshWifiNetworks({
    bool forceRefresh = false,
    bool requestPermissionsIfNeeded = false,
  }) async {
    _syncSessionScopeFromApiClient();
    _isScanningWifi = true;
    notifyListeners();

    try {
      var env = await _wifiScanner.getEnvironment();
      _wifiEnvironment = env;

      if (!env.wifiEnabled) {
        _wifiScanSupported = env.scanSupported;
        _availableWifiNetworks = const <ScannedWifiNetwork>[];
        _detectedHotspotNetworks = const <ScannedWifiNetwork>[];
        _savedWifiProfiles = await _credentialStore.listSavedProfiles();
        if (!_sessionInFlight) {
          _lastFailure = const WifiDisabledFailure(
            'El Wi-Fi está desactivado en tu teléfono.',
            recoveryHint:
                'Activa el Wi-Fi para detectar las redes disponibles.',
          );
          _setMachineState(ProvisioningMachineState.wifiDisabled);
          _logger.error(
            ProvisioningMachineState.wifiDisabled,
            'WiFi scan skipped because Wi-Fi radio is disabled',
            reason: 'wifi_disabled',
            recoveryAction: 'Enable Wi-Fi in system settings',
          );
        }
        return WifiScanOutcome(
          networks: const <ScannedWifiNetwork>[],
          scanSupported: env.scanSupported,
          wifiEnabled: false,
          locationServiceEnabled: env.locationServiceEnabled,
          permissionGranted: env.hasFineLocationPermission,
        );
      }

      if (requestPermissionsIfNeeded &&
          env.scanSupported &&
          (!env.hasFineLocationPermission || !env.hasNearbyWifiPermission)) {
        final granted = await _wifiScanner.requestWifiScanPermissions();
        env = await _wifiScanner.getEnvironment();
        _wifiEnvironment = env;
        if (!granted && !env.hasFineLocationPermission && !_sessionInFlight) {
          _lastFailure = const PermissionFailure(
            'Permiso de ubicación requerido para detectar redes Wi-Fi.',
            recoveryHint: 'Concede el permiso de ubicación cercana en Ajustes.',
          );
          _setMachineState(ProvisioningMachineState.permissionRequired);
        }
      }

      final outcome = await _wifiScanner.scanNetworks(
        forceRefresh: forceRefresh,
      );
      _wifiScanSupported = outcome.scanSupported;
      _wifiScanThrottled = outcome.throttled;

      final routers = <ScannedWifiNetwork>[];
      final hotspots = <ScannedWifiNetwork>[];
      for (final net in outcome.networks) {
        if (net.isDeviceHotspot) {
          hotspots.add(net);
        } else {
          routers.add(net);
        }
      }

      // Ensure active connected Wi-Fi (if not a device hotspot) is always represented first
      final currentSsid = env.currentSsid;
      if (currentSsid != null &&
          currentSsid.isNotEmpty &&
          !routers.any((r) => r.ssid == currentSsid)) {
        final probe = ScannedWifiNetwork(
          ssid: currentSsid,
          bssid: env.currentBssid,
          bssids: env.currentBssid != null
              ? <String>[env.currentBssid!]
              : const <String>[],
          rssi: env.currentRssi,
          frequencyMhz: env.currentFrequencyMhz,
          securityType: WifiSecurityType.wpa2,
          is24Ghz: !env.currentLooks5Ghz,
          is5Ghz: env.currentLooks5Ghz,
          isConnected: true,
        );
        if (probe.isDeviceHotspot) {
          hotspots.insert(0, probe);
        } else {
          routers.insert(0, probe);
        }
      }

      _availableWifiNetworks = routers;
      _detectedHotspotNetworks = hotspots;
      _savedWifiProfiles = await _credentialStore.listSavedProfiles();
      return outcome;
    } finally {
      _isScanningWifi = false;
      notifyListeners();
    }
  }

  /// Looks up saved encrypted credentials for [ssid] without logging or exposing secrets.
  Future<ResolvedWifiCredential?> resolveSavedCredentialFor({
    required String ssid,
    WifiSecurityType? securityType,
    String? bssid,
  }) async {
    _syncSessionScopeFromApiClient();
    final cleanSsid = ssid.trim();
    if (cleanSsid.isEmpty) return null;
    _logger.info(_machineState, 'WiFi network selected: $cleanSsid');
    final found = await _credentialStore.findCredential(
      ssid: cleanSsid,
      securityType: securityType,
      bssid: bssid,
    );
    if (found != null) {
      _logger.info(_machineState, 'Credentials available');
    }
    return found;
  }

  Future<SavedWifiProfile> saveOrUpdateWifiCredential({
    required String ssid,
    required String password,
    required WifiSecurityType securityType,
    String? bssid,
    bool isHidden = false,
  }) async {
    _syncSessionScopeFromApiClient();
    final saved = await _credentialStore.saveOrUpdateCredential(
      ssid: ssid,
      password: password,
      securityType: securityType,
      bssid: bssid,
      isHidden: isHidden,
    );
    _savedWifiProfiles = await _credentialStore.listSavedProfiles();
    notifyListeners();
    return saved;
  }

  Future<void> deleteSavedWifiProfile(String profileId) async {
    _syncSessionScopeFromApiClient();
    await _credentialStore.deleteProfile(profileId);
    _savedWifiProfiles = await _credentialStore.listSavedProfiles();
    notifyListeners();
  }

  /// Full automatic onboarding initialization when the user opens "Add Device":
  /// 1. Scans available Wi-Fi networks & loads remembered encrypted credentials.
  /// 2. Discovers nearby devices across BLE Quick Pairing, LAN, and SoftAP beacons.
  /// 3. Queries verifiable device configuration state and selects:
  ///    - `Case A` (`unconfigured`) -> automatic `QuickPairing`!
  ///    - `Case B` (`configured`) -> `MethodSelection` with compatible methods.
  ///    - `Case C` (`configured_disconnected` / `connection_failed`) -> `RecoveryReconfiguration` without factory reset.
  ///    - `Case D` (`unknown`) -> controlled inspection & guided method selection.
  Future<void> initializeSmartOnboardingSession({
    bool requestPermissions = true,
    Duration discoveryTimeout = const Duration(seconds: 4),
  }) async {
    if (_sessionInFlight || _discoveryInFlight) return;
    _discoveryInFlight = true;
    _isDiscoveringDevices = true;
    _cancelled = false;
    _lastFailure = null;
    notifyListeners();

    try {
      await refreshWifiNetworks(
        forceRefresh: false,
        requestPermissionsIfNeeded: requestPermissions,
      );
      if (_cancelled) return;
      if (_machineState == ProvisioningMachineState.wifiDisabled &&
          _wifiEnvironment?.bluetoothEnabled != true) {
        return;
      }

      await _discoverAndClassifyInternal(timeout: discoveryTimeout);
    } finally {
      _discoveryInFlight = false;
      _isDiscoveringDevices = false;
      notifyListeners();
    }
  }

  Future<void> discoverAndClassifyNearbyDevice({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    if (_sessionInFlight || _discoveryInFlight) return;
    _discoveryInFlight = true;
    _isDiscoveringDevices = true;
    _cancelled = false;
    _lastFailure = null;
    notifyListeners();

    try {
      await _discoverAndClassifyInternal(timeout: timeout);
    } finally {
      _discoveryInFlight = false;
      _isDiscoveringDevices = false;
      notifyListeners();
    }
  }

  Future<void> _discoverAndClassifyInternal({
    required Duration timeout,
  }) async {
    _setMachineState(ProvisioningMachineState.discovering);
    _logger.info(
      ProvisioningMachineState.discovering,
      'Discovering nearby devices...',
    );

    final env = await _wifiScanner.getEnvironment();
    _wifiEnvironment = env;
    final bleStrategy = _strategiesByMethod[ProvisioningMethodId.bleQuickPair];
    final lanStrategy =
        _strategiesByMethod[ProvisioningMethodId.localNetworkSync];

    if (!env.wifiEnabled && (!env.bluetoothEnabled || bleStrategy == null)) {
      _lastFailure = const WifiDisabledFailure(
        'El Wi-Fi está desactivado en tu teléfono.',
        recoveryHint: 'Activa el Wi-Fi para configurar el dispositivo.',
      );
      _setMachineState(ProvisioningMachineState.wifiDisabled);
      return;
    }

    final mergedCandidates = <DiscoveredCandidate>[];
    AppFailure? bleFailure;

    if (bleStrategy != null) {
      if (!env.bluetoothEnabled) {
        bleFailure = const BluetoothDisabledFailure(
          'El Bluetooth está desactivado en tu teléfono.',
          recoveryHint:
              'Activa Bluetooth para detectar automáticamente dispositivos nuevos.',
        );
      } else {
        final bleRes = await bleStrategy.discoverCandidates(timeout: timeout);
        if (_cancelled) return;
        bleRes.fold(
          onOk: mergedCandidates.addAll,
          onErr: (f) => bleFailure = f,
        );
      }
    }

    // If no BLE candidate yet, check LAN discovery & detected SoftAP hotspots
    if (mergedCandidates.isEmpty &&
        env.wifiEnabled &&
        lanStrategy != null &&
        !_cancelled) {
      final lanTimeout = timeout > const Duration(seconds: 2)
          ? const Duration(seconds: 2)
          : timeout;
      final lanRes = await lanStrategy.discoverCandidates(timeout: lanTimeout);
      if (lanRes case Ok(:final value)) {
        mergedCandidates.addAll(value);
      }
    }

    if (mergedCandidates.isEmpty &&
        env.wifiEnabled &&
        _detectedHotspotNetworks.isNotEmpty) {
      for (final ap in _detectedHotspotNetworks) {
        final chipId = ap.extractedHotspotChipId ?? ap.ssid;
        final softApFamily =
            DeviceFamilyId.resolve(candidateNameOrSsid: ap.ssid);
        mergedCandidates.add(
          DiscoveredCandidate(
            id: chipId,
            displayName: PresentationLabels.sanitizeCandidateName(
              ap.ssid,
              chipId,
              family: softApFamily,
            ),
            transport: CandidateTransport.softAp,
            rssi: ap.rssi,
            macOrBssid: ap.bssid,
            model: softApFamily != DeviceFamilyId.unknown
                ? softApFamily.canonicalModel
                : BleGattProvisioningAdapter.inferModelFromAdvertisement(
                    ap.ssid,
                    const <String>{},
                  ),
            inspection: DeviceStateInspection(
              status: DeviceConfigurationStatus.provisioningMode,
              deviceFamily: softApFamily,
              deviceCode: softApFamily.code,
              credentialMode: softApFamily.isCellularCapable
                  ? DeviceCredentialMode.apn
                  : DeviceCredentialMode.wifi,
              supportsApn: softApFamily.isCellularCapable,
              accountBound: false,
              inProvisioningMode: true,
              compatibleMethods: DeviceStateInspection.resolveCompatibleMethods(
                family: softApFamily,
              ),
            ),
          ),
        );
      }
    }

    if (_cancelled) return;

    if (mergedCandidates.isEmpty) {
      if (!env.wifiEnabled) {
        _lastFailure = const WifiDisabledFailure(
          'El Wi-Fi está desactivado en tu teléfono.',
          recoveryHint: 'Activa el Wi-Fi para configurar el dispositivo.',
        );
        _setMachineState(ProvisioningMachineState.wifiDisabled);
        return;
      }
      if (bleFailure is BluetoothDisabledFailure) {
        _lastFailure = bleFailure;
        _setMachineState(ProvisioningMachineState.bluetoothDisabled);
        _logger.error(
          ProvisioningMachineState.bluetoothDisabled,
          'Nearby discovery blocked because Bluetooth is disabled',
          reason: 'bluetooth_disabled',
          recoveryAction: 'Enable Bluetooth or select Wi-Fi Hotspot Mode',
        );
        return;
      }
      if (bleFailure is PermissionFailure) {
        _lastFailure = bleFailure;
        _setMachineState(ProvisioningMachineState.permissionRequired);
        _logger.error(
          ProvisioningMachineState.permissionRequired,
          'Nearby discovery requires Bluetooth/Location permissions',
          reason: 'permission_denied',
          recoveryAction: 'Grant nearby devices and location permissions',
        );
        return;
      }
      _candidates = const <DiscoveredCandidate>[];
      _activeCandidate = null;
      _activeInspection = null;
      _setMachineState(ProvisioningMachineState.deviceNotFound);
      _logger.info(
        ProvisioningMachineState.deviceNotFound,
        'No nearby devices found during initial scan',
      );
      return;
    }

    _candidates = mergedCandidates;
    var primary = mergedCandidates.first;
    _activeCandidate = primary;
    _setMachineState(ProvisioningMachineState.deviceIdentified);
    _setMachineState(ProvisioningMachineState.checkingConfiguration);

    var inspection = primary.inspection;
    // Perform explicit GATT `0014`/`26a9` state query when inspection wasn't in advertisement,
    // when the device is cellular-capable (to retrieve auto-detected `apn` & `credential_mode`),
    // or when device reports stored credentials (`configured_ssid` & `last_wifi_error`).
    if (primary.transport == CandidateTransport.bleGatt &&
        bleStrategy is BleProvisioningStrategy) {
      final repo = bleStrategy.bleRepository;
      if (repo case final IBleConfigurationInspector inspector
          when inspection == null ||
              inspection.deviceFamily.isCellularCapable ||
              inspection.status != DeviceConfigurationStatus.unconfigured) {
        final inspectRes =
            await inspector.inspectCandidateConfiguration(primary);
        if (inspectRes case Ok(:final value)) {
          inspection = value;
          final resolvedModel = (value.deviceFamily != DeviceFamilyId.unknown &&
                  (primary.model == null ||
                      primary.model!.isEmpty ||
                      primary.model == 'Smart Switch'))
              ? value.deviceFamily.canonicalModel
              : primary.model;
          primary = primary.copyWith(
            model: resolvedModel,
            inspection: value,
          );
          _activeCandidate = primary;
          _candidates = <DiscoveredCandidate>[
            primary,
            ...mergedCandidates.skip(1),
          ];
        }
      }
    }

    final fallbackFamily = DeviceFamilyId.resolve(
      model: primary.model,
      candidateNameOrSsid: primary.displayName,
    );
    inspection ??= DeviceStateInspection(
      status: primary.transport == CandidateTransport.bleGatt
          ? DeviceConfigurationStatus.unconfigured
          : DeviceConfigurationStatus.unknown,
      deviceFamily: fallbackFamily,
      deviceCode: fallbackFamily.code,
      credentialMode: fallbackFamily.isCellularCapable
          ? DeviceCredentialMode.apn
          : DeviceCredentialMode.wifi,
      hasWifiCredentials:
          primary.transport == CandidateTransport.bleGatt ? false : null,
      supportsApn: fallbackFamily.isCellularCapable,
      inProvisioningMode: true,
      compatibleMethods: DeviceStateInspection.resolveCompatibleMethods(
        model: primary.model,
        family: fallbackFamily,
      ),
    );

    if (!env.wifiEnabled && inspection.credentialMode.requiresWifi) {
      _lastFailure = const WifiDisabledFailure(
        'El Wi-Fi está desactivado en tu teléfono.',
        recoveryHint: 'Activa el Wi-Fi para configurar el dispositivo.',
      );
      _setMachineState(ProvisioningMachineState.wifiDisabled);
      return;
    }
    if (!env.wifiEnabled && !inspection.credentialMode.requiresWifi) {
      _lastFailure = null;
    }
    _activeInspection = inspection;

    switch (inspection.onboardingCase) {
      case DeviceOnboardingCase.caseAUnconfiguredAutoQuickPair:
        _recommendedMethod = ProvisioningMethodId.bleQuickPair;
        _setMachineState(ProvisioningMachineState.unconfigured);
        _logger.info(
          ProvisioningMachineState.unconfigured,
          'Device state: Unconfigured',
        );
        _setMachineState(ProvisioningMachineState.quickPairing);
        _logger.info(
          ProvisioningMachineState.quickPairing,
          'Method selected: Quick Pairing',
        );
      case DeviceOnboardingCase.caseBConfiguredSelectMethod:
        _recommendedMethod = inspection.compatibleMethods.isNotEmpty
            ? inspection.compatibleMethods.first
            : ProvisioningMethodId.localNetworkSync;
        _setMachineState(ProvisioningMachineState.configured);
        _logger.info(
          ProvisioningMachineState.configured,
          'Device state: Configured',
        );
        _setMachineState(ProvisioningMachineState.methodSelection);
      case DeviceOnboardingCase.caseCDisconnectedRecovery:
        _recommendedMethod = inspection.compatibleMethods.contains(
                  ProvisioningMethodId.bleQuickPair,
                ) &&
                primary.transport == CandidateTransport.bleGatt
            ? ProvisioningMethodId.bleQuickPair
            : (inspection.compatibleMethods.isNotEmpty
                ? inspection.compatibleMethods.first
                : ProvisioningMethodId.bleQuickPair);
        _setMachineState(ProvisioningMachineState.configured);
        _setMachineState(ProvisioningMachineState.recoveryRequired);
        _setMachineState(ProvisioningMachineState.recoveryReconfiguration);
        _logger.info(
          ProvisioningMachineState.recoveryReconfiguration,
          'Device state: Configured but disconnected (${inspection.status.name}) — offering connectivity recovery',
        );
      case DeviceOnboardingCase.caseDUnknownControlledFallback:
        _recommendedMethod = primary.transport == CandidateTransport.softAp
            ? ProvisioningMethodId.wifiHotspot
            : ProvisioningMethodId.bleQuickPair;
        _setMachineState(ProvisioningMachineState.methodSelection);
        _logger.info(
          ProvisioningMachineState.methodSelection,
          'Device state: Unknown — presenting guided compatible methods',
        );
    }
  }

  Future<Result<List<DiscoveredCandidate>>> scanForDevices(
    ProvisioningMethodId method, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    if (_sessionInFlight) {
      return const Err(
        ValidationFailure('Ya hay una operación de configuración en curso.'),
      );
    }
    final strategy = _strategiesByMethod[method];
    if (strategy == null) {
      return const Err(
        ValidationFailure('Método de vinculación no disponible.'),
      );
    }

    _cancelled = false;
    _lastFailure = null;
    _setStage(OnboardingVisualStage.searching);
    _setMachineState(ProvisioningMachineState.discovering);
    _logger.info(
      ProvisioningMachineState.discovering,
      'Discovering nearby devices...',
    );

    final res = await strategy.discoverCandidates(timeout: timeout);
    if (_cancelled) {
      _setStage(OnboardingVisualStage.idle);
      _setMachineState(ProvisioningMachineState.cancelled);
      return const Ok(<DiscoveredCandidate>[]);
    }

    return res.fold(
      onOk: (list) {
        _candidates = list;
        if (list.isNotEmpty) {
          _activeCandidate = list.first;
          _activeInspection = list.first.inspection;
          _setStage(OnboardingVisualStage.deviceFound);
          _setMachineState(ProvisioningMachineState.deviceIdentified);
        } else {
          _setStage(OnboardingVisualStage.timeout);
          _setMachineState(ProvisioningMachineState.deviceNotFound);
        }
        return Ok(list);
      },
      onErr: (f) {
        _lastFailure = f;
        _setStage(
          f is TimeoutFailure
              ? OnboardingVisualStage.timeout
              : OnboardingVisualStage.pairingError,
        );
        _setMachineState(_mapFailureToMachineState(f));
        return Err(f);
      },
    );
  }

  Future<Result<ProvisioningOutcome>> executeProvisioning(
    ProvisioningRequestContext request,
  ) async {
    // Concurrency guard: prevent overlapping sessions or duplicate calls on the same hardware
    final candidateKey = (request.targetCandidate?.id ??
            request.manualDeviceId ??
            request.hotspotSsid ??
            '')
        .trim()
        .toUpperCase();

    if (_sessionInFlight ||
        (candidateKey.isNotEmpty &&
            _provisioningChipIds.contains(candidateKey))) {
      return const Err(
        ValidationFailure(
          'Ya hay una configuración activa en curso. Espera un momento.',
        ),
      );
    }

    final strategy = _strategiesByMethod[request.method];
    if (strategy == null) {
      const err = ValidationFailure('Método de vinculación no disponible.');
      _lastFailure = err;
      _setStage(OnboardingVisualStage.pairingError);
      return const Err(err);
    }

    _syncSessionScopeFromApiClient();
    _sessionInFlight = true;
    if (candidateKey.isNotEmpty) {
      _provisioningChipIds.add(candidateKey);
    }
    _cancelled = false;
    _lastFailure = null;
    _lastAddedDevice = null;

    try {
      // Scenario 16: Idempotent retry when hardware already connected to Wi-Fi
      // and only cloud registration failed on the previous attempt.
      final pending = _pendingCloudRegistration;
      if (pending != null &&
          pending.method == request.method &&
          (request.targetCandidate == null ||
              request.targetCandidate!.id == pending.candidate.id)) {
        _pendingCloudRegistration = null;
        return await _finalizeCloudRegistration(
          transferredCandidate: pending.candidate,
          resolvedCandidate: pending.candidate,
          request: request,
          preMintedBundle: null,
        );
      }

      // Radio state preconditions
      final env = await _wifiScanner.getEnvironment();
      _wifiEnvironment = env;
      if (request.method == ProvisioningMethodId.bleQuickPair &&
          !env.bluetoothEnabled) {
        return _failWith(
          const BluetoothDisabledFailure(
            'El Bluetooth está desactivado en tu teléfono.',
            recoveryHint:
                'Activa Bluetooth para configurar tu dispositivo automáticamente.',
          ),
        );
      }
      if ((request.method == ProvisioningMethodId.wifiHotspot ||
              request.method == ProvisioningMethodId.smartConfigBroadcast ||
              request.method == ProvisioningMethodId.localNetworkSync) &&
          !env.wifiEnabled) {
        return _failWith(
          const WifiDisabledFailure(
            'El Wi-Fi está desactivado en tu teléfono.',
            recoveryHint:
                'Activa el Wi-Fi para continuar con la configuración.',
          ),
        );
      }

      // Determine candidate & dynamic credential mode (`wifi` | `apn` | `adopt_only` | `wifi_and_apn`)
      final inferredHotspotFamily = (request.hotspotSsid != null &&
              request.hotspotSsid!.trim().isNotEmpty)
          ? DeviceFamilyId.resolve(
              candidateNameOrSsid: request.hotspotSsid!.trim(),
            )
          : DeviceFamilyId.unknown;

      DiscoveredCandidate? resolvedCandidate = request.targetCandidate;
      var effectiveCredMode = request.credentialMode ??
          resolvedCandidate?.inspection?.credentialMode ??
          _activeInspection?.credentialMode;

      // Step 1: Emit standardized `searching` stage & resolve candidate identity early
      // when needed so cellular `apn` / `adopt_only` BLE devices aren't blocked by Wi-Fi checks.
      _setStage(OnboardingVisualStage.searching);
      _setMachineState(ProvisioningMachineState.discovering);

      if (resolvedCandidate == null &&
          request.method == ProvisioningMethodId.bleQuickPair &&
          (effectiveCredMode == null || request.wifiSsid.trim().isNotEmpty || !effectiveCredMode.requiresWifi)) {
        final scan = await strategy.discoverCandidates(
          timeout: const Duration(seconds: 6),
        );
        if (scan case Err(:final failure)) {
          return _failWith(failure);
        }
        final list = scan.valueOrNull ?? const <DiscoveredCandidate>[];
        if (list.isEmpty) {
          return _failWith(
            const TimeoutFailure(
              'No se detectaron dispositivos cercanos.',
              recoveryHint:
                  'Acerca tu teléfono al dispositivo y verifica que su indicador parpadee.',
            ),
          );
        }
        resolvedCandidate = list.first;
        _activeCandidate = resolvedCandidate;
        _activeInspection = resolvedCandidate.inspection;
        _candidates = list;
        effectiveCredMode =
            request.credentialMode ?? resolvedCandidate.inspection?.credentialMode;
        _setStage(OnboardingVisualStage.deviceFound);
        _setMachineState(ProvisioningMachineState.deviceIdentified);
      }

      effectiveCredMode ??= inferredHotspotFamily.isCellularCapable
          ? ((request.cellularApn ?? '').trim().isNotEmpty
              ? DeviceCredentialMode.apn
              : DeviceCredentialMode.adoptOnly)
          : DeviceCredentialMode.wifi;

      // Resolve Wi-Fi SSID & remembered encrypted password when required (or explicitly supplied as optional fallback)
      final requiresWifiCredentials =
          request.method == ProvisioningMethodId.smartConfigBroadcast ||
              ((request.method == ProvisioningMethodId.bleQuickPair ||
                      request.method == ProvisioningMethodId.wifiHotspot) &&
                  effectiveCredMode.requiresWifi);
      final requiresApnCredentials =
          (request.method == ProvisioningMethodId.bleQuickPair ||
                  request.method == ProvisioningMethodId.wifiHotspot) &&
              effectiveCredMode.requiresApn;

      var effectiveSsid = request.wifiSsid.trim();
      var effectivePassword = request.wifiPassword;
      var effectiveSecurity = request.wifiSecurityType;
      final effectiveBssid = request.wifiBssid;

      if (requiresWifiCredentials) {
        if (effectiveSsid.isEmpty &&
            env.currentSsid != null &&
            env.currentSsid!.isNotEmpty) {
          final currentProbe = ScannedWifiNetwork(
            ssid: env.currentSsid!,
            securityType: WifiSecurityType.wpa2,
          );
          if (!currentProbe.isDeviceHotspot) {
            effectiveSsid = env.currentSsid!;
          }
        }
        if (effectiveSsid.isEmpty) {
          return _failWith(
            const ValidationFailure(
              'Selecciona tu red Wi-Fi antes de continuar.',
            ),
          );
        }

        _logger.info(_machineState, 'WiFi network selected: $effectiveSsid');

        if (effectiveSecurity == WifiSecurityType.open) {
          effectivePassword = '';
        } else if (effectivePassword.isEmpty) {
          final saved = await _credentialStore.findCredential(
            ssid: effectiveSsid,
            securityType: effectiveSecurity,
            bssid: effectiveBssid,
          );
          if (saved != null) {
            effectivePassword = saved.password;
            effectiveSecurity ??= saved.profile.securityType;
            _logger.info(_machineState, 'Credentials available');
          }
        }
      } else if (effectiveSsid.isNotEmpty) {
        // Optional backup Wi-Fi explicitly chosen on a cellular/adopt-only device
        if (effectiveSecurity == WifiSecurityType.open) {
          effectivePassword = '';
        } else if (effectivePassword.isEmpty) {
          final saved = await _credentialStore.findCredential(
            ssid: effectiveSsid,
            securityType: effectiveSecurity,
            bssid: effectiveBssid,
          );
          if (saved != null) {
            effectivePassword = saved.password;
            effectiveSecurity ??= saved.profile.securityType;
          }
        }
      } else {
        effectivePassword = '';
      }

      final cleanApn = (request.cellularApn ?? '').trim();
      if (requiresApnCredentials && cleanApn.isEmpty) {
        return _failWith(
          const ValidationFailure(
            'Ingresa o selecciona el APN del operador celular antes de continuar.',
          ),
        );
      }

      if (resolvedCandidate == null &&
          request.method == ProvisioningMethodId.bleQuickPair) {
        final scan = await strategy.discoverCandidates(
          timeout: const Duration(seconds: 6),
        );
        if (scan case Err(:final failure)) {
          return _failWith(failure);
        }
        final list = scan.valueOrNull ?? const <DiscoveredCandidate>[];
        if (list.isEmpty) {
          return _failWith(
            const TimeoutFailure(
              'No se detectaron dispositivos cercanos.',
              recoveryHint:
                  'Acerca tu teléfono al dispositivo y verifica que su indicador parpadee.',
            ),
          );
        }
        resolvedCandidate = list.first;
        _activeCandidate = resolvedCandidate;
        _activeInspection = resolvedCandidate.inspection;
        _candidates = list;
        _setStage(OnboardingVisualStage.deviceFound);
        _setMachineState(ProvisioningMachineState.deviceIdentified);
      } else if (resolvedCandidate == null &&
          request.method == ProvisioningMethodId.localNetworkSync) {
        final disc = await strategy.discoverCandidates(
          timeout: const Duration(seconds: 4),
        );
        if (disc case Ok(:final value) when value.isNotEmpty) {
          resolvedCandidate = value.first;
          _activeCandidate = resolvedCandidate;
          _activeInspection = resolvedCandidate.inspection;
          _setStage(OnboardingVisualStage.deviceFound);
          _setMachineState(ProvisioningMachineState.deviceIdentified);
        }
      } else if (resolvedCandidate == null &&
          request.method == ProvisioningMethodId.wifiHotspot &&
          (request.hotspotSsid == null ||
              request.hotspotSsid!.trim().isEmpty)) {
        // User may already be connected manually to the device's SoftAP
        final disc = await strategy.discoverCandidates(
          timeout: const Duration(seconds: 4),
        );
        if (disc case Ok(:final value) when value.isNotEmpty) {
          resolvedCandidate = value.first;
          _activeCandidate = resolvedCandidate;
          _activeInspection = resolvedCandidate.inspection;
          _setStage(OnboardingVisualStage.deviceFound);
          _setMachineState(ProvisioningMachineState.deviceIdentified);
        }
      } else if (resolvedCandidate != null) {
        _activeCandidate = resolvedCandidate;
        _activeInspection = resolvedCandidate.inspection ?? _activeInspection;
        _setStage(OnboardingVisualStage.deviceFound);
        _setMachineState(ProvisioningMachineState.deviceIdentified);
      }

      if (_cancelled) {
        return _failWith(const CancelledFailure());
      }

      // Extract ChipId from hotspot SSID (`VESIS-B81B05BBBC2C` -> `B81B05BBBC2C`)
      // BEFORE binding to the no-Internet SoftAP so cloud credentials can be minted while online!
      final hotspotExtractedChipId = (request.hotspotSsid != null &&
              request.hotspotSsid!.trim().isNotEmpty)
          ? ScannedWifiNetwork(
              ssid: request.hotspotSsid!.trim(),
              securityType: WifiSecurityType.open,
            ).extractedHotspotChipId
          : null;

      final initialChipId = resolvedCandidate?.id ??
          hotspotExtractedChipId ??
          request.manualDeviceId?.trim() ??
          '';

      final effectiveFamily = request.deviceFamily ??
          resolvedCandidate?.inspection?.deviceFamily ??
          (inferredHotspotFamily != DeviceFamilyId.unknown
              ? inferredHotspotFamily
              : DeviceFamilyId.resolve(
                  model: resolvedCandidate?.model,
                  candidateNameOrSsid: resolvedCandidate?.displayName,
                ));

      final inferredHotspotModel = (resolvedCandidate?.model == null &&
              request.hotspotSsid != null &&
              request.hotspotSsid!.trim().isNotEmpty)
          ? (effectiveFamily != DeviceFamilyId.unknown
              ? effectiveFamily.canonicalModel
              : BleGattProvisioningAdapter.inferModelFromAdvertisement(
                  request.hotspotSsid!.trim(),
                  const <String>{},
                ))
          : (resolvedCandidate?.model ??
              (effectiveFamily != DeviceFamilyId.unknown
                  ? effectiveFamily.canonicalModel
                  : null));

      // Step 2: Pre-mint platform credentials on `IoT.Api` WITHOUT sending `wifiPassword` or `apn_pass`
      ProvisionedDeviceBundle? cloudBundle;

      if (request.method == ProvisioningMethodId.manualClaimCode &&
          request.claimCode != null &&
          request.claimCode!.trim().isNotEmpty) {
        final claimRes = await _apiClient.claimDevice(
          chipId: initialChipId,
          claimSecret: request.claimCode!.trim(),
          name: request.customDeviceName,
          model: inferredHotspotModel,
        );
        if (claimRes case Err(:final failure)) {
          return _failWith(
            _classifyCloudFailure(failure, afterLocalTransfer: false),
          );
        }
        cloudBundle = claimRes.valueOrNull
            ?.resolveEffectiveHostForApi(_apiClient.apiHost);
      } else if (initialChipId.isNotEmpty) {
        final preDetectedChannels = resolvedCandidate?.inspection?.channelCount;
        final provRes = await _apiClient.provisionDevice(
          chipId: initialChipId,
          macAddress: resolvedCandidate?.macOrBssid,
          name: request.customDeviceName ?? resolvedCandidate?.displayName,
          model: inferredHotspotModel,
          capabilities: _inferCapabilities(
            inferredHotspotModel,
            initialChipId,
            family: effectiveFamily,
          ),
          pairingMode: _apiPairingModeName(request.method),
          // Never transmit Wi-Fi or APN passwords to the cloud backend
          wifiSsid: null,
          wifiPassword: null,
          deviceParameters: _buildNonSecretDeviceParameters(
            family: effectiveFamily,
            credentialMode: effectiveCredMode,
            channelCount: preDetectedChannels,
            apn: cleanApn,
            apnUser: request.cellularApnUser,
            emergencyPhone: request.emergencyPhone,
          ),
        );
        if (provRes case Ok(:final value)) {
          cloudBundle = value.resolveEffectiveHostForApi(_apiClient.apiHost);
        } else if (provRes case Err(:final failure)) {
          // In SoftAP mode, if the phone is ALREADY manually connected to a no-Internet
          // hotspot, defer cloud registration until after `restoreHomeWifiConnection()`!
          final deferUntilWifiRestored =
              request.method == ProvisioningMethodId.wifiHotspot &&
                  failure is! AlreadyBoundFailure &&
                  failure is! ValidationFailure;
          if (!deferUntilWifiRestored) {
            return _failWith(
              _classifyCloudFailure(failure, afterLocalTransfer: false),
            );
          }
        }
      }

      if (_cancelled) {
        return _failWith(const CancelledFailure());
      }

      // Step 3: Transfer credentials to hardware via the selected strategy
      _setMachineState(ProvisioningMachineState.provisioning);
      _logger.info(
        ProvisioningMachineState.provisioning,
        'Sending configuration...',
      );

      final fallbackServerHost =
          _apiClient.apiHost.isNotEmpty ? _apiClient.apiHost : '127.0.0.1';
      final transportMap = cloudBundle?.toTransportMap(
            wifiSsid: effectiveSsid,
            wifiPassword: effectivePassword,
          ) ??
          <String, dynamic>{
            if (effectiveSsid.isNotEmpty) ...<String, dynamic>{
              'ssid': effectiveSsid,
              'pass': effectivePassword,
              'password': effectivePassword,
            },
            'server': fallbackServerHost,
            'mqttHost': fallbackServerHost,
            'port': 1883,
            'mqttPort': 1883,
          };

      WifiSecurityType? effectiveHotspotSecurity = request.hotspotSecurityType;
      if (effectiveHotspotSecurity == null &&
          request.hotspotSsid != null &&
          request.hotspotSsid!.trim().isNotEmpty) {
        final targetHotspotLower = request.hotspotSsid!.trim().toLowerCase();
        for (final net in _detectedHotspotNetworks) {
          if (net.ssid.trim().toLowerCase() == targetHotspotLower) {
            effectiveHotspotSecurity = net.securityType;
            break;
          }
        }
      }

      final enrichedRequest = ProvisioningRequestContext(
        method: request.method,
        wifiSsid: effectiveSsid,
        wifiPassword: effectivePassword,
        wifiSecurityType: effectiveSecurity,
        wifiBssid: effectiveBssid,
        isHiddenWifi: request.isHiddenWifi,
        customDeviceName: request.customDeviceName,
        roomName: request.roomName,
        targetCandidate: resolvedCandidate,
        hotspotSsid: request.hotspotSsid,
        hotspotPassword: request.hotspotPassword,
        hotspotSecurityType: effectiveHotspotSecurity,
        manualHost: request.manualHost,
        manualDeviceId: request.manualDeviceId,
        claimCode: request.claimCode,
        cellularApn: cleanApn.isNotEmpty
            ? cleanApn
            : resolvedCandidate?.inspection?.configuredApn,
        cellularApnUser: request.cellularApnUser,
        cellularApnPassword: request.cellularApnPassword,
        emergencyPhone: request.emergencyPhone,
        credentialMode: effectiveCredMode,
        deviceFamily: effectiveFamily,
      );

      final transferRes = await strategy.transferCredentials(
        context: enrichedRequest,
        transportBundle: transportMap,
        onStageChanged: (nextStage, {candidate}) {
          if (candidate != null) {
            _activeCandidate = candidate;
            if (candidate.inspection != null) {
              _activeInspection = candidate.inspection;
            }
          }
          _setStage(nextStage);
          if (nextStage == OnboardingVisualStage.awaitingConnection) {
            _setMachineState(ProvisioningMachineState.waitingForDevice);
            _logger.info(
              ProvisioningMachineState.waitingForDevice,
              'Waiting for device connection...',
            );
          }
        },
      );

      if (_cancelled) {
        return _failWith(const CancelledFailure());
      }

      if (transferRes case Err(:final failure)) {
        return _failWith(failure);
      }

      final transferredCandidate = transferRes.valueOrNull!;
      _activeCandidate = transferredCandidate;
      _logger.info(
        ProvisioningMachineState.verifyingConnection,
        'Device connected to WiFi',
      );

      // Persist validated Wi-Fi credentials in the encrypted local account vault
      if (effectiveSsid.isNotEmpty &&
          (requiresWifiCredentials || request.wifiSsid.trim().isNotEmpty)) {
        final resolvedSec = effectiveSecurity ??
            (effectivePassword.isEmpty
                ? WifiSecurityType.open
                : WifiSecurityType.wpa2);
        await saveOrUpdateWifiCredential(
          ssid: effectiveSsid,
          password: effectivePassword,
          securityType: resolvedSec,
          bssid: effectiveBssid,
          isHidden: request.isHiddenWifi,
        );
      }

      // If SoftAP restored Home Wi-Fi and cloudBundle was deferred, allow brief OS DHCP settle
      if (request.method == ProvisioningMethodId.wifiHotspot &&
          cloudBundle == null &&
          onlinePollInterval > Duration.zero) {
        await Future<void>.delayed(const Duration(milliseconds: 900));
      }

      return await _finalizeCloudRegistration(
        transferredCandidate: transferredCandidate,
        resolvedCandidate: resolvedCandidate,
        request: enrichedRequest,
        preMintedBundle: cloudBundle,
      );
    } finally {
      _sessionInFlight = false;
      if (candidateKey.isNotEmpty) {
        _provisioningChipIds.remove(candidateKey);
      }
      notifyListeners();
    }
  }

  Future<Result<ProvisioningOutcome>> _finalizeCloudRegistration({
    required DiscoveredCandidate transferredCandidate,
    required DiscoveredCandidate? resolvedCandidate,
    required ProvisioningRequestContext request,
    required ProvisionedDeviceBundle? preMintedBundle,
  }) async {
    _setStage(OnboardingVisualStage.awaitingConnection);
    _setMachineState(ProvisioningMachineState.verifyingConnection);

    _setStage(OnboardingVisualStage.registeringDevice);
    _setMachineState(ProvisioningMachineState.registering);

    var cloudBundle = preMintedBundle;
    final bundleWasMintedAfterTransfer = cloudBundle == null;

    if (cloudBundle == null) {
      final postDetectedChannels =
          transferredCandidate.inspection?.channelCount ??
              resolvedCandidate?.inspection?.channelCount;
      final postFamily = transferredCandidate.inspection?.deviceFamily ??
          request.deviceFamily ??
          DeviceFamilyId.resolve(
            model: transferredCandidate.model,
            candidateNameOrSsid: transferredCandidate.displayName,
          );
      final postCredMode = transferredCandidate.inspection?.credentialMode ??
          request.credentialMode ??
          DeviceCredentialMode.wifi;
      final provRes = await _apiClient.provisionDevice(
        chipId: transferredCandidate.id,
        macAddress: transferredCandidate.macOrBssid,
        name: request.customDeviceName ?? transferredCandidate.displayName,
        model: transferredCandidate.model,
        capabilities: _inferCapabilities(
          transferredCandidate.model,
          transferredCandidate.id,
          family: postFamily,
        ),
        pairingMode: _apiPairingModeName(request.method),
        wifiSsid: null,
        wifiPassword: null,
        deviceParameters: _buildNonSecretDeviceParameters(
          family: postFamily,
          credentialMode: postCredMode,
          channelCount: postDetectedChannels,
          apn: request.cellularApn ??
              transferredCandidate.inspection?.configuredApn,
          apnUser: request.cellularApnUser,
          emergencyPhone: request.emergencyPhone,
        ),
      );
      if (provRes case Err(:final failure)) {
        final classified = _classifyCloudFailure(
          failure,
          afterLocalTransfer: true,
        );
        if (classified is BackendRegistrationFailure) {
          _pendingCloudRegistration = _PendingCloudRegistration(
            candidate: transferredCandidate,
            method: request.method,
            wifiSsid: request.wifiSsid,
            customDeviceName: request.customDeviceName,
            roomName: request.roomName,
          );
        }
        return _failWith(classified);
      }
      cloudBundle =
          provRes.valueOrNull!.resolveEffectiveHostForApi(_apiClient.apiHost);
    }

    // For SmartConfig (or deferred SoftAP), inject the minted broker & API key
    // over LAN `/zeroconf/config` so the device connects to MQTT immediately!
    if ((request.method == ProvisioningMethodId.smartConfigBroadcast ||
            bundleWasMintedAfterTransfer) &&
        transferredCandidate.ipAddress != null &&
        transferredCandidate.ipAddress!.isNotEmpty) {
      final lanStrategy =
          _strategiesByMethod[ProvisioningMethodId.localNetworkSync];
      if (lanStrategy is LocalNetworkProvisioningStrategy) {
        final lanRepo = lanStrategy.lanRepository;
        if (lanRepo is MdnsZeroconfLanAdapter) {
          await lanRepo.pushBrokerConfigToLanDevice(
            hostIp: transferredCandidate.ipAddress!,
            port: transferredCandidate.port ?? 8081,
            deviceId: transferredCandidate.id,
            currentDeviceKey: cloudBundle.deviceKey,
            selfApiKey: cloudBundle.apiKey,
            configPayload: <String, dynamic>{
              'mqtt_broker': cloudBundle.brokerHost,
              'server': cloudBundle.brokerHost,
              'mqtt_port': cloudBundle.brokerPort,
              'port': cloudBundle.brokerPort,
              'apikey': cloudBundle.apiKey,
              'account': cloudBundle.apiKey,
              'devicekey': cloudBundle.deviceKey,
              if (cloudBundle.bindToken.isNotEmpty)
                'bind_token': cloudBundle.bindToken,
            },
          );
        }
      }
    }

    PlatformDevice? verifiedDevice;
    var isOnlineNow = false;

    for (var i = 0; i < onlinePollAttempts; i++) {
      if (_cancelled) break;
      final devRes = await _apiClient.getDeviceById(cloudBundle.deviceId);
      if (devRes case Ok(:final value)) {
        verifiedDevice = value;
        if (value.isOnline) {
          isOnlineNow = true;
          break;
        }
      }
      if (i + 1 < onlinePollAttempts && onlinePollInterval > Duration.zero) {
        await Future<void>.delayed(onlinePollInterval);
      }
    }

    final modelChangedDuringHandshake = transferredCandidate.model != null &&
        transferredCandidate.model!.trim().isNotEmpty &&
        transferredCandidate.model != resolvedCandidate?.model;

    if ((request.customDeviceName != null &&
            request.customDeviceName!.trim().isNotEmpty) ||
        (request.roomName != null && request.roomName!.trim().isNotEmpty) ||
        modelChangedDuringHandshake) {
      final updRes = await _apiClient.updateDevice(
        deviceId: cloudBundle.deviceId,
        name: request.customDeviceName,
        room: request.roomName,
        model: modelChangedDuringHandshake ? transferredCandidate.model : null,
      );
      if (updRes case Ok(:final value)) {
        verifiedDevice = value;
      }
    }

    final resolvedHostIp =
        (transferredCandidate.ipAddress?.trim().isNotEmpty == true)
            ? transferredCandidate.ipAddress!.trim()
            : (verifiedDevice?.localIp.trim() ?? '');
    final baseDevice = verifiedDevice ??
        PlatformDevice(
          id: cloudBundle.deviceId,
          chipId: cloudBundle.chipId,
          name: request.customDeviceName?.trim().isNotEmpty == true
              ? request.customDeviceName!.trim()
              : transferredCandidate.displayName,
          room: request.roomName?.trim() ?? '',
          model: transferredCandidate.model ?? 'Smart Switch',
          operationalStatus: isOnlineNow ? 'Online' : 'Offline',
        );

    SwitchDevice? provisionedLocalSwitch;
    if (baseDevice.isSwitch &&
        cloudBundle.chipId.trim().isNotEmpty &&
        (cloudBundle.deviceKey.isNotEmpty || cloudBundle.apiKey.isNotEmpty)) {
      final normalizedBase = baseDevice.chipId.trim().isNotEmpty
          ? baseDevice
          : baseDevice.copyWith(chipId: cloudBundle.chipId.trim());
      provisionedLocalSwitch = normalizedBase.toSwitchDevice().copyWith(
            name: normalizedBase.name,
            room: normalizedBase.room,
            hostIp: resolvedHostIp,
            port: transferredCandidate.port ?? 8081,
            deviceKey: cloudBundle.deviceKey,
            selfApiKey: cloudBundle.apiKey,
            encryptedLan: cloudBundle.deviceKey.isNotEmpty,
            ssid: request.wifiSsid.trim().isNotEmpty
                ? request.wifiSsid.trim()
                : normalizedBase.wifiSsid,
            onlineLan: resolvedHostIp.isNotEmpty,
          );
      if (_deviceVault != null) {
        await _deviceVault.upsertSwitch(provisionedLocalSwitch);
      }
      _localSwitchController?.upsertProvisionedSwitch(provisionedLocalSwitch);
    }

    final finalDevice = provisionedLocalSwitch != null
        ? baseDevice.copyWith(localSwitch: provisionedLocalSwitch)
        : baseDevice;

    _pendingCloudRegistration = null;
    _lastAddedDevice = finalDevice;
    _setMachineState(ProvisioningMachineState.completed);
    _setStage(OnboardingVisualStage.deviceAdded);
    _logger.info(
      ProvisioningMachineState.completed,
      'Registration completed',
    );

    return Ok(
      ProvisioningOutcome(
        device: finalDevice,
        method: request.method,
        verifiedOnline: isOnlineNow,
      ),
    );
  }

  /// Retries only the cloud registration step when hardware provisioning already
  /// succeeded (`BackendRegistrationFailed`), preventing duplicate hardware resets.
  Future<Result<ProvisioningOutcome>> retryPendingBackendRegistration() async {
    final pending = _pendingCloudRegistration;
    if (pending == null) {
      return const Err(
        ValidationFailure('No hay un registro pendiente por reintentar.'),
      );
    }
    return executeProvisioning(
      ProvisioningRequestContext(
        method: pending.method,
        wifiSsid: pending.wifiSsid,
        targetCandidate: pending.candidate,
        customDeviceName: pending.customDeviceName,
        roomName: pending.roomName,
      ),
    );
  }

  /// Cleans up BLE scans, SoftAP network bindings, UDP sockets, and concurrency locks
  /// when the user cancels or when the OS interrupts/backgrounds the app.
  Future<void> cancelActive() async {
    _cancelled = true;
    for (final s in _strategiesByMethod.values) {
      await s.cancel();
    }
    await _wifiScanner.disconnectHotspot();
    _sessionInFlight = false;
    _discoveryInFlight = false;
    _isDiscoveringDevices = false;
    _provisioningChipIds.clear();
    _setMachineState(ProvisioningMachineState.cancelled);
    _setStage(OnboardingVisualStage.idle);
    _logger.info(
      ProvisioningMachineState.cancelled,
      'Provisioning session cancelled and resources released',
    );
  }

  AppFailure _classifyCloudFailure(
    AppFailure failure, {
    required bool afterLocalTransfer,
  }) {
    if (failure is AlreadyBoundFailure || failure is ValidationFailure) {
      return failure;
    }
    if (!afterLocalTransfer) {
      return failure;
    }
    return BackendRegistrationFailure(
      failure.message,
      recoveryHint:
          'Verifica tu conexión a internet y pulsa Intentar nuevamente para finalizar el registro.',
    );
  }

  ProvisioningMachineState _mapFailureToMachineState(AppFailure failure) {
    return switch (failure) {
      PermissionFailure() => ProvisioningMachineState.permissionRequired,
      BluetoothDisabledFailure() => ProvisioningMachineState.bluetoothDisabled,
      WifiDisabledFailure() => ProvisioningMachineState.wifiDisabled,
      InvalidCredentialsFailure() =>
        ProvisioningMachineState.invalidCredentials,
      DeviceRejectedCredentialsFailure() =>
        ProvisioningMachineState.deviceRejectedCredentials,
      ConnectionLostFailure() => ProvisioningMachineState.connectionLost,
      BackendRegistrationFailure() =>
        ProvisioningMachineState.backendRegistrationFailed,
      TimeoutFailure() => ProvisioningMachineState.provisioningTimeout,
      CancelledFailure() => ProvisioningMachineState.cancelled,
      AlreadyBoundFailure() => ProvisioningMachineState.recoveryRequired,
      _ => ProvisioningMachineState.connectionLost,
    };
  }

  Result<ProvisioningOutcome> _failWith(AppFailure failure) {
    _lastFailure = failure;
    final nextMachineState = _mapFailureToMachineState(failure);
    _setMachineState(nextMachineState);

    if (failure is CancelledFailure) {
      _setStage(OnboardingVisualStage.idle);
    } else if (failure is AlreadyBoundFailure) {
      _setStage(OnboardingVisualStage.alreadyBound);
    } else if (failure is TimeoutFailure) {
      _setStage(OnboardingVisualStage.timeout);
    } else {
      _setStage(OnboardingVisualStage.pairingError);
    }

    _logger.error(
      nextMachineState,
      failure.message,
      reason: failure.code ?? failure.runtimeType.toString(),
      recoveryAction:
          failure.recoveryHint ?? 'Review device state and retry provisioning',
    );
    return Err(failure);
  }

  void _setMachineState(ProvisioningMachineState next) {
    _machineState = next;
    if (_machineStateHistory.isEmpty || _machineStateHistory.last != next) {
      _machineStateHistory.add(next);
    }
    notifyListeners();
  }

  void _setStage(OnboardingVisualStage next) {
    _stage = next;
    notifyListeners();
  }

  static String _apiPairingModeName(ProvisioningMethodId method) =>
      switch (method) {
        ProvisioningMethodId.bleQuickPair => 'ble',
        ProvisioningMethodId.wifiHotspot => 'softap',
        ProvisioningMethodId.smartConfigBroadcast => 'smartconfig',
        ProvisioningMethodId.localNetworkSync => 'lan',
        ProvisioningMethodId.manualClaimCode => 'claim',
      };

  static Map<String, String?>? _buildNonSecretDeviceParameters({
    required DeviceFamilyId family,
    required DeviceCredentialMode credentialMode,
    int? channelCount,
    String? apn,
    String? apnUser,
    String? emergencyPhone,
  }) {
    final params = <String, String?>{};
    if (family != DeviceFamilyId.unknown) {
      params['device_family'] = family.wireValue;
    }
    params['credential_mode'] = credentialMode.wireValue;
    if (channelCount != null && channelCount > 1) {
      params['channel_count'] = '$channelCount';
    }
    if (apn != null && apn.trim().isNotEmpty) {
      params['apn'] = apn.trim();
    }
    if (apnUser != null && apnUser.trim().isNotEmpty) {
      params['apn_user'] = apnUser.trim();
    }
    if (emergencyPhone != null && emergencyPhone.trim().isNotEmpty) {
      params['emergency_phone'] = emergencyPhone.trim();
    }
    return params.isEmpty ? null : params;
  }

  static List<String>? _inferCapabilities(
    String? model,
    String chipId, {
    DeviceFamilyId? family,
  }) {
    switch (family) {
      case DeviceFamilyId.gpsEsp32:
        return const <String>['Gps', 'Switch'];
      case DeviceFamilyId.gpsEsp8266:
        return const <String>['Gps'];
      case DeviceFamilyId.glpPressure:
        return const <String>['LevelTelemetry', 'Pressure'];
      case DeviceFamilyId.toourIot:
      case DeviceFamilyId.fligoIot:
        return const <String>['Gps', 'NfcTicket', 'QrReader'];
      case DeviceFamilyId.relayWifi:
        return const <String>['Switch'];
      case DeviceFamilyId.unknown:
      case null:
        break;
    }

    final m = (model ?? '').trim().toLowerCase();
    final c = chipId.trim().toUpperCase();
    if (m.contains('gps-esp32') ||
        m.contains('gps_esp32') ||
        m.contains('gps-relay') ||
        (m.contains('gps') && m.contains('relay'))) {
      return const <String>['Gps', 'Switch'];
    }
    if (m.contains('validator') ||
        m.contains('fligo') ||
        m.contains('toour') ||
        c.startsWith('FLIGO-') ||
        c.startsWith('TOOUR-')) {
      return const <String>['Gps', 'NfcTicket', 'QrReader'];
    }
    if (m.contains('glp') ||
        m.contains('pressure') ||
        m.contains('level') ||
        m.contains('tank') ||
        c.startsWith('GLP-')) {
      return const <String>['LevelTelemetry', 'Pressure'];
    }
    if (m.contains('gps') ||
        m.contains('gv50') ||
        m.contains('tracker') ||
        m.contains('rastreador') ||
        c.startsWith('GPS-')) {
      return const <String>['Gps'];
    }
    if (m.contains('relay') ||
        m.contains('switch') ||
        m.contains('interruptor') ||
        m.contains('vesis') ||
        m.contains('plug') ||
        c.startsWith('RELAY-') ||
        c.startsWith('SWITCH-') ||
        c.startsWith('VESIS-')) {
      return const <String>['Switch'];
    }
    return null;
  }
}
