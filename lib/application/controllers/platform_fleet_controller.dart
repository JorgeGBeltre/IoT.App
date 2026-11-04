import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/platform_device.dart';
import '../../domain/entities/switch_device.dart';
import '../../domain/entities/user_session.dart';
import '../../infrastructure/api/iot_api_client.dart';
import '../../infrastructure/realtime/fleet_signalr_service.dart';
import 'switch_fleet_controller.dart';

/// Unified device & telemetry controller combining cloud REST (`IoT.Api`),
/// real-time SignalR (`FleetSignalRService`), and optional local LAN control
/// (`SwitchFleetController`) when on the same Wi-Fi network.
final class PlatformFleetController extends ChangeNotifier {
  PlatformFleetController({
    required IotApiClient apiClient,
    required FleetSignalRService realtimeService,
    SwitchFleetController? localSwitchController,
  })  : _apiClient = apiClient,
        _realtime = realtimeService,
        _localSwitches = localSwitchController {
    _bindRealtimeStreams();
    _localSwitches?.addListener(_onLocalSwitchesUpdated);
  }

  final IotApiClient _apiClient;
  final FleetSignalRService _realtime;
  final SwitchFleetController? _localSwitches;

  final List<StreamSubscription<dynamic>> _subs =
      <StreamSubscription<dynamic>>[];

  List<PlatformDevice> _cloudDevices = const <PlatformDevice>[];
  final Set<String> _busyDeviceIds = <String>{};
  final List<RealtimeAlertEvent> _recentAlerts = <RealtimeAlertEvent>[];
  bool _isLoading = false;
  bool _realtimeConnected = false;
  bool _isSyncingToLocal = false;
  AppFailure? _lastError;

  bool get isLoading => _isLoading;
  bool get realtimeConnected => _realtimeConnected;
  AppFailure? get lastError => _lastError;
  List<RealtimeAlertEvent> get recentAlerts =>
      List<RealtimeAlertEvent>.unmodifiable(_recentAlerts);

  /// Merged list of cloud devices enriched with local LAN status when matching
  /// by `chipId`/`deviceId`, plus any LAN-only switches not yet synced.
  List<PlatformDevice> get devices {
    final localByChip = <String, SwitchDevice>{
      if (_localSwitches != null)
        for (final sw in _localSwitches.switches)
          sw.deviceId.trim().toUpperCase(): sw,
    };

    final merged = <PlatformDevice>[];
    final seenChips = <String>{};

    for (final cloud in _cloudDevices) {
      final normChip = cloud.chipId.trim().toUpperCase();
      if (normChip.isNotEmpty) {
        seenChips.add(normChip);
      }
      final normId = cloud.id.trim().toUpperCase();
      final local = (normChip.isNotEmpty ? localByChip[normChip] : null) ??
          localByChip[normId];
      merged.add(
        local != null ? cloud.copyWith(localSwitch: local) : cloud,
      );
    }

    for (final entry in localByChip.entries) {
      if (!seenChips.contains(entry.key) && entry.value.hostIp.isNotEmpty) {
        merged.add(PlatformDevice.fromLocalSwitch(entry.value));
      }
    }

    return merged;
  }

  List<PlatformDevice> get mapCapableDevices =>
      devices.where((d) => d.hasCoordinates).toList();

  List<String> get availableRooms {
    final rooms = <String>{
      ...SwitchFleetController.defaultRooms,
      if (_localSwitches != null) ..._localSwitches.availableRooms,
      for (final d in _cloudDevices)
        if (d.room.trim().isNotEmpty) d.room.trim(),
    };
    return rooms.toList();
  }

  bool isBusy(String deviceId) => _busyDeviceIds.contains(deviceId);

  PlatformDevice? findById(String idOrChip) {
    final norm = idOrChip.trim().toUpperCase();
    for (final d in devices) {
      if (d.id == idOrChip ||
          d.chipId == idOrChip ||
          d.id.trim().toUpperCase() == norm ||
          (d.chipId.isNotEmpty && d.chipId.trim().toUpperCase() == norm)) {
        return d;
      }
    }
    return null;
  }

  Future<void> bindSession(
    UserSession session, {
    required String serverOrigin,
    bool skipSignalRNegotiation = false,
  }) async {
    await refreshDevices();
    await _realtime.connect(
      serverOrigin: serverOrigin,
      accessToken: session.token,
      tenantId: session.tenantId,
      skipNegotiation: skipSignalRNegotiation,
    );
  }

