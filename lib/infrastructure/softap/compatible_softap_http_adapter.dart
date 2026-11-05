import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/device_configuration_state.dart';
import '../../domain/entities/discovered_candidate.dart';
import '../../domain/entities/provisioning_credentials.dart';
import '../../domain/entities/wifi_network_entities.dart';
import '../../domain/repositories/i_softap_provisioning_repository.dart';
import '../../presentation/l10n/presentation_labels.dart';
import '../wifi/native_wifi_scanner_adapter.dart';

/// Unified Wi-Fi Hotspot (SoftAP) provisioning adapter supporting both:
/// - Modern firmware portal (`192.168.4.1`: `/device` + `/ap` and `/api/info` + `/api/wifi`)
/// - Compatible switch portal (`10.10.7.1`: `/device` + `/ap`)
/// Uses native `WifiNetworkSpecifier` + `bindProcessToNetwork` on Android 10–15
/// so hotspots without Internet access are never dropped mid-provisioning.
final class CompatibleSoftApHttpAdapter implements ISoftApProvisioningRepository {
  CompatibleSoftApHttpAdapter({
    http.Client? httpClient,
    IWifiScannerService? wifiScanner,
    this.probeRetryRounds = 3,
    this.probeRetryDelay = const Duration(milliseconds: 350),
  })  : _http = httpClient ?? http.Client(),
        _wifiScanner = wifiScanner ?? NativeWifiScannerAdapter();

  final http.Client _http;
  final IWifiScannerService _wifiScanner;
  final int probeRetryRounds;
  final Duration probeRetryDelay;

  static const List<({String ip, String infoPath, String postPath})>
      _candidateEndpoints = <({String ip, String infoPath, String postPath})>[
    (ip: '192.168.4.1', infoPath: '/device', postPath: '/ap'),
    (ip: '192.168.4.1', infoPath: '/api/info', postPath: '/api/wifi'),
    (ip: '10.10.7.1', infoPath: '/device', postPath: '/ap'),
    (ip: '10.10.7.1', infoPath: '/api/info', postPath: '/api/wifi'),
  ];

  /// Default WPA2-PSK passphrase used by firmware SoftAP portals when no custom
  /// hotspot password was typed by the user.
  static String defaultPassphraseForSsid(String ssid) {
    final upper = ssid.trim().toUpperCase();
    if (upper.startsWith('GLP-')) {
      return 'glp12345';
    }
    return '12345678';
  }

  /// True when [ssid] matches an ecosystem firmware family whose SoftAP always
  /// operates with WPA2-PSK (`VESIS-*`, `RELAY-*`, `GPS-*`, `FLIGO-*`, `TOOUR-*`, `GV50CG-*`, `GLP-*`).
  static bool isKnownWpa2FirmwareHotspot(String ssid) {
    final upper = ssid.trim().toUpperCase();
    return upper.startsWith('VESIS-') ||
        upper.startsWith('RELAY-') ||
        upper.startsWith('GPS-') ||
        upper.startsWith('FLIGO-') ||
        upper.startsWith('TOOUR-') ||
        upper.startsWith('GV50CG-') ||
        upper.startsWith('GLP-');
  }

  String? get _boundHotspotGatewayIp {
    final scanner = _wifiScanner;
    if (scanner is NativeWifiScannerAdapter) {
      final gw = scanner.lastBoundHotspotGatewayIp?.trim();
      if (gw != null && gw.isNotEmpty) return gw;
    }
    return null;
  }

