/// Security classification of a detected or configured Wi-Fi network.
enum WifiSecurityType {
  open,
  wep,
  wpa2,
  wpa3,
  enterprise;

  bool get isProtected => this != WifiSecurityType.open;

  /// Primary security family used for credential matching (`open` vs `protected`),
  /// allowing seamless WPA2/WPA3 transition routers without credential mismatch.
  String get securityFamily => isProtected ? 'protected' : 'open';

  String get wireValue => name;

  static WifiSecurityType fromWire(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    return switch (normalized) {
      'open' || 'none' || 'owe' => WifiSecurityType.open,
      'wep' => WifiSecurityType.wep,
      'wpa3' || 'sae' => WifiSecurityType.wpa3,
      'enterprise' || 'eap' => WifiSecurityType.enterprise,
      _ => WifiSecurityType.wpa2,
    };
  }
}

/// Real Wi-Fi network reported by OS scan or active interface inspection.
final class ScannedWifiNetwork {
  const ScannedWifiNetwork({
    required this.ssid,
    required this.securityType,
    this.bssid,
    this.bssids = const <String>[],
    this.rssi,
    this.frequencyMhz,
    this.is24Ghz = true,
    this.is5Ghz = false,
    this.isConnected = false,
    this.isHidden = false,
    this.ageMs = 0,
  });

  final String ssid;
  final WifiSecurityType securityType;
  final String? bssid;
  final List<String> bssids;
  final int? rssi;
  final int? frequencyMhz;
  final bool is24Ghz;
  final bool is5Ghz;
  final bool isConnected;
  final bool isHidden;
  final int ageMs;

  bool get isProtected => securityType.isProtected;

  /// Signal quality bars `0..4` computed from dBm RSSI when available.
  int get signalBars {
    final level = rssi;
    if (level == null) return 3;
    if (level >= -55) return 4;
    if (level >= -67) return 3;
    if (level >= -78) return 2;
    if (level >= -88) return 1;
    return 0;
  }

  /// True when the SSID matches a known device temporary hotspot prefix.
  bool get isDeviceHotspot {
    final upper = ssid.trim().toUpperCase();
    return upper.startsWith('VESIS-') ||
        upper.startsWith('RELAY-') ||
        upper.startsWith('SWITCH-') ||
        upper.startsWith('GPS-') ||
        upper.startsWith('GLP-CONFIG-') ||
        upper.startsWith('GLP-') ||
        upper.startsWith('FLIGO-') ||
        upper.startsWith('TOOUR-') ||
        upper.startsWith('GV50CG-') ||
        upper.startsWith('IOT-');
  }

  /// Extracts the canonical hardware `ChipId` if this SSID is a device hotspot
  /// (e.g. `VESIS-B81B05BBBC2C` -> `B81B05BBBC2C`).
  String? get extractedHotspotChipId {
    if (!isDeviceHotspot) return null;
    final upper = ssid.trim().toUpperCase();
    for (final prefix in const <String>[
      'GLP-CONFIG-',
      'GV50CG-',
      'SWITCH-',
      'VESIS-',
      'RELAY-',
      'FLIGO-',
      'TOOUR-',
      'GPS-',
      'GLP-',
      'IOT-',
    ]) {
      if (upper.startsWith(prefix) && ssid.trim().length > prefix.length) {
        return ssid.trim().substring(prefix.length).trim();
      }
    }
    return null;
  }
}

/// Public, non-secret metadata of a remembered Wi-Fi profile.
final class SavedWifiProfile {
  const SavedWifiProfile({
    required this.profileId,
    required this.ssid,
    required this.securityType,
    required this.updatedAt,
    required this.lastUsedAt,
    this.isHidden = false,
    this.knownBssids = const <String>[],
  });

  final String profileId;
  final String ssid;
  final WifiSecurityType securityType;
  final bool isHidden;
  final List<String> knownBssids;
  final DateTime updatedAt;
  final DateTime lastUsedAt;

  bool get isProtected => securityType.isProtected;

  @override
  String toString() =>
      'SavedWifiProfile(id: $profileId, ssid: $ssid, security: ${securityType.name}, hidden: $isHidden)';
}

/// Resolved credential entry retrieved from the encrypted local vault.
final class ResolvedWifiCredential {
  const ResolvedWifiCredential({
    required this.profile,
    required this.password,
  });

  final SavedWifiProfile profile;
  final String password;

  @override
  String toString() =>
      'ResolvedWifiCredential(ssid: ${profile.ssid}, security: ${profile.securityType.name}, password: [REDACTED])';
}

/// Snapshot of OS radio, permission, and current Wi-Fi association state.
final class WifiEnvironmentSnapshot {
  const WifiEnvironmentSnapshot({
    required this.platform,
    required this.scanSupported,
    required this.wifiEnabled,
    required this.bluetoothEnabled,
    required this.locationServiceEnabled,
    required this.hasFineLocationPermission,
    required this.hasNearbyWifiPermission,
    required this.hasBluetoothPermissions,
    this.hotspotBound = false,
    this.currentSsid,
    this.currentBssid,
    this.currentRssi,
    this.currentFrequencyMhz,
    this.currentIpv4,
  });

  final String platform;
  final bool scanSupported;
  final bool wifiEnabled;
  final bool bluetoothEnabled;
  final bool locationServiceEnabled;
  final bool hasFineLocationPermission;
  final bool hasNearbyWifiPermission;
  final bool hasBluetoothPermissions;
  final bool hotspotBound;
  final String? currentSsid;
  final String? currentBssid;
  final int? currentRssi;
  final int? currentFrequencyMhz;
  final String? currentIpv4;

  bool get currentLooks5Ghz =>
      (currentFrequencyMhz != null && currentFrequencyMhz! >= 4900) ||
      (currentSsid != null &&
          (currentSsid!.toLowerCase().contains('5g') ||
              currentSsid!.toLowerCase().endsWith('_5') ||
              currentSsid!.toLowerCase().endsWith('-5')));
}

/// Outcome of a platform Wi-Fi scan request.
final class WifiScanOutcome {
  const WifiScanOutcome({
    required this.networks,
    required this.scanSupported,
    required this.wifiEnabled,
    required this.locationServiceEnabled,
    required this.permissionGranted,
    this.throttled = false,
    this.fromCache = false,
  });

  final List<ScannedWifiNetwork> networks;
  final bool scanSupported;
  final bool wifiEnabled;
  final bool locationServiceEnabled;
  final bool permissionGranted;
  final bool throttled;
  final bool fromCache;
}

