import '../ports/provisioning_strategy.dart';

/// Verifiable hardware configuration state reported by the device (NVS + live radio),
/// distinguishing unconfigured factory devices from configured-but-disconnected ones.
enum DeviceConfigurationStatus {
  /// Zero Wi-Fi credentials stored in NVS (factory / unprovisioned state).
  unconfigured,

  /// Wi-Fi credentials exist, but platform broker/account credentials are missing.
  incomplete,

  /// Wi-Fi credentials exist in NVS, but the device is currently disconnected.
  configuredDisconnected,

  /// Wi-Fi credentials exist in NVS, and the last connection attempt failed
  /// (`auth_failed`, `ap_not_found`, or `connect_timeout`).
  connectionFailed,

  /// Device is associated with a Wi-Fi network (`WL_CONNECTED`).
  wifiConnected,

  /// Device is connected to both Wi-Fi and the platform broker.
  online,

  /// Device is in active pairing mode without explicit credential breakdown.
  provisioningMode,

  /// Configuration state could not yet be verified over discovery/query.
  unknown;

  bool get hasStoredWifiCredentials => switch (this) {
        DeviceConfigurationStatus.incomplete ||
        DeviceConfigurationStatus.configuredDisconnected ||
        DeviceConfigurationStatus.connectionFailed ||
        DeviceConfigurationStatus.wifiConnected ||
        DeviceConfigurationStatus.online =>
          true,
        _ => false,
      };

  bool get isFactoryUnconfigured =>
      this == DeviceConfigurationStatus.unconfigured;

  bool get needsConnectivityRecovery =>
      this == DeviceConfigurationStatus.configuredDisconnected ||
      this == DeviceConfigurationStatus.connectionFailed ||
      this == DeviceConfigurationStatus.incomplete;

  static DeviceConfigurationStatus fromWire(
    String? rawState, {
    bool? hasWifiCredentials,
    bool? hasBrokerCredentials,
    bool? wifiConnected,
    bool? mqttConnected,
    String? lastWifiError,
  }) {
    final normalized = (rawState ?? '').trim().toLowerCase();
    switch (normalized) {
      case 'unconfigured':
      case 'ready_to_claim':
      case 'factory':
        if (hasWifiCredentials == true) {
          return (lastWifiError != null && lastWifiError.isNotEmpty)
              ? DeviceConfigurationStatus.connectionFailed
              : DeviceConfigurationStatus.configuredDisconnected;
        }
        return DeviceConfigurationStatus.unconfigured;
      case 'incomplete':
        return DeviceConfigurationStatus.incomplete;
      case 'connection_failed':
        return DeviceConfigurationStatus.connectionFailed;
      case 'configured_disconnected':
      case 'disconnected':
        return DeviceConfigurationStatus.configuredDisconnected;
      case 'wifi_connected':
        return (mqttConnected == true)
            ? DeviceConfigurationStatus.online
            : DeviceConfigurationStatus.wifiConnected;
      case 'online':
        return DeviceConfigurationStatus.online;
      case 'configured':
        if (mqttConnected == true && wifiConnected == true) {
          return DeviceConfigurationStatus.online;
        }
        if (wifiConnected == true) {
          return DeviceConfigurationStatus.wifiConnected;
        }
        if (lastWifiError != null && lastWifiError.isNotEmpty) {
          return DeviceConfigurationStatus.connectionFailed;
        }
        return DeviceConfigurationStatus.configuredDisconnected;
      case 'provisioning_mode':
        return DeviceConfigurationStatus.provisioningMode;
      default:
        if (hasWifiCredentials == false) {
          return DeviceConfigurationStatus.unconfigured;
        }
        if (hasWifiCredentials == true) {
          if (mqttConnected == true && wifiConnected == true) {
            return DeviceConfigurationStatus.online;
          }
          if (wifiConnected == true) {
            return (hasBrokerCredentials == false)
                ? DeviceConfigurationStatus.incomplete
                : DeviceConfigurationStatus.wifiConnected;
          }
          if (lastWifiError != null && lastWifiError.isNotEmpty) {
            return DeviceConfigurationStatus.connectionFailed;
          }
          return DeviceConfigurationStatus.configuredDisconnected;
        }
        return DeviceConfigurationStatus.unknown;
    }
  }
}

/// Decision branch from Section 6 of the provisioning specification.
enum DeviceOnboardingCase {
  /// Case A: Device has no Wi-Fi credentials -> start Quick Proximity Pairing automatically.
  caseAUnconfiguredAutoQuickPair,

  /// Case B: Device already has credentials and is connected -> present compatible reconfiguration methods.
  caseBConfiguredSelectMethod,

  /// Case C: Device has credentials stored, but is disconnected or failed to connect ->
  /// diagnose state and offer guided connectivity recovery without forcing factory reset.
  caseCDisconnectedRecovery,