  @override
  Future<Result<void>> connectToDeviceSoftAp({
    required String softApSsid,
    String softApPassword = '',
    WifiSecurityType? hotspotSecurityType,
  }) async {
    final cleanSsid = softApSsid.trim();
    if (cleanSsid.isEmpty) {
      return const Err(
        ValidationFailure(
          'Selecciona la red temporal del dispositivo para continuar.',
        ),
      );
    }

    // 1. Explicit password entered by caller/user: try exact WPA2 passphrase.
    if (softApPassword.isNotEmpty) {
      return _wifiScanner.connectToHotspot(
        ssid: cleanSsid,
        password: softApPassword,
        isOpen: false,
      );
    }

    final defaultWpa2Pass = defaultPassphraseForSsid(cleanSsid);

    // 2. OS Wi-Fi scan explicitly reported an OPEN (`NONE`) temporary hotspot.
    if (hotspotSecurityType == WifiSecurityType.open) {
      final openAttempt = await _wifiScanner.connectToHotspot(
        ssid: cleanSsid,
        password: '',
        isOpen: true,
      );
      if (openAttempt.isOk) {
        return const Ok(null);
      }
      final wpa2Fallback = await _wifiScanner.connectToHotspot(
        ssid: cleanSsid,
        password: defaultWpa2Pass,
        isOpen: false,
      );
      if (wpa2Fallback.isOk) {
        return const Ok(null);
      }
      return openAttempt;
    }

    // 3. Protected WPA2 scan result OR unscanned SSID (e.g. `VESIS-B81B05BBBC2C`):
    //    Always attempt WPA2 with the canonical firmware passphrase FIRST so Android 10–15
    //    `WifiNetworkSpecifier` matches WPA2 scan results on the very first attempt!
    final primaryAttempt = await _wifiScanner.connectToHotspot(
      ssid: cleanSsid,
      password: defaultWpa2Pass,
      isOpen: false,
    );
    if (primaryAttempt.isOk) {
      return const Ok(null);
    }

    if (defaultWpa2Pass != '12345678') {
      final altWpa2Attempt = await _wifiScanner.connectToHotspot(
        ssid: cleanSsid,
        password: '12345678',
        isOpen: false,
      );
      if (altWpa2Attempt.isOk) {
        return const Ok(null);
      }
    } else if (hotspotSecurityType == null &&
        !isKnownWpa2FirmwareHotspot(cleanSsid)) {
      // Only fall back to OPEN when scan security is unknown (e.g. iOS) AND the SSID
      // is not a known WPA2-only firmware prefix, avoiding duplicate Android dialogs.
      final openFallback = await _wifiScanner.connectToHotspot(
        ssid: cleanSsid,
        password: '',
        isOpen: true,
      );
      if (openFallback.isOk) {
        return const Ok(null);
      }
    }

    return primaryAttempt;
  }

  @override
  Future<Result<DiscoveredCandidate>> fetchSoftApDeviceIdentity({
    String gatewayIp = '192.168.4.1',
    int port = 80,
  }) async {
    final boundGw = _boundHotspotGatewayIp;
    final probes = <({String ip, String infoPath})>[
      if (boundGw != null) ...<({String ip, String infoPath})>[
        (ip: boundGw, infoPath: '/device'),
        (ip: boundGw, infoPath: '/api/info'),
      ],
      if (gatewayIp.trim().isNotEmpty) ...<({String ip, String infoPath})>[
        (ip: gatewayIp.trim(), infoPath: '/device'),
        (ip: gatewayIp.trim(), infoPath: '/api/info'),
      ],
      for (final ep in _candidateEndpoints)
        (ip: ep.ip, infoPath: ep.infoPath),
    ];

    Object? lastErr;
    final maxRounds = probeRetryRounds < 1 ? 1 : probeRetryRounds;

    for (var round = 0; round < maxRounds; round++) {
      if (round > 0 && probeRetryDelay > Duration.zero) {
        await Future<void>.delayed(probeRetryDelay);
      }
      final visited = <String>{};
      for (final probe in probes) {
        final key = '${probe.ip}:$port${probe.infoPath}';
        if (!visited.add(key)) continue;
        try {
          final uri = Uri.http('${probe.ip}:$port', probe.infoPath);
          final response = await _http.get(
            uri,
            headers: const <String, String>{
              'Accept': 'application/json',
              'Connection': 'close',
            },
          ).timeout(const Duration(seconds: 4));
          if (response.statusCode != 200) continue;

          final decoded = jsonDecode(response.body);
          if (decoded is! Map) continue;
          final map = decoded.map((k, v) => MapEntry(k.toString(), v));

          final deviceId = (map['deviceid'] ??
                  map['device_id'] ??
                  map['chipid'] ??
                  map['chip_id'] ??
                  '')
              .toString()
              .trim();
          if (deviceId.isEmpty) continue;

          final rawModel = (map['device_type'] ??
                  map['model'] ??
                  map['type'] ??
                  'Smart Switch')
              .toString();
          final fallbackModel =
              rawModel == 'PSC-B67-GL' ? 'Smart Switch' : rawModel;
          final inspection = DeviceStateInspection.fromPayloadMap(
            map,
            fallbackModel: fallbackModel,
            candidateName: (map['name'] ?? '').toString(),
          );
          final resolvedModel =
              (inspection.deviceFamily != DeviceFamilyId.unknown &&
                      (fallbackModel.trim().isEmpty ||
                          fallbackModel == 'Smart Switch'))
                  ? inspection.deviceFamily.canonicalModel
                  : fallbackModel;

          return Ok(
            DiscoveredCandidate(
              id: deviceId,
              displayName: PresentationLabels.sanitizeCandidateName(
                (map['name'] ?? '').toString(),
                deviceId,
                family: inspection.deviceFamily,
              ),
              transport: CandidateTransport.softAp,
              ipAddress: probe.ip,
              port: port,
              macOrBssid: (map['chipid'] ?? map['mac'])?.toString(),
              model: resolvedModel,
              firmwareVersion: map['version']?.toString(),
              inspection: inspection,
            ),
          );
        } catch (e) {
          lastErr = e;
        }
      }
    }

    return Err(
      ConnectionLostFailure(
        'No se detectó respuesta del dispositivo en modo punto de acceso ($lastErr).',
        recoveryHint:
            'Verifica que tu teléfono siga conectado a la red temporal del dispositivo.',
      ),
    );
  }

