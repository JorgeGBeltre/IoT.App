import '../ports/provisioning_strategy.dart';

/// Canonical hardware family identifier emitted by firmware in BLE Manufacturer Data
/// (`deviceCode` `1..6`) and JSON state endpoints (`device_family`).
enum DeviceFamilyId {
  relayWifi(
    code: 1,
    wireValue: 'relay_wifi',
    canonicalModel: 'Relay-Wifi',
    isCellularCapable: false,
    isGpsCapable: false,
  ),
  gpsEsp32(
    code: 2,
    wireValue: 'gps_esp32',
    canonicalModel: 'GPS-ESP32',
    isCellularCapable: true,
    isGpsCapable: true,
  ),
  gpsEsp8266(
    code: 3,
    wireValue: 'gps_esp8266',
    canonicalModel: 'GPS-Tracker',
    isCellularCapable: true,
    isGpsCapable: true,
  ),
  glpPressure(
    code: 4,
    wireValue: 'glp_pressure',
    canonicalModel: 'GLP-Sensor',
    isCellularCapable: true,
    isGpsCapable: true,
  ),
  toourIot(
    code: 5,
    wireValue: 'toour_iot',
    canonicalModel: 'Toour-IoT',
    isCellularCapable: true,
    isGpsCapable: true,
  ),
  fligoIot(
    code: 6,
    wireValue: 'fligo_iot',
    canonicalModel: 'Fligo-IoT',
    isCellularCapable: true,
    isGpsCapable: true,
  ),
  unknown(
    code: 0,
    wireValue: 'unknown',
    canonicalModel: 'Smart Switch',
    isCellularCapable: false,
    isGpsCapable: false,
  );

  const DeviceFamilyId({
    required this.code,
    required this.wireValue,
    required this.canonicalModel,
    required this.isCellularCapable,
    required this.isGpsCapable,
  });

  final int code;
  final String wireValue;
  final String canonicalModel;
  final bool isCellularCapable;
  final bool isGpsCapable;

  static DeviceFamilyId fromCode(int? rawCode) {
    return switch (rawCode) {
      1 => DeviceFamilyId.relayWifi,
      2 => DeviceFamilyId.gpsEsp32,
      3 => DeviceFamilyId.gpsEsp8266,
      4 => DeviceFamilyId.glpPressure,
      5 => DeviceFamilyId.toourIot,
      6 => DeviceFamilyId.fligoIot,
      _ => DeviceFamilyId.unknown,
    };
  }

  static DeviceFamilyId resolve({
    String? wireFamily,
    int? deviceCode,
    String? model,
    String? candidateNameOrSsid,
  }) {
    final wf = (wireFamily ?? '').trim().toLowerCase();
    switch (wf) {
      case 'relay_wifi':
        return DeviceFamilyId.relayWifi;
      case 'gps_esp32':
        return DeviceFamilyId.gpsEsp32;
      case 'gps_esp8266':
        return DeviceFamilyId.gpsEsp8266;
      case 'glp_pressure':
        return DeviceFamilyId.glpPressure;
      case 'toour_iot':
        return DeviceFamilyId.toourIot;
      case 'fligo_iot':
        return DeviceFamilyId.fligoIot;
    }

    final byCode = fromCode(deviceCode);
    if (byCode != DeviceFamilyId.unknown) {
      return byCode;
    }

    final combined =
        '${candidateNameOrSsid ?? ''} ${model ?? ''}'.trim().toLowerCase();
    if (combined.isEmpty) return DeviceFamilyId.unknown;
    if (combined.contains('fligo')) return DeviceFamilyId.fligoIot;
    if (combined.contains('toour')) return DeviceFamilyId.toourIot;
    if (combined.contains('glp') ||
        combined.contains('pressure') ||
        combined.contains('tanque')) {
      return DeviceFamilyId.glpPressure;
    }
    if (combined.contains('gps_esp8266') ||
        combined.contains('gps-esp8266') ||
        combined.contains('sim800') ||
        combined.contains('esp8266')) {
      return DeviceFamilyId.gpsEsp8266;
    }
    if (combined.contains('gps-esp32') ||
        combined.contains('gps_esp32') ||
        combined.contains('gps-relay') ||
        (combined.contains('gps') && combined.contains('relay'))) {
      return DeviceFamilyId.gpsEsp32;
    }
    if (combined.contains('gps') ||
        combined.contains('tracker') ||
        combined.contains('rastreador')) {
      return DeviceFamilyId.gpsEsp32;
    }
    if (combined.contains('relay') ||
        combined.contains('switch') ||
        combined.contains('interruptor') ||
        combined.contains('vesis') ||
        combined.contains('plug') ||
        combined.contains('minir')) {
      return DeviceFamilyId.relayWifi;
    }
    return DeviceFamilyId.unknown;
  }
}

