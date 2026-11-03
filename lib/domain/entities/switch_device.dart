enum StartupMode {
  off('off', 'Always OFF after power loss'),
  on('on', 'Always ON after power loss'),
  stay('stay', 'Restore last state before power loss');

  const StartupMode(this.wireValue, this.label);
  final String wireValue;
  final String label;

  static StartupMode fromWire(String? value) {
    return switch (value?.toLowerCase()) {
      'on' => StartupMode.on,
      'stay' => StartupMode.stay,
      _ => StartupMode.off,
    };
  }
}

final class PulseConfig {
  const PulseConfig({
    required this.enabled,
    required this.widthMs,
  });

  static const PulseConfig disabledDefault = PulseConfig(
    enabled: false,
    widthMs: 1000,
  );

  final bool enabled;
  final int widthMs;

  PulseConfig copyWith({bool? enabled, int? widthMs}) {
    return PulseConfig(
      enabled: enabled ?? this.enabled,
      widthMs: widthMs ?? this.widthMs,
    );
  }
}

enum TimerRepeatType {
  once('once', 'Single Shot (UTC ISO)'),
  repeat('repeat', 'Recurring Cron Schedule'),
  duration('duration', 'Loop / Cycle Timer');

  const TimerRepeatType(this.wireValue, this.label);
  final String wireValue;
  final String label;

  static TimerRepeatType fromWire(String? value) {
    return switch (value?.toLowerCase()) {
      'repeat' => TimerRepeatType.repeat,
      'duration' => TimerRepeatType.duration,
      _ => TimerRepeatType.once,
    };
  }
}

final class ScheduledTimer {
  const ScheduledTimer({
    required this.id,
    required this.enabled,
    required this.type,
    required this.atExpression,
    required this.targetSwitchOn,
  });

  final String id;
  final bool enabled;
  final TimerRepeatType type;
  final String atExpression;
  final bool targetSwitchOn;

  Map<String, dynamic> toZeroconfJson() => <String, dynamic>{
        'mId': id,
        'enabled': enabled ? 1 : 0,
        'type': type.wireValue,
        'at': atExpression,
        'do': <String, dynamic>{'switch': targetSwitchOn ? 'on' : 'off'},
      };
}

final class PowerTelemetry {
  const PowerTelemetry({
    required this.voltageV,
    required this.currentA,
    required this.activePowerW,
    this.dayKwh = 0.0,
    this.monthKwh = 0.0,
  });

  final double voltageV;
  final double currentA;
  final double activePowerW;
  final double dayKwh;
  final double monthKwh;
}

final class SwitchDevice {
  const SwitchDevice({
    required this.deviceId,
    required this.name,
    required this.hostIp,
    this.room = '',
    this.port = 8081,
    this.model = 'Smart Switch',
    this.uiid = 32,
    this.firmwareVersion = '3.7.1',
    this.deviceKey = '',
    this.selfApiKey = '00000000-0000-0000-0000-000000000000',
    this.encryptedLan = false,
    this.relayOn = false,
    this.startupMode = StartupMode.off,
    this.pulse = PulseConfig.disabledDefault,
    this.sledOnline = true,
    this.rssiDbm,
    this.ssid,
    this.sequence = 0,
    this.timers = const <ScheduledTimer>[],
    this.telemetry,
    this.onlineLan = false,
  });

  final String deviceId;
  final String name;
  final String hostIp;
  final String room;
  final int port;
  final String model;
  final int uiid;
  final String firmwareVersion;
  final String deviceKey;
  final String selfApiKey;
  final bool encryptedLan;
  final bool relayOn;
  final StartupMode startupMode;
  final PulseConfig pulse;
  final bool sledOnline;
  final int? rssiDbm;
  final String? ssid;
  final int sequence;
  final List<ScheduledTimer> timers;
  final PowerTelemetry? telemetry;
  final bool onlineLan;

  bool get hasDeviceKey => deviceKey.trim().isNotEmpty;

  SwitchDevice copyWith({
    String? name,
    String? hostIp,
    String? room,
    int? port,
    String? model,
    int? uiid,
    String? firmwareVersion,
    String? deviceKey,
    String? selfApiKey,
    bool? encryptedLan,
    bool? relayOn,
    StartupMode? startupMode,
    PulseConfig? pulse,
    bool? sledOnline,
    int? rssiDbm,
    String? ssid,
    int? sequence,
    List<ScheduledTimer>? timers,
    PowerTelemetry? telemetry,
    bool? onlineLan,
  }) {
    return SwitchDevice(
      deviceId: deviceId,
      name: name ?? this.name,
      hostIp: hostIp ?? this.hostIp,
      room: room ?? this.room,
      port: port ?? this.port,
      model: model ?? this.model,
      uiid: uiid ?? this.uiid,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      deviceKey: deviceKey ?? this.deviceKey,
      selfApiKey: selfApiKey ?? this.selfApiKey,
      encryptedLan: encryptedLan ?? this.encryptedLan,
      relayOn: relayOn ?? this.relayOn,
      startupMode: startupMode ?? this.startupMode,
      pulse: pulse ?? this.pulse,
      sledOnline: sledOnline ?? this.sledOnline,
      rssiDbm: rssiDbm ?? this.rssiDbm,
      ssid: ssid ?? this.ssid,
      sequence: sequence ?? this.sequence,
      timers: timers ?? this.timers,
      telemetry: telemetry ?? this.telemetry,
      onlineLan: onlineLan ?? this.onlineLan,
    );
  }
}