  /// Case D: Device state could not be determined -> offer controlled query & guided selection.
  caseDUnknownControlledFallback,
}

/// Complete, verifiable inspection snapshot of a candidate device's configuration state.
final class DeviceStateInspection {
  const DeviceStateInspection({
    required this.status,
    this.hasWifiCredentials,
    this.hasBrokerCredentials,
    this.wifiConnected = false,
    this.mqttConnected = false,
    this.inFactoryMode = false,
    this.inProvisioningMode = false,
    this.configuredSsid,
    this.lastWifiError,
    this.channelCount,
    this.compatibleMethods = const <ProvisioningMethodId>[
      ProvisioningMethodId.bleQuickPair,
      ProvisioningMethodId.wifiHotspot,
      ProvisioningMethodId.smartConfigBroadcast,
    ],
  });

  final DeviceConfigurationStatus status;
  final bool? hasWifiCredentials;
  final bool? hasBrokerCredentials;
  final bool wifiConnected;
  final bool mqttConnected;
  final bool inFactoryMode;
  final bool inProvisioningMode;
  final String? configuredSsid;
  final String? lastWifiError;
  final int? channelCount;
  final List<ProvisioningMethodId> compatibleMethods;

  DeviceOnboardingCase get onboardingCase => switch (status) {
        DeviceConfigurationStatus.unconfigured =>
          DeviceOnboardingCase.caseAUnconfiguredAutoQuickPair,
        DeviceConfigurationStatus.wifiConnected ||
        DeviceConfigurationStatus.online =>
          DeviceOnboardingCase.caseBConfiguredSelectMethod,
        DeviceConfigurationStatus.incomplete ||
        DeviceConfigurationStatus.configuredDisconnected ||
        DeviceConfigurationStatus.connectionFailed =>
          DeviceOnboardingCase.caseCDisconnectedRecovery,
        DeviceConfigurationStatus.provisioningMode ||
        DeviceConfigurationStatus.unknown =>
          DeviceOnboardingCase.caseDUnknownControlledFallback,
      };

  /// Infers compatible provisioning methods for a detected hardware model and wire list.
  static List<ProvisioningMethodId> resolveCompatibleMethods({
    String? model,
    List<String>? declaredWireMethods,
  }) {
    if (declaredWireMethods != null && declaredWireMethods.isNotEmpty) {
      final mapped = <ProvisioningMethodId>{};
      for (final raw in declaredWireMethods) {
        switch (raw.trim().toLowerCase()) {
          case 'ble':
          case 'quick_pairing':
            mapped.add(ProvisioningMethodId.bleQuickPair);
          case 'softap':
          case 'ap':
          case 'hotspot':
            mapped.add(ProvisioningMethodId.wifiHotspot);
          case 'smartconfig':
          case 'esptouch':
          case 'airkiss':
          case 'broadcast':
            mapped.add(ProvisioningMethodId.smartConfigBroadcast);
          case 'lan':
          case 'zeroconf':
          case 'mdns':
            mapped.add(ProvisioningMethodId.localNetworkSync);
          case 'claim':
          case 'imei':
            mapped.add(ProvisioningMethodId.manualClaimCode);
        }
      }
      if (mapped.isNotEmpty) {
        return mapped.toList(growable: false);
      }
    }

    final m = (model ?? '').trim().toLowerCase();
    // Commercial cellular trackers only use device code / IMEI registration
    if (m.contains('gv50cg-cellular') ||
        m.contains('teltonika') ||
        m.contains('gt06') ||
        m.contains('coban')) {
      return const <ProvisioningMethodId>[
        ProvisioningMethodId.manualClaimCode,
      ];
    }

    // Fligo / Toour / GLP / GPS-ESP32 use BLE + Wi-Fi Hotspot (no SmartConfig broadcast)
    if (m.contains('validator') ||
        m.contains('fligo') ||
        m.contains('toour') ||
        m.contains('glp') ||
        m.contains('gps')) {
      return const <ProvisioningMethodId>[
        ProvisioningMethodId.bleQuickPair,
        ProvisioningMethodId.wifiHotspot,
      ];
    }

    // Relay-Wifi / Smart Switch ESP32 supports all 3 wireless methods + LAN sync
    return const <ProvisioningMethodId>[
      ProvisioningMethodId.bleQuickPair,
      ProvisioningMethodId.wifiHotspot,
      ProvisioningMethodId.smartConfigBroadcast,
      ProvisioningMethodId.localNetworkSync,
    ];
  }

