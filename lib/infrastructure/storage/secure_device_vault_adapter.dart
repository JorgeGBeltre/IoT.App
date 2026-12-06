import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/local_scene.dart';
import '../../domain/entities/switch_device.dart';
import '../../domain/repositories/i_device_vault_repository.dart';

/// Optional contract for vaults that partition keys per `tenantId_userId`.
abstract interface class IAccountScopedDeviceVault {
  void bindNamespace(String? namespace);
}

/// Persists provisioned switches, room assignments, local scenes, and symmetric
/// `deviceKey` secrets using OS-backed encrypted storage.
final class SecureDeviceVaultAdapter
    implements IDeviceVaultRepository, IAccountScopedDeviceVault {
  SecureDeviceVaultAdapter({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(
                encryptedSharedPreferences: true,
                resetOnError: true,
              ),
              // Keychain atado a ESTE dispositivo: la deviceKey/selfApiKey no deben
              // migrar por backup/iCloud a otro equipo.
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.unlocked_this_device,
              ),
            );

  static const String _vaultStorageKey =
      'iot_app_provisioned_switches_v1';
  static const String _scenesStorageKey = 'iot_app_local_scenes_v1';

  final FlutterSecureStorage _storage;
  String? _namespace;

  /// Partitions the encrypted vault by authenticated `tenantId_userId` so
  /// shared-phone sessions never read or overwrite another account's keys.
  @override
  void bindNamespace(String? namespace) {
    final sanitized = namespace
        ?.trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    _namespace = (sanitized != null && sanitized.isNotEmpty) ? sanitized : null;
  }

  String get _effectiveVaultKey =>
      _namespace == null ? _vaultStorageKey : '${_vaultStorageKey}_$_namespace';

  String get _effectiveScenesKey => _namespace == null
      ? _scenesStorageKey
      : '${_scenesStorageKey}_$_namespace';

  @override
  Future<Result<List<SwitchDevice>>> loadSavedSwitches() async {
    try {
      final raw = await _storage.read(key: _effectiveVaultKey);
      if (raw == null || raw.isEmpty) {
        return const Ok(<SwitchDevice>[]);
      }
      final list = jsonDecode(raw);
      if (list is! List) {
        return const Ok(<SwitchDevice>[]);
      }
      final devices = <SwitchDevice>[];
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          devices.add(_fromJson(item));
        }
      }
      return Ok(devices);
    } catch (e) {
      return Err(TransportFailure('Failed to read secure device vault: $e'));
    }
  }

  @override
  Future<Result<void>> upsertSwitch(SwitchDevice device) async {
    final currentRes = await loadSavedSwitches();
    final list = List<SwitchDevice>.of(
      currentRes.valueOrNull ?? const <SwitchDevice>[],
    );
    final idx = list.indexWhere((d) => d.deviceId == device.deviceId);
    if (idx >= 0) {
      list[idx] = device;
    } else {
      list.insert(0, device);
    }
    return _persistAll(list);
  }

  @override
  Future<Result<void>> removeSwitch(String deviceId) async {
    final currentRes = await loadSavedSwitches();
    final list = (currentRes.valueOrNull ?? const <SwitchDevice>[])
        .where((d) => d.deviceId != deviceId)
        .toList();
    return _persistAll(list);
  }

  @override
  Future<Result<List<LocalScene>>> loadSavedScenes() async {
    try {
      final raw = await _storage.read(key: _effectiveScenesKey);
      if (raw == null || raw.isEmpty) {
        return const Ok(<LocalScene>[]);
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const Ok(<LocalScene>[]);
      }
      final scenes = <LocalScene>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          final actionsRaw = item['actions'];
          final actions = <SceneSwitchAction>[];
          if (actionsRaw is List) {
            for (final a in actionsRaw) {
              if (a is Map<String, dynamic>) {
                actions.add(
                  SceneSwitchAction(
                    deviceId: (a['deviceId'] ?? '').toString(),
                    deviceName: (a['deviceName'] ?? 'Switch').toString(),
                    turnOn: a['turnOn'] == true,
                  ),
                );
              }
            }
          }
          scenes.add(
            LocalScene(
              id: (item['id'] ?? '').toString(),
              name: (item['name'] ?? 'Scene').toString(),
              trigger: SceneTriggerType.fromWire(item['trigger']?.toString()),
              actions: actions,
              enabled: item['enabled'] != false,
            ),
          );
        }
      }
      return Ok(scenes);
    } catch (e) {
      return Err(TransportFailure('Failed to read local scenes: $e'));
    }
  }

  @override
  Future<Result<void>> saveScenes(List<LocalScene> scenes) async {
    try {
      final encoded = jsonEncode(
        scenes
            .map(
              (sc) => <String, dynamic>{
                'id': sc.id,
                'name': sc.name,
                'trigger': sc.trigger.wireValue,
                'enabled': sc.enabled,
                'actions': sc.actions
                    .map(
                      (a) => <String, dynamic>{
                        'deviceId': a.deviceId,
                        'deviceName': a.deviceName,
                        'turnOn': a.turnOn,
                      },
                    )
                    .toList(),
              },
            )
            .toList(),
      );
      await _storage.write(key: _effectiveScenesKey, value: encoded);
      return const Ok(null);
    } catch (e) {
      return Err(TransportFailure('Failed to save local scenes: $e'));
    }
  }

  @override
  Future<Result<void>> wipeAll() async {
    try {
      await _storage.delete(key: _effectiveVaultKey);
      await _storage.delete(key: _effectiveScenesKey);
      await _storage.delete(key: _vaultStorageKey);
      await _storage.delete(key: _scenesStorageKey);
      _namespace = null;
      return const Ok(null);
    } catch (e) {
      return Err(TransportFailure('Failed to wipe secure device vault: $e'));
    }
  }

  Future<Result<void>> _persistAll(List<SwitchDevice> devices) async {
    try {
      final encoded = jsonEncode(devices.map(_toJson).toList());
      await _storage.write(key: _effectiveVaultKey, value: encoded);
      return const Ok(null);
    } catch (e) {
      return Err(TransportFailure('Failed to write secure device vault: $e'));
    }
  }

  static Map<String, dynamic> _toJson(SwitchDevice d) => <String, dynamic>{
        'deviceId': d.deviceId,
        'name': d.name,
        'hostIp': d.hostIp,
        'room': d.room,
        'port': d.port,
        'model': d.model,
        'uiid': d.uiid,
        'firmwareVersion': d.firmwareVersion,
        'deviceKey': d.deviceKey,
        'selfApiKey': d.selfApiKey,
        'encryptedLan': d.encryptedLan,
        'relayOn': d.relayOn,
        'startupMode': d.startupMode.wireValue,
        'pulseEnabled': d.pulse.enabled,
        'pulseWidthMs': d.pulse.widthMs,
        'sledOnline': d.sledOnline,
        'ssid': d.ssid,
      };

  static SwitchDevice _fromJson(Map<String, dynamic> m) {
    return SwitchDevice(
      deviceId: (m['deviceId'] ?? '').toString(),
      name: (m['name'] ?? 'Smart Switch').toString(),
      hostIp: (m['hostIp'] ?? '').toString(),
      room: (m['room'] ?? '').toString(),
      port: int.tryParse('${m['port'] ?? 8081}') ?? 8081,
      model: (m['model'] ?? 'Smart Switch').toString(),
      uiid: int.tryParse('${m['uiid'] ?? 32}') ?? 32,
      firmwareVersion: (m['firmwareVersion'] ?? '3.7.1').toString(),
      deviceKey: (m['deviceKey'] ?? '').toString(),
      selfApiKey:
          (m['selfApiKey'] ?? '00000000-0000-0000-0000-000000000000').toString(),
      encryptedLan: m['encryptedLan'] == true,
      relayOn: m['relayOn'] == true,
      startupMode: StartupMode.fromWire(m['startupMode']?.toString()),
      pulse: PulseConfig(
        enabled: m['pulseEnabled'] == true,
        widthMs: int.tryParse('${m['pulseWidthMs'] ?? 1000}') ?? 1000,
      ),
      sledOnline: m['sledOnline'] != false,
      ssid: m['ssid']?.toString(),
    );
  }
}
