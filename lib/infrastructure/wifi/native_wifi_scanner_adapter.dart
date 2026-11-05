import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wifi_iot/wifi_iot.dart';

import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/wifi_network_entities.dart';

/// Platform abstraction for Wi-Fi network scanning, active network inspection,
/// temporary device hotspot binding (`WifiNetworkSpecifier` / `NEHotspotConfigurationManager`),
/// and UDP multicast lock lifecycle.
abstract interface class IWifiScannerService {
  Future<WifiEnvironmentSnapshot> getEnvironment();

  Future<bool> requestWifiScanPermissions();

  Future<WifiScanOutcome> scanNetworks({bool forceRefresh = false});

  Future<Result<void>> connectToHotspot({
    required String ssid,
    String? password,
    bool isOpen = false,
    Duration timeout = const Duration(seconds: 35),
  });

  Future<void> disconnectHotspot();

  Future<void> acquireMulticastLock();

  Future<void> releaseMulticastLock();

  Future<void> openSystemSettings(String target);
}

/// Native mobile implementation:
/// - **Android**: Uses `MethodChannel('com.iotplatform.iot_app/wifi_native')` backed by
///   `WifiManager`, `LocationManager`, `WifiNetworkSpecifier` + `bindProcessToNetwork`,
///   and `WifiManager.MulticastLock`, respecting OS scan throttling and cached results.
/// - **iOS**: Uses Apple-sanctioned `NetworkInfo` (`NEHotspotNetwork.fetchCurrent`) for
///   active network SSID/BSSID and `WiFiForIoTPlugin` (`NEHotspotConfigurationManager`)
///   for hotspot join/remove, reporting `scanSupported: false` without ever simulating
///   a fake nearby Wi-Fi list.
final class NativeWifiScannerAdapter implements IWifiScannerService {
  NativeWifiScannerAdapter({MethodChannel? channel, NetworkInfo? networkInfo})
      : _channel =
            channel ?? const MethodChannel('com.iotplatform.iot_app/wifi_native'),
        _networkInfo = networkInfo;

  final MethodChannel _channel;
  final NetworkInfo? _networkInfo;
  String? _lastBoundHotspotGatewayIp;

  /// Gateway IPv4 reported by Android `LinkProperties` for the currently bound SoftAP, if any.
  String? get lastBoundHotspotGatewayIp => _lastBoundHotspotGatewayIp;

  bool get _isHeadlessFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  @override
  Future<WifiEnvironmentSnapshot> getEnvironment() async {
    if (kIsWeb || _isHeadlessFlutterTest) {
      return const WifiEnvironmentSnapshot(
        platform: 'test',
        scanSupported: false,
        wifiEnabled: true,
        bluetoothEnabled: true,
        locationServiceEnabled: true,
        hasFineLocationPermission: true,
        hasNearbyWifiPermission: true,
        hasBluetoothPermissions: true,
      );
    }

    if (Platform.isAndroid) {
      try {
        final raw = await _channel.invokeMapMethod<String, dynamic>(
          'getEnvironment',
        );
        if (raw != null) {
          return WifiEnvironmentSnapshot(
            platform: (raw['platform'] ?? 'android').toString(),
            scanSupported: raw['scanSupported'] != false,
            wifiEnabled: raw['wifiEnabled'] != false,
            bluetoothEnabled: raw['bluetoothEnabled'] != false,
            locationServiceEnabled: raw['locationServiceEnabled'] != false,
            hasFineLocationPermission: raw['hasFineLocationPermission'] == true,
            hasNearbyWifiPermission: raw['hasNearbyWifiPermission'] != false,
            hasBluetoothPermissions: raw['hasBluetoothPermissions'] != false,
            hotspotBound: raw['hotspotBound'] == true,
            currentSsid: _cleanSsid(raw['currentSsid']?.toString()),
            currentBssid: _cleanBssid(raw['currentBssid']?.toString()),
            currentRssi: (raw['currentRssi'] is num)
                ? (raw['currentRssi'] as num).toInt()
                : null,
            currentFrequencyMhz: (raw['currentFrequencyMhz'] is num)
                ? (raw['currentFrequencyMhz'] as num).toInt()
                : null,
            currentIpv4: raw['currentIpv4']?.toString(),
          );
        }
      } on MissingPluginException {
        // Fallback when running outside full native activity context.
      } catch (_) {}
    }

    // iOS and fallback platforms: Apple does not expose a public Wi-Fi list scan API
    // without private `NEHotspotHelper` entitlement; inspect active network honestly.
    String? currentSsid;
    String? currentBssid;
    String? currentIpv4;
    var hasFineLocation = true;
    var locationEnabled = true;

    try {
      final locStatus = await Permission.locationWhenInUse.status;
      hasFineLocation = locStatus.isGranted;
      locationEnabled =
          await Permission.locationWhenInUse.serviceStatus.isEnabled;
      if (hasFineLocation) {
        final info = _networkInfo ?? NetworkInfo();
        currentSsid = _cleanSsid(await info.getWifiName());
        currentBssid = _cleanBssid(await info.getWifiBSSID());
        currentIpv4 = await info.getWifiIP();
      }
    } catch (_) {}

    return WifiEnvironmentSnapshot(
      platform: Platform.isIOS ? 'ios' : Platform.operatingSystem,
      scanSupported: false,
      wifiEnabled: true,
      bluetoothEnabled: true,
      locationServiceEnabled: locationEnabled,
      hasFineLocationPermission: hasFineLocation,
      hasNearbyWifiPermission: true,
      hasBluetoothPermissions: true,
      currentSsid: currentSsid,
      currentBssid: currentBssid,
      currentIpv4: currentIpv4,
    );
  }

