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
  once('once', 'Countdown Timer'),
  repeat('repeat', 'Recurring Schedule'),
  duration('duration', 'Loop / Cycle Timer');

  const TimerRepeatType(this.wireValue, this.label);
  final String wireValue;
  final String label;

  static TimerRepeatType fromWire(String? value) {
    return switch (value?.trim().toLowerCase()) {
      'repeat' || 'schedule' => TimerRepeatType.repeat,
      'duration' || 'loop' => TimerRepeatType.duration,
      _ => TimerRepeatType.once,
    };
  }
}

final class ScheduledTimer {
  const ScheduledTimer({
    required this.id,
    required this.enabled,
    required this.type,
    this.channel = 1,
    this.targetSwitchOn = true,
    this.hourUtc = 0,
    this.minuteUtc = 0,
    this.weekdaysMask = 0x7F,
    this.targetEpochSec = 0,
    this.cycleStartEpochSec = 0,
    this.cyclePeriodSec = 120,
    this.cycleOnDurationSec = 60,
    this.startSwitchOn = true,
    this.endSwitchOn = false,
  });

  factory ScheduledTimer.fromLocalSchedule({
    required String id,
    bool enabled = true,
    int channel = 1,
    required int localHour,
    required int localMinute,
    required int localWeekdaysMask,
    required bool turnOn,
    int? timeZoneOffsetMinutes,
  }) {
    final offsetMin =
        timeZoneOffsetMinutes ?? DateTime.now().timeZoneOffset.inMinutes;
    final totalUtcMinutes = localHour * 60 + localMinute - offsetMin;
    final dayShift = (totalUtcMinutes / 1440).floor();
    final utcMinOfDay = ((totalUtcMinutes % 1440) + 1440) % 1440;
    final utcMask = localWeekdaysMask == 0
        ? 0
        : _shiftWeekdayMask(localWeekdaysMask, dayShift);

    return ScheduledTimer(
      id: id,
      enabled: enabled,
      type: TimerRepeatType.repeat,
      channel: channel.clamp(0, 16),
      targetSwitchOn: turnOn,
      hourUtc: utcMinOfDay ~/ 60,
      minuteUtc: utcMinOfDay % 60,
      weekdaysMask: utcMask,
    );
  }

  factory ScheduledTimer.countdown({
    required String id,
    bool enabled = true,
    int channel = 1,
    required int targetEpochSec,
    required bool turnOn,
  }) {
    return ScheduledTimer(
      id: id,
      enabled: enabled,
      type: TimerRepeatType.once,
      channel: channel.clamp(0, 16),
      targetSwitchOn: turnOn,
      targetEpochSec: targetEpochSec,
    );
  }

  factory ScheduledTimer.loop({
    required String id,
    bool enabled = true,
    int channel = 1,
    required int onDurationSec,
    required int offDurationSec,
    int? startEpochSec,
    bool startOn = true,
  }) {
    final safeOn = onDurationSec < 1 ? 1 : onDurationSec;
    final safeOff = offDurationSec < 1 ? 1 : offDurationSec;
    final nowEpoch = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    return ScheduledTimer(
      id: id,
      enabled: enabled,
      type: TimerRepeatType.duration,
      channel: channel.clamp(0, 16),
      cycleStartEpochSec: startEpochSec ?? nowEpoch,
      cyclePeriodSec: safeOn + safeOff,
      cycleOnDurationSec: safeOn,
      startSwitchOn: startOn,
      endSwitchOn: !startOn,
    );
  }

