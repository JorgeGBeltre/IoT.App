import 'switch_device.dart';

/// Real-time or last-known geographic position reported by a platform device.
final class DevicePosition {
  const DevicePosition({
    required this.latitude,
    required this.longitude,
    required this.recordedAt,
    this.speedKph,
    this.heading,
    this.altitudeM,
    this.satellites,
    this.isLiveStream = false,
  });

  final double latitude;
  final double longitude;
  final double? speedKph;
  final double? heading;
  final double? altitudeM;
  final int? satellites;
  final DateTime recordedAt;
  final bool isLiveStream;

  bool get isValid =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude >= -90.0 &&
      latitude <= 90.0 &&
      longitude >= -180.0 &&
      longitude <= 180.0 &&
      !(latitude == 0.0 && longitude == 0.0);

  DevicePosition copyWith({
    double? latitude,
    double? longitude,
    double? speedKph,
    double? heading,
    double? altitudeM,
    int? satellites,
    DateTime? recordedAt,
    bool? isLiveStream,
  }) {
    return DevicePosition(
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      speedKph: speedKph ?? this.speedKph,
      heading: heading ?? this.heading,
      altitudeM: altitudeM ?? this.altitudeM,
      satellites: satellites ?? this.satellites,
      recordedAt: recordedAt ?? this.recordedAt,
      isLiveStream: isLiveStream ?? this.isLiveStream,
    );
  }

  factory DevicePosition.fromJson(
    Map<String, dynamic> json, {
    bool isLiveStream = false,
  }) {
    double toDouble(Object? v, [double fallback = 0.0]) {
      if (v is num) return v.toDouble();
      if (v != null) return double.tryParse(v.toString()) ?? fallback;
      return fallback;
    }

    double? toNullableDouble(Object? v) {
      if (v == null) return null;
      if (v is num) return v.toDouble();
      return double.tryParse(v.toString());
    }

    int? toNullableInt(Object? v) {
      if (v == null) return null;
      if (v is num) return v.toInt();
      return int.tryParse(v.toString());
    }

    final rawTime = json['recordedAt'] ?? json['receivedAt'] ?? json['timestamp'];
    final recorded = rawTime != null
        ? (DateTime.tryParse(rawTime.toString())?.toUtc() ??
            DateTime.now().toUtc())
        : DateTime.now().toUtc();

    return DevicePosition(
      latitude: toDouble(json['latitude']),
      longitude: toDouble(json['longitude']),
      speedKph: toNullableDouble(json['speedKph'] ?? json['speed']),
      heading: toNullableDouble(json['heading']),
      altitudeM: toNullableDouble(json['altitudeM']),
      satellites: toNullableInt(json['satellites']),
      recordedAt: recorded,
      isLiveStream: isLiveStream,
    );
  }
}

/// End-to-end command execution phase surfaced to the user interface.
enum CommandExecutionPhase {
  idle,
  sending,
  executing,
  confirmed,
  error,
  timeout;

  bool get isInFlight =>
      this == CommandExecutionPhase.sending ||
      this == CommandExecutionPhase.executing;

  String label({required bool isEs}) => switch (this) {
        CommandExecutionPhase.idle => '',
        CommandExecutionPhase.sending =>
          isEs ? 'Enviando comando' : 'Sending command',
        CommandExecutionPhase.executing =>
          isEs ? 'Ejecutando' : 'Executing',
        CommandExecutionPhase.confirmed =>
          isEs ? 'Confirmado' : 'Confirmed',
        CommandExecutionPhase.error => isEs ? 'Error' : 'Error',
        CommandExecutionPhase.timeout =>
          isEs ? 'Tiempo de espera agotado' : 'Command timed out',
      };
}

/// Correlated command lifecycle snapshot for a specific device.
final class CommandLifecycleState {
  const CommandLifecycleState({
    required this.deviceId,
    required this.phase,
    required this.updatedAt,
    this.commandId,
    this.channel,
    this.desiredState,
    this.errorMessage,
  });

  final String deviceId;
  final String? commandId;
  final int? channel;
  final bool? desiredState;
  final CommandExecutionPhase phase;
  final DateTime updatedAt;
  final String? errorMessage;

