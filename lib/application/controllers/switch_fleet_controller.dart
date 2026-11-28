import 'package:flutter/foundation.dart';

import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/local_scene.dart';
import '../../domain/entities/switch_device.dart';
import '../use_cases/control_lan_switch_use_case.dart';
import '../use_cases/discover_lan_switches_use_case.dart';

final class SwitchFleetController extends ChangeNotifier {
  SwitchFleetController({
    required DiscoverLanSwitchesUseCase discoverUseCase,
    required ControlLanSwitchUseCase controlUseCase,
  })  : _discoverUseCase = discoverUseCase,
        _controlUseCase = controlUseCase;

  final DiscoverLanSwitchesUseCase _discoverUseCase;
  final ControlLanSwitchUseCase _controlUseCase;

  static const List<String> defaultRooms = <String>[
    'Sala',
    'Dormitorio',
    'Cocina',
    'Oficina',
    'Exterior',
  ];

  List<SwitchDevice> _switches = const <SwitchDevice>[];
  List<LocalScene> _scenes = const <LocalScene>[];
  final List<SceneExecutionLog> _sceneLogs = <SceneExecutionLog>[];
  final List<DeviceActivityEntry> _activityLogs = <DeviceActivityEntry>[];
  final List<String> _customRooms = <String>[];

  bool _isScanning = false;
  int _sessionEpoch = 0;
  final Set<String> _busyDeviceIds = <String>{};
  AppFailure? _lastError;

  List<SwitchDevice> get switches => _switches;
  List<LocalScene> get scenes => _scenes;
  List<SceneExecutionLog> get sceneLogs =>
      List<SceneExecutionLog>.unmodifiable(_sceneLogs);
  List<DeviceActivityEntry> get activityLogs =>
      List<DeviceActivityEntry>.unmodifiable(_activityLogs);
  bool get isScanning => _isScanning;
  AppFailure? get lastError => _lastError;

  List<String> get availableRooms {
    final merged = <String>{
      ...defaultRooms,
      ..._customRooms,
      for (final sw in _switches)
        if (sw.room.trim().isNotEmpty) sw.room.trim(),
    };
    return merged.toList();
  }

  bool isBusy(String deviceId) => _busyDeviceIds.contains(deviceId);

  SwitchDevice? findById(String deviceId) {
    final target = deviceId.trim().toUpperCase();
    for (final s in _switches) {
      if (s.deviceId == deviceId || s.deviceId.trim().toUpperCase() == target) {
        return s;
      }
    }
    return null;
  }

  void addCustomRoom(String roomName) {
    final trimmed = roomName.trim();
    if (trimmed.isEmpty || availableRooms.contains(trimmed)) return;
    _customRooms.add(trimmed);
    notifyListeners();
  }

  void recordActivity({
    required String title,
    required String subtitle,
    required ActivityCategory category,
    bool isError = false,
  }) {
    _activityLogs.insert(
      0,
      DeviceActivityEntry(
        title: title,
        subtitle: subtitle,
        timestamp: DateTime.now(),
        category: category,
        isError: isError,
      ),
    );
    if (_activityLogs.length > 100) {
      _activityLogs.removeRange(100, _activityLogs.length);
    }
    notifyListeners();
  }

  void clearActivityLogs() {
    _activityLogs.clear();
    notifyListeners();
  }

  void clearSessionState() {
    _sessionEpoch += 1;
    _isScanning = false;
    _switches = const <SwitchDevice>[];
    _scenes = const <LocalScene>[];
    _sceneLogs.clear();
    _activityLogs.clear();
    _customRooms.clear();
    _busyDeviceIds.clear();
    _lastError = null;
    notifyListeners();
  }