  factory ScheduledTimer.fromJson(Map<String, dynamic> json) {
    int toInt(Object? v, [int fallback = 0]) {
      if (v is num) return v.toInt();
      if (v != null) return int.tryParse(v.toString().trim()) ?? fallback;
      return fallback;
    }

    bool parseSw(Object? raw, {bool fallback = false}) {
      if (raw is Map) {
        final s = raw['switch']?.toString().trim().toLowerCase();
        if (s != null) return s == 'on' || s == '1' || s == 'true';
      }
      if (raw is String) {
        final s = raw.trim().toLowerCase();
        return s == 'on' || s == '1' || s == 'true';
      }
      if (raw is bool) return raw;
      return fallback;
    }

    final rawEnabled = json['enabled'];
    final enabled = rawEnabled == null
        ? true
        : (rawEnabled is bool
            ? rawEnabled
            : (rawEnabled is num
                ? rawEnabled != 0
                : rawEnabled.toString().toLowerCase() == 'true' ||
                    rawEnabled.toString() == '1'));

    final type = TimerRepeatType.fromWire(json['type']?.toString());
    final rawChannel = json.containsKey('channel')
        ? toInt(json['channel'], 1)
        : (json.containsKey('outlet') ? toInt(json['outlet'], 0) + 1 : 1);

    final startOn = parseSw(json['startDo'], fallback: true);
    final endOn = parseSw(json['endDo'], fallback: !startOn);

    return ScheduledTimer(
      id: (json['id'] ?? json['mId'] ?? 'tmr_1').toString(),
      enabled: enabled,
      type: type,
      channel: rawChannel.clamp(0, 16),
      targetSwitchOn: parseSw(
        json['do'] ?? json['action'],
        fallback: true,
      ),
      hourUtc: toInt(json['hour'], 0).clamp(0, 23),
      minuteUtc: toInt(json['minute'], 0).clamp(0, 59),
      weekdaysMask: toInt(json['weekdays'], 0x7F) & 0x7F,
      targetEpochSec: toInt(json['at'] ?? json['targetEpochSec'], 0),
      cycleStartEpochSec: toInt(json['startAt'], 0),
      cyclePeriodSec: toInt(json['periodSec'], 120),
      cycleOnDurationSec: toInt(json['onDurationSec'], 60),
      startSwitchOn: startOn,
      endSwitchOn: endOn,
    );
  }

  final String id;
  final bool enabled;
  final TimerRepeatType type;
  /// `0` = all channels, `1..16` = specific 1-based channel.
  final int channel;
  final bool targetSwitchOn;
  final int hourUtc;
  final int minuteUtc;
  final int weekdaysMask;
  final int targetEpochSec;
  final int cycleStartEpochSec;
  final int cyclePeriodSec;
  final int cycleOnDurationSec;
  final bool startSwitchOn;
  final bool endSwitchOn;

  int get cycleOffDurationSec {
    final off = cyclePeriodSec - cycleOnDurationSec;
    return off < 1 ? 1 : off;
  }

  ({int hourLocal, int minuteLocal, int weekdaysLocal}) toLocalSchedule({
    int? timeZoneOffsetMinutes,
  }) {
    final offsetMin =
        timeZoneOffsetMinutes ?? DateTime.now().timeZoneOffset.inMinutes;
    final totalLocalMinutes = hourUtc * 60 + minuteUtc + offsetMin;
    final dayShift = (totalLocalMinutes / 1440).floor();
    final localMinOfDay = ((totalLocalMinutes % 1440) + 1440) % 1440;
    return (
      hourLocal: localMinOfDay ~/ 60,
      minuteLocal: localMinOfDay % 60,
      weekdaysLocal: weekdaysMask == 0
          ? 0
          : _shiftWeekdayMask(weekdaysMask, dayShift),
    );
  }

  String get atExpression => humanTitle(isEs: true);

  String humanTitle({required bool isEs, int? timeZoneOffsetMinutes}) {
    switch (type) {
      case TimerRepeatType.repeat:
        final local =
            toLocalSchedule(timeZoneOffsetMinutes: timeZoneOffsetMinutes);
        final hh = local.hourLocal.toString().padLeft(2, '0');
        final mm = local.minuteLocal.toString().padLeft(2, '0');
        return '$hh:$mm';
      case TimerRepeatType.once:
        final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
        final diff = targetEpochSec - nowSec;
        if (diff <= 0) {
          return isEs ? 'Finalizado' : 'Completed';
        }
        return isEs
            ? 'En ${formatDurationHuman(diff, isEs: true)}'
            : 'In ${formatDurationHuman(diff, isEs: false)}';
      case TimerRepeatType.duration:
        final onTxt = formatDurationHuman(cycleOnDurationSec, isEs: isEs);
        final offTxt = formatDurationHuman(cycleOffDurationSec, isEs: isEs);
        return isEs
            ? '$onTxt encendido · $offTxt apagado'
            : '$onTxt ON · $offTxt OFF';
    }
  }