  Future<void> unbindSession() async {
    await _realtime.disconnect();
    _cloudDevices = const <PlatformDevice>[];
    _recentAlerts.clear();
    _lastError = null;
    notifyListeners();
  }

  Future<void> refreshDevices() async {
    if (_isLoading) return;
    _isLoading = true;
    _lastError = null;
    notifyListeners();

    final cloudFuture = _apiClient.getDevices();
    final lanFuture = _localSwitches?.discoverAndRefresh();

    final cloudRes = await cloudFuture;
    if (lanFuture != null) {
      await lanFuture;
    }

    cloudRes.fold(
      onOk: (list) {
        final existingTimersById = <String, List<ScheduledTimer>>{
          for (final prev in _cloudDevices)
            if (prev.timers.isNotEmpty) prev.id: prev.timers,
        };
        _cloudDevices = <PlatformDevice>[
          for (final item in list)
            existingTimersById.containsKey(item.id) && item.timers.isEmpty
                ? item.copyWith(timers: existingTimersById[item.id])
                : item,
        ];
        _syncSwitchesToLocal();
      },
      onErr: (f) => _lastError = f,
    );

    _isLoading = false;
    notifyListeners();
  }

  void upsertDevice(PlatformDevice device) {
    final normChip = device.chipId.trim().toUpperCase();
    final idx = _cloudDevices.indexWhere(
      (d) =>
          d.id == device.id ||
          (normChip.isNotEmpty && d.chipId.trim().toUpperCase() == normChip),
    );
    final next = List<PlatformDevice>.of(_cloudDevices);
    if (idx >= 0) {
      next[idx] = device;
    } else {
      next.insert(0, device);
    }
    _cloudDevices = next;
    _syncSwitchesToLocal();
    notifyListeners();
  }

  Future<Result<void>> toggleSwitchChannel(
    PlatformDevice device, {
    int channel = 1,
  }) async {
    final currentlyOn = device.isChannelOn(channel);
    final targetState = !currentlyOn;
    _busyDeviceIds.add(device.id);
    notifyListeners();

    try {
      var lanSucceeded = false;
      if (device.localSwitch != null &&
          device.localSwitch!.onlineLan &&
          _localSwitches != null) {
        final lanRes = await _localSwitches.toggleRelay(
          device.localSwitch!,
          channel: channel,
        );
        lanSucceeded = lanRes.isOk;
        if (lanSucceeded && !_looksLikeUuid(device.id)) {
          _applyOptimisticChannelState(device.id, channel, targetState);
          return const Ok(null);
        }
      }

      final cmdName = device.channelCount > 1 ? 'set_channel' : 'set_switch';
      final payload = <String, dynamic>{
        'switch': targetState ? 'on' : 'off',
        'state': targetState,
        if (device.channelCount > 1) 'channel': channel,
      };

      final res = await _apiClient.sendCommand(
        deviceId: device.id,
        commandName: cmdName,
        payload: payload,
      );
      if (res.isOk || lanSucceeded) {
        _applyOptimisticChannelState(device.id, channel, targetState);
        return const Ok(null);
      }
      _lastError = res.failureOrNull;
      return Err(res.failureOrNull!);
    } finally {
      _busyDeviceIds.remove(device.id);
      notifyListeners();
    }
  }

  Future<Result<void>> setAllSwitchChannels(
    PlatformDevice device, {
    required bool turnOn,
  }) async {
    _busyDeviceIds.add(device.id);
    notifyListeners();

    try {
      var lanSucceeded = false;
      if (device.localSwitch != null &&
          device.localSwitch!.onlineLan &&
          _localSwitches != null) {
        final lanRes = await _localSwitches.setAllChannels(
          device.localSwitch!,
          turnOn: turnOn,
        );
        lanSucceeded = lanRes.isOk;
        if (lanSucceeded && !_looksLikeUuid(device.id)) {
          _applyOptimisticAllChannelsState(device.id, turnOn);
          return const Ok(null);
        }
      }

      final res = await _apiClient.sendCommand(
        deviceId: device.id,
        commandName: 'SET_POWER_ALL',
        payload: <String, dynamic>{
          'state': turnOn ? 'ON' : 'OFF',
          'switch': turnOn ? 'on' : 'off',
        },
      );
      if (res.isOk || lanSucceeded) {
        _applyOptimisticAllChannelsState(device.id, turnOn);
        return const Ok(null);
      }
      _lastError = res.failureOrNull;
      return Err(res.failureOrNull!);
    } finally {
      _busyDeviceIds.remove(device.id);
      notifyListeners();
    }
  }