  Future<void> discoverAndRefresh() async {
    if (_isScanning) return;
    final capturedEpoch = _sessionEpoch;
    _isScanning = true;
    _lastError = null;
    notifyListeners();

    final scenesRes = await _controlUseCase.loadScenes();
    if (capturedEpoch != _sessionEpoch) {
      return;
    }
    if (scenesRes case Ok(:final value)) {
      _scenes = value;
    }

    final res = await _discoverUseCase.execute(
      shouldAbort: () => capturedEpoch != _sessionEpoch,
    );
    if (capturedEpoch != _sessionEpoch) {
      return;
    }
    res.fold(
      onOk: (list) {
        final existingByKey = <String, SwitchDevice>{
          for (final ex in _switches) ex.deviceId.trim().toUpperCase(): ex,
        };
        final reconciled = <SwitchDevice>[
          for (final d in list)
            () {
              final prev = existingByKey[d.deviceId.trim().toUpperCase()];
              if (prev != null && prev.stateVersion > d.stateVersion) {
                return d.copyWith(
                  relayOn: prev.relayOn,
                  channelStates: prev.channelStates,
                  stateVersion: prev.stateVersion,
                );
              }
              return d;
            }(),
        ];
        final discoveredKeys = <String>{
          for (final d in reconciled) d.deviceId.trim().toUpperCase(),
        };
        final preservedCloudOnly = _switches.where(
          (existing) =>
              existing.hostIp.isEmpty &&
              !discoveredKeys.contains(existing.deviceId.trim().toUpperCase()),
        );
        _switches = <SwitchDevice>[...reconciled, ...preservedCloudOnly];
        final onlineCount = reconciled.where((d) => d.onlineLan).length;
        recordActivity(
          title: 'Sincronización de red local',
          subtitle:
              '${reconciled.length} equipo(s) guardados • $onlineCount en línea',
          category: ActivityCategory.lan,
        );
      },
      onErr: (err) {
        _lastError = err;
        recordActivity(
          title: 'Aviso de red local',
          subtitle: 'No se pudo completar la búsqueda local.',
          category: ActivityCategory.lan,
          isError: true,
        );
      },
    );

    _isScanning = false;
    notifyListeners();
  }

  void upsertProvisionedSwitch(SwitchDevice device) {
    final targetKey = device.deviceId.trim().toUpperCase();
    final idx = _switches.indexWhere(
      (d) => d.deviceId.trim().toUpperCase() == targetKey,
    );
    if (idx >= 0) {
      final copy = List<SwitchDevice>.of(_switches);
      copy[idx] = device;
      _switches = copy;
    } else {
      _switches = <SwitchDevice>[device, ..._switches];
    }
    notifyListeners();
  }

  /// Synchronizes cloud-backed switch metadata into the local switch list
  /// idempotently without overwriting active LAN endpoints or causing listener loops.
  void syncCloudSwitches(Iterable<SwitchDevice> cloudSwitches) {
    final next = List<SwitchDevice>.of(_switches);
    var changed = false;

    for (final cloud in cloudSwitches) {
      final key = cloud.deviceId.trim().toUpperCase();
      if (key.isEmpty) continue;
      final idx = next.indexWhere(
        (s) => s.deviceId.trim().toUpperCase() == key,
      );
      if (idx < 0) {
        next.add(cloud);
        changed = true;
        continue;
      }

      final existing = next[idx];
      final mergedName =
          cloud.name.trim().isNotEmpty ? cloud.name : existing.name;
      final mergedRoom =
          cloud.room.trim().isNotEmpty ? cloud.room : existing.room;
      final mergedHostIp =
          existing.hostIp.trim().isNotEmpty ? existing.hostIp : cloud.hostIp;
      final mergedSsid =
          (existing.ssid != null && existing.ssid!.trim().isNotEmpty)
              ? existing.ssid
              : cloud.ssid;
      final cloudNewerOrEqual = cloud.stateVersion >= existing.stateVersion;
      final mergedStateVersion = cloud.stateVersion > existing.stateVersion
          ? cloud.stateVersion
          : existing.stateVersion;
      final mergedRelay = cloudNewerOrEqual
          ? cloud.relayOn
          : (existing.onlineLan ? existing.relayOn : cloud.relayOn);
      final mergedChannels = cloud.channelCount > existing.channelCount
          ? cloud.channelCount
          : existing.channelCount;
      final mergedChannelStates = cloudNewerOrEqual
          ? <int, bool>{...existing.channelStates, ...cloud.channelStates}
          : (existing.onlineLan && existing.channelStates.isNotEmpty
              ? existing.channelStates
              : <int, bool>{...existing.channelStates, ...cloud.channelStates});
      final mergedTimers = cloud.timers;
      final mergedTelemetry = existing.telemetry ?? cloud.telemetry;

      var statesDiffer =
          existing.channelStates.length != mergedChannelStates.length;
      if (!statesDiffer) {
        for (final entry in mergedChannelStates.entries) {
          if (existing.channelStates[entry.key] != entry.value) {
            statesDiffer = true;
            break;
          }
        }
      }

      if (existing.name != mergedName ||
          existing.room != mergedRoom ||
          existing.hostIp != mergedHostIp ||
          existing.ssid != mergedSsid ||
          existing.relayOn != mergedRelay ||
          existing.stateVersion != mergedStateVersion ||
          existing.channelCount != mergedChannels ||
          statesDiffer ||
          existing.timers.length != mergedTimers.length ||
          (existing.telemetry == null && mergedTelemetry != null)) {
        next[idx] = existing.copyWith(
          name: mergedName,
          room: mergedRoom,
          hostIp: mergedHostIp,
          ssid: mergedSsid,
          relayOn: mergedRelay,
          stateVersion: mergedStateVersion,
          channelCount: mergedChannels,
          channelStates: mergedChannelStates,
          timers: mergedTimers,
          telemetry: mergedTelemetry,
        );
        changed = true;
      }
    }

    if (changed) {
      _switches = next;
      notifyListeners();
    }
  }