  String humanSubtitle({
    required bool isEs,
    int channelCount = 1,
    int? timeZoneOffsetMinutes,
  }) {
    final parts = <String>[];
    switch (type) {
      case TimerRepeatType.repeat:
        final local =
            toLocalSchedule(timeZoneOffsetMinutes: timeZoneOffsetMinutes);
        parts.add(formatWeekdaysMask(local.weekdaysLocal, isEs: isEs));
        parts.add(
          targetSwitchOn
              ? (isEs ? 'Encender' : 'Turn ON')
              : (isEs ? 'Apagar' : 'Turn OFF'),
        );
      case TimerRepeatType.once:
        if (targetEpochSec > 1000000000) {
          final dt = DateTime.fromMillisecondsSinceEpoch(
            targetEpochSec * 1000,
            isUtc: true,
          ).toLocal();
          final hh = dt.hour.toString().padLeft(2, '0');
          final mm = dt.minute.toString().padLeft(2, '0');
          final ss = dt.second.toString().padLeft(2, '0');
          parts.add(isEs ? 'Hora objetivo $hh:$mm:$ss' : 'Target $hh:$mm:$ss');
        }
        parts.add(
          targetSwitchOn
              ? (isEs ? 'Encender' : 'Turn ON')
              : (isEs ? 'Apagar' : 'Turn OFF'),
        );
      case TimerRepeatType.duration:
        parts.add(
          startSwitchOn
              ? (isEs ? 'Inicia encendido' : 'Starts ON')
              : (isEs ? 'Inicia apagado' : 'Starts OFF'),
        );
    }

    if (channelCount > 1) {
      if (channel == 0) {
        parts.add(isEs ? 'Todos los canales' : 'All channels');
      } else {
        parts.add(isEs ? 'Interruptor $channel' : 'Switch $channel');
      }
    }
    return parts.join(' • ');
  }

  ScheduledTimer copyWith({
    String? id,
    bool? enabled,
    TimerRepeatType? type,
    int? channel,
    bool? targetSwitchOn,
    int? hourUtc,
    int? minuteUtc,
    int? weekdaysMask,
    int? targetEpochSec,
    int? cycleStartEpochSec,
    int? cyclePeriodSec,
    int? cycleOnDurationSec,
    bool? startSwitchOn,
    bool? endSwitchOn,
  }) {
    return ScheduledTimer(
      id: id ?? this.id,
      enabled: enabled ?? this.enabled,
      type: type ?? this.type,
      channel: channel ?? this.channel,
      targetSwitchOn: targetSwitchOn ?? this.targetSwitchOn,
      hourUtc: hourUtc ?? this.hourUtc,
      minuteUtc: minuteUtc ?? this.minuteUtc,
      weekdaysMask: weekdaysMask ?? this.weekdaysMask,
      targetEpochSec: targetEpochSec ?? this.targetEpochSec,
      cycleStartEpochSec: cycleStartEpochSec ?? this.cycleStartEpochSec,
      cyclePeriodSec: cyclePeriodSec ?? this.cyclePeriodSec,
      cycleOnDurationSec: cycleOnDurationSec ?? this.cycleOnDurationSec,
      startSwitchOn: startSwitchOn ?? this.startSwitchOn,
      endSwitchOn: endSwitchOn ?? this.endSwitchOn,
    );
  }