  @override
  Future<bool> requestWifiScanPermissions() async {
    if (kIsWeb || _isHeadlessFlutterTest) return true;
    try {
      if (Platform.isAndroid) {
        final statuses = await <Permission>[
          Permission.locationWhenInUse,
          Permission.nearbyWifiDevices,
        ].request();
        final fineOk = statuses[Permission.locationWhenInUse]?.isGranted == true;
        final nearbyStatus = statuses[Permission.nearbyWifiDevices];
        final nearbyOk = nearbyStatus == null ||
            nearbyStatus.isGranted ||
            nearbyStatus.isLimited;
        return fineOk && nearbyOk;
      }
      if (Platform.isIOS) {
        final status = await Permission.locationWhenInUse.request();
        return status.isGranted || status.isLimited;
      }
    } catch (_) {}
    return false;
  }

  @override
  Future<WifiScanOutcome> scanNetworks({bool forceRefresh = false}) async {
    if (kIsWeb || _isHeadlessFlutterTest) {
      return const WifiScanOutcome(
        networks: <ScannedWifiNetwork>[],
        scanSupported: false,
        wifiEnabled: true,
        locationServiceEnabled: true,
        permissionGranted: true,
      );
    }

    if (!Platform.isAndroid) {
      final env = await getEnvironment();
      // Never simulate a Wi-Fi list on iOS; surface only the real active network if known,
      // while reporting `scanSupported: false` so UI offers saved networks & manual entry.
      final activeOnly = <ScannedWifiNetwork>[
        if (env.currentSsid != null && env.currentSsid!.isNotEmpty)
          ScannedWifiNetwork(
            ssid: env.currentSsid!,
            bssid: env.currentBssid,
            bssids: env.currentBssid != null
                ? <String>[env.currentBssid!]
                : const <String>[],
            securityType: WifiSecurityType.wpa2,
            isConnected: true,
            is24Ghz: !env.currentLooks5Ghz,
            is5Ghz: env.currentLooks5Ghz,
          ),
      ];
      return WifiScanOutcome(
        networks: activeOnly,
        scanSupported: false,
        wifiEnabled: env.wifiEnabled,
        locationServiceEnabled: env.locationServiceEnabled,
        permissionGranted: env.hasFineLocationPermission,
      );
    }

    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'scanNetworks',
        <String, dynamic>{'forceRefresh': forceRefresh},
      );
      if (raw == null) {
        return const WifiScanOutcome(
          networks: <ScannedWifiNetwork>[],
          scanSupported: true,
          wifiEnabled: true,
          locationServiceEnabled: true,
          permissionGranted: false,
        );
      }

      final rawList = raw['networks'];
      final parsed = <ScannedWifiNetwork>[];
      if (rawList is List) {
        for (final item in rawList) {
          if (item is Map) {
            final m = item.map((k, v) => MapEntry(k.toString(), v));
            final ssid = _cleanSsid(m['ssid']?.toString());
            if (ssid == null || ssid.isEmpty) continue;
            final bssidList = (m['bssids'] is List)
                ? (m['bssids'] as List)
                    .map((e) => e.toString())
                    .where((s) => s.isNotEmpty)
                    .toList(growable: false)
                : const <String>[];
            parsed.add(
              ScannedWifiNetwork(
                ssid: ssid,
                securityType:
                    WifiSecurityType.fromWire(m['securityType']?.toString()),
                bssid: _cleanBssid(m['bssid']?.toString()),
                bssids: bssidList,
                rssi: (m['rssi'] is num) ? (m['rssi'] as num).toInt() : null,
                frequencyMhz: (m['frequencyMhz'] is num)
                    ? (m['frequencyMhz'] as num).toInt()
                    : null,
                is24Ghz: m['is24Ghz'] != false,
                is5Ghz: m['is5Ghz'] == true,
                isConnected: m['isConnected'] == true,
                ageMs: (m['ageMs'] is num) ? (m['ageMs'] as num).toInt() : 0,
              ),
            );
          }
        }
      }