  @override
  Future<Result<void>> postSoftApCredentials({
    required ProvisioningCredentials credentials,
    String gatewayIp = '192.168.4.1',
    int port = 80,
  }) async {
    final boundGw = _boundHotspotGatewayIp;
    final targets = <({String ip, String postPath})>[
      if (boundGw != null) ...<({String ip, String postPath})>[
        (ip: boundGw, postPath: '/ap'),
        (ip: boundGw, postPath: '/api/wifi'),
      ],
      if (gatewayIp.trim().isNotEmpty) ...<({String ip, String postPath})>[
        (ip: gatewayIp.trim(), postPath: '/ap'),
        (ip: gatewayIp.trim(), postPath: '/api/wifi'),
      ],
      for (final ep in _candidateEndpoints)
        (ip: ep.ip, postPath: ep.postPath),
    ];

    final resolvedBroker = credentials.mqttHost ?? credentials.serverName;
    final resolvedPort = credentials.mqttPort ?? credentials.serverPort;
    final hasWifiSsid = credentials.ssid.trim().isNotEmpty;
    final payloadJson = jsonEncode(<String, dynamic>{
      ...credentials.toBleOrSoftApJson(),
      if (hasWifiSsid) ...<String, dynamic>{
        'pass': credentials.password,
        'wifi_ssid': credentials.ssid,
        'wifi_pass': credentials.password,
      },
      'server': resolvedBroker,
      'mqtt_broker': resolvedBroker,
      'mqtt_server': resolvedBroker,
      'port': resolvedPort,
      'mqtt_port': resolvedPort,
      'account': credentials.selfApiKey,
      'mqtt_user': credentials.selfApiKey,
      'mqtt_pass': credentials.selfApiKey,
    });

    Object? lastErr;
    final maxRounds = probeRetryRounds < 1 ? 1 : probeRetryRounds;

    for (var round = 0; round < maxRounds; round++) {
      if (round > 0 && probeRetryDelay > Duration.zero) {
        await Future<void>.delayed(probeRetryDelay);
      }
      final visited = <String>{};
      for (final target in targets) {
        final key = '${target.ip}:$port${target.postPath}';
        if (!visited.add(key)) continue;
        try {
          final uri = Uri.http('${target.ip}:$port', target.postPath);
          final response = await _http
              .post(
                uri,
                headers: const <String, String>{
                  'Content-Type': 'application/json; charset=utf-8',
                  'Connection': 'close',
                },
                body: payloadJson,
              )
              .timeout(const Duration(seconds: 6));

          if (response.statusCode != 200) {
            if (response.statusCode == 400) {
              return const Err(
                DeviceRejectedCredentialsFailure(
                  'El dispositivo rechazó los parámetros Wi-Fi enviados.',
                  recoveryHint:
                      'Revisa el nombre de la red Wi-Fi e inténtalo de nuevo.',
                ),
              );
            }
            continue;
          }

          if (response.body.trim().isNotEmpty) {
            final decoded = jsonDecode(response.body);
            if (decoded is Map &&
                decoded.containsKey('error') &&
                decoded['error'] != 0) {
              lastErr = 'error=${decoded['error']}';
              continue;
            }
          }
          return const Ok(null);
        } catch (e) {
          lastErr = e;
        }
      }
    }

    return Err(
      ConnectionLostFailure(
        'No se pudieron transferir las credenciales al punto de acceso ($lastErr).',
        recoveryHint:
            'Mantén el teléfono cerca del dispositivo y vuelve a intentarlo.',
      ),
    );
  }

  @override
  Future<Result<void>> restoreHomeWifiConnection() async {
    try {
      await _wifiScanner.disconnectHotspot();
      return const Ok(null);
    } catch (e) {
      return Err(TransportFailure('Error al restaurar la red Wi-Fi: $e'));
    }
  }
}