  Future<Result<void>> setSwitchStartupMode(
    PlatformDevice device,
    StartupMode mode,
  ) async {
    _busyDeviceIds.add(device.id);
    notifyListeners();
    try {
      var lanOk = false;
      if (device.localSwitch != null &&
          device.localSwitch!.onlineLan &&
          _localSwitches != null) {
        final r = await _localSwitches.setStartupMode(device.localSwitch!, mode);
        lanOk = r.isOk;
      }

      if (_looksLikeUuid(device.id)) {
        final cloudRes = await _apiClient.sendCommand(
          deviceId: device.id,
          commandName: 'startup:${mode.wireValue}',
        );
        if (cloudRes.isOk || lanOk) {
          _applyOptimisticMetricPatch(
            device.id,
            <String, Object?>{'startup': mode.wireValue},
          );
          if (_localSwitches != null && !lanOk) {
            final mirrored = _localSwitches.findById(device.chipId);
            if (mirrored != null) {
              _localSwitches.upsertProvisionedSwitch(
                mirrored.copyWith(startupMode: mode),
              );
            }
          }
          return const Ok(null);
        }
        return Err(cloudRes.failureOrNull!);
      }

      if (lanOk) return const Ok(null);
      return const Err(
        TransportFailure('No se pudo actualizar el estado de arranque.'),
      );
    } finally {
      _busyDeviceIds.remove(device.id);
      notifyListeners();
    }
  }

  Future<Result<void>> setSwitchPulseConfig(
    PlatformDevice device,
    PulseConfig config,
  ) async {
    _busyDeviceIds.add(device.id);
    notifyListeners();
    try {
      var lanOk = false;
      if (device.localSwitch != null &&
          device.localSwitch!.onlineLan &&
          _localSwitches != null) {
        final r =
            await _localSwitches.setPulseConfig(device.localSwitch!, config);
        lanOk = r.isOk;
      }

      if (_looksLikeUuid(device.id)) {
        final wireCmd = config.enabled
            ? 'pulse:on,${config.widthMs}'
            : 'pulse:off';
        final cloudRes = await _apiClient.sendCommand(
          deviceId: device.id,
          commandName: wireCmd,
        );
        if (cloudRes.isOk || lanOk) {
          _applyOptimisticMetricPatch(
            device.id,
            <String, Object?>{
              'pulse': config.enabled ? 'on' : 'off',
              'pulseWidth': config.widthMs,
            },
          );
          if (_localSwitches != null && !lanOk) {
            final mirrored = _localSwitches.findById(device.chipId);
            if (mirrored != null) {
              _localSwitches.upsertProvisionedSwitch(
                mirrored.copyWith(pulse: config),
              );
            }
          }
          return const Ok(null);
        }
        return Err(cloudRes.failureOrNull!);
      }

      if (lanOk) return const Ok(null);
      return const Err(
        TransportFailure('No se pudo guardar el modo pulso en el equipo.'),
      );
    } finally {
      _busyDeviceIds.remove(device.id);
      notifyListeners();
    }
  }

  Future<Result<void>> setSwitchStatusLed(
    PlatformDevice device, {
    required bool enabled,
  }) async {
    _busyDeviceIds.add(device.id);
    notifyListeners();
    try {
      var lanOk = false;
      if (device.localSwitch != null &&
          device.localSwitch!.onlineLan &&
          _localSwitches != null) {
        final r = await _localSwitches.setStatusLed(
          device.localSwitch!,
          enabled: enabled,
        );
        lanOk = r.isOk;
      }

      if (_looksLikeUuid(device.id)) {
        final cloudRes = await _apiClient.sendCommand(
          deviceId: device.id,
          commandName: enabled ? 'sled:on' : 'sled:off',
        );
        if (cloudRes.isOk || lanOk) {
          _applyOptimisticMetricPatch(
            device.id,
            <String, Object?>{'sledOnline': enabled ? 'on' : 'off'},
          );
          if (_localSwitches != null && !lanOk) {
            final mirrored = _localSwitches.findById(device.chipId);
            if (mirrored != null) {
              _localSwitches.upsertProvisionedSwitch(
                mirrored.copyWith(sledOnline: enabled),
              );
            }
          }
          return const Ok(null);
        }
        return Err(cloudRes.failureOrNull!);
      }

      if (lanOk) return const Ok(null);
      return const Err(
        TransportFailure('No se pudo actualizar el indicador luminoso.'),
      );
    } finally {
      _busyDeviceIds.remove(device.id);
      notifyListeners();
    }
  }