      return WifiScanOutcome(
        networks: parsed,
        scanSupported: true,
        wifiEnabled: raw['wifiEnabled'] != false,
        locationServiceEnabled: raw['locationServiceEnabled'] != false,
        permissionGranted: raw['permissionGranted'] == true,
        throttled: raw['throttled'] == true,
        fromCache: raw['fromCache'] == true,
      );
    } on MissingPluginException {
      return const WifiScanOutcome(
        networks: <ScannedWifiNetwork>[],
        scanSupported: false,
        wifiEnabled: true,
        locationServiceEnabled: true,
        permissionGranted: false,
      );
    } catch (_) {
      return const WifiScanOutcome(
        networks: <ScannedWifiNetwork>[],
        scanSupported: true,
        wifiEnabled: true,
        locationServiceEnabled: true,
        permissionGranted: false,
      );
    }
  }

  @override
  Future<Result<void>> connectToHotspot({
    required String ssid,
    String? password,
    bool isOpen = false,
    Duration timeout = const Duration(seconds: 35),
  }) async {
    final trimmedSsid = ssid.trim();
    if (trimmedSsid.isEmpty) {
      return const Err(
        ValidationFailure('Selecciona o introduce la red temporal del equipo.'),
      );
    }

    _lastBoundHotspotGatewayIp = null;

    if (!kIsWeb && !_isHeadlessFlutterTest && Platform.isAndroid) {
      try {
        final raw = await _channel.invokeMapMethod<String, dynamic>(
          'connectToHotspot',
          <String, dynamic>{
            'ssid': trimmedSsid,
            'password': password ?? '',
            'isOpen': isOpen || (password == null || password.isEmpty),
            'timeoutMs': timeout.inMilliseconds,
          },
        );
        if (raw != null) {
          if (raw['connected'] == true) {
            final gw = raw['gatewayIp']?.toString().trim();
            if (gw != null && gw.isNotEmpty) {
              _lastBoundHotspotGatewayIp = gw;
            }
            final hasIpv4 =
                raw['localIp']?.toString().trim().isNotEmpty == true;
            await Future<void>.delayed(
              Duration(milliseconds: hasIpv4 ? 250 : 500),
            );
            return const Ok(null);
          }
          if (raw['legacyFallback'] != true) {
            return Err(
              ConnectionLostFailure(
                'No fue posible conectarse a la red temporal "$trimmedSsid".',
                recoveryHint:
                    'Acerca tu teléfono al dispositivo y acepta la conexión Wi-Fi temporal.',
              ),
            );
          }
        }
      } on MissingPluginException {
        // Fall through to plugin fallback.
      } catch (e) {
        return Err(
          TransportFailure(
            'Error al enlazar con la red temporal del equipo: $e',
          ),
        );
      }
    }

    // iOS (`NEHotspotConfigurationManager`) and legacy Android < 10 fallback
    try {
      final connected = await WiFiForIoTPlugin.connect(
        trimmedSsid,
        password: password ?? '',
        security: (isOpen || password == null || password.isEmpty)
            ? NetworkSecurity.NONE
            : NetworkSecurity.WPA,
        joinOnce: true,
        withInternet: false,
      );
      if (!connected) {
        return Err(
          ConnectionLostFailure(
            'No fue posible conectarse automáticamente a "$trimmedSsid".',
            recoveryHint:
                'Conéctate a la red del dispositivo desde Ajustes > Wi-Fi y vuelve a la aplicación.',
          ),
        );
      }
      if (!kIsWeb && Platform.isAndroid) {
        await WiFiForIoTPlugin.forceWifiUsage(true);
      }
      await Future<void>.delayed(const Duration(milliseconds: 700));
      return const Ok(null);
    } catch (e) {
      return Err(
        TransportFailure('No se pudo conectar al punto de acceso: $e'),
      );
    }
  }

  @override
  Future<void> disconnectHotspot() async {
    _lastBoundHotspotGatewayIp = null;
    if (kIsWeb || _isHeadlessFlutterTest) return;
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod<void>('disconnectHotspot');
      } catch (_) {}
    }
    try {
      if (Platform.isAndroid) {
        await WiFiForIoTPlugin.forceWifiUsage(false);
      }
      await WiFiForIoTPlugin.disconnect();
    } catch (_) {}
  }

  @override
  Future<void> acquireMulticastLock() async {
    if (kIsWeb || _isHeadlessFlutterTest || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('acquireMulticastLock');
    } catch (_) {}
  }

  @override
  Future<void> releaseMulticastLock() async {
    if (kIsWeb || _isHeadlessFlutterTest || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('releaseMulticastLock');
    } catch (_) {}
  }

  @override
  Future<void> openSystemSettings(String target) async {
    if (kIsWeb || _isHeadlessFlutterTest) return;
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod<void>(
          'openSystemSettings',
          <String, dynamic>{'target': target},
        );
        return;
      } catch (_) {}
    }
    await openAppSettings();
  }

  static String? _cleanSsid(String? raw) {
    if (raw == null) return null;
    var trimmed = raw.trim();
    if (trimmed.length >= 2 &&
        trimmed.startsWith('"') &&
        trimmed.endsWith('"')) {
      trimmed = trimmed.substring(1, trimmed.length - 1).trim();
    }
    if (trimmed.isEmpty ||
        trimmed.toLowerCase() == '<unknown ssid>' ||
        trimmed == '0x') {
      return null;
    }
    return trimmed;
  }

  static String? _cleanBssid(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim().toUpperCase();
    if (trimmed.isEmpty ||
        trimmed == '02:00:00:00:00:00' ||
        trimmed == '00:00:00:00:00:00') {
      return null;
    }
    return trimmed;
  }
}

