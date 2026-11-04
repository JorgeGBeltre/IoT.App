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
  final SwitchDevice? localSwitch;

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

  /// Resolves 1..4 switch channels from `latestMetrics` or `model`.
  int get channelCount {
    var maxCh = 0;
    for (var i = 1; i <= 4; i++) {
      if (latestMetrics.containsKey('switch_$i') ||
          latestMetrics.containsKey('relay_$i') ||
          latestMetrics.containsKey('ch$i')) {
        maxCh = i;
      }
    }
    if (maxCh > 0) return maxCh;
    final m = model.toLowerCase();
    if (m.contains('4ch') || m.contains('4-ch')) return 4;
    if (m.contains('3ch') || m.contains('3-ch')) return 3;
    if (m.contains('2ch') || m.contains('2-ch') || m.contains('dual')) return 2;
    return 1;
  }

  bool isChannelOn(int channelIndex) {
    if (channelCount <= 1 && channelIndex <= 1) {
      if (localSwitch != null) return localSwitch!.relayOn;
      final single = latestMetrics['switch'] ??
          latestMetrics['relay'] ??
          latestMetrics['switch_1'] ??
          latestMetrics['relay_1'] ??
          latestMetrics['power_on'];
      return _truthyMetric(single);
    }
    final indexed = latestMetrics['switch_$channelIndex'] ??
        latestMetrics['relay_$channelIndex'] ??
        latestMetrics['ch$channelIndex'];
    return _truthyMetric(indexed);
  }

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
        'switch': sw.relayOn,
        if (sw.telemetry?.voltageV != null)
          'voltage_v': sw.telemetry!.voltageV,
        if (sw.telemetry?.currentA != null)
          'current_a': sw.telemetry!.currentA,
        if (sw.telemetry?.activePowerW != null)
          'power_w': sw.telemetry!.activePowerW,
        if (sw.telemetry?.dayKwh != null)
          'energy_day_kwh': sw.telemetry!.dayKwh,
      },
      localSwitch: sw,
    );
  }

  /// Resolves a complete `SwitchDevice` representation merging any local LAN
  /// endpoint (`localSwitch`) with cloud identity, metrics, and hardware settings.
  SwitchDevice toSwitchDevice() {
    final local = localSwitch;
    final resolvedChip = chipId.trim().isNotEmpty ? chipId.trim() : id;
    if (local != null) {
      return local.copyWith(
        name: name.trim().isNotEmpty ? name : local.name,
        room: room.trim().isNotEmpty ? room : local.room,
        model: model.trim().isNotEmpty ? model : local.model,
        relayOn: isChannelOn(1),
        telemetry: powerTelemetry ?? local.telemetry,
      );
    }
    return SwitchDevice(
      deviceId: resolvedChip,
      name: name,
      hostIp: '',
      room: room,
      model: model.trim().isNotEmpty ? model : 'Smart Switch',
      firmwareVersion:
          firmwareVersion.isNotEmpty ? firmwareVersion : '1.0.0',
      relayOn: isChannelOn(1),
      startupMode: startupMode,
      pulse: pulseConfig,
      sledOnline: sledOnline,
      rssiDbm: rssiDbm,
      telemetry: powerTelemetry,
      onlineLan: false,
    );
  }
}