  CommandLifecycleState copyWith({
    String? commandId,
    int? channel,
    bool? desiredState,
    CommandExecutionPhase? phase,
    DateTime? updatedAt,
    String? errorMessage,
  }) {
    return CommandLifecycleState(
      deviceId: deviceId,
      commandId: commandId ?? this.commandId,
      channel: channel ?? this.channel,
      desiredState: desiredState ?? this.desiredState,
      phase: phase ?? this.phase,
      updatedAt: updatedAt ?? this.updatedAt,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

/// Sanitized firmware update availability returned by the backend (never
/// exposes package URLs, file paths, or integrity hashes).
final class DeviceFirmwareAvailability {
  const DeviceFirmwareAvailability({
    required this.deviceId,
    required this.currentVersion,
    required this.updateAvailable,
    this.availableVersion,
    this.releaseNotes,
    this.channel = 'stable',
  });

  final String deviceId;
  final String currentVersion;
  final bool updateAvailable;
  final String? availableVersion;
  final String? releaseNotes;
  final String channel;

  factory DeviceFirmwareAvailability.fromJson(Map<String, dynamic> json) {
    final rawNotes = json['releaseNotes']?.toString().trim();
    final rawAvail = json['availableVersion']?.toString().trim();
    return DeviceFirmwareAvailability(
      deviceId: (json['deviceId'] ?? '').toString(),
      currentVersion: (json['currentVersion'] ?? '').toString().trim(),
      updateAvailable: json['updateAvailable'] == true &&
          rawAvail != null &&
          rawAvail.isNotEmpty,
      availableVersion:
          (rawAvail != null && rawAvail.isNotEmpty) ? rawAvail : null,
      releaseNotes:
          (rawNotes != null && rawNotes.isNotEmpty) ? rawNotes : null,
      channel: (json['channel'] ?? 'stable').toString(),
    );
  }
}

/// High-level user-facing OTA installation stages.
enum DeviceOtaStage {
  idle,
  downloading,
  verifying,
  installing,
  rebooting,
  completed,
  error;

  bool get isActive =>
      this == DeviceOtaStage.downloading ||
      this == DeviceOtaStage.verifying ||
      this == DeviceOtaStage.installing ||
      this == DeviceOtaStage.rebooting;

  String label({required bool isEs}) => switch (this) {
        DeviceOtaStage.idle => '',
        DeviceOtaStage.downloading =>
          isEs ? 'Descargando actualización' : 'Downloading update',
        DeviceOtaStage.verifying =>
          isEs ? 'Verificando paquete' : 'Verifying package',
        DeviceOtaStage.installing =>
          isEs ? 'Instalando actualización' : 'Installing update',
        DeviceOtaStage.rebooting =>
          isEs ? 'Reiniciando dispositivo' : 'Restarting device',
        DeviceOtaStage.completed =>
          isEs ? 'Actualización completada' : 'Update completed',
        DeviceOtaStage.error => isEs
            ? 'Error durante la actualización'
            : 'Error during update',
      };
}

/// Live OTA progress snapshot for a device.
final class DeviceOtaProgressState {
  const DeviceOtaProgressState({
    required this.deviceId,
    required this.stage,
    this.percentage = 0,
    this.version,
    this.errorMessage,
  });

  final String deviceId;
  final DeviceOtaStage stage;
  final int percentage;
  final String? version;
  final String? errorMessage;
}

/// High-level device category resolved from capabilities, model, and metrics.
enum PlatformDeviceCategory {
  smartSwitch,
  gpsTracker,
  telemetrySensor,
  multiPurpose,
}

/// Unified platform device combining cloud state (`IoT.Api` + SignalR) and
/// optional local LAN switch state (`SwitchDevice`).
final class PlatformDevice {
  const PlatformDevice({
    required this.id,
    required this.chipId,
    required this.name,
    this.macAddress = '',
    this.room = '',
    this.model = '',
    this.manufacturer = '',
    this.operationalStatus = 'Offline',
    this.capabilities = const <String>[],
    this.latestMetrics = const <String, Object?>{},
    this.latestPosition,
    this.lastCommunication,
    this.wifiSsid = '',
    this.localIp = '',
    this.timers = const <ScheduledTimer>[],
    this.localSwitch,
  });

  final String id;
  final String chipId;
  final String macAddress;
  final String name;
  final String room;
  final String model;
  final String manufacturer;
  final String operationalStatus;
  final List<String> capabilities;
  final Map<String, Object?> latestMetrics;
  final DevicePosition? latestPosition;
  final DateTime? lastCommunication;
  final String wifiSsid;
  final String localIp;
  final List<ScheduledTimer> timers;
  final SwitchDevice? localSwitch;

  String get effectiveWifiSsid {
    if (localSwitch?.ssid != null && localSwitch!.ssid!.trim().isNotEmpty) {
      return localSwitch!.ssid!.trim();
    }
    if (wifiSsid.trim().isNotEmpty) return wifiSsid.trim();
    final metricSsid = latestMetrics['wifi_ssid']?.toString().trim();
    return (metricSsid != null && metricSsid.isNotEmpty) ? metricSsid : '';
  }

  String get effectiveLocalIp {
    if (localSwitch != null && localSwitch!.hostIp.trim().isNotEmpty) {
      return localSwitch!.hostIp.trim();
    }
    if (localIp.trim().isNotEmpty) return localIp.trim();
    final metricIp = latestMetrics['local_ip']?.toString().trim();
    return (metricIp != null && metricIp.isNotEmpty) ? metricIp : '';
  }

  bool get isOnline {
    final norm = operationalStatus.toLowerCase();
    return norm == 'online' ||
        norm == 'moving' ||
        norm == 'idle' ||
        norm == 'inalert' ||
        (localSwitch?.onlineLan ?? false);
  }

  bool get hasAlert => operationalStatus.toLowerCase() == 'inalert';

  bool get hasCoordinates =>
      latestPosition != null && latestPosition!.isValid;

  bool get isLivePosition =>
      hasCoordinates && (latestPosition!.isLiveStream || isOnline);

  bool get isGps {
    final caps = capabilities.map((c) => c.toLowerCase()).toSet();
    final modelLower = model.toLowerCase();
    final explicitGpsCap = caps.contains('gps') ||
        caps.contains('location') ||
        caps.contains('tracking') ||
        caps.contains('1');
    if (explicitGpsCap || hasCoordinates) {
      return true;
    }
    final explicitSwitchOnly = (caps.contains('switch') ||
            caps.contains('2') ||
            modelLower.contains('relay-wifi') ||
            modelLower.contains('smart switch') ||
            modelLower.contains('interruptor')) &&
        !modelLower.contains('gps-relay');
    if (explicitSwitchOnly) {
      return false;
    }
    return modelLower.contains('gps') ||
        modelLower.contains('gv50') ||
        modelLower.contains('gt06') ||
        modelLower.contains('tk103') ||
        modelLower.contains('teltonika') ||
        modelLower.contains('tracker') ||
        modelLower.contains('rastreador');
  }

  bool get isSensor {
    final caps = capabilities.map((c) => c.toLowerCase()).toSet();
    final modelLower = model.toLowerCase();
    return caps.contains('glp') ||
        caps.contains('leveltelemetry') ||
        caps.contains('pressure') ||
        caps.contains('sensor') ||
        caps.contains('3') ||
        caps.contains('4') ||
        latestMetrics.containsKey('tank_level_pct') ||
        latestMetrics.containsKey('level_pct') ||
        latestMetrics.containsKey('gas_ppm') ||
        latestMetrics.containsKey('pressure_bar') ||
        latestMetrics.containsKey('temperature_c') ||
        modelLower.contains('glp') ||
        modelLower.contains('sensor') ||
        modelLower.contains('tanque');
  }

  bool get isSwitch {
    if (localSwitch != null) return true;
    final caps = capabilities.map((c) => c.toLowerCase()).toSet();
    final modelLower = model.toLowerCase();
    if (caps.contains('switch') ||
        caps.contains('relay') ||
        caps.contains('actuator') ||
        caps.contains('command') ||
        caps.contains('2')) {
      return true;
    }
    if (latestMetrics.keys.any(
      (k) =>
          k == 'relay' ||
          k == 'switch' ||
          k.startsWith('switch_') ||
          k.startsWith('relay_'),
    )) {
      return true;
    }
    return modelLower.contains('switch') ||
        modelLower.contains('relay') ||
        modelLower.contains('vesis') ||
        modelLower.contains('plug') ||
        modelLower.contains('interruptor') ||
        (!isGps && !isSensor);
  }

  PlatformDeviceCategory get primaryCategory {
    if (isGps && (isSwitch || isSensor)) return PlatformDeviceCategory.multiPurpose;
    if (isGps) return PlatformDeviceCategory.gpsTracker;
    if (isSensor && !isSwitch) return PlatformDeviceCategory.telemetrySensor;
    return PlatformDeviceCategory.smartSwitch;
  }

  PlatformDeviceCategory get category => primaryCategory;

  DevicePosition? get position => latestPosition;

  double? get activePowerW =>
      metricDouble(const <String>['power_w', 'active_power_w', 'activePowerW', 'power']) ??
      localSwitch?.telemetry?.activePowerW;

  StartupMode get startupMode {
    if (localSwitch != null) return localSwitch!.startupMode;
    final raw = latestMetrics['startup'] ?? latestMetrics['startup_mode'];
    return StartupMode.fromWire(raw?.toString());
  }

  PulseConfig get pulseConfig {
    if (localSwitch != null) return localSwitch!.pulse;
    final rawEn = latestMetrics['pulse'] ?? latestMetrics['pulse_enabled'];
    final rawWidth = latestMetrics['pulseWidth'] ?? latestMetrics['pulse_width_ms'];
    final widthMs = rawWidth is num
        ? rawWidth.toInt()
        : (int.tryParse(rawWidth?.toString() ?? '') ?? 1000);
    return PulseConfig(
      enabled: _truthyMetric(rawEn),
      widthMs: widthMs >= 500 ? widthMs : 1000,
    );
  }

  bool get sledOnline {
    if (localSwitch != null) return localSwitch!.sledOnline;
    final raw = latestMetrics['sledOnline'] ?? latestMetrics['sled_online'];
    if (raw == null) return true;
    return _truthyMetric(raw);
  }

  int? get rssiDbm {
    if (localSwitch?.rssiDbm != null) return localSwitch!.rssiDbm;
    final v = metricDouble(const <String>['rssi', 'rssi_dbm', 'wifi_rssi']);
    return v?.round();
  }

  String get firmwareVersion {
    final raw = latestMetrics['fw_version'] ??
        latestMetrics['firmwareVersion'] ??
        latestMetrics['firmware_version'];
    if (raw != null && raw.toString().trim().isNotEmpty) {
      return raw.toString().trim();
    }
    return localSwitch?.firmwareVersion ?? '';
  }

  /// Monotonic hardware state version reported by the device (`state_version`).
  int get stateVersion {
    final raw = latestMetrics['state_version'] ?? latestMetrics['stateVersion'];
    var metricVer = 0;
    if (raw is num) {
      metricVer = raw.round();
    } else if (raw != null) {
      metricVer = int.tryParse(raw.toString().trim()) ?? 0;
    }
    final localVer = localSwitch?.stateVersion ?? 0;
    return metricVer >= localVer ? metricVer : localVer;
  }

  PowerTelemetry? get powerTelemetry {
    if (localSwitch?.telemetry != null) return localSwitch!.telemetry;
    final w = metricDouble(
      const <String>['power_w', 'active_power_w', 'activePowerW', 'power'],
    );
    final v = metricDouble(
      const <String>['voltage_v', 'voltageV', 'voltage'],
    );
    final a = metricDouble(
      const <String>['current_a', 'currentA', 'current'],
    );
    final day = metricDouble(
      const <String>['energy_day_kwh', 'day_kwh', 'dayKwh'],
    );
    final month = metricDouble(
      const <String>['energy_month_kwh', 'month_kwh', 'monthKwh'],
    );
    if (w == null && v == null && a == null && day == null && month == null) {
      return null;
    }
    return PowerTelemetry(
      voltageV: v ?? 0.0,
      currentA: a ?? 0.0,
      activePowerW: w ?? 0.0,
      dayKwh: day ?? 0.0,
      monthKwh: month ?? 0.0,
    );
  }

  double? get tankLevelPercent => metricDouble(
        const <String>['tank_level_pct', 'level_pct', 'glp_level', 'level'],
      );

  /// Resolves `1..16` switch actuators from explicit `channel_count`/`devices_count`,
  /// local LAN discovery, indexed telemetry keys, or model/name descriptors.
  int get channelCount {
    var maxCh = localSwitch?.channelCount ?? 1;

    for (final countKey in const <String>[
      'channel_count',
      'devices_count',
      'channels',
    ]) {
      final raw = latestMetrics[countKey];
      if (raw is num && raw >= 1 && raw <= 16) {
        final c = raw.round();
        if (c > maxCh) maxCh = c;
      } else if (raw != null) {
        final parsed = int.tryParse(raw.toString().trim());
        if (parsed != null && parsed >= 1 && parsed <= 16 && parsed > maxCh) {
          maxCh = parsed;
        }
      }
    }

    final cleanChip = chipId.trim();
    for (var i = 1; i <= 16; i++) {
      final padded = i.toString().padLeft(2, '0');
      if (latestMetrics.containsKey('switch_$i') ||
          latestMetrics.containsKey('relay_state_$i') ||
          latestMetrics.containsKey('relay_${i}_state_binary') ||
          latestMetrics.containsKey('device_switch${i}_state_binary') ||
          (cleanChip.isNotEmpty &&
              latestMetrics.containsKey('$cleanChip-${padded}_state_binary')) ||
          latestMetrics.containsKey('relay_$i') ||
          latestMetrics.containsKey('channel_$i') ||
          latestMetrics.containsKey('ch$i')) {
        if (i > maxCh) maxCh = i;
      }
    }

    final descriptor = '${model.toLowerCase()} ${name.toLowerCase()}';
    final gangMatch = RegExp(
      r'\b([1-9]|1[0-6])\s*(?:-?\s*(?:ch|canales|gang|relays|switches))\b',
    ).firstMatch(descriptor);
    if (gangMatch != null) {
      final n = int.tryParse(gangMatch.group(1) ?? '');
      if (n != null && n >= 1 && n <= 16 && n > maxCh) {
        maxCh = n;
      }
    } else if (descriptor.contains('quad') && maxCh < 4) {
      maxCh = 4;
    } else if (descriptor.contains('triple') && maxCh < 3) {
      maxCh = 3;
    } else if ((descriptor.contains('dual') || descriptor.contains('doble')) &&
        maxCh < 2) {
      maxCh = 2;
    }

    return maxCh < 1 ? 1 : maxCh;
  }

  bool isChannelOn(int channelIndex) {
    final idx = channelIndex < 1 ? 1 : channelIndex;
    final cleanChip = chipId.trim();
    final padded = idx.toString().padLeft(2, '0');

    final indexedMetric = latestMetrics['switch_$idx'] ??
        latestMetrics['relay_state_$idx'] ??
        latestMetrics['relay_${idx}_state_binary'] ??
        latestMetrics['device_switch${idx}_state_binary'] ??
        (cleanChip.isNotEmpty
            ? latestMetrics['$cleanChip-${padded}_state_binary']
            : null) ??
        latestMetrics['relay_$idx'] ??
        latestMetrics['channel_$idx'] ??
        latestMetrics['ch$idx'];

    if (indexedMetric != null) {
      return _truthyMetric(indexedMetric);
    }

    if (idx == 1) {
      final singleMetric = latestMetrics['switch'] ??
          latestMetrics['relay_state'] ??
          latestMetrics['relay'] ??
          latestMetrics['power_on'];
      if (singleMetric != null) {
        return _truthyMetric(singleMetric);
      }
    }

    if (localSwitch != null) {
      return localSwitch!.isChannelOn(idx);
    }

    return false;
  }

  bool get anyChannelOn {
    final total = channelCount;
    for (var ch = 1; ch <= total; ch++) {
      if (isChannelOn(ch)) return true;
    }
    return false;
  }

  bool get allChannelsOff => !anyChannelOn;

  double? metricDouble(List<String> candidateKeys) {
    for (final k in candidateKeys) {
      final v = latestMetrics[k];
      if (v is num) return v.toDouble();
      if (v != null) {
        final parsed = double.tryParse(v.toString());
        if (parsed != null) return parsed;
      }
    }
    return null;
  }

  static bool _truthyMetric(Object? value) {
    if (value is bool) return value;
    if (value is num) return value > 0;
    if (value is String) {
      final s = value.trim().toLowerCase();
      return s == 'on' || s == 'true' || s == '1';
    }
    return false;
  }

  PlatformDevice copyWith({
    String? id,
    String? chipId,
    String? macAddress,
    String? name,
    String? room,
    String? model,
    String? manufacturer,
    String? operationalStatus,
    List<String>? capabilities,
    Map<String, Object?>? latestMetrics,
    DevicePosition? latestPosition,
    DateTime? lastCommunication,
    String? wifiSsid,
    String? localIp,
    List<ScheduledTimer>? timers,
    SwitchDevice? localSwitch,
  }) {
    return PlatformDevice(
      id: id ?? this.id,
      chipId: chipId ?? this.chipId,
      macAddress: macAddress ?? this.macAddress,
      name: name ?? this.name,
      room: room ?? this.room,
      model: model ?? this.model,
      manufacturer: manufacturer ?? this.manufacturer,
      operationalStatus: operationalStatus ?? this.operationalStatus,
      capabilities: capabilities ?? this.capabilities,
      latestMetrics: latestMetrics ?? this.latestMetrics,
      latestPosition: latestPosition ?? this.latestPosition,
      lastCommunication: lastCommunication ?? this.lastCommunication,
      wifiSsid: wifiSsid ?? this.wifiSsid,
      localIp: localIp ?? this.localIp,
      timers: timers ?? this.timers,
      localSwitch: localSwitch ?? this.localSwitch,
    );
  }

  factory PlatformDevice.fromJson(
    Map<String, dynamic> json, {
    SwitchDevice? localSwitch,
  }) {
    final rawCaps = json['capabilities'];
    final caps = rawCaps is List
        ? rawCaps.map((e) => e.toString()).toList()
        : const <String>[];

    final rawMetrics = json['latestMetrics'];
    final metrics = <String, Object?>{};
    if (rawMetrics is Map) {
      for (final entry in rawMetrics.entries) {
        metrics[entry.key.toString()] = entry.value;
      }
    }
    final dtoChannels = json['channelCount'];
    if (dtoChannels is num &&
        dtoChannels >= 1 &&
        dtoChannels <= 16 &&
        !metrics.containsKey('channel_count')) {
      metrics['channel_count'] = dtoChannels.round();
    }

    DevicePosition? pos;
    final rawPos = json['latestPosition'];
    if (rawPos is Map<String, dynamic>) {
      final candidate = DevicePosition.fromJson(rawPos);
      if (candidate.isValid) {
        pos = candidate;
      }
    } else if (rawPos is Map) {
      final candidate = DevicePosition.fromJson(
        rawPos.map((k, v) => MapEntry(k.toString(), v)),
      );
      if (candidate.isValid) {
        pos = candidate;
      }
    }

    final rawLast = json['lastCommunication'] ?? json['lastSeenAt'];
    final lastComm =
        rawLast != null ? DateTime.tryParse(rawLast.toString())?.toUtc() : null;

    return PlatformDevice(
      id: (json['id'] ?? '').toString(),
      chipId: (json['chipId'] ?? '').toString(),
      macAddress: (json['macAddress'] ?? '').toString(),
      name: (json['name'] ?? 'Dispositivo').toString(),
      room: (json['groupName'] ?? json['room'] ?? localSwitch?.room ?? '')
          .toString(),
      model: (json['model'] ?? localSwitch?.model ?? '').toString(),
      manufacturer: (json['manufacturer'] ?? '').toString(),
      operationalStatus: (json['operationalStatus'] ?? 'Offline').toString(),
      capabilities: caps,
      latestMetrics: metrics,
      latestPosition: pos,
      lastCommunication: lastComm ?? pos?.recordedAt,
      wifiSsid: (json['wifiSsid'] ?? metrics['wifi_ssid'] ?? '').toString(),
      localIp: (json['localIp'] ?? metrics['local_ip'] ?? '').toString(),
      localSwitch: localSwitch,
    );
  }

  factory PlatformDevice.fromLocalSwitch(SwitchDevice sw) {
    return PlatformDevice(
      id: sw.deviceId,
      chipId: sw.deviceId,
      name: sw.name,
      room: sw.room,
      model: sw.model,
      operationalStatus: sw.onlineLan ? 'Online' : 'Offline',
      capabilities: const <String>['Switch', 'Telemetry'],
      latestMetrics: <String, Object?>{
        'channel_count': sw.channelCount,
        'switch': sw.isChannelOn(1),
        if (sw.stateVersion > 0) 'state_version': sw.stateVersion,
        for (var ch = 1; ch <= sw.channelCount; ch++)
          'switch_$ch': sw.isChannelOn(ch),
        if (sw.telemetry?.voltageV != null)
          'voltage_v': sw.telemetry!.voltageV,
        if (sw.telemetry?.currentA != null)
          'current_a': sw.telemetry!.currentA,
        if (sw.telemetry?.activePowerW != null)
          'power_w': sw.telemetry!.activePowerW,
        if (sw.telemetry?.dayKwh != null)
          'energy_day_kwh': sw.telemetry!.dayKwh,
      },
      wifiSsid: sw.ssid ?? '',
      localIp: sw.hostIp,
      timers: sw.timers,
      localSwitch: sw,
    );
  }

  /// Resolves a complete `SwitchDevice` representation merging any local LAN
  /// endpoint (`localSwitch`) with cloud identity, metrics, and hardware settings.
  SwitchDevice toSwitchDevice() {
    final local = localSwitch;
    final resolvedChip = chipId.trim().isNotEmpty ? chipId.trim() : id;
    final totalCh = channelCount;
    final chStates = <int, bool>{
      for (var ch = 1; ch <= totalCh; ch++) ch: isChannelOn(ch),
    };
    final resolvedSsid = effectiveWifiSsid;
    final resolvedIp = effectiveLocalIp;
    final resolvedTimers =
        timers.isNotEmpty ? timers : (local?.timers ?? const <ScheduledTimer>[]);
    if (local != null) {
      final hasCloudSwitchMetric = latestMetrics.keys.any(
        (k) =>
            k == 'switch' ||
            k == 'relay' ||
            k.startsWith('switch_') ||
            k.startsWith('relay_'),
      );
      final localNewer =
          local.onlineLan &&
          local.stateVersion > 0 &&
          (!hasCloudSwitchMetric || local.stateVersion > stateVersion);
      final resolvedChStates = localNewer
          ? <int, bool>{
              for (var ch = 1; ch <= totalCh; ch++) ch: local.isChannelOn(ch),
            }
          : chStates;
      return local.copyWith(
        name: name.trim().isNotEmpty ? name : local.name,
        hostIp: local.hostIp.trim().isNotEmpty ? local.hostIp : resolvedIp,
        room: room.trim().isNotEmpty ? room : local.room,
        model: model.trim().isNotEmpty ? model : local.model,
        firmwareVersion:
            firmwareVersion.isNotEmpty ? firmwareVersion : local.firmwareVersion,
        relayOn: resolvedChStates[1] ?? isChannelOn(1),
        channelCount: totalCh,
        channelStates: resolvedChStates,
        stateVersion: stateVersion,
        ssid: resolvedSsid.isNotEmpty ? resolvedSsid : local.ssid,
        timers: resolvedTimers,
        telemetry: powerTelemetry ?? local.telemetry,
      );
    }
    return SwitchDevice(
      deviceId: resolvedChip,
      name: name,
      hostIp: resolvedIp,
      room: room,
      model: model.trim().isNotEmpty ? model : 'Smart Switch',
      firmwareVersion:
          firmwareVersion.isNotEmpty ? firmwareVersion : '1.0.0',
      relayOn: isChannelOn(1),
      channelCount: totalCh,
      channelStates: chStates,
      stateVersion: stateVersion,
      startupMode: startupMode,
      pulse: pulseConfig,
      sledOnline: sledOnline,
      rssiDbm: rssiDbm,
      ssid: resolvedSsid.isNotEmpty ? resolvedSsid : null,
      timers: resolvedTimers,
      telemetry: powerTelemetry,
      onlineLan: false,
    );
  }
}