  Map<String, dynamic> toApiJson() {
    switch (type) {
      case TimerRepeatType.repeat:
        return <String, dynamic>{
          'id': id,
          'enabled': enabled,
          'type': 'repeat',
          'channel': channel,
          'hour': hourUtc,
          'minute': minuteUtc,
          'weekdays': weekdaysMask,
          'do': <String, dynamic>{'switch': targetSwitchOn ? 'on' : 'off'},
        };
      case TimerRepeatType.once:
        return <String, dynamic>{
          'id': id,
          'enabled': enabled,
          'type': 'once',
          'channel': channel,
          'at': targetEpochSec,
          'do': <String, dynamic>{'switch': targetSwitchOn ? 'on' : 'off'},
        };
      case TimerRepeatType.duration:
        return <String, dynamic>{
          'id': id,
          'enabled': enabled,
          'type': 'duration',
          'channel': channel,
          'startAt': cycleStartEpochSec,
          'periodSec': cyclePeriodSec,
          'onDurationSec': cycleOnDurationSec,
          'startDo': <String, dynamic>{'switch': startSwitchOn ? 'on' : 'off'},
          'endDo': <String, dynamic>{'switch': endSwitchOn ? 'on' : 'off'},
        };
    }
  }

  Map<String, dynamic> toZeroconfJson() => toApiJson();

  static int _shiftWeekdayMask(int mask, int dayShift) {
    if (mask <= 0 || dayShift == 0) return mask & 0x7F;
    var out = 0;
    for (var d = 0; d < 7; d++) {
      if ((mask & (1 << d)) != 0) {
        final shifted = (((d + dayShift) % 7) + 7) % 7;
        out |= (1 << shifted);
      }
    }
    return out & 0x7F;
  }