  Future<SwitchDevice> renameAndAssignRoom(
    SwitchDevice device, {
    required String name,
    required String room,
  }) async {
    final cleanName = name.trim().isEmpty ? device.name : name.trim();
    final updated = device.copyWith(name: cleanName, room: room.trim());
    await _controlUseCase.saveManualEndpoint(updated);
    upsertProvisionedSwitch(updated);
    recordActivity(
      title: 'Device Updated: ${updated.name}',
      subtitle:
          'ID ${updated.deviceId}${updated.room.isNotEmpty ? " • Room: ${updated.room}" : ""}',
      category: ActivityCategory.pairing,
    );
    return updated;
  }

  Future<void> upsertScene(LocalScene scene) async {
    final idx = _scenes.indexWhere((s) => s.id == scene.id);
    final next = List<LocalScene>.of(_scenes);
    if (idx >= 0) {
      next[idx] = scene;
    } else {
      next.insert(0, scene);
    }
    _scenes = next;
    await _controlUseCase.saveScenes(_scenes);
    notifyListeners();
  }

  Future<void> deleteScene(String sceneId) async {
    _scenes = _scenes.where((s) => s.id != sceneId).toList();
    await _controlUseCase.saveScenes(_scenes);
    notifyListeners();
  }

  Future<SceneExecutionLog> executeScene(LocalScene scene) async {
    var okCount = 0;
    for (final act in scene.actions) {
      final target = findById(act.deviceId);
      if (target == null || target.hostIp.isEmpty) continue;
      final res = await _runDeviceMutation(
        target.deviceId,
        () => _controlUseCase.toggleRelay(target, turnOn: act.turnOn),
      );
      if (res.isOk) {
        okCount++;
      }
    }
    final log = SceneExecutionLog(
      sceneName: scene.name,
      executedAt: DateTime.now(),
      succeededCount: okCount,
      totalCount: scene.actions.length,
    );
    _sceneLogs.insert(0, log);
    recordActivity(
      title: 'Scene Executed: ${scene.name}',
      subtitle:
          '$okCount/${scene.actions.length} LAN switch action(s) succeeded',
      category: ActivityCategory.scene,
      isError: okCount < scene.actions.length,
    );
    notifyListeners();
    return log;
  }

  Future<Result<SwitchDevice>> setChannelState(
    SwitchDevice device, {
    int channel = 1,
    required bool turnOn,
  }) async {
    final res = await _runDeviceMutation(
      device.deviceId,
      () => _controlUseCase.toggleRelay(
        device,
        turnOn: turnOn,
        channel: channel,
      ),
    );
    res.fold(
      onOk: (d) => recordActivity(
        title:
            '${d.name} -> ${d.isChannelOn(channel) ? "ENCENDIDO" : "APAGADO"}',
        subtitle: d.room.isNotEmpty ? d.room : 'Control directo',
        category: ActivityCategory.relay,
      ),
      onErr: (_) => recordActivity(
        title: 'Acción no completada (${device.name})',
        subtitle: 'Verifica que el equipo esté conectado.',
        category: ActivityCategory.relay,
        isError: true,
      ),
    );
    return res;
  }

