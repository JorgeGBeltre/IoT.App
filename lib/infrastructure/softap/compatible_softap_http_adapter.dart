import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:wifi_iot/wifi_iot.dart';

import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/discovered_candidate.dart';
import '../../domain/entities/provisioning_credentials.dart';
import '../../domain/repositories/i_softap_provisioning_repository.dart';
import '../../presentation/l10n/presentation_labels.dart';

/// Unified Wi-Fi Hotspot (SoftAP) provisioning adapter supporting both:
/// - Modern firmware portal (`192.168.4.1`: `/api/info` + `/api/wifi`)
/// - Compatible switch portal (`10.10.7.1`: `/device` + `/ap`)
final class CompatibleSoftApHttpAdapter implements ISoftApProvisioningRepository {
  CompatibleSoftApHttpAdapter({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final http.Client _http;

  static const List<({String ip, String infoPath, String postPath})>
      _candidateEndpoints = <({String ip, String infoPath, String postPath})>[
    (ip: '192.168.4.1', infoPath: '/api/info', postPath: '/api/wifi'),
    (ip: '192.168.4.1', infoPath: '/device', postPath: '/ap'),
    (ip: '10.10.7.1', infoPath: '/device', postPath: '/ap'),
    (ip: '10.10.7.1', infoPath: '/api/info', postPath: '/api/wifi'),
  ];

  @override
  Future<Result<void>> connectToDeviceSoftAp({
    required String softApSsid,
    String softApPassword = '12345678',
  }) async {
    try {
      final connected = await WiFiForIoTPlugin.connect(
        softApSsid,
        password: softApPassword,
        security: softApPassword.isEmpty
            ? NetworkSecurity.NONE
            : NetworkSecurity.WPA,
        joinOnce: true,
        withInternet: false,
      );
      if (!connected) {
        return Err(
          TransportFailure(
            'No fue posible conectarse automáticamente a "$softApSsid". Conéctate desde los ajustes Wi-Fi del teléfono e inténtalo de nuevo.',
          ),
        );
      }
      await WiFiForIoTPlugin.forceWifiUsage(true);
      await Future<void>.delayed(const Duration(milliseconds: 900));
      return const Ok(null);
    } catch (e) {
      return Err(TransportFailure('Error al asociar el punto de acceso: $e'));
    }
  }

  @override
  Future<Result<DiscoveredCandidate>> fetchSoftApDeviceIdentity({
    String gatewayIp = '10.10.7.1',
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
            .toString();
        if (deviceId.isEmpty) continue;

        final rawModel = (map['device_type'] ??
                map['model'] ??
                map['type'] ??
                'Smart Switch')
            .toString();
        return Ok(
          DiscoveredCandidate(
            id: deviceId,
            displayName: PresentationLabels.sanitizeCandidateName(
              (map['name'] ?? '').toString(),
              deviceId,
            ),
            transport: CandidateTransport.softAp,
            ipAddress: probe.ip,
            macOrBssid: (map['chipid'] ?? map['mac'])?.toString(),
            model: rawModel == 'PSC-B67-GL' ? 'Smart Switch' : rawModel,
          ),
        );
      } catch (e) {
        lastErr = e;
      }
    }

    return Err(
      TransportFailure(
        'No se detectó un dispositivo en modo punto de acceso ($lastErr).',
      ),
    );
  }

  @override
  Future<Result<void>> postSoftApCredentials({
    required ProvisioningCredentials credentials,
    String gatewayIp = '10.10.7.1',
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

        if (response.statusCode != 200) continue;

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
      TransportFailure(
        'No se pudieron transferir las credenciales al punto de acceso ($lastErr).',
      ),
    );
  }

  @override
  Future<Result<void>> restoreHomeWifiConnection() async {
    try {
      await WiFiForIoTPlugin.forceWifiUsage(false);
      await WiFiForIoTPlugin.disconnect();
      return const Ok(null);
    } catch (e) {
      return Err(TransportFailure('Error al restaurar la red Wi-Fi: $e'));
    }
  }
}