/// Provisioning credential requirement reported dynamically by firmware (`credential_mode`
/// and `provFlags` bits `0..1`).
enum DeviceCredentialMode {
  /// Device requires 2.4 GHz Wi-Fi credentials (`Relay_Wifi_Esp32`).
  wifi('wifi'),

  /// Cellular/GPS device requires carrier APN configuration (`GPS-ESP32`, `GPS`, `GLP_Presure`, `Toour_IoT`, `FligoV0.0.1`).
  apn('apn'),

  /// Device already resolved connectivity (auto-APN or active link) and only needs account binding (`server`, `apikey`, `devicekey`, `bind_token`).
  adoptOnly('adopt_only'),

  /// Device requires both Wi-Fi and cellular APN credentials.
  wifiAndApn('wifi_and_apn');

  const DeviceCredentialMode(this.wireValue);

  final String wireValue;

  bool get requiresWifi =>
      this == DeviceCredentialMode.wifi ||
      this == DeviceCredentialMode.wifiAndApn;

  bool get requiresApn =>
      this == DeviceCredentialMode.apn ||
      this == DeviceCredentialMode.wifiAndApn;

  bool get isAdoptOnly => this == DeviceCredentialMode.adoptOnly;

  static DeviceCredentialMode fromBits(int bits) {
    return switch (bits & 0x03) {
      1 => DeviceCredentialMode.apn,
      2 => DeviceCredentialMode.adoptOnly,
      3 => DeviceCredentialMode.wifiAndApn,
      _ => DeviceCredentialMode.wifi,
    };
  }