  Future<void> refreshSwitchState(PlatformDevice device) async {
    if (device.localSwitch != null &&
        device.localSwitch!.hostIp.isNotEmpty &&
        _localSwitches != null) {
      await _localSwitches.refreshDevice(device.localSwitch!);
    }
    if (_looksLikeUuid(device.id)) {
      await _apiClient.sendCommand(
        deviceId: device.id,
        commandName: 'status',
      );
      await loadDeviceTimers(device);
    }
    await refreshDevices();
  }

  Future<Result<List<ScheduledTimer>>> loadDeviceTimers(
    PlatformDevice device,
  ) async {
    if (!_looksLikeUuid(device.id)) {
      final local = device.localSwitch ?? _localSwitches?.findById(device.chipId);
      return Ok(local?.timers ?? device.timers);
    }
    final res = await _apiClient.getDeviceTimers(device.id);
    if (res case Ok(:final value)) {
      _applyTimersState(device.id, device.chipId, value);
    }
    return res;
  }

  Future<Result<List<ScheduledTimer>>> saveDeviceTimers(
    PlatformDevice device,
    List<ScheduledTimer> timers,
  ) async {
    _busyDeviceIds.add(device.id);
    notifyListeners();
    try {
      var lanOk = false;
      if (device.localSwitch != null &&
          device.localSwitch!.onlineLan &&
          _localSwitches != null) {
        final lanRes =
            await _localSwitches.setTimers(device.localSwitch!, timers);
        lanOk = lanRes.isOk;
      }

      if (_looksLikeUuid(device.id)) {
        final cloudRes = await _apiClient.updateDeviceTimers(
          deviceId: device.id,
          timers: timers,
        );
        if (cloudRes case Ok(:final value)) {
          _applyTimersState(device.id, device.chipId, value);
          return Ok(value);
        }
        if (lanOk) {
          _applyTimersState(device.id, device.chipId, timers);
          return Ok(timers);
        }
        return Err(cloudRes.failureOrNull!);
      }

      if (lanOk) {
        return Ok(timers);
      }
      return const Err(
        TransportFailure('No se pudo guardar la programación en el interruptor.'),
      );
    } finally {
      _busyDeviceIds.remove(device.id);
      notifyListeners();
    }
  }

  Future<Result<String>> changeDeviceWifi(
    PlatformDevice device, {
    required String ssid,
    required String password,
    String? clientWifiSsid,
    String? lanProof,
  }) async {
    _busyDeviceIds.add(device.id);
    notifyListeners();
    try {
      if (_looksLikeUuid(device.id)) {
        final res = await _apiClient.changeDeviceWifi(
          deviceId: device.id,
          ssid: ssid,
          password: password,
          clientWifiSsid: clientWifiSsid,
          lanProof: lanProof,
          clientPlatform: 'mobile',
        );
        if (res.isOk) {
          _applyOptimisticMetricPatch(
            device.id,
            <String, Object?>{'wifi_ssid': ssid.trim()},
          );
        }
        return res;
      }

      if (device.localSwitch != null && _localSwitches != null) {
        final lanRes = await _localSwitches.updateDeviceWifi(
          device.localSwitch!,
          ssid: ssid,
          password: password,
        );
        final mapped = lanRes.fold<Result<String>>(
          onOk: (_) => const Ok('lan'),
          onErr: Err.new,
        );
        return mapped;
      }

      return const Err(
        TransportFailure(
          'El dispositivo debe estar registrado y en línea para cambiar su red Wi-Fi.',
        ),
      );
    } finally {
      _busyDeviceIds.remove(device.id);
      notifyListeners();
    }
  }

