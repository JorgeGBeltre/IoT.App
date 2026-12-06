import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/platform_device.dart';
import '../../domain/entities/switch_device.dart';
import '../../domain/entities/user_session.dart';
import '../../infrastructure/api/iot_api_client.dart';
import '../../infrastructure/lan/mdns_zeroconf_lan_adapter.dart';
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
    MdnsZeroconfLanAdapter? lanAdapter,
    this.commandConfirmationTimeout = const Duration(seconds: 8),
    this.otaStatusPollInterval = const Duration(seconds: 2),
  })  : _apiClient = apiClient,
        _realtime = realtimeService,
        _localSwitches = localSwitchController,
        _lanAdapter = lanAdapter {
    _bindRealtimeStreams();
    _localSwitches?.addListener(_onLocalSwitchesUpdated);
  }

  final IotApiClient _apiClient;
  final FleetSignalRService _realtime;
  final SwitchFleetController? _localSwitches;
  final MdnsZeroconfLanAdapter? _lanAdapter;
  final Duration commandConfirmationTimeout;
  final Duration otaStatusPollInterval;

  final List<StreamSubscription<dynamic>> _subs =
      <StreamSubscription<dynamic>>[];

  List<PlatformDevice> _cloudDevices = const <PlatformDevice>[];
  final Set<String> _busyDeviceIds = <String>{};
  final List<RealtimeAlertEvent> _recentAlerts = <RealtimeAlertEvent>[];
  final Map<String, int> _highestStateVersionByDevice = <String, int>{};
  final Map<String, DateTime> _lastRealtimeUpdateByDevice =
      <String, DateTime>{};
  final Map<String, List<ScheduledTimer>> _explicitTimersByDeviceId =
      <String, List<ScheduledTimer>>{};
  final Map<String, CommandLifecycleState> _commandStatesByDevice =
      <String, CommandLifecycleState>{};
  final Map<String, Map<String, Object?>> _preCommandMetricsByDevice =
      <String, Map<String, Object?>>{};
  final Map<String, Timer> _commandTimeoutTimers = <String, Timer>{};
  final Map<String, Timer> _otaPollTimers = <String, Timer>{};
  final Map<String, DeviceFirmwareAvailability> _firmwareAvailabilityByDevice =
      <String, DeviceFirmwareAvailability>{};
  final Map<String, DeviceOtaProgressState> _otaProgressByDevice =
      <String, DeviceOtaProgressState>{};

  bool _isLoading = false;
  bool _realtimeConnected = false;
  bool _isSyncingToLocal = false;
  AppFailure? _lastError;

  bool get isLoading => _isLoading;
  bool get realtimeConnected => _realtimeConnected;
  AppFailure? get lastError => _lastError;
  List<RealtimeAlertEvent> get recentAlerts =>
      List<RealtimeAlertEvent>.unmodifiable(_recentAlerts);

  CommandLifecycleState? commandStateFor(String deviceId) =>
      _commandStatesByDevice[deviceId];

  DeviceFirmwareAvailability? firmwareAvailabilityFor(String deviceId) =>
      _firmwareAvailabilityByDevice[deviceId];

  DeviceOtaProgressState? otaProgressFor(String deviceId) =>
      _otaProgressByDevice[deviceId];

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
    final effectiveSession = _apiClient.activeSession ?? session;
    await _realtime.connect(
      serverOrigin: serverOrigin,
      accessToken: effectiveSession.token,
      tenantId: effectiveSession.tenantId,
      skipNegotiation: skipSignalRNegotiation,
    );
  }

  /// Updates the cached JWT on the active SignalR client after token rotation.
  void updateRealtimeToken(String nextToken) {
    _realtime.updateAccessToken(nextToken);
  }

  Future<void> unbindSession() async {
    _cancelAllCommandTimers();
    _cancelAllOtaPollTimers();
    await _realtime.disconnect();
    _localSwitches?.clearSessionState();
    _cloudDevices = const <PlatformDevice>[];
    _recentAlerts.clear();
    _highestStateVersionByDevice.clear();
    _lastRealtimeUpdateByDevice.clear();
    _explicitTimersByDeviceId.clear();
    _commandStatesByDevice.clear();
    _preCommandMetricsByDevice.clear();
    _firmwareAvailabilityByDevice.clear();
    _otaProgressByDevice.clear();
    _lastError = null;
    notifyListeners();
  }

  Future<void> refreshDevices() async {
    if (_isLoading) return;
    _isLoading = true;
    _lastError = null;
    notifyListeners();

    final refreshStartedAt = DateTime.now().toUtc();
    if (_localSwitches != null) {
      // Non-blocking LAN scan so mDNS discovery never stalls Cloud loading or
      // races with user switch commands.
      unawaited(_localSwitches.discoverAndRefresh());
    }

    final cloudRes = await _apiClient.getDevices();

    cloudRes.fold(
      onOk: (list) {
        final prevById = <String, PlatformDevice>{
          for (final prev in _cloudDevices) prev.id: prev,
        };
        final reconciled = <PlatformDevice>[];
        for (final item in list) {
          final prev = prevById[item.id];
          final prevVer =
              _highestStateVersionByDevice[item.id] ?? prev?.stateVersion ?? 0;
          final incomingVer = item.stateVersion;
          final hasNewerRealtime = _lastRealtimeUpdateByDevice[item.id]
                  ?.isAfter(refreshStartedAt) ??
              false;
          final inFlight =
              _commandStatesByDevice[item.id]?.phase.isInFlight ?? false;
          final keepPrevMetrics = prev != null &&
              (inFlight ||
                  hasNewerRealtime ||
                  (prevVer > 0 && incomingVer < prevVer));

          final mergedMetrics = keepPrevMetrics
              ? <String, Object?>{
                  ...item.latestMetrics,
                  ...prev.latestMetrics,
                }
              : item.latestMetrics;

          final resolvedTimers = _explicitTimersByDeviceId.containsKey(item.id)
              ? _explicitTimersByDeviceId[item.id]!
              : (item.timers.isNotEmpty
                  ? item.timers
                  : (prev?.timers ?? const <ScheduledTimer>[]));

          final resolved = item.copyWith(
            latestMetrics: mergedMetrics,
            timers: resolvedTimers,
          );
          final maxVer = max(prevVer, resolved.stateVersion);
          if (maxVer > 0) {
            _highestStateVersionByDevice[item.id] = maxVer;
          }
          reconciled.add(resolved);
        }
        _cloudDevices = reconciled;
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
    if (device.stateVersion > 0) {
      _highestStateVersionByDevice[device.id] = max(
        _highestStateVersionByDevice[device.id] ?? 0,
        device.stateVersion,
      );
    }
    _cloudDevices = next;
    _syncSwitchesToLocal();
    notifyListeners();
  }

  Future<Result<void>> toggleSwitchChannel(
    PlatformDevice device, {
    int channel = 1,
  }) async {
    final current = findById(device.id) ?? device;
    final currentlyOn = current.isChannelOn(channel);
    final targetState = !currentlyOn;
    final clientRequestId = _generateCorrelationId();

    _busyDeviceIds.add(device.id);
    _savePreCommandSnapshot(device.id);
    _setCommandState(
      CommandLifecycleState(
        deviceId: device.id,
        commandId: clientRequestId,
        channel: channel,
        desiredState: targetState,
        phase: CommandExecutionPhase.sending,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
    // Apply immediate optimistic Desired State preview; reconciled against
    // authoritative hardware Reported State on ACK / Telemetry / Failure.
    _applyOptimisticChannelState(device.id, channel, targetState);
    notifyListeners();

    try {
      final isCloudDevice = _isCloudManagedDevice(device);

      if (!isCloudDevice &&
          device.lanControlEnabled &&
          device.localSwitch != null &&
          device.localSwitch!.onlineLan &&
          _localSwitches != null) {
        final lanRes = await _localSwitches.setChannelState(
          device.localSwitch!,
          channel: channel,
          turnOn: targetState,
        );
        if (lanRes.isOk) {
          _setCommandState(
            CommandLifecycleState(
              deviceId: device.id,
              commandId: clientRequestId,
              channel: channel,
              desiredState: targetState,
              phase: CommandExecutionPhase.confirmed,
              updatedAt: DateTime.now().toUtc(),
            ),
          );
          return const Ok(null);
        }
        _revertPreCommandSnapshot(device.id);
        _setCommandState(
          CommandLifecycleState(
            deviceId: device.id,
            commandId: clientRequestId,
            channel: channel,
            desiredState: targetState,
            phase: CommandExecutionPhase.error,
            errorMessage: lanRes.failureOrNull?.toString(),
            updatedAt: DateTime.now().toUtc(),
          ),
        );
        return Err(lanRes.failureOrNull!);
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
        clientRequestId: clientRequestId,
        allowOfflineQueueing: false,
      );

      if (res case Ok(:final value)) {
        final serverCommandId = value.isNotEmpty ? value : clientRequestId;
        _setCommandState(
          CommandLifecycleState(
            deviceId: device.id,
            commandId: serverCommandId,
            channel: channel,
            desiredState: targetState,
            phase: CommandExecutionPhase.executing,
            updatedAt: DateTime.now().toUtc(),
          ),
        );
        _armCommandConfirmationTimeout(
          deviceId: device.id,
          commandId: serverCommandId,
        );
        return const Ok(null);
      }

      // Single-transport fallback: ONLY try local LAN if Cloud transport itself
      // was unreachable (never when Cloud already accepted and published MQTT).
      final failure = res.failureOrNull!;
      final canFallbackLan = (failure is TransportFailure ||
              failure is TimeoutFailure) &&
          device.lanControlEnabled &&
          device.localSwitch != null &&
          device.localSwitch!.onlineLan &&
          _localSwitches != null;

      if (canFallbackLan) {
        final lanRes = await _localSwitches.setChannelState(
          device.localSwitch!,
          channel: channel,
          turnOn: targetState,
        );
        if (lanRes.isOk) {
          _applyOptimisticChannelState(device.id, channel, targetState);
          _setCommandState(
            CommandLifecycleState(
              deviceId: device.id,
              commandId: clientRequestId,
              channel: channel,
              desiredState: targetState,
              phase: CommandExecutionPhase.confirmed,
              updatedAt: DateTime.now().toUtc(),
            ),
          );
          return const Ok(null);
        }
      }

      _revertPreCommandSnapshot(device.id);
      _lastError = failure;
      _setCommandState(
        CommandLifecycleState(
          deviceId: device.id,
          commandId: clientRequestId,
          channel: channel,
          desiredState: targetState,
          phase: CommandExecutionPhase.error,
          errorMessage: failure.toString(),
          updatedAt: DateTime.now().toUtc(),
        ),
      );
      return Err(failure);
    } finally {
      _busyDeviceIds.remove(device.id);
      notifyListeners();
    }
  }

  Future<Result<void>> setAllSwitchChannels(
    PlatformDevice device, {
    required bool turnOn,
  }) async {
    final clientRequestId = _generateCorrelationId();
    _busyDeviceIds.add(device.id);
    _savePreCommandSnapshot(device.id);
    _setCommandState(
      CommandLifecycleState(
        deviceId: device.id,
        commandId: clientRequestId,
        desiredState: turnOn,
        phase: CommandExecutionPhase.sending,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
    _applyOptimisticAllChannelsState(device.id, turnOn);
    notifyListeners();

    try {
      final isCloudDevice = _isCloudManagedDevice(device);

      if (!isCloudDevice &&
          device.lanControlEnabled &&
          device.localSwitch != null &&
          device.localSwitch!.onlineLan &&
          _localSwitches != null) {
        final lanRes = await _localSwitches.setAllChannels(
          device.localSwitch!,
          turnOn: turnOn,
        );
        if (lanRes.isOk) {
          _setCommandState(
            CommandLifecycleState(
              deviceId: device.id,
              commandId: clientRequestId,
              desiredState: turnOn,
              phase: CommandExecutionPhase.confirmed,
              updatedAt: DateTime.now().toUtc(),
            ),
          );
          return const Ok(null);
        }
        _revertPreCommandSnapshot(device.id);
        _setCommandState(
          CommandLifecycleState(
            deviceId: device.id,
            commandId: clientRequestId,
            desiredState: turnOn,
            phase: CommandExecutionPhase.error,
            errorMessage: lanRes.failureOrNull?.toString(),
            updatedAt: DateTime.now().toUtc(),
          ),
        );
        return Err(lanRes.failureOrNull!);
      }

      final res = await _apiClient.sendCommand(
        deviceId: device.id,
        commandName: 'SET_POWER_ALL',
        payload: <String, dynamic>{
          'state': turnOn ? 'ON' : 'OFF',
          'switch': turnOn ? 'on' : 'off',
        },
        clientRequestId: clientRequestId,
        allowOfflineQueueing: false,
      );

      if (res case Ok(:final value)) {
        final serverCommandId = value.isNotEmpty ? value : clientRequestId;
        _setCommandState(
          CommandLifecycleState(
            deviceId: device.id,
            commandId: serverCommandId,
            desiredState: turnOn,
            phase: CommandExecutionPhase.executing,
            updatedAt: DateTime.now().toUtc(),
          ),
        );
        _armCommandConfirmationTimeout(
          deviceId: device.id,
          commandId: serverCommandId,
        );
        return const Ok(null);
      }

      final failure = res.failureOrNull!;
      final canFallbackLan = (failure is TransportFailure ||
              failure is TimeoutFailure) &&
          device.lanControlEnabled &&
          device.localSwitch != null &&
          device.localSwitch!.onlineLan &&
          _localSwitches != null;

      if (canFallbackLan) {
        final lanRes = await _localSwitches.setAllChannels(
          device.localSwitch!,
          turnOn: turnOn,
        );
        if (lanRes.isOk) {
          _applyOptimisticAllChannelsState(device.id, turnOn);
          _setCommandState(
            CommandLifecycleState(
              deviceId: device.id,
              commandId: clientRequestId,
              desiredState: turnOn,
              phase: CommandExecutionPhase.confirmed,
              updatedAt: DateTime.now().toUtc(),
            ),
          );
          return const Ok(null);
        }
      }

      _revertPreCommandSnapshot(device.id);
      _lastError = failure;
      _setCommandState(
        CommandLifecycleState(
          deviceId: device.id,
          commandId: clientRequestId,
          desiredState: turnOn,
          phase: CommandExecutionPhase.error,
          errorMessage: failure.toString(),
          updatedAt: DateTime.now().toUtc(),
        ),
      );
      return Err(failure);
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
      if (_looksLikeUuid(device.id)) {
        final cloudRes = await _apiClient.sendCommand(
          deviceId: device.id,
          commandName: 'startup:${mode.wireValue}',
          allowOfflineQueueing: false,
        );
        if (cloudRes.isOk) {
          _applyOptimisticMetricPatch(
            device.id,
            <String, Object?>{'startup': mode.wireValue},
          );
          if (_localSwitches != null) {
            final mirrored = _localSwitches.findById(device.chipId);
            if (mirrored != null) {
              _localSwitches.upsertProvisionedSwitch(
                mirrored.copyWith(startupMode: mode),
              );
            }
          }
          return const Ok(null);
        }
        if (device.localSwitch != null &&
            device.localSwitch!.onlineLan &&
            _localSwitches != null) {
          final lanRes =
              await _localSwitches.setStartupMode(device.localSwitch!, mode);
          if (lanRes.isOk) {
            _applyOptimisticMetricPatch(
              device.id,
              <String, Object?>{'startup': mode.wireValue},
            );
            return const Ok(null);
          }
        }
        return Err(cloudRes.failureOrNull!);
      }

      if (device.localSwitch != null &&
          device.localSwitch!.onlineLan &&
          _localSwitches != null) {
        final r = await _localSwitches.setStartupMode(device.localSwitch!, mode);
        if (r.isOk) return const Ok(null);
      }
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
      if (_looksLikeUuid(device.id)) {
        final wireCmd =
            config.enabled ? 'pulse:on,${config.widthMs}' : 'pulse:off';
        final cloudRes = await _apiClient.sendCommand(
          deviceId: device.id,
          commandName: wireCmd,
          allowOfflineQueueing: false,
        );
        if (cloudRes.isOk) {
          _applyOptimisticMetricPatch(
            device.id,
            <String, Object?>{
              'pulse': config.enabled ? 'on' : 'off',
              'pulseWidth': config.widthMs,
            },
          );
          if (_localSwitches != null) {
            final mirrored = _localSwitches.findById(device.chipId);
            if (mirrored != null) {
              _localSwitches.upsertProvisionedSwitch(
                mirrored.copyWith(pulse: config),
              );
            }
          }
          return const Ok(null);
        }
        if (device.localSwitch != null &&
            device.localSwitch!.onlineLan &&
            _localSwitches != null) {
          final lanRes =
              await _localSwitches.setPulseConfig(device.localSwitch!, config);
          if (lanRes.isOk) {
            _applyOptimisticMetricPatch(
              device.id,
              <String, Object?>{
                'pulse': config.enabled ? 'on' : 'off',
                'pulseWidth': config.widthMs,
              },
            );
            return const Ok(null);
          }
        }
        return Err(cloudRes.failureOrNull!);
      }

      if (device.localSwitch != null &&
          device.localSwitch!.onlineLan &&
          _localSwitches != null) {
        final r =
            await _localSwitches.setPulseConfig(device.localSwitch!, config);
        if (r.isOk) return const Ok(null);
      }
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
      if (_looksLikeUuid(device.id)) {
        final cloudRes = await _apiClient.sendCommand(
          deviceId: device.id,
          commandName: enabled ? 'sled:on' : 'sled:off',
          allowOfflineQueueing: false,
        );
        if (cloudRes.isOk) {
          _applyOptimisticMetricPatch(
            device.id,
            <String, Object?>{'sledOnline': enabled ? 'on' : 'off'},
          );
          if (_localSwitches != null) {
            final mirrored = _localSwitches.findById(device.chipId);
            if (mirrored != null) {
              _localSwitches.upsertProvisionedSwitch(
                mirrored.copyWith(sledOnline: enabled),
              );
            }
          }
          return const Ok(null);
        }
        if (device.localSwitch != null &&
            device.localSwitch!.onlineLan &&
            _localSwitches != null) {
          final lanRes = await _localSwitches.setStatusLed(
            device.localSwitch!,
            enabled: enabled,
          );
          if (lanRes.isOk) {
            _applyOptimisticMetricPatch(
              device.id,
              <String, Object?>{'sledOnline': enabled ? 'on' : 'off'},
            );
            return const Ok(null);
          }
        }
        return Err(cloudRes.failureOrNull!);
      }

      if (device.localSwitch != null &&
          device.localSwitch!.onlineLan &&
          _localSwitches != null) {
        final r = await _localSwitches.setStatusLed(
          device.localSwitch!,
          enabled: enabled,
        );
        if (r.isOk) return const Ok(null);
      }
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
      await loadDeviceTimers(device);
    }
    await refreshDevices();
  }

  Future<Result<List<ScheduledTimer>>> loadDeviceTimers(
    PlatformDevice device,
  ) async {
    if (!_looksLikeUuid(device.id)) {
      final local =
          device.localSwitch ?? _localSwitches?.findById(device.chipId);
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
      // Single authoritative mutation: update timer definitions ONLY (never
      // touches relay state). Cloud API persists to PostgreSQL and syncs to
      // ESP32 over MQTT; fall back to LAN only when Cloud is unreachable.
      if (_looksLikeUuid(device.id)) {
        final cloudRes = await _apiClient.updateDeviceTimers(
          deviceId: device.id,
          timers: timers,
        );
        if (cloudRes case Ok(:final value)) {
          _applyTimersState(device.id, device.chipId, value);
          return Ok(value);
        }
        final failure = cloudRes.failureOrNull!;
        if ((failure is TransportFailure || failure is TimeoutFailure) &&
            device.localSwitch != null &&
            device.localSwitch!.onlineLan &&
            _localSwitches != null) {
          final lanRes =
              await _localSwitches.setTimers(device.localSwitch!, timers);
          if (lanRes.isOk) {
            _applyTimersState(device.id, device.chipId, timers);
            return Ok(timers);
          }
        }
        return Err(failure);
      }

      if (device.localSwitch != null &&
          device.localSwitch!.onlineLan &&
          _localSwitches != null) {
        final lanRes =
            await _localSwitches.setTimers(device.localSwitch!, timers);
        if (lanRes.isOk) {
          _applyTimersState(device.id, device.chipId, timers);
          return Ok(timers);
        }
      }
      return const Err(
        TransportFailure(
          'No se pudo guardar la programación en el interruptor.',
        ),
      );
    } finally {
      _busyDeviceIds.remove(device.id);
      notifyListeners();
    }
  }

  Future<Result<DeviceFirmwareAvailability>> checkDeviceFirmwareAvailability(
    PlatformDevice device,
  ) async {
    if (!_looksLikeUuid(device.id)) {
      final unavailable = DeviceFirmwareAvailability(
        deviceId: device.id,
        currentVersion: device.firmwareVersion,
        updateAvailable: false,
      );
      _firmwareAvailabilityByDevice[device.id] = unavailable;
      notifyListeners();
      return Ok(unavailable);
    }
    final res = await _apiClient.getAvailableDeviceFirmware(device.id);
    if (res case Ok(:final value)) {
      _firmwareAvailabilityByDevice[device.id] = value;
      notifyListeners();
    }
    return res;
  }

  Future<Result<void>> startDeviceFirmwareUpdate(PlatformDevice device) async {
    if (!_looksLikeUuid(device.id)) {
      return const Err(
        ValidationFailure(
          'El dispositivo debe estar conectado al servidor para actualizar su software.',
        ),
      );
    }
    final avail = _firmwareAvailabilityByDevice[device.id];
    _otaProgressByDevice[device.id] = DeviceOtaProgressState(
      deviceId: device.id,
      stage: DeviceOtaStage.downloading,
      percentage: 0,
      version: avail?.availableVersion,
    );
    notifyListeners();

    final res = await _apiClient.applyAvailableDeviceFirmware(device.id);
    if (res case Err(:final failure)) {
      _cancelOtaPollTimer(device.id);
      _otaProgressByDevice[device.id] = DeviceOtaProgressState(
        deviceId: device.id,
        stage: DeviceOtaStage.error,
        percentage: 0,
        version: avail?.availableVersion,
        errorMessage: failure.toString(),
      );
      notifyListeners();
      return Err(failure);
    }
    _startOtaStatusPolling(device.id);
    return const Ok(null);
  }

  Future<void> syncDeviceOtaStatus(
    PlatformDevice device, {
    bool startPollingIfActive = true,
  }) async {
    if (!_looksLikeUuid(device.id)) return;
    final res = await _apiClient.getDeviceOtaStatus(device.id);
    if (res case Ok(:final value)) {
      final inProgress = value['otaInProgress'] == true;
      final completed = value['otaCompleted'] == true;
      final rawErr = value['otaErrorMessage']?.toString().trim();
      final hasErr = rawErr != null && rawErr.isNotEmpty;
      final targetVer = value['otaTargetVersion']?.toString().trim();
      final resolvedVer = (targetVer != null && targetVer.isNotEmpty)
          ? targetVer
          : _firmwareAvailabilityByDevice[device.id]?.availableVersion;

      if (hasErr && !inProgress) {
        _cancelOtaPollTimer(device.id);
        _otaProgressByDevice[device.id] = DeviceOtaProgressState(
          deviceId: device.id,
          stage: DeviceOtaStage.error,
          percentage: 0,
          version: resolvedVer,
          errorMessage: rawErr,
        );
        notifyListeners();
        return;
      }

      if (completed && !inProgress) {
        _cancelOtaPollTimer(device.id);
        final installedVer =
            value['currentFirmwareVersion']?.toString().trim();
        final finalVer = (installedVer != null && installedVer.isNotEmpty)
            ? installedVer
            : (resolvedVer ?? device.firmwareVersion);
        _otaProgressByDevice[device.id] = DeviceOtaProgressState(
          deviceId: device.id,
          stage: DeviceOtaStage.completed,
          percentage: 100,
          version: finalVer,
        );
        _firmwareAvailabilityByDevice[device.id] = DeviceFirmwareAvailability(
          deviceId: device.id,
          currentVersion: finalVer,
          updateAvailable: false,
        );
        notifyListeners();
        return;
      }

      if (inProgress) {
        final lastChunk = value['otaLastChunkSent'] is num
            ? (value['otaLastChunkSent'] as num).toInt()
            : 0;
        final totalChunks = value['otaTotalChunks'] is num
            ? (value['otaTotalChunks'] as num).toInt()
            : 0;
        final rawPct = value['percentage'] is num
            ? (value['percentage'] as num).round()
            : (totalChunks > 0 ? ((lastChunk * 100) ~/ totalChunks) : 0);
        final clampedPct = rawPct.clamp(0, 99);
        final prev = _otaProgressByDevice[device.id];
        final monotonicPct =
            (prev != null && prev.stage.isActive && prev.version == resolvedVer)
                ? max(prev.percentage, clampedPct)
                : clampedPct;
        final stage = monotonicPct >= 97
            ? DeviceOtaStage.installing
            : (monotonicPct >= 90
                ? DeviceOtaStage.verifying
                : DeviceOtaStage.downloading);
        _otaProgressByDevice[device.id] = DeviceOtaProgressState(
          deviceId: device.id,
          stage: stage,
          percentage: monotonicPct,
          version: resolvedVer,
        );
        if (startPollingIfActive && !_otaPollTimers.containsKey(device.id)) {
          _startOtaStatusPolling(device.id);
        }
        notifyListeners();
      }
    }
  }

  void _startOtaStatusPolling(String deviceId) {
    _cancelOtaPollTimer(deviceId);
    _otaPollTimers[deviceId] = Timer.periodic(otaStatusPollInterval, (_) {
      final dev = findById(deviceId);
      if (dev == null) {
        _cancelOtaPollTimer(deviceId);
        return;
      }
      unawaited(syncDeviceOtaStatus(dev, startPollingIfActive: false));
    });
  }

  void _cancelOtaPollTimer(String deviceId) {
    _otaPollTimers.remove(deviceId)?.cancel();
  }

  void _cancelAllOtaPollTimers() {
    for (final t in _otaPollTimers.values) {
      t.cancel();
    }
    _otaPollTimers.clear();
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
    _explicitTimersByDeviceId[deviceId] = List<ScheduledTimer>.unmodifiable(
      timers,
    );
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
  }) {
    return updateDevicePreferences(
      device,
      name: name,
      room: room,
    );
  }

  Future<Result<PlatformDevice>> updateDevicePreferences(
    PlatformDevice device, {
    String? name,
    String? room,
    String? displayAs,
    bool? lanControlEnabled,
    bool? pushNoticeEnabled,
    bool? offlineAlertEnabled,
    String? tempUnit,
  }) async {
    _busyDeviceIds.add(device.id);
    notifyListeners();
    try {
      if (device.localSwitch != null && _localSwitches != null) {
        if (name != null || room != null) {
          await _localSwitches.renameAndAssignRoom(
            device.localSwitch!,
            name: name ?? device.name,
            room: room ?? device.room,
          );
        }
        final mirrored = _localSwitches.findById(
          device.chipId.isNotEmpty ? device.chipId : device.id,
        );
        if (mirrored != null) {
          _localSwitches.upsertProvisionedSwitch(
            mirrored.copyWith(
              name: name?.trim(),
              room: room?.trim(),
              displayAs: displayAs?.trim(),
              lanControlEnabled: lanControlEnabled,
              tempUnit: tempUnit?.trim(),
            ),
          );
        }
      }

      if (!_looksLikeUuid(device.id)) {
        final updated = device.copyWith(
          name: name?.trim() ?? device.name,
          room: room?.trim() ?? device.room,
          displayAs: displayAs?.trim() ?? device.displayAs,
          lanControlEnabled: lanControlEnabled ?? device.lanControlEnabled,
          pushNoticeEnabled: pushNoticeEnabled ?? device.pushNoticeEnabled,
          offlineAlertEnabled:
              offlineAlertEnabled ?? device.offlineAlertEnabled,
          tempUnit: tempUnit?.trim() ?? device.tempUnit,
        );
        return Ok(updated);
      }

      final res = await _apiClient.updateDevice(
        deviceId: device.id,
        name: name,
        room: room,
        displayAs: displayAs,
        lanControlEnabled: lanControlEnabled,
        pushNoticeEnabled: pushNoticeEnabled,
        offlineAlertEnabled: offlineAlertEnabled,
        tempUnit: tempUnit,
      );
      if (res case Ok(:final value)) {
        final prev = findById(device.id);
        final merged = prev != null
            ? value.copyWith(
                latestMetrics: value.latestMetrics.isNotEmpty
                    ? value.latestMetrics
                    : prev.latestMetrics,
                timers: value.timers.isNotEmpty ? value.timers : prev.timers,
                localSwitch: value.localSwitch ?? prev.localSwitch,
              )
            : value;
        upsertDevice(merged);
        return Ok(merged);
      }
      return res;
    } finally {
      _busyDeviceIds.remove(device.id);
      notifyListeners();
    }
  }

  Future<Result<List<DeviceEventLogItem>>> loadDeviceEvents(
    PlatformDevice device, {
    int limit = 60,
  }) async {
    if (!_looksLikeUuid(device.id)) {
      return const Ok(<DeviceEventLogItem>[]);
    }
    return _apiClient.getDeviceEvents(device.id, limit: limit);
  }

  Future<Result<void>> unbindDevice(PlatformDevice device) async {
    _busyDeviceIds.add(device.id);
    notifyListeners();
    try {
      Map<String, dynamic>? unlinkData;
      if (_looksLikeUuid(device.id)) {
        final res = await _apiClient.unlinkDevice(device.id);
        if (res case Err(:final failure)) {
          return Err(failure);
        }
        unlinkData = res.valueOrNull;
      }

      final dispatchedMqtt = unlinkData?['factoryResetDispatchedViaMqtt'] == true;
      final unlinkProof = (unlinkData?['unlinkProof'] ?? '').toString().trim();
      var candidateIp =
          (unlinkData?['localIp']?.toString().trim().isNotEmpty == true)
              ? unlinkData!['localIp'].toString().trim()
              : (device.localIp.trim().isNotEmpty
                    ? device.localIp.trim()
                    : (device.localSwitch?.hostIp.trim() ?? ''));
      if (!dispatchedMqtt &&
          unlinkProof.length == 32 &&
          candidateIp.isEmpty &&
          _lanAdapter != null &&
          device.chipId.trim().isNotEmpty) {
        final probed = await _lanAdapter.probeUdpLanDevices();
        for (final c in probed) {
          if (c.id.trim().toUpperCase() == device.chipId.trim().toUpperCase() &&
              c.ipAddress != null &&
              c.ipAddress!.trim().isNotEmpty) {
            candidateIp = c.ipAddress!.trim();
            break;
          }
        }
      }
      if (!dispatchedMqtt &&
          unlinkProof.length == 32 &&
          candidateIp.isNotEmpty) {
        var sent = await _apiClient.sendLanUnlinkBestEffort(
          localIp: candidateIp,
          chipId: device.chipId,
          unlinkProof: unlinkProof,
          deviceKey: device.localSwitch?.deviceKey,
          port: device.localSwitch?.port ?? 8081,
        );
        if (!sent && _lanAdapter != null && device.chipId.trim().isNotEmpty) {
          final probed = await _lanAdapter.probeUdpLanDevices();
          for (final c in probed) {
            final probedIp = c.ipAddress?.trim() ?? '';
            if (c.id.trim().toUpperCase() ==
                    device.chipId.trim().toUpperCase() &&
                probedIp.isNotEmpty &&
                probedIp != candidateIp) {
              sent = await _apiClient.sendLanUnlinkBestEffort(
                localIp: probedIp,
                chipId: device.chipId,
                unlinkProof: unlinkProof,
                deviceKey: device.localSwitch?.deviceKey,
                port: c.port ?? 8081,
              );
              break;
            }
          }
        }
      }
      if (_localSwitches != null) {
        final localId = device.localSwitch?.deviceId ?? device.chipId;
        if (localId.trim().isNotEmpty) {
          await _localSwitches.removeSwitch(localId);
        }
      }
      _cancelCommandTimerForDevice(device.id);
      _cancelOtaPollTimer(device.id);
      _commandStatesByDevice.remove(device.id);
      _preCommandMetricsByDevice.remove(device.id);
      _explicitTimersByDeviceId.remove(device.id);
      _firmwareAvailabilityByDevice.remove(device.id);
      _otaProgressByDevice.remove(device.id);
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

  bool _isCloudManagedDevice(PlatformDevice device) =>
      _looksLikeUuid(device.id) ||
      _cloudDevices.any((d) => d.id == device.id);

  void _savePreCommandSnapshot(String deviceId) {
    final idx = _cloudDevices.indexWhere((d) => d.id == deviceId);
    if (idx >= 0) {
      _preCommandMetricsByDevice[deviceId] = Map<String, Object?>.of(
        _cloudDevices[idx].latestMetrics,
      );
    }
  }

  void _revertPreCommandSnapshot(String deviceId) {
    final snapshot = _preCommandMetricsByDevice.remove(deviceId);
    if (snapshot == null) return;
    final idx = _cloudDevices.indexWhere((d) => d.id == deviceId);
    if (idx < 0) return;
    final current = _cloudDevices[idx];
    // Never revert over a newer hardware-reported state_version that arrived
    // in the meantime.
    final snapVer = _extractVersionFromMap(snapshot);
    if (current.stateVersion > snapVer && current.stateVersion > 0) {
      return;
    }
    final next = List<PlatformDevice>.of(_cloudDevices);
    next[idx] = current.copyWith(latestMetrics: snapshot);
    _cloudDevices = next;
    _syncSwitchesToLocal();
  }

  void _setCommandState(CommandLifecycleState next) {
    _commandStatesByDevice[next.deviceId] = next;
  }

  void _armCommandConfirmationTimeout({
    required String deviceId,
    required String commandId,
  }) {
    _cancelCommandTimerForDevice(deviceId);
    if (!_realtime.isConnected) {
      return;
    }
    _commandTimeoutTimers[deviceId] = Timer(commandConfirmationTimeout, () {
      _commandTimeoutTimers.remove(deviceId);
      final active = _commandStatesByDevice[deviceId];
      if (active == null ||
          active.commandId != commandId ||
          !active.phase.isInFlight) {
        return;
      }
      _revertPreCommandSnapshot(deviceId);
      _commandStatesByDevice[deviceId] = active.copyWith(
        phase: CommandExecutionPhase.timeout,
        updatedAt: DateTime.now().toUtc(),
      );
      notifyListeners();
    });
  }

  void _cancelCommandTimerForDevice(String deviceId) {
    _commandTimeoutTimers.remove(deviceId)?.cancel();
  }

  void _cancelAllCommandTimers() {
    for (final timer in _commandTimeoutTimers.values) {
      timer.cancel();
    }
    _commandTimeoutTimers.clear();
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
    final cleanChip = current.chipId.trim();
    if (cleanChip.isNotEmpty) {
      final padded = channel.toString().padLeft(2, '0');
      final legacyKey = '$cleanChip-${padded}_state_binary';
      if (nextMetrics.containsKey(legacyKey)) {
        nextMetrics[legacyKey] = isOn ? 1.0 : 0.0;
      }
    }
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
    final cleanChip = current.chipId.trim();
    final nextMetrics = Map<String, Object?>.of(current.latestMetrics);
    nextMetrics['switch'] = isOn;
    nextMetrics['relay'] = isOn;
    nextMetrics['relay_state'] = isOn ? 1 : 0;
    for (var ch = 1; ch <= total; ch++) {
      nextMetrics['switch_$ch'] = isOn;
      nextMetrics['relay_state_$ch'] = isOn ? 1 : 0;
      if (cleanChip.isNotEmpty) {
        final padded = ch.toString().padLeft(2, '0');
        final legacyKey = '$cleanChip-${padded}_state_binary';
        if (nextMetrics.containsKey(legacyKey)) {
          nextMetrics[legacyKey] = isOn ? 1.0 : 0.0;
        }
      }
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
        final idx = _findCloudDeviceIndex(evt.deviceId, evt.chipId);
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
        final idx = _findCloudDeviceIndex(evt.deviceId, evt.chipId);
        if (idx < 0) return;
        final current = _cloudDevices[idx];
        final prevVer =
            _highestStateVersionByDevice[current.id] ?? current.stateVersion;
        final incomingVer = _extractVersionFromMap(evt.metrics);

        // Monotonic state_version guard: discard out-of-order switch frames
        // with an older hardware stateVersion (unless device rebooted to <= 1).
        if (incomingVer > 0 && prevVer > 0 && incomingVer < prevVer) {
          final isFreshBoot = incomingVer <= 1 && prevVer > 2;
          if (!isFreshBoot) {
            return;
          }
        }

        // If a command is currently in flight and an older unversioned frame
        // arrives without command correlation or physical button override,
        // prevent it from bouncing the optimistic state.
        final inFlight = _commandStatesByDevice[current.id];
        final source = evt.metrics['source']?.toString() ?? '';
        final corrCmdId = evt.metrics['command_id']?.toString() ?? '';
        if (inFlight != null &&
            inFlight.phase.isInFlight &&
            incomingVer == 0 &&
            corrCmdId != inFlight.commandId &&
            source != 'PHYSICAL_BUTTON' &&
            source != 'MQTT_COMMAND') {
          return;
        }

        if (incomingVer > 0) {
          _highestStateVersionByDevice[current.id] = incomingVer;
        }
        _lastRealtimeUpdateByDevice[current.id] = DateTime.now().toUtc();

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

        final updated = current.copyWith(
          latestMetrics: mergedMetrics,
          lastCommunication: evt.recordedAt,
          operationalStatus: 'Online',
        );
        final next = List<PlatformDevice>.of(_cloudDevices);
        next[idx] = updated;
        _cloudDevices = next;
        _syncSwitchesToLocal();

        // Reconcile any active command lifecycle against hardware Reported State.
        if (inFlight != null && inFlight.phase.isInFlight) {
          final matchesCmdId = corrCmdId.isNotEmpty &&
              inFlight.commandId != null &&
              corrCmdId == inFlight.commandId;
          final matchesDesired = inFlight.desiredState != null &&
              (inFlight.channel != null
                  ? updated.isChannelOn(inFlight.channel!) ==
                      inFlight.desiredState
                  : updated.anyChannelOn == inFlight.desiredState);
          if (matchesCmdId || matchesDesired || source == 'PHYSICAL_BUTTON') {
            _cancelCommandTimerForDevice(current.id);
            _preCommandMetricsByDevice.remove(current.id);
            _commandStatesByDevice[current.id] = inFlight.copyWith(
              phase: CommandExecutionPhase.confirmed,
              updatedAt: DateTime.now().toUtc(),
            );
          }
        }

        notifyListeners();
      }),
    );

    _subs.add(
      _realtime.onCommandStatusUpdated.listen((evt) {
        final idx = _findCloudDeviceIndex(evt.deviceId, '');
        final targetId = idx >= 0 ? _cloudDevices[idx].id : evt.deviceId;
        if (targetId.isEmpty) return;

        final existing = _commandStatesByDevice[targetId];
        // Ignore stale notifications for older commands when a newer command is in flight.
        if (existing != null &&
            existing.phase.isInFlight &&
            existing.commandId != null &&
            existing.commandId!.isNotEmpty &&
            evt.commandId.isNotEmpty &&
            existing.commandId != evt.commandId) {
          return;
        }

        final normStatus = evt.status.trim().toLowerCase();
        if (normStatus == 'sent' || normStatus == 'dispatched') {
          _commandStatesByDevice[targetId] = CommandLifecycleState(
            deviceId: targetId,
            commandId: evt.commandId,
            channel: existing?.channel,
            desiredState: existing?.desiredState,
            phase: CommandExecutionPhase.executing,
            updatedAt: evt.timestamp,
          );
          notifyListeners();
          return;
        }

        if (normStatus == 'confirmed' || normStatus == 'applied') {
          _cancelCommandTimerForDevice(targetId);
          _preCommandMetricsByDevice.remove(targetId);
          _applyAckReportedMetrics(idx, evt.resultJson);
          _commandStatesByDevice[targetId] = CommandLifecycleState(
            deviceId: targetId,
            commandId: evt.commandId,
            channel: existing?.channel,
            desiredState: existing?.desiredState,
            phase: CommandExecutionPhase.confirmed,
            updatedAt: evt.timestamp,
          );
          notifyListeners();
          return;
        }

        if (normStatus == 'timedout' || normStatus == 'timeout') {
          _cancelCommandTimerForDevice(targetId);
          _revertPreCommandSnapshot(targetId);
          _commandStatesByDevice[targetId] = CommandLifecycleState(
            deviceId: targetId,
            commandId: evt.commandId,
            channel: existing?.channel,
            desiredState: existing?.desiredState,
            phase: CommandExecutionPhase.timeout,
            updatedAt: evt.timestamp,
          );
          notifyListeners();
          return;
        }

        if (normStatus == 'failed' ||
            normStatus == 'rejected' ||
            normStatus == 'stale_rejected') {
          _cancelCommandTimerForDevice(targetId);
          final appliedHardwareState =
              _applyAckReportedMetrics(idx, evt.resultJson);
          if (!appliedHardwareState) {
            _revertPreCommandSnapshot(targetId);
          } else {
            _preCommandMetricsByDevice.remove(targetId);
          }
          _commandStatesByDevice[targetId] = CommandLifecycleState(
            deviceId: targetId,
            commandId: evt.commandId,
            channel: existing?.channel,
            desiredState: existing?.desiredState,
            phase: CommandExecutionPhase.error,
            updatedAt: evt.timestamp,
          );
          notifyListeners();
        }
      }),
    );

    _subs.add(
      _realtime.onDeviceStatusUpdated.listen((evt) {
        final idx = _findCloudDeviceIndex(evt.deviceId, evt.chipId);
        if (idx >= 0) {
          final current = _cloudDevices[idx];
          if (evt.status.toLowerCase() == 'unlinked') {
            _cancelCommandTimerForDevice(current.id);
            _commandStatesByDevice.remove(current.id);
            _preCommandMetricsByDevice.remove(current.id);
            _explicitTimersByDeviceId.remove(current.id);
            _firmwareAvailabilityByDevice.remove(current.id);
            _otaProgressByDevice.remove(current.id);
            if (_localSwitches != null) {
              final localId = current.localSwitch?.deviceId ?? current.chipId;
              if (localId.trim().isNotEmpty) {
                _localSwitches.removeSwitch(localId);
              }
            }
            _cloudDevices = _cloudDevices
                .where(
                  (d) =>
                      d.id != current.id &&
                      (current.chipId.isEmpty || d.chipId != current.chipId),
                )
                .toList();
            notifyListeners();
            return;
          }
          final next = List<PlatformDevice>.of(_cloudDevices);
          next[idx] = current.copyWith(
            operationalStatus: evt.status,
            lastCommunication: evt.timestamp,
          );
          _cloudDevices = next;

          // If an OTA reboot was in progress and the device just came back
          // Online, transition OTA progress to completed.
          final ota = _otaProgressByDevice[current.id];
          if (ota != null &&
              ota.stage == DeviceOtaStage.rebooting &&
              evt.status.toLowerCase() == 'online') {
            _otaProgressByDevice[current.id] = DeviceOtaProgressState(
              deviceId: current.id,
              stage: DeviceOtaStage.completed,
              percentage: 100,
              version: ota.version,
            );
            _firmwareAvailabilityByDevice[current.id] =
                DeviceFirmwareAvailability(
              deviceId: current.id,
              currentVersion: ota.version ?? current.firmwareVersion,
              updateAvailable: false,
            );
          }
          notifyListeners();
        }
      }),
    );

    _subs.add(
      _realtime.onDeviceAlertReceived.listen((evt) {
        if (evt.alertType.toUpperCase() == 'TIMERS_UPDATED') {
          final idx = _findCloudDeviceIndex(evt.deviceId, evt.chipId);
          if (idx >= 0) {
            final dev = _cloudDevices[idx];
            final parsedTimers = _tryParseTimersAlertJson(evt.message);
            if (parsedTimers != null) {
              _applyTimersState(dev.id, dev.chipId, parsedTimers);
              return;
            }
          }
        }
        _recentAlerts.insert(0, evt);
        if (_recentAlerts.length > 50) {
          _recentAlerts.removeRange(50, _recentAlerts.length);
        }
        notifyListeners();
      }),
    );

    _subs.add(
      _realtime.onOtaProgressUpdated.listen((evt) {
        final idx = _findCloudDeviceIndex(evt.deviceId ?? '', evt.chipId);
        if (idx < 0) return;
        final dev = _cloudDevices[idx];
        final stage = _mapOtaStage(evt);
        _otaProgressByDevice[dev.id] = DeviceOtaProgressState(
          deviceId: dev.id,
          stage: stage,
          percentage: evt.percentage,
          version: evt.version ??
              _firmwareAvailabilityByDevice[dev.id]?.availableVersion,
          errorMessage: evt.errorMessage,
        );
        if (stage == DeviceOtaStage.completed ||
            stage == DeviceOtaStage.error) {
          _cancelOtaPollTimer(dev.id);
        }
        if (stage == DeviceOtaStage.completed) {
          _firmwareAvailabilityByDevice[dev.id] = DeviceFirmwareAvailability(
            deviceId: dev.id,
            currentVersion: evt.version ?? dev.firmwareVersion,
            updateAvailable: false,
          );
        }
        notifyListeners();
      }),
    );
  }

  int _findCloudDeviceIndex(String deviceId, String chipId) {
    final normChip = chipId.trim().toUpperCase();
    return _cloudDevices.indexWhere(
      (d) =>
          (deviceId.isNotEmpty && d.id == deviceId) ||
          (normChip.isNotEmpty && d.chipId.trim().toUpperCase() == normChip),
    );
  }

  bool _applyAckReportedMetrics(int deviceIdx, String? resultJson) {
    if (deviceIdx < 0 ||
        deviceIdx >= _cloudDevices.length ||
        resultJson == null ||
        resultJson.trim().isEmpty) {
      return false;
    }
    try {
      final decoded = jsonDecode(resultJson);
      if (decoded is! Map) return false;
      final map = decoded.map((k, v) => MapEntry(k.toString(), v));
      final current = _cloudDevices[deviceIdx];
      final ackVer = _extractVersionFromMap(map);
      final prevVer =
          _highestStateVersionByDevice[current.id] ?? current.stateVersion;
      if (ackVer > 0 && prevVer > 0 && ackVer < prevVer) {
        return false;
      }

      final nextMetrics = Map<String, Object?>.of(current.latestMetrics);
      var touched = false;
      if (ackVer > 0) {
        nextMetrics['state_version'] = ackVer;
        _highestStateVersionByDevice[current.id] = ackVer;
        touched = true;
      }

      final switches = map['switches'];
      if (switches is List && switches.isNotEmpty) {
        for (final entry in switches) {
          if (entry is Map) {
            final outlet = entry['outlet'] is num
                ? (entry['outlet'] as num).toInt() + 1
                : 1;
            final isOn = entry['switch']?.toString().toLowerCase() == 'on' ||
                entry['switch'] == true;
            nextMetrics['switch_$outlet'] = isOn;
            nextMetrics['relay_state_$outlet'] = isOn ? 1 : 0;
            if (outlet == 1) {
              nextMetrics['switch'] = isOn;
              nextMetrics['relay'] = isOn;
              nextMetrics['relay_state'] = isOn ? 1 : 0;
            }
            touched = true;
          }
        }
      } else if (map.containsKey('reportedState') &&
          map['reportedState'] != null) {
        final rawRep = map['reportedState'];
        final isOn = rawRep == true ||
            rawRep?.toString().toLowerCase() == 'on' ||
            rawRep?.toString() == '1';
        final ch = map['channel'] is num ? (map['channel'] as num).toInt() : 1;
        nextMetrics['switch_$ch'] = isOn;
        nextMetrics['relay_state_$ch'] = isOn ? 1 : 0;
        if (ch <= 1) {
          nextMetrics['switch'] = isOn;
          nextMetrics['relay'] = isOn;
          nextMetrics['relay_state'] = isOn ? 1 : 0;
        }
        touched = true;
      }

      if (!touched) return false;
      _lastRealtimeUpdateByDevice[current.id] = DateTime.now().toUtc();
      final next = List<PlatformDevice>.of(_cloudDevices);
      next[deviceIdx] = current.copyWith(
        latestMetrics: nextMetrics,
        operationalStatus: 'Online',
      );
      _cloudDevices = next;
      _syncSwitchesToLocal();
      return true;
    } catch (_) {
      return false;
    }
  }

  static List<ScheduledTimer>? _tryParseTimersAlertJson(String message) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return const <ScheduledTimer>[];
    try {
      final decoded = jsonDecode(trimmed);
      final List<dynamic>? list = decoded is List
          ? decoded
          : (decoded is Map && decoded['timers'] is List
              ? decoded['timers'] as List<dynamic>
              : null);
      if (list == null) return null;
      return <ScheduledTimer>[
        for (final item in list)
          if (item is Map<String, dynamic>)
            ScheduledTimer.fromJson(item)
          else if (item is Map)
            ScheduledTimer.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
      ];
    } catch (_) {
      return null;
    }
  }

  static DeviceOtaStage _mapOtaStage(RealtimeOtaProgressEvent evt) {
    final st = evt.status.trim().toLowerCase();
    if (st.contains('fail') || st.contains('error') || st.contains('abort')) {
      return DeviceOtaStage.error;
    }
    if (st == 'completed' || evt.completed && st == 'online') {
      return DeviceOtaStage.completed;
    }
    if (st.contains('reboot') || st.contains('restart')) {
      return DeviceOtaStage.rebooting;
    }
    if (st.contains('verif') || (evt.percentage >= 90 && evt.percentage < 97)) {
      return DeviceOtaStage.verifying;
    }
    if (st.contains('install') ||
        st.contains('flash') ||
        evt.percentage >= 97) {
      return evt.completed
          ? DeviceOtaStage.completed
          : DeviceOtaStage.installing;
    }
    return DeviceOtaStage.downloading;
  }

  static int _extractVersionFromMap(Map<String, Object?> map) {
    final raw = map['state_version'] ?? map['stateVersion'];
    if (raw is num) return raw.round();
    if (raw != null) return int.tryParse(raw.toString().trim()) ?? 0;
    return 0;
  }

  static String _generateCorrelationId() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
  }

  void _onLocalSwitchesUpdated() {
    if (_isSyncingToLocal) return;
    notifyListeners();
  }

  static bool _looksLikeUuid(String id) =>
      RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      ).hasMatch(id);

  @override
  void dispose() {
    _cancelAllCommandTimers();
    _cancelAllOtaPollTimers();
    for (final s in _subs) {
      s.cancel();
    }
    _localSwitches?.removeListener(_onLocalSwitchesUpdated);
    super.dispose();
  }
}