  static DeviceCredentialMode resolve({
    String? rawMode,
    bool? requiresWifi,
    bool? requiresApn,
    bool? adoptReady,
    bool? apnAutoDetected,
    bool? cellularConnected,
    bool? wifiConnected,
    bool? accountBound,
    DeviceFamilyId family = DeviceFamilyId.unknown,
  }) {
    final norm = (rawMode ?? '').trim().toLowerCase();
    switch (norm) {
      case 'adopt_only':
      case 'adopt':
        return DeviceCredentialMode.adoptOnly;
      case 'apn':
      case 'cellular':
        return DeviceCredentialMode.apn;
      case 'wifi_and_apn':
      case 'both':
        return DeviceCredentialMode.wifiAndApn;
      case 'wifi':
        return DeviceCredentialMode.wifi;
    }

    if (adoptReady == true) {
      return DeviceCredentialMode.adoptOnly;
    }
    if (requiresWifi == true && requiresApn == true) {
      return DeviceCredentialMode.wifiAndApn;
    }
    if (requiresApn == true && requiresWifi != true) {
      return DeviceCredentialMode.apn;
    }
    if (requiresWifi == true && requiresApn != true) {
      return DeviceCredentialMode.wifi;
    }

    if (family.isCellularCapable) {
      if ((apnAutoDetected == true ||
              cellularConnected == true ||
              wifiConnected == true) &&
          accountBound == false) {
        return DeviceCredentialMode.adoptOnly;
      }
      return DeviceCredentialMode.apn;
    }

    return DeviceCredentialMode.wifi;
  }
}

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
    this.deviceFamily = DeviceFamilyId.unknown,
    this.deviceCode = 0,
    this.credentialMode = DeviceCredentialMode.wifi,
    this.hasWifiCredentials,
    this.hasBrokerCredentials,
    this.wifiConnected = false,
    this.mqttConnected = false,
    this.cellularConnected = false,
    this.apnAutoDetected = false,
    this.simPresent,
    this.supportsWifi = true,
    this.supportsApn = false,
    this.adoptReady = false,
    this.accountBound,
    this.inFactoryMode = false,
    this.inProvisioningMode = false,
    this.configuredSsid,
    this.configuredApn,
    this.emergencyPhone,
    this.lastWifiError,
    this.channelCount,
    this.compatibleMethods = const <ProvisioningMethodId>[
      ProvisioningMethodId.bleQuickPair,
      ProvisioningMethodId.wifiHotspot,
      ProvisioningMethodId.smartConfigBroadcast,
    ],
  });

  final DeviceConfigurationStatus status;
  final DeviceFamilyId deviceFamily;
  final int deviceCode;
  final DeviceCredentialMode credentialMode;
  final bool? hasWifiCredentials;
  final bool? hasBrokerCredentials;
  final bool wifiConnected;
  final bool mqttConnected;
  final bool cellularConnected;
  final bool apnAutoDetected;
  final bool? simPresent;
  final bool supportsWifi;
  final bool supportsApn;
  final bool adoptReady;
  final bool? accountBound;
  final bool inFactoryMode;
  final bool inProvisioningMode;
  final String? configuredSsid;
  final String? configuredApn;
  final String? emergencyPhone;
  final String? lastWifiError;
  final int? channelCount;
  final List<ProvisioningMethodId> compatibleMethods;

  DeviceOnboardingCase get onboardingCase {
    if ((credentialMode == DeviceCredentialMode.adoptOnly || adoptReady) &&
        accountBound == false &&
        hasBrokerCredentials != true) {
      return DeviceOnboardingCase.caseAUnconfiguredAutoQuickPair;
    }
    if (credentialMode == DeviceCredentialMode.apn &&
        accountBound == false &&
        hasBrokerCredentials != true &&
        status != DeviceConfigurationStatus.connectionFailed) {
      return DeviceOnboardingCase.caseAUnconfiguredAutoQuickPair;
    }
    return switch (status) {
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
  }

  /// Infers compatible provisioning methods for a detected hardware model and wire list.
  static List<ProvisioningMethodId> resolveCompatibleMethods({
    String? model,
    DeviceFamilyId? family,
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

    if (family == DeviceFamilyId.gpsEsp8266) {
      return const <ProvisioningMethodId>[
        ProvisioningMethodId.wifiHotspot,
        ProvisioningMethodId.localNetworkSync,
      ];
    }
    if (family != null && family.isCellularCapable) {
      return const <ProvisioningMethodId>[
        ProvisioningMethodId.bleQuickPair,
        ProvisioningMethodId.wifiHotspot,
      ];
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

  /// Parses BLE Manufacturer Data (`'V','S', stateCode, [deviceCode, provFlags]`)
  /// advertised by platform firmware (supports both 5-byte legacy and 7-byte extended frames).
  static DeviceStateInspection? fromBleManufacturerStateByte(
    int stateByte, {
    String? model,
    int? deviceCode,
    int? provFlags,
    String? candidateName,
  }) {
    final resolvedFamily = DeviceFamilyId.resolve(
      deviceCode: deviceCode,
      model: model,
      candidateNameOrSsid: candidateName,
    );
    final effectiveModel =
        (resolvedFamily != DeviceFamilyId.unknown && (model == null || model.isEmpty))
            ? resolvedFamily.canonicalModel
            : model;
    final methods = resolveCompatibleMethods(
      model: effectiveModel,
      family: resolvedFamily,
    );

    final hasExtendedFlags = provFlags != null;
    final flags = (provFlags ?? 0) & 0xFF;
    final credMode = hasExtendedFlags
        ? DeviceCredentialMode.fromBits(flags & 0x03)
        : (resolvedFamily.isCellularCapable
            ? DeviceCredentialMode.apn
            : DeviceCredentialMode.wifi);
    final apnAuto = hasExtendedFlags && (flags & 0x04) != 0;
    final cellConn = hasExtendedFlags && (flags & 0x08) != 0;
    final supWifi = hasExtendedFlags ? (flags & 0x10) != 0 : true;
    final acctBound = hasExtendedFlags ? (flags & 0x20) != 0 : null;
    final advChannels =
        (hasExtendedFlags && resolvedFamily == DeviceFamilyId.relayWifi)
            ? (((flags >> 6) & 0x03) + 1)
            : null;
    final resolvedCode = deviceCode ?? resolvedFamily.code;

    return switch (stateByte & 0xFF) {
      0x00 => DeviceStateInspection(
          status: DeviceConfigurationStatus.unconfigured,
          deviceFamily: resolvedFamily,
          deviceCode: resolvedCode,
          credentialMode: credMode,
          hasWifiCredentials: false,
          hasBrokerCredentials: false,
          cellularConnected: cellConn,
          apnAutoDetected: apnAuto,
          supportsWifi: supWifi,
          supportsApn: resolvedFamily.isCellularCapable || credMode.requiresApn,
          adoptReady: credMode == DeviceCredentialMode.adoptOnly,
          accountBound: acctBound,
          channelCount: advChannels,
          inFactoryMode: true,
          inProvisioningMode: true,
          compatibleMethods: methods,
        ),
      0x01 => DeviceStateInspection(
          status: DeviceConfigurationStatus.incomplete,
          deviceFamily: resolvedFamily,
          deviceCode: resolvedCode,
          credentialMode: credMode,
          hasWifiCredentials: !resolvedFamily.isCellularCapable || supWifi,
          hasBrokerCredentials: false,
          cellularConnected: cellConn,
          apnAutoDetected: apnAuto,
          supportsWifi: supWifi,
          supportsApn: resolvedFamily.isCellularCapable || credMode.requiresApn,
          adoptReady: credMode == DeviceCredentialMode.adoptOnly,
          accountBound: acctBound,
          channelCount: advChannels,
          inProvisioningMode: true,
          compatibleMethods: methods,
        ),
      0x02 => DeviceStateInspection(
          status: DeviceConfigurationStatus.configuredDisconnected,
          deviceFamily: resolvedFamily,
          deviceCode: resolvedCode,
          credentialMode: credMode,
          hasWifiCredentials: true,
          hasBrokerCredentials: acctBound ?? true,
          cellularConnected: cellConn,
          apnAutoDetected: apnAuto,
          supportsWifi: supWifi,
          supportsApn: resolvedFamily.isCellularCapable || credMode.requiresApn,
          adoptReady: credMode == DeviceCredentialMode.adoptOnly,
          accountBound: acctBound,
          channelCount: advChannels,
          inProvisioningMode: true,
          compatibleMethods: methods,
        ),
      0x03 => DeviceStateInspection(
          status: DeviceConfigurationStatus.connectionFailed,
          deviceFamily: resolvedFamily,
          deviceCode: resolvedCode,
          credentialMode: credMode,
          hasWifiCredentials: true,
          hasBrokerCredentials: acctBound ?? true,
          cellularConnected: cellConn,
          apnAutoDetected: apnAuto,
          supportsWifi: supWifi,
          supportsApn: resolvedFamily.isCellularCapable || credMode.requiresApn,
          adoptReady: credMode == DeviceCredentialMode.adoptOnly,
          accountBound: acctBound,
          channelCount: advChannels,
          inProvisioningMode: true,
          lastWifiError: 'connection_failed',
          compatibleMethods: methods,
        ),
      0x04 => DeviceStateInspection(
          status: DeviceConfigurationStatus.wifiConnected,
          deviceFamily: resolvedFamily,
          deviceCode: resolvedCode,
          credentialMode: credMode,
          hasWifiCredentials: !cellConn || supWifi,
          hasBrokerCredentials: acctBound,
          wifiConnected: !cellConn,
          cellularConnected: cellConn,
          apnAutoDetected: apnAuto,
          supportsWifi: supWifi,
          supportsApn: resolvedFamily.isCellularCapable || credMode.requiresApn,
          adoptReady: credMode == DeviceCredentialMode.adoptOnly,
          accountBound: acctBound,
          channelCount: advChannels,
          inProvisioningMode: true,
          compatibleMethods: methods,
        ),
      _ => null,
    };
  }

  /// Parses JSON state dictionary returned by BLE `0014`/`26a9`, SoftAP `/device` & `/api/info`,
  /// or LAN `/zeroconf/info` & UDP `:48899`.
  static DeviceStateInspection fromPayloadMap(
    Map<String, dynamic> map, {
    String? fallbackModel,
    String? candidateName,
  }) {
    final nestedData = map['data'];
    final effectiveMap = (nestedData is Map)
        ? <String, dynamic>{
            ...map,
            ...nestedData.map((k, v) => MapEntry(k.toString(), v)),
          }
        : map;

    final rawConfigState =
        (effectiveMap['config_state'] ?? effectiveMap['status'])
            ?.toString()
            .trim();
    bool? hasWifi = effectiveMap['has_wifi_credentials'] is bool
        ? effectiveMap['has_wifi_credentials'] as bool
        : null;
    final bool? hasBroker = effectiveMap['has_broker_credentials'] is bool
        ? effectiveMap['has_broker_credentials'] as bool
        : null;
    final bool wifiConn = effectiveMap['wifi_connected'] == true;
    final bool mqttConn = effectiveMap['mqtt_connected'] == true;
    final bool cellConn = effectiveMap['cellular_connected'] == true;
    final bool apnAuto = effectiveMap['apn_auto_detected'] == true;
    final bool? simPres = effectiveMap['sim_present'] is bool
        ? effectiveMap['sim_present'] as bool
        : null;
    final bool? acctBound = effectiveMap['account_bound'] is bool
        ? effectiveMap['account_bound'] as bool
        : null;
    final configuredSsid =
        (effectiveMap['configured_ssid'] ?? effectiveMap['wifi_ssid'] ?? effectiveMap['ssid'])
            ?.toString()
            .trim();
    final configuredApn = effectiveMap['apn']?.toString().trim();
    final emergencyPhone = effectiveMap['emergency_phone']?.toString().trim();
    final lastErr = effectiveMap['last_wifi_error']?.toString().trim();

    if (hasWifi == null) {
      if (configuredSsid != null && configuredSsid.isNotEmpty) {
        hasWifi = true;
      } else if (effectiveMap['apikey']?.toString() ==
          '00000000-0000-0000-0000-000000000000') {
        hasWifi = false;
      }
    }

    final rawCodeVal = effectiveMap['device_code'];
    final parsedDeviceCode = rawCodeVal is num
        ? rawCodeVal.toInt()
        : int.tryParse((rawCodeVal ?? '').toString().trim());
    final rawMethods = effectiveMap['methods'];
    final wireMethods = rawMethods is List
        ? rawMethods.map((e) => e.toString()).toList()
        : null;
    final rawModel =
        (effectiveMap['device_type'] ?? effectiveMap['model'] ?? fallbackModel)
            ?.toString();
    final resolvedFamily = DeviceFamilyId.resolve(
      wireFamily: effectiveMap['device_family']?.toString(),
      deviceCode: parsedDeviceCode,
      model: rawModel,
      candidateNameOrSsid:
          candidateName ?? effectiveMap['name']?.toString(),
    );
    final model = (rawModel == null || rawModel.trim().isEmpty) &&
            resolvedFamily != DeviceFamilyId.unknown
        ? resolvedFamily.canonicalModel
        : rawModel;

    final resolvedCredMode = DeviceCredentialMode.resolve(
      rawMode: effectiveMap['credential_mode']?.toString(),
      requiresWifi: effectiveMap['requires_wifi'] is bool
          ? effectiveMap['requires_wifi'] as bool
          : null,
      requiresApn: effectiveMap['requires_apn'] is bool
          ? effectiveMap['requires_apn'] as bool
          : null,
      adoptReady: effectiveMap['adopt_ready'] is bool
          ? effectiveMap['adopt_ready'] as bool
          : null,
      apnAutoDetected: apnAuto,
      cellularConnected: cellConn,
      wifiConnected: wifiConn,
      accountBound: acctBound,
      family: resolvedFamily,
    );

    final bool supportsWifi = effectiveMap['supports_wifi'] is bool
        ? effectiveMap['supports_wifi'] as bool
        : true;
    final bool supportsApn = effectiveMap['supports_apn'] is bool
        ? effectiveMap['supports_apn'] as bool
        : (resolvedFamily.isCellularCapable || resolvedCredMode.requiresApn);

    int? parsedChannels;
    for (final key in const <String>[
      'channel_count',
      'devices_count',
      'channels',
    ]) {
      final raw = effectiveMap[key];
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
        effectiveMap['switches'] is List &&
        (effectiveMap['switches'] as List).isNotEmpty) {
      final len = (effectiveMap['switches'] as List).length;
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
      deviceFamily: resolvedFamily,
      deviceCode: parsedDeviceCode ?? resolvedFamily.code,
      credentialMode: resolvedCredMode,
      hasWifiCredentials: hasWifi ?? status.hasStoredWifiCredentials,
      hasBrokerCredentials: hasBroker,
      wifiConnected: wifiConn,
      mqttConnected: mqttConn,
      cellularConnected: cellConn,
      apnAutoDetected: apnAuto,
      simPresent: simPres,
      supportsWifi: supportsWifi,
      supportsApn: supportsApn,
      adoptReady: effectiveMap['adopt_ready'] == true ||
          resolvedCredMode == DeviceCredentialMode.adoptOnly,
      accountBound: acctBound,
      inFactoryMode: effectiveMap['factory_mode'] == true ||
          status.isFactoryUnconfigured,
      inProvisioningMode: effectiveMap['provisioning_mode'] == true,
      configuredSsid: (configuredSsid != null && configuredSsid.isNotEmpty)
          ? configuredSsid
          : null,
      configuredApn: (configuredApn != null && configuredApn.isNotEmpty)
          ? configuredApn
          : null,
      emergencyPhone: (emergencyPhone != null && emergencyPhone.isNotEmpty)
          ? emergencyPhone
          : null,
      lastWifiError: (lastErr != null && lastErr.isNotEmpty) ? lastErr : null,
      channelCount: parsedChannels,
      compatibleMethods: resolveCompatibleMethods(
        model: model,
        family: resolvedFamily,
        declaredWireMethods: wireMethods,
      ),
    );
  }
}

