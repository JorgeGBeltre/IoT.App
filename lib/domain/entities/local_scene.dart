enum SceneTriggerType {
  tapToRun('tap', 'Tap-to-Run'),
  nfcTag('nfc', 'NFC Tag');

  const SceneTriggerType(this.wireValue, this.label);
  final String wireValue;
  final String label;

  static SceneTriggerType fromWire(String? v) =>
      v == 'nfc' ? SceneTriggerType.nfcTag : SceneTriggerType.tapToRun;
}

final class SceneSwitchAction {
  const SceneSwitchAction({
    required this.deviceId,
    required this.deviceName,
    required this.turnOn,
  });

  final String deviceId;
  final String deviceName;
  final bool turnOn;
}

final class LocalScene {
  const LocalScene({
    required this.id,
    required this.name,
    required this.trigger,
    required this.actions,
    this.enabled = true,
  });

  final String id;
  final String name;
  final SceneTriggerType trigger;
  final List<SceneSwitchAction> actions;
  final bool enabled;

  LocalScene copyWith({
    String? name,
    SceneTriggerType? trigger,
    List<SceneSwitchAction>? actions,
    bool? enabled,
  }) {
    return LocalScene(
      id: id,
      name: name ?? this.name,
      trigger: trigger ?? this.trigger,
      actions: actions ?? this.actions,
      enabled: enabled ?? this.enabled,
    );
  }
}

final class SceneExecutionLog {
  const SceneExecutionLog({
    required this.sceneName,
    required this.executedAt,
    required this.succeededCount,
    required this.totalCount,
  });

  final String sceneName;
  final DateTime executedAt;
  final int succeededCount;
  final int totalCount;
}

enum ActivityCategory { lan, relay, pairing, scene, ota }

final class DeviceActivityEntry {
  const DeviceActivityEntry({
    required this.title,
    required this.subtitle,
    required this.timestamp,
    required this.category,
    this.isError = false,
  });

  final String title;
  final String subtitle;
  final DateTime timestamp;
  final ActivityCategory category;
  final bool isError;
}