  void _applyTimersState(
    String deviceId,
    String chipId,
    List<ScheduledTimer> timers,
  ) {
    final idx = _cloudDevices.indexWhere((d) => d.id == deviceId);
    if (idx >= 0) {
      final next = List<PlatformDevice>.of(_cloudDevices);
      next[idx] = _cloudDevices[idx].copyWith(timers: timers);
      _cloudDevices = next;
    }
    if (_localSwitches != null && chipId.trim().isNotEmpty) {
      final mirrored = _localSwitches.findById(chipId);
      if (mirrored != null) {
        _localSwitches.upsertProvisionedSwitch(
          mirrored.copyWith(timers: timers),
        );
      }
    }
    notifyListeners();
  }

  Future<Result<PlatformDevice>> renameAndMoveRoom(
    PlatformDevice device, {
    required String name,
    required String room,
  }) async {
    _busyDeviceIds.add(device.id);
    notifyListeners();
    try {
      if (device.localSwitch != null && _localSwitches != null) {
        await _localSwitches.renameAndAssignRoom(
          device.localSwitch!,
          name: name,
          room: room,
        );
      }
      if (!_looksLikeUuid(device.id)) {
        final updated = device.copyWith(name: name.trim(), room: room.trim());
        return Ok(updated);
      }
      final res = await _apiClient.updateDevice(
        deviceId: device.id,
        name: name,
        room: room,
      );
      if (res case Ok(:final value)) {
        upsertDevice(value);
      }
      return res;
    } finally {
      _busyDeviceIds.remove(device.id);
      notifyListeners();
    }
  }

  Future<Result<void>> unbindDevice(PlatformDevice device) async {
    _busyDeviceIds.add(device.id);
    notifyListeners();
    try {
      if (_looksLikeUuid(device.id)) {
        final res = await _apiClient.deleteDevice(device.id);
        if (res case Err(:final failure)) {
          return Err(failure);
        }
      }
      if (_localSwitches != null) {
        final localId = device.localSwitch?.deviceId ?? device.chipId;
        if (localId.trim().isNotEmpty) {
          await _localSwitches.removeSwitch(localId);
        }
      }
      _cloudDevices = _cloudDevices
          .where(
            (d) =>
                d.id != device.id &&
                (device.chipId.isEmpty || d.chipId != device.chipId),
          )
          .toList();
      return const Ok(null);
    } finally {
      _busyDeviceIds.remove(device.id);
      notifyListeners();
    }
  }

  void _applyOptimisticChannelState(
    String deviceId,
    int channel,
    bool isOn,
  ) {
    final idx = _cloudDevices.indexWhere((d) => d.id == deviceId);
    if (idx < 0) return;
    final current = _cloudDevices[idx];
    final nextMetrics = Map<String, Object?>.of(current.latestMetrics);
    if (channel <= 1) {
      nextMetrics['switch'] = isOn;
      nextMetrics['relay'] = isOn;
      nextMetrics['relay_state'] = isOn ? 1 : 0;
    }
    nextMetrics['switch_$channel'] = isOn;
    nextMetrics['relay_state_$channel'] = isOn ? 1 : 0;
    final next = List<PlatformDevice>.of(_cloudDevices);
    next[idx] = current.copyWith(latestMetrics: nextMetrics);
    _cloudDevices = next;
    _syncSwitchesToLocal();
  }

  void _applyOptimisticAllChannelsState(String deviceId, bool isOn) {
    final idx = _cloudDevices.indexWhere((d) => d.id == deviceId);
    if (idx < 0) return;
    final current = _cloudDevices[idx];
    final total = current.channelCount;
    final nextMetrics = Map<String, Object?>.of(current.latestMetrics);
    nextMetrics['switch'] = isOn;
    nextMetrics['relay'] = isOn;
    nextMetrics['relay_state'] = isOn ? 1 : 0;
    for (var ch = 1; ch <= total; ch++) {
      nextMetrics['switch_$ch'] = isOn;
      nextMetrics['relay_state_$ch'] = isOn ? 1 : 0;
    }
    final next = List<PlatformDevice>.of(_cloudDevices);
    next[idx] = current.copyWith(latestMetrics: nextMetrics);
    _cloudDevices = next;
    _syncSwitchesToLocal();
  }

