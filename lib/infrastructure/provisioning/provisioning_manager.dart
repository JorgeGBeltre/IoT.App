import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/discovered_candidate.dart';
import '../../domain/entities/platform_device.dart';
import '../../domain/entities/provisioning_credentials.dart';
import '../../domain/ports/provisioning_strategy.dart';
import '../../domain/repositories/i_ble_provisioning_repository.dart';
import '../../domain/repositories/i_lan_switch_repository.dart';
import '../../domain/repositories/i_smartconfig_repository.dart';
import '../../domain/repositories/i_softap_provisioning_repository.dart';
import '../../presentation/l10n/presentation_labels.dart';
import '../api/iot_api_client.dart';
import '../ble/ble_gatt_provisioning_adapter.dart';

/// Strategy 1: BLE Proximity Provisioning (Schema A, Schema B, `0xFFF0`, `0xBBB0`).
final class BleProvisioningStrategy implements IProvisioningStrategy {
  BleProvisioningStrategy(this._bleRepository);

  final IBleProvisioningRepository _bleRepository;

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
          TimeoutFailure('No se detectaron dispositivos cercanos por Bluetooth.'),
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
      apn: context.cellularApn,
    );

    onStageChanged(OnboardingVisualStage.sendingCredentials, candidate: target);

    final bleAdapter = _bleRepository;
    if (bleAdapter is BleGattProvisioningAdapter) {
      return bleAdapter.provisionOverBleWithCustomPayload(
        candidate: target,
        credentials: creds,
        prebuiltSchemaAJson: transportBundle['bleSchemaAJson']?.toString(),
        prebuiltSchemaBJson: transportBundle['bleSchemaBJson']?.toString(),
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

    final creds = ProvisioningCredentials(
      ssid: context.wifiSsid,
      password: context.wifiPassword,
      deviceKey: (transportBundle['devicekey'] ?? '').toString(),
      selfApiKey: (transportBundle['apikey'] ?? '').toString(),
      serverName: (transportBundle['server'] ?? '127.0.0.1').toString(),
      serverPort: (transportBundle['port'] is int)
          ? transportBundle['port'] as int
          : 1883,
      mqttHost: transportBundle['mqttHost']?.toString(),
      mqttPort: (transportBundle['mqttPort'] is int)
          ? transportBundle['mqttPort'] as int
          : null,
      apn: context.cellularApn,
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
    onStageChanged(OnboardingVisualStage.configuringWifi);
    final wifiCtx = await _smartConfigRepository.readActiveWifiContext();
    final ctxVal = wifiCtx.valueOrNull;

    final creds = ProvisioningCredentials(
      ssid: context.wifiSsid,
      password: context.wifiPassword,
      bssid: ctxVal?.bssid,
      deviceKey: (transportBundle['devicekey'] ?? '').toString(),
      selfApiKey: (transportBundle['apikey'] ?? '').toString(),
    );

    onStageChanged(OnboardingVisualStage.sendingCredentials);
    final broadcastRes = await _smartConfigRepository.broadcastSmartConfig(
      credentials: creds,
      localIpv4: ctxVal?.localIpv4,
      timeout: const Duration(seconds: 30),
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
          macOrBssid: c.macOrBssid,
          model: c.model == 'PSC-B67-GL' ? 'Smart Switch' : c.model,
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

  @override
  ProvisioningMethodId get methodId => ProvisioningMethodId.localNetworkSync;

  @override
  bool get isSupportedOnCurrentPlatform => !kIsWeb;

  @override
  Future<Result<List<DiscoveredCandidate>>> discoverCandidates({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final res = await _lanRepository.discoverMdnsSwitches(
      knownKeysByDeviceId: const <String, String>{},
      timeout: timeout,
    );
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
                model: sw.model == 'PSC-B67-GL' ? 'Smart Switch' : sw.model,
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
    if (context.targetCandidate != null) {
      onStageChanged(
        OnboardingVisualStage.deviceFound,
        candidate: context.targetCandidate,
      );
      return Ok(context.targetCandidate!);
    }
    onStageChanged(OnboardingVisualStage.searching);
    final foundRes = await discoverCandidates();
    if (foundRes case Err(:final failure)) return Err(failure);
    final list = foundRes.valueOrNull ?? const <DiscoveredCandidate>[];
    if (list.isEmpty) {
      return const Err(
        TimeoutFailure('No se detectaron equipos disponibles en tu red local.'),
      );
    }
    onStageChanged(OnboardingVisualStage.deviceFound, candidate: list.first);
    return Ok(list.first);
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
    return Ok(candidate);
  }

  @override
  Future<void> cancel() async {}
}

/// Unified `ProvisioningManager` orchestrating all [IProvisioningStrategy] implementations,
/// registering devices on `IoT.Api`, verifying online activation, and exposing the
/// 11 standardized commercial `OnboardingVisualStage` states.
final class ProvisioningManager extends ChangeNotifier {
  ProvisioningManager({
    required IotApiClient apiClient,
    required List<IProvisioningStrategy> strategies,
    this.onlinePollAttempts = 8,
    this.onlinePollInterval = const Duration(milliseconds: 1200),
  })  : _apiClient = apiClient,
        _strategiesByMethod = <ProvisioningMethodId, IProvisioningStrategy>{
          for (final s in strategies) s.methodId: s,
        };

  final IotApiClient _apiClient;
  final Map<ProvisioningMethodId, IProvisioningStrategy> _strategiesByMethod;
  final int onlinePollAttempts;
  final Duration onlinePollInterval;

  OnboardingVisualStage _stage = OnboardingVisualStage.idle;
  List<DiscoveredCandidate> _candidates = const <DiscoveredCandidate>[];
  DiscoveredCandidate? _activeCandidate;
  PlatformDevice? _lastAddedDevice;
  AppFailure? _lastFailure;
  bool _cancelled = false;

  OnboardingVisualStage get stage => _stage;
  List<DiscoveredCandidate> get candidates => _candidates;
  DiscoveredCandidate? get activeCandidate => _activeCandidate;
  PlatformDevice? get lastAddedDevice => _lastAddedDevice;
  AppFailure? get lastFailure => _lastFailure;

  bool get isBusy =>
      _stage != OnboardingVisualStage.idle &&
      _stage != OnboardingVisualStage.deviceAdded &&
      _stage != OnboardingVisualStage.pairingError &&
      _stage != OnboardingVisualStage.timeout &&
      _stage != OnboardingVisualStage.alreadyBound;

  IProvisioningStrategy? strategyFor(ProvisioningMethodId method) =>
      _strategiesByMethod[method];

  void reset() {
    _cancelled = false;
    _stage = OnboardingVisualStage.idle;
    _candidates = const <DiscoveredCandidate>[];
    _activeCandidate = null;
    _lastAddedDevice = null;
    _lastFailure = null;
    notifyListeners();
  }

  Future<Result<List<DiscoveredCandidate>>> scanForDevices(
    ProvisioningMethodId method, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final strategy = _strategiesByMethod[method];
    if (strategy == null) {
      return const Err(ValidationFailure('Método de vinculación no disponible.'));
    }

    _cancelled = false;
    _lastFailure = null;
    _setStage(OnboardingVisualStage.searching);

    final res = await strategy.discoverCandidates(timeout: timeout);
    if (_cancelled) {
      _setStage(OnboardingVisualStage.idle);
      return const Ok(<DiscoveredCandidate>[]);
    }

    return res.fold(
      onOk: (list) {
        _candidates = list;
        if (list.isNotEmpty) {
          _activeCandidate = list.first;
          _setStage(OnboardingVisualStage.deviceFound);
        } else {
          _setStage(OnboardingVisualStage.timeout);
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
        return Err(f);
      },
    );
  }

  Future<Result<ProvisioningOutcome>> executeProvisioning(
    ProvisioningRequestContext request,
  ) async {
    final strategy = _strategiesByMethod[request.method];
    if (strategy == null) {
      const err = ValidationFailure('Método de vinculación no disponible.');
      _lastFailure = err;
      _setStage(OnboardingVisualStage.pairingError);
      return const Err(err);
    }

    _cancelled = false;
    _lastFailure = null;
    _lastAddedDevice = null;

    // Step 1: Resolve candidate identity first when not yet known
    DiscoveredCandidate? resolvedCandidate = request.targetCandidate;
    if (resolvedCandidate == null &&
        request.method == ProvisioningMethodId.bleQuickPair) {
      _setStage(OnboardingVisualStage.searching);
      final scan = await strategy.discoverCandidates(
        timeout: const Duration(seconds: 6),
      );
      if (scan case Err(:final failure)) {
        return _failWith(failure);
      }
      final list = scan.valueOrNull ?? const <DiscoveredCandidate>[];
      if (list.isEmpty) {
        return _failWith(
          const TimeoutFailure('No se detectaron dispositivos cercanos.'),
        );
      }
      resolvedCandidate = list.first;
      _activeCandidate = resolvedCandidate;
      _candidates = list;
      _setStage(OnboardingVisualStage.deviceFound);
    }

    if (_cancelled) return const Err(ValidationFailure('Cancelado.'));

    // For Wi-Fi Hotspot or Local Network without pre-selected candidate, discover identity
    if (resolvedCandidate == null &&
        (request.method == ProvisioningMethodId.wifiHotspot ||
            request.method == ProvisioningMethodId.localNetworkSync)) {
      _setStage(OnboardingVisualStage.searching);
      final disc = await strategy.discoverCandidates(
        timeout: const Duration(seconds: 5),
      );
      if (disc case Ok(:final value) when value.isNotEmpty) {
        resolvedCandidate = value.first;
        _activeCandidate = resolvedCandidate;
        _setStage(OnboardingVisualStage.deviceFound);
      }
    } else if (resolvedCandidate != null) {
      _activeCandidate = resolvedCandidate;
      _setStage(OnboardingVisualStage.deviceFound);
    }

    final initialChipId = resolvedCandidate?.id ??
        request.manualDeviceId?.trim() ??
        '';

    // Step 2: If Manual Claim Code has a secret claim token, call `/devices/claim`;
    // otherwise pre-mint platform credentials on `IoT.Api` (`/devices/provision`)
    // while keeping visual stage at `deviceFound` until physical link starts.
    ProvisionedDeviceBundle? cloudBundle;

    if (request.method == ProvisioningMethodId.manualClaimCode &&
        request.claimCode != null &&
        request.claimCode!.trim().isNotEmpty) {
      final claimRes = await _apiClient.claimDevice(
        chipId: initialChipId,
        claimSecret: request.claimCode!.trim(),
        name: request.customDeviceName,
        model: resolvedCandidate?.model,
      );
      if (claimRes case Err(:final failure)) {
        return _failWith(failure);
      }
      cloudBundle =
          claimRes.valueOrNull?.resolveEffectiveHostForApi(_apiClient.apiHost);
    } else if (initialChipId.isNotEmpty) {
      final provRes = await _apiClient.provisionDevice(
        chipId: initialChipId,
        macAddress: resolvedCandidate?.macOrBssid,
        name: request.customDeviceName ?? resolvedCandidate?.displayName,
        model: resolvedCandidate?.model,
        capabilities: _inferCapabilities(
          resolvedCandidate?.model,
          initialChipId,
        ),
        pairingMode: _apiPairingModeName(request.method),
        wifiSsid: request.wifiSsid,
        wifiPassword: request.wifiPassword,
      );
      if (provRes case Err(:final failure)) {
        return _failWith(failure);
      }
      cloudBundle =
          provRes.valueOrNull?.resolveEffectiveHostForApi(_apiClient.apiHost);
    }

    if (_cancelled) return const Err(ValidationFailure('Cancelado.'));

    // Step 3: Transfer credentials to hardware via the selected strategy
    final transportMap = cloudBundle?.toTransportMap(
          wifiSsid: request.wifiSsid,
          wifiPassword: request.wifiPassword,
        ) ??
        <String, dynamic>{
          'ssid': request.wifiSsid,
          'pass': request.wifiPassword,
          'password': request.wifiPassword,
        };

    final enrichedRequest = ProvisioningRequestContext(
      method: request.method,
      wifiSsid: request.wifiSsid,
      wifiPassword: request.wifiPassword,
      customDeviceName: request.customDeviceName,
      roomName: request.roomName,
      targetCandidate: resolvedCandidate,
      hotspotSsid: request.hotspotSsid,
      hotspotPassword: request.hotspotPassword,
      manualHost: request.manualHost,
      manualDeviceId: request.manualDeviceId,
      claimCode: request.claimCode,
      cellularApn: request.cellularApn,
    );

    final transferRes = await strategy.transferCredentials(
      context: enrichedRequest,
      transportBundle: transportMap,
      onStageChanged: (nextStage, {candidate}) {
        if (candidate != null) {
          _activeCandidate = candidate;
        }
        _setStage(nextStage);
      },
    );

    if (transferRes case Err(:final failure)) {
      return _failWith(failure);
    }
    final transferredCandidate = transferRes.valueOrNull!;
    _activeCandidate = transferredCandidate;

    // Step 4: Await device connection on the network (`Esperando conexión`)
    _setStage(OnboardingVisualStage.awaitingConnection);

    // Step 5: Finalize registration & metadata on `IoT.Api` (`Registrando dispositivo`)
    _setStage(OnboardingVisualStage.registeringDevice);
    if (cloudBundle == null) {
      final provRes = await _apiClient.provisionDevice(
        chipId: transferredCandidate.id,
        macAddress: transferredCandidate.macOrBssid,
        name: request.customDeviceName ?? transferredCandidate.displayName,
        model: transferredCandidate.model,
        capabilities: _inferCapabilities(
          transferredCandidate.model,
          transferredCandidate.id,
        ),
        pairingMode: _apiPairingModeName(request.method),
        wifiSsid: request.wifiSsid,
        wifiPassword: request.wifiPassword,
      );
      if (provRes case Err(:final failure)) {
        return _failWith(failure);
      }
      cloudBundle =
          provRes.valueOrNull!.resolveEffectiveHostForApi(_apiClient.apiHost);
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

    final finalDevice = verifiedDevice ??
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

    _lastAddedDevice = finalDevice;
    _setStage(OnboardingVisualStage.deviceAdded);

    return Ok(
      ProvisioningOutcome(
        device: finalDevice,
        method: request.method,
        verifiedOnline: isOnlineNow,
      ),
    );
  }

  Future<void> cancelActive() async {
    _cancelled = true;
    for (final s in _strategiesByMethod.values) {
      await s.cancel();
    }
    _setStage(OnboardingVisualStage.idle);
  }

  Result<ProvisioningOutcome> _failWith(AppFailure failure) {
    _lastFailure = failure;
    if (failure is AlreadyBoundFailure) {
      _setStage(OnboardingVisualStage.alreadyBound);
    } else if (failure is TimeoutFailure) {
      _setStage(OnboardingVisualStage.timeout);
    } else {
      _setStage(OnboardingVisualStage.pairingError);
    }
    return Err(failure);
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

  static List<String>? _inferCapabilities(String? model, String chipId) {
    final m = (model ?? '').trim().toLowerCase();
    final c = chipId.trim().toUpperCase();
    if (m.contains('gps-relay') || (m.contains('gps') && m.contains('relay'))) {
      return const <String>['Gps', 'Switch'];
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
    if (m.contains('glp') ||
        m.contains('pressure') ||
        m.contains('level') ||
        m.contains('tank') ||
        c.startsWith('GLP-')) {
      return const <String>['LevelTelemetry', 'Pressure'];
    }
    if (m.contains('validator') ||
        m.contains('fligo') ||
        m.contains('toour') ||
        c.startsWith('FLIGO-') ||
        c.startsWith('TOOUR-')) {
      return const <String>['NfcTicket', 'QrReader'];
    }
    if (m.contains('gps') ||
        m.contains('gv50') ||
        m.contains('tracker') ||
        m.contains('rastreador') ||
        c.startsWith('GPS-')) {
      return const <String>['Gps'];
    }
    return null;
  }
}