  static String formatWeekdaysMask(int localMask, {required bool isEs}) {
    final m = localMask & 0x7F;
    if (m == 0) return isEs ? 'Una sola vez' : 'Once';
    if (m == 0x7F) return isEs ? 'Todos los días' : 'Every day';
    if (m == 0x3E) return isEs ? 'Lun a Vie' : 'Weekdays';
    if (m == 0x41) return isEs ? 'Fin de semana' : 'Weekends';
    const esDays = <String>['Dom', 'Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb'];
    const enDays = <String>['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    final names = isEs ? esDays : enDays;
    final picked = <String>[];
    for (var d = 0; d < 7; d++) {
      if ((m & (1 << d)) != 0) picked.add(names[d]);
    }
    return picked.join(', ');
  }

  static String formatDurationHuman(int seconds, {required bool isEs}) {
    final safe = seconds < 0 ? 0 : seconds;
    final h = safe ~/ 3600;
    final m = (safe % 3600) ~/ 60;
    final s = safe % 60;
    final parts = <String>[];
    if (h > 0) parts.add('$h h');
    if (m > 0) parts.add('$m min');
    if (s > 0 || parts.isEmpty) parts.add('$s s');
    return parts.join(' ');
  }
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
    this.displayAs = '',
    this.lanControlEnabled = true,
    this.tempUnit = 'C',
    this.port = 8081,
    this.model = 'Smart Switch',
    this.uiid = 32,
    this.firmwareVersion = '3.7.1',
    this.deviceKey = '',
    this.selfApiKey = '00000000-0000-0000-0000-000000000000',
    this.encryptedLan = false,
    this.relayOn = false,
    this.channelCount = 1,
    this.channelStates = const <int, bool>{},
    this.startupMode = StartupMode.off,
    this.pulse = PulseConfig.disabledDefault,
    this.sledOnline = true,
    this.rssiDbm,
    this.ssid,
    this.lanProof,
    this.sequence = 0,
    this.stateVersion = 0,
    this.timers = const <ScheduledTimer>[],
    this.telemetry,
    this.onlineLan = false,
  });

  final String deviceId;
  final String name;
  final String hostIp;
  final String room;
  final String displayAs;
  final bool lanControlEnabled;
  final String tempUnit;
  final int port;
  final String model;
  final int uiid;
  final String firmwareVersion;
  final String deviceKey;
  final String selfApiKey;
  final bool encryptedLan;
  final bool relayOn;
  final int channelCount;
  final Map<int, bool> channelStates;
  final StartupMode startupMode;
  final PulseConfig pulse;
  final bool sledOnline;
  final int? rssiDbm;
  final String? ssid;
  final String? lanProof;
  final int sequence;
  final int stateVersion;
  final List<ScheduledTimer> timers;
  final PowerTelemetry? telemetry;
  final bool onlineLan;

  bool get hasDeviceKey => deviceKey.trim().isNotEmpty;

  bool isChannelOn(int channel) {
    final direct = channelStates[channel];
    if (direct != null) return direct;
    if (channel <= 1) return relayOn;
    return false;
  }

  bool get anyChannelOn {
    final total = channelCount < 1 ? 1 : channelCount;
    for (var ch = 1; ch <= total; ch++) {
      if (isChannelOn(ch)) return true;
    }
    return false;
  }

  bool get allChannelsOff => !anyChannelOn;

  SwitchDevice withChannelState(int channel, bool isOn) {
    final nextMap = Map<int, bool>.of(channelStates);
    nextMap[channel] = isOn;
    final nextTotal = channel > channelCount ? channel : channelCount;
    return copyWith(
      relayOn: channel == 1 ? isOn : relayOn,
      channelCount: nextTotal,
      channelStates: nextMap,
    );
  }

  SwitchDevice withAllChannelsState(bool isOn) {
    final total = channelCount < 1 ? 1 : channelCount;
    final nextMap = <int, bool>{
      for (var ch = 1; ch <= total; ch++) ch: isOn,
    };
    return copyWith(
      relayOn: isOn,
      channelStates: nextMap,
    );
  }

  SwitchDevice copyWith({
    String? name,
    String? hostIp,
    String? room,
    String? displayAs,
    bool? lanControlEnabled,
    String? tempUnit,
    int? port,
    String? model,
    int? uiid,
    String? firmwareVersion,
    String? deviceKey,
    String? selfApiKey,
    bool? encryptedLan,
    bool? relayOn,
    int? channelCount,
    Map<int, bool>? channelStates,
    StartupMode? startupMode,
    PulseConfig? pulse,
    bool? sledOnline,
    int? rssiDbm,
    String? ssid,
    String? lanProof,
    int? sequence,
    int? stateVersion,
    List<ScheduledTimer>? timers,
    PowerTelemetry? telemetry,
    bool? onlineLan,
  }) {
    return SwitchDevice(
      deviceId: deviceId,
      name: name ?? this.name,
      hostIp: hostIp ?? this.hostIp,
      room: room ?? this.room,
      displayAs: displayAs ?? this.displayAs,
      lanControlEnabled: lanControlEnabled ?? this.lanControlEnabled,
      tempUnit: tempUnit ?? this.tempUnit,
      port: port ?? this.port,
      model: model ?? this.model,
      uiid: uiid ?? this.uiid,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      deviceKey: deviceKey ?? this.deviceKey,
      selfApiKey: selfApiKey ?? this.selfApiKey,
      encryptedLan: encryptedLan ?? this.encryptedLan,
      relayOn: relayOn ?? this.relayOn,
      channelCount: channelCount ?? this.channelCount,
      channelStates: channelStates ?? this.channelStates,
      startupMode: startupMode ?? this.startupMode,
      pulse: pulse ?? this.pulse,
      sledOnline: sledOnline ?? this.sledOnline,
      rssiDbm: rssiDbm ?? this.rssiDbm,
      ssid: ssid ?? this.ssid,
      lanProof: lanProof ?? this.lanProof,
      sequence: sequence ?? this.sequence,
      stateVersion: stateVersion ?? this.stateVersion,
      timers: timers ?? this.timers,
      telemetry: telemetry ?? this.telemetry,
      onlineLan: onlineLan ?? this.onlineLan,
    );
  }
}