  void _applyOptimisticMetricPatch(
    String deviceId,
    Map<String, Object?> patch,
  ) {
    final idx = _cloudDevices.indexWhere((d) => d.id == deviceId);
    if (idx < 0) return;
    final current = _cloudDevices[idx];
    final nextMetrics = <String, Object?>{
      ...current.latestMetrics,
      ...patch,
    };
    final next = List<PlatformDevice>.of(_cloudDevices);
    next[idx] = current.copyWith(latestMetrics: nextMetrics);
    _cloudDevices = next;
  }

  void _syncSwitchesToLocal() {
    final local = _localSwitches;
    if (local == null || _isSyncingToLocal) return;
    _isSyncingToLocal = true;
    try {
      final switchModels = _cloudDevices
          .where((d) => d.isSwitch)
          .map((d) => d.toSwitchDevice())
          .toList();
      if (switchModels.isNotEmpty) {
        local.syncCloudSwitches(switchModels);
      }
    } finally {
      _isSyncingToLocal = false;
    }
  }

  void _bindRealtimeStreams() {
    _subs.add(
      _realtime.onConnectionChanged.listen((connected) {
        _realtimeConnected = connected;
        notifyListeners();
      }),
    );

    _subs.add(
      _realtime.onPositionUpdated.listen((evt) {
        final idx = _cloudDevices.indexWhere(
          (d) =>
              d.id == evt.deviceId ||
              (evt.chipId.isNotEmpty && d.chipId == evt.chipId),
        );
        if (idx >= 0) {
          final current = _cloudDevices[idx];
          final next = List<PlatformDevice>.of(_cloudDevices);
          next[idx] = current.copyWith(
            latestPosition: evt.position,
            lastCommunication: evt.position.recordedAt,
            operationalStatus: (evt.position.speedKph ?? 0) > 1.0
                ? 'Moving'
                : 'Online',
          );
          _cloudDevices = next;
          notifyListeners();
        }
      }),
    );

    _subs.add(
      _realtime.onTelemetryReceived.listen((evt) {
        final idx = _cloudDevices.indexWhere(
          (d) =>
              d.id == evt.deviceId ||
              (evt.chipId.isNotEmpty && d.chipId == evt.chipId),
        );
        if (idx >= 0) {
          final current = _cloudDevices[idx];
          final mergedMetrics = <String, Object?>{
            ...current.latestMetrics,
            ...evt.metrics,
          };
          for (final countKey in const <String>[
            'channel_count',
            'devices_count',
          ]) {
            final prevV = current.latestMetrics[countKey];
            final nextV = evt.metrics[countKey];
            if (prevV is num && nextV is num && prevV > nextV) {
              mergedMetrics[countKey] = prevV;
            }
          }
          final next = List<PlatformDevice>.of(_cloudDevices);
          next[idx] = current.copyWith(
            latestMetrics: mergedMetrics,
            lastCommunication: evt.recordedAt,
            operationalStatus: 'Online',
          );
          _cloudDevices = next;
          notifyListeners();
        }
      }),
    );

    _subs.add(
      _realtime.onDeviceStatusUpdated.listen((evt) {
        final idx = _cloudDevices.indexWhere(
          (d) =>
              d.id == evt.deviceId ||
              (evt.chipId.isNotEmpty && d.chipId == evt.chipId),
        );
        if (idx >= 0) {
          final current = _cloudDevices[idx];
          final next = List<PlatformDevice>.of(_cloudDevices);
          next[idx] = current.copyWith(
            operationalStatus: evt.status,
            lastCommunication: evt.timestamp,
          );
          _cloudDevices = next;
          notifyListeners();
        }
      }),
    );

    _subs.add(
      _realtime.onDeviceAlertReceived.listen((evt) {
        _recentAlerts.insert(0, evt);
        if (_recentAlerts.length > 50) {
          _recentAlerts.removeRange(50, _recentAlerts.length);
        }
        notifyListeners();
      }),
    );
  }

  void _onLocalSwitchesUpdated() {
    if (_isSyncingToLocal) return;
    notifyListeners();
  }

  static bool _looksLikeUuid(String id) =>
      RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
          .hasMatch(id);

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _localSwitches?.removeListener(_onLocalSwitchesUpdated);
    super.dispose();
  }
}