  Future<Result<SwitchDevice>> toggleRelay(
    SwitchDevice device, {
    int channel = 1,
  }) {
    return setChannelState(
      device,
      channel: channel,
      turnOn: !device.isChannelOn(channel),
    );
  }

  Future<Result<SwitchDevice>> setAllChannels(
    SwitchDevice device, {
    required bool turnOn,
  }) async {
    return _runDeviceMutation(
      device.deviceId,
      () => _controlUseCase.toggleRelay(
        device,
        turnOn: turnOn,
        allChannels: true,
      ),
    );
  }

  Future<Result<SwitchDevice>> refreshDevice(SwitchDevice device) async {
    return _runDeviceMutation(
      device.deviceId,
      () => _controlUseCase.refresh(device),
    );
  }

  Future<Result<SwitchDevice>> setStartupMode(
    SwitchDevice device,
    StartupMode mode,
  ) {
    return _runDeviceMutation(
      device.deviceId,
      () => _controlUseCase.updateStartup(device, mode),
    );
  }

  Future<Result<SwitchDevice>> setPulseConfig(
    SwitchDevice device,
    PulseConfig config,
  ) {
    return _runDeviceMutation(
      device.deviceId,
      () => _controlUseCase.updatePulse(device, config),
    );
  }

  Future<Result<SwitchDevice>> setStatusLed(
    SwitchDevice device, {
    required bool enabled,
  }) {
    return _runDeviceMutation(
      device.deviceId,
      () => _controlUseCase.updateStatusLed(device, enabled: enabled),
    );
  }

  Future<Result<SwitchDevice>> setTimers(
    SwitchDevice device,
    List<ScheduledTimer> timers,
  ) {
    return _runDeviceMutation(
      device.deviceId,
      () => _controlUseCase.updateTimers(device, timers),
    );
  }

  Future<Result<void>> updateDeviceWifi(
    SwitchDevice device, {
    required String ssid,
    required String password,
  }) {
    return _controlUseCase.updateWifi(
      device,
      ssid: ssid,
      password: password,
    );
  }

  Future<Result<void>> flashLocalOta(
    SwitchDevice device, {
    required String firmwareUrl,
    required String sha256Hex,
  }) async {
    final res = await _controlUseCase.flashLocalOta(
      device,
      firmwareUrl: firmwareUrl,
      sha256Hex: sha256Hex,
    );
    res.fold(
      onOk: (_) => recordActivity(
        title: 'Local OTA Triggered (${device.name})',
        subtitle: firmwareUrl,
        category: ActivityCategory.ota,
      ),
      onErr: (f) => recordActivity(
        title: 'Local OTA Rejected (${device.name})',
        subtitle: f.toString(),
        category: ActivityCategory.ota,
        isError: true,
      ),
    );
    return res;
  }

  Future<void> registerManualLanSwitch(SwitchDevice device) async {
    await _controlUseCase.saveManualEndpoint(device);
    upsertProvisionedSwitch(device);
    recordActivity(
      title: 'Manual Switch Bound: ${device.name}',
      subtitle: '${device.hostIp}:${device.port} (ID ${device.deviceId})',
      category: ActivityCategory.pairing,
    );
    await refreshDevice(device);
  }

  Future<void> removeSwitch(String deviceId) async {
    await _controlUseCase.deleteSwitch(deviceId);
    _switches = _switches.where((d) => d.deviceId != deviceId).toList();
    notifyListeners();
  }

  Future<Result<SwitchDevice>> _runDeviceMutation(
    String deviceId,
    Future<Result<SwitchDevice>> Function() action,
  ) async {
    _busyDeviceIds.add(deviceId);
    _lastError = null;
    notifyListeners();

    final res = await action();
    res.fold(
      onOk: upsertProvisionedSwitch,
      onErr: (err) => _lastError = err,
    );

    _busyDeviceIds.remove(deviceId);
    notifyListeners();
    return res;
  }
}
