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
        for (final sw in _localSwitches.switches) sw.deviceId: sw,
    };

    final merged = <PlatformDevice>[];
    final seenChips = <String>{};

    for (final cloud in _cloudDevices) {
      seenChips.add(cloud.chipId);
      final local = localByChip[cloud.chipId] ?? localByChip[cloud.id];
      merged.add(
        local != null ? cloud.copyWith(localSwitch: local) : cloud,
      );
    }

    for (final entry in localByChip.entries) {
      if (!seenChips.contains(entry.key)) {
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
    for (final d in devices) {
      if (d.id == idOrChip || d.chipId == idOrChip) return d;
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
      onOk: (list) => _cloudDevices = list,
      onErr: (f) => _lastError = f,
    );

    _isLoading = false;
    notifyListeners();
  }

  void upsertDevice(PlatformDevice device) {
    final idx = _cloudDevices.indexWhere(
      (d) => d.id == device.id || (device.chipId.isNotEmpty && d.chipId == device.chipId),
    );
    final next = List<PlatformDevice>.of(_cloudDevices);
    if (idx >= 0) {
      next[idx] = device;
    } else {
      next.insert(0, device);
    }
    _cloudDevices = next;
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
      // Hybrid control: if local LAN switch is online for 1-channel relay, prefer instant LAN
      // and also dispatch cloud command if backed by IoT.Api UUID.
      if (channel == 1 &&
          device.localSwitch != null &&
          device.localSwitch!.onlineLan &&
          _localSwitches != null) {
        final lanRes = await _localSwitches.toggleRelay(device.localSwitch!);
        if (lanRes.isOk && !_looksLikeUuid(device.id)) {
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
      if (res.isOk) {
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
      if (device.localSwitch != null && _localSwitches != null) {
        await _localSwitches.removeSwitch(device.localSwitch!.deviceId);
      }
      if (_looksLikeUuid(device.id)) {
        final res = await _apiClient.deleteDevice(device.id);
        if (res case Err(:final failure)) {
          return Err(failure);
        }
      }
      _cloudDevices = _cloudDevices
          .where((d) => d.id != device.id && d.chipId != device.chipId)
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
    if (current.channelCount <= 1 && channel <= 1) {
      nextMetrics['switch'] = isOn;
      nextMetrics['relay'] = isOn;
    } else {
      nextMetrics['switch_$channel'] = isOn;
    }
    final next = List<PlatformDevice>.of(_cloudDevices);
    next[idx] = current.copyWith(latestMetrics: nextMetrics);
    _cloudDevices = next;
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

