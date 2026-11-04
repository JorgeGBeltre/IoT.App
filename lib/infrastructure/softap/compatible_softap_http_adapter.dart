import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/device_configuration_state.dart';
import '../../domain/entities/discovered_candidate.dart';
import '../../domain/entities/provisioning_credentials.dart';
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
  })  : _http = httpClient ?? http.Client(),
        _wifiScanner = wifiScanner ?? NativeWifiScannerAdapter();

  final http.Client _http;
  final IWifiScannerService _wifiScanner;

  static const List<({String ip, String infoPath, String postPath})>
      _candidateEndpoints = <({String ip, String infoPath, String postPath})>[
    (ip: '192.168.4.1', infoPath: '/device', postPath: '/ap'),
    (ip: '192.168.4.1', infoPath: '/api/info', postPath: '/api/wifi'),
    (ip: '10.10.7.1', infoPath: '/device', postPath: '/ap'),
    (ip: '10.10.7.1', infoPath: '/api/info', postPath: '/api/wifi'),
  ];

  @override
  Future<Result<void>> connectToDeviceSoftAp({
    required String softApSsid,
    String softApPassword = '',
  }) async {
    final cleanSsid = softApSsid.trim();
    if (cleanSsid.isEmpty) {
      return const Err(
        ValidationFailure(
          'Selecciona la red temporal del dispositivo para continuar.',
        ),
      );
    }

    final isOpenAttempt = softApPassword.isEmpty;
    final firstAttempt = await _wifiScanner.connectToHotspot(
      ssid: cleanSsid,
      password: softApPassword,
      isOpen: isOpenAttempt,
    );
    if (firstAttempt.isOk) {
      return const Ok(null);
    }

    // Legacy compatible switches use default passphrase `12345678` when no custom password was supplied
    if (isOpenAttempt && !_looksLikeOpenVesisHotspot(cleanSsid)) {
      final fallbackAttempt = await _wifiScanner.connectToHotspot(
        ssid: cleanSsid,
        password: '12345678',
        isOpen: false,
      );
      if (fallbackAttempt.isOk) {
        return const Ok(null);
      }
    }

    return firstAttempt;
  }

  static bool _looksLikeOpenVesisHotspot(String ssid) {
    final upper = ssid.toUpperCase();
    return upper.startsWith('VESIS-') ||
        upper.startsWith('RELAY-') ||
        upper.startsWith('GPS-') ||
        upper.startsWith('GLP-');
  }

  @override
  Future<Result<DiscoveredCandidate>> fetchSoftApDeviceIdentity({
    String gatewayIp = '192.168.4.1',
    int port = 80,
  }) async {
    final probes = <({String ip, String infoPath})>[
      if (gatewayIp.trim().isNotEmpty) ...<({String ip, String infoPath})>[
        (ip: gatewayIp.trim(), infoPath: '/device'),
        (ip: gatewayIp.trim(), infoPath: '/api/info'),
      ],
      for (final ep in _candidateEndpoints)
        (ip: ep.ip, infoPath: ep.infoPath),
    ];

    final visited = <String>{};
    Object? lastErr;

    for (final probe in probes) {
      final key = '${probe.ip}:$port${probe.infoPath}';
      if (!visited.add(key)) continue;
      try {
        final uri = Uri.http('${probe.ip}:$port', probe.infoPath);
        final response =
            await _http.get(uri).timeout(const Duration(seconds: 4));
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
        final resolvedModel =
            rawModel == 'PSC-B67-GL' ? 'Smart Switch' : rawModel;
        final inspection = DeviceStateInspection.fromPayloadMap(
          map,
          fallbackModel: resolvedModel,
        );

        return Ok(
          DiscoveredCandidate(
            id: deviceId,
            displayName: PresentationLabels.sanitizeCandidateName(
              (map['name'] ?? '').toString(),
              deviceId,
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
    final targets = <({String ip, String postPath})>[
      if (gatewayIp.trim().isNotEmpty) ...<({String ip, String postPath})>[
        (ip: gatewayIp.trim(), postPath: '/ap'),
        (ip: gatewayIp.trim(), postPath: '/api/wifi'),
      ],
      for (final ep in _candidateEndpoints)
        (ip: ep.ip, postPath: ep.postPath),
    ];

    final resolvedBroker = credentials.mqttHost ?? credentials.serverName;
    final resolvedPort = credentials.mqttPort ?? credentials.serverPort;
    final payloadJson = jsonEncode(<String, dynamic>{
      ...credentials.toBleOrSoftApJson(),
      'pass': credentials.password,
      'server': resolvedBroker,
      'mqtt_broker': resolvedBroker,
      'mqtt_server': resolvedBroker,
      'port': resolvedPort,
      'mqtt_port': resolvedPort,
      'account': credentials.selfApiKey,
      'mqtt_user': credentials.selfApiKey,
      'mqtt_pass': credentials.selfApiKey,
    });

    final visited = <String>{};
    Object? lastErr;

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
              },
              body: payloadJson,
            )
            .timeout(const Duration(seconds: 6));

        if (response.statusCode != 200) {
          if (response.statusCode == 400) {
            return const Err(
              DeviceRejectedCredentialsFailure(
                'El dispositivo rechazó los parámetros Wi-Fi enviados.',
                recoveryHint: 'Revisa el nombre de la red Wi-Fi e inténtalo de nuevo.',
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