  /// Parses BLE Manufacturer Data (`'V','S', stateCode`) advertised by updated firmware.
  static DeviceStateInspection? fromBleManufacturerStateByte(
    int stateByte, {
    String? model,
  }) {
    final methods = resolveCompatibleMethods(model: model);
    return switch (stateByte & 0xFF) {
      0x00 => DeviceStateInspection(
          status: DeviceConfigurationStatus.unconfigured,
          hasWifiCredentials: false,
          hasBrokerCredentials: false,
          inFactoryMode: true,
          inProvisioningMode: true,
          compatibleMethods: methods,
        ),
      0x01 => DeviceStateInspection(
          status: DeviceConfigurationStatus.incomplete,
          hasWifiCredentials: true,
          hasBrokerCredentials: false,
          inProvisioningMode: true,
          compatibleMethods: methods,
        ),
      0x02 => DeviceStateInspection(
          status: DeviceConfigurationStatus.configuredDisconnected,
          hasWifiCredentials: true,
          hasBrokerCredentials: true,
          inProvisioningMode: true,
          compatibleMethods: methods,
        ),
      0x03 => DeviceStateInspection(
          status: DeviceConfigurationStatus.connectionFailed,
          hasWifiCredentials: true,
          hasBrokerCredentials: true,
          inProvisioningMode: true,
          lastWifiError: 'connection_failed',
          compatibleMethods: methods,
        ),
      0x04 => DeviceStateInspection(
          status: DeviceConfigurationStatus.wifiConnected,
          hasWifiCredentials: true,
          wifiConnected: true,
          inProvisioningMode: true,
          compatibleMethods: methods,
        ),
      _ => null,
    };
  }

  /// Parses JSON state dictionary returned by BLE `0014`, SoftAP `/device` & `/api/info`,
  /// or LAN `/zeroconf/info` & UDP `:48899`.
  static DeviceStateInspection fromPayloadMap(
    Map<String, dynamic> map, {
    String? fallbackModel,
  }) {
    final rawConfigState =
        (map['config_state'] ?? map['status'])?.toString().trim();
    bool? hasWifi = map['has_wifi_credentials'] is bool
        ? map['has_wifi_credentials'] as bool
        : null;
    final bool? hasBroker = map['has_broker_credentials'] is bool
        ? map['has_broker_credentials'] as bool
        : null;
    final bool wifiConn = map['wifi_connected'] == true;
    final bool mqttConn = map['mqtt_connected'] == true;
    final configuredSsid =
        (map['configured_ssid'] ?? map['wifi_ssid'])?.toString().trim();
    final lastErr = map['last_wifi_error']?.toString().trim();

    if (hasWifi == null) {
      if (configuredSsid != null && configuredSsid.isNotEmpty) {
        hasWifi = true;
      } else if (map['apikey']?.toString() ==
          '00000000-0000-0000-0000-000000000000') {
        hasWifi = false;
      }
    }

    final rawMethods = map['methods'];
    final wireMethods = rawMethods is List
        ? rawMethods.map((e) => e.toString()).toList()
        : null;
    final model =
        (map['device_type'] ?? map['model'] ?? fallbackModel)?.toString();

    int? parsedChannels;
    for (final key in const <String>[
      'channel_count',
      'devices_count',
      'channels',
    ]) {
      final raw = map[key];
      if (raw is num && raw >= 1 && raw <= 16) {
        parsedChannels = raw.round();
        break;
      }
      if (raw != null) {
        final n = int.tryParse(raw.toString().trim());
        if (n != null && n >= 1 && n <= 16) {
          parsedChannels = n;
          break;
        }
      }
    }
    if (parsedChannels == null &&
        map['switches'] is List &&
        (map['switches'] as List).isNotEmpty) {
      final len = (map['switches'] as List).length;
      if (len >= 1 && len <= 16) {
        parsedChannels = len;
      }
    }

    final status = DeviceConfigurationStatus.fromWire(
      rawConfigState,
      hasWifiCredentials: hasWifi,
      hasBrokerCredentials: hasBroker,
      wifiConnected: wifiConn,
      mqttConnected: mqttConn,
      lastWifiError: lastErr,
    );

    return DeviceStateInspection(
      status: status,
      hasWifiCredentials: hasWifi ?? status.hasStoredWifiCredentials,
      hasBrokerCredentials: hasBroker,
      wifiConnected: wifiConn,
      mqttConnected: mqttConn,
      inFactoryMode:
          map['factory_mode'] == true || status.isFactoryUnconfigured,
      inProvisioningMode: map['provisioning_mode'] == true,
      configuredSsid: (configuredSsid != null && configuredSsid.isNotEmpty)
          ? configuredSsid
          : null,
      lastWifiError: (lastErr != null && lastErr.isNotEmpty) ? lastErr : null,
      channelCount: parsedChannels,
      compatibleMethods: resolveCompatibleMethods(
        model: model,
        declaredWireMethods: wireMethods,
      ),
    );
  }
}

