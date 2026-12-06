import 'dart:convert';
import 'dart:typed_data';

import 'package:iot_app/application/controllers/auth_controller.dart';
import 'package:iot_app/application/controllers/platform_fleet_controller.dart';
import 'package:iot_app/application/controllers/provisioning_session_controller.dart';
import 'package:iot_app/application/controllers/switch_fleet_controller.dart';
import 'package:iot_app/application/use_cases/control_lan_switch_use_case.dart';
import 'package:iot_app/application/use_cases/discover_lan_switches_use_case.dart';
import 'package:iot_app/application/use_cases/parse_onboarding_payload_use_case.dart';
import 'package:iot_app/application/use_cases/provision_compatible_softap_use_case.dart';
import 'package:iot_app/application/use_cases/provision_quick_pairing_use_case.dart';
import 'package:iot_app/application/use_cases/provision_soundwave_use_case.dart';
import 'package:iot_app/core/result/result.dart';
import 'package:iot_app/domain/entities/discovered_candidate.dart';
import 'package:iot_app/domain/entities/local_scene.dart';
import 'package:iot_app/domain/entities/provisioning_credentials.dart';
import 'package:iot_app/domain/entities/switch_device.dart';
import 'package:iot_app/domain/entities/user_session.dart';
import 'package:iot_app/domain/ports/provisioning_strategy.dart';
import 'package:iot_app/domain/repositories/i_acoustic_pairing_repository.dart';
import 'package:iot_app/domain/repositories/i_ble_provisioning_repository.dart';
import 'package:iot_app/domain/repositories/i_device_vault_repository.dart';
import 'package:iot_app/domain/repositories/i_lan_switch_repository.dart';
import 'package:iot_app/domain/repositories/i_smartconfig_repository.dart';
import 'package:iot_app/domain/repositories/i_softap_provisioning_repository.dart';
import 'package:iot_app/infrastructure/api/iot_api_client.dart';
import 'package:iot_app/infrastructure/ble/ble_gatt_provisioning_adapter.dart';
import 'package:iot_app/domain/entities/platform_device.dart';
import 'package:iot_app/domain/entities/wifi_network_entities.dart';
import 'package:iot_app/infrastructure/onboarding/qr_nfc_matter_parser_adapter.dart';
import 'package:iot_app/infrastructure/provisioning/provisioning_manager.dart';
import 'package:iot_app/infrastructure/realtime/fleet_signalr_service.dart';
import 'package:iot_app/infrastructure/storage/saved_wifi_credential_store.dart';
import 'package:iot_app/infrastructure/storage/secure_device_vault_adapter.dart';
import 'package:iot_app/infrastructure/wifi/native_wifi_scanner_adapter.dart';
import 'package:iot_app/main.dart';
import 'package:iot_app/presentation/l10n/app_strings.dart';
import 'package:iot_app/presentation/l10n/presentation_labels.dart';
import 'package:iot_app/presentation/screens/device_settings_screen.dart';
import 'package:iot_app/presentation/screens/firmware_ota_screen.dart';
import 'package:iot_app/presentation/screens/fleet_map_screen.dart';
import 'package:iot_app/presentation/screens/platform_device_detail_screen.dart';
import 'package:iot_app/presentation/screens/schedule_timer_screen.dart';
import 'package:iot_app/presentation/screens/switch_detail_screen.dart';
import 'package:iot_app/presentation/screens/unified_onboarding_screen.dart';
import 'package:iot_app/presentation/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const String _tenantId = '11111111-1111-1111-1111-111111111111';
const String _switchId = '22222222-2222-2222-2222-222222222222';
const String _trackerId = '33333333-3333-3333-3333-333333333333';
const String _glpSensorId = '44444444-4444-4444-4444-444444444444';

final class _FakeBleRepo implements IBleProvisioningRepository {
  ProvisioningCredentials? lastProvisionedCredentials;
  List<DiscoveredCandidate> candidates = const <DiscoveredCandidate>[
    DiscoveredCandidate(
      id: 'ESP32A1B2C3',
      displayName: 'Interruptor A1B2C3',
      transport: CandidateTransport.bleGatt,
      rssi: -49,
      model: 'Smart Switch',
    ),
  ];

  @override
  Future<Result<List<DiscoveredCandidate>>> scanProvisionableDevices({
    Duration timeout = const Duration(seconds: 6),
  }) async =>
      Ok(candidates);

  @override
  Future<Result<DiscoveredCandidate>> provisionOverBleGatt({
    required DiscoveredCandidate candidate,
    required ProvisioningCredentials credentials,
  }) async {
    lastProvisionedCredentials = credentials;
    return Ok(candidate);
  }

  @override
  Future<void> stopScan() async {}
}

final class _FakeSmartConfigRepo implements ISmartConfigRepository {
  @override
  Future<Result<({String? ssid, String? bssid, String? localIpv4})>>
      readActiveWifiContext() async => const Ok((
            ssid: 'Hogar_2.4G',
            bssid: '11:22:33:44:55:66',
            localIpv4: '192.168.1.10',
          ));

  @override
  Future<Result<DiscoveredCandidate>> broadcastSmartConfig({
    required ProvisioningCredentials credentials,
    String? localIpv4,
    Duration timeout = const Duration(seconds: 40),
  }) async =>
      const Ok(
        DiscoveredCandidate(
          id: 'ESP32A1B2C3',
          displayName: 'Interruptor A1B2C3',
          transport: CandidateTransport.smartConfigAck,
        ),
      );

  @override
  Future<void> stopSmartConfig() async {}
}

final class _FakeSoftApRepo implements ISoftApProvisioningRepository {
  @override
  Future<Result<void>> connectToDeviceSoftAp({
    required String softApSsid,
    String softApPassword = '12345678',
    WifiSecurityType? hotspotSecurityType,
  }) async =>
      const Ok(null);

  @override
  Future<Result<DiscoveredCandidate>> fetchSoftApDeviceIdentity({
    String gatewayIp = '192.168.4.1',
    int port = 80,
  }) async =>
      const Ok(
        DiscoveredCandidate(
          id: 'ESP32A1B2C3',
          displayName: 'Dispositivo A1B2C3',
          transport: CandidateTransport.softAp,
        ),
      );

  @override
  Future<Result<void>> postSoftApCredentials({
    required ProvisioningCredentials credentials,
    String gatewayIp = '192.168.4.1',
    int port = 80,
  }) async =>
      const Ok(null);

  @override
  Future<Result<void>> restoreHomeWifiConnection() async => const Ok(null);
}

final class _FakeAcousticRepo implements IAcousticPairingRepository {
  @override
  Uint8List encodeCredentialsToWavPcm(ProvisioningCredentials credentials) =>
      Uint8List(44);

  @override
  Future<Result<void>> playSoundWaveCredentials({
    required ProvisioningCredentials credentials,
    int repeatCount = 3,
  }) async =>
      const Ok(null);

  @override
  Future<void> stopPlayback() async {}
}

final class _EmptyLanRepo implements ILanSwitchRepository {
  @override
  Future<Result<List<SwitchDevice>>> discoverMdnsSwitches({
    required Map<String, String> knownKeysByDeviceId,
    Duration timeout = const Duration(seconds: 4),
  }) async =>
      const Ok(<SwitchDevice>[]);

  @override
  Future<Result<SwitchDevice>> fetchSwitchInfo(SwitchDevice device) async =>
      Ok(device);

  @override
  Future<Result<SwitchDevice>> setRelayState(
    SwitchDevice device, {
    required bool turnOn,
    int? channel,
    bool allChannels = false,
  }) async =>
      Ok(
        allChannels
            ? device.withAllChannelsState(turnOn)
            : device.withChannelState(channel ?? 1, turnOn),
      );

  @override
  Future<Result<SwitchDevice>> setStartupMode(
    SwitchDevice device,
    StartupMode mode,
  ) async =>
      Ok(device.copyWith(startupMode: mode));

  @override
  Future<Result<SwitchDevice>> setPulseConfig(
    SwitchDevice device,
    PulseConfig config,
  ) async =>
      Ok(device.copyWith(pulse: config));

  @override
  Future<Result<SwitchDevice>> setStatusLed(
    SwitchDevice device, {
    required bool enabled,
  }) async =>
      Ok(device.copyWith(sledOnline: enabled));

  @override
  Future<Result<SwitchDevice>> setTimers(
    SwitchDevice device,
    List<ScheduledTimer> timers,
  ) async =>
      Ok(device.copyWith(timers: timers));

  @override
  Future<Result<void>> updateSwitchWifi(
    SwitchDevice device, {
    required String ssid,
    required String password,
  }) async =>
      const Ok(null);

  @override
  Future<Result<void>> triggerVerifiedLocalOta(
    SwitchDevice device, {
    required Uri firmwareUrl,
    required String sha256Hex,
  }) async =>
      const Ok(null);
}

final class _EmptyVaultRepo implements IDeviceVaultRepository {
  @override
  Future<Result<List<SwitchDevice>>> loadSavedSwitches() async =>
      const Ok(<SwitchDevice>[]);

  @override
  Future<Result<void>> upsertSwitch(SwitchDevice device) async =>
      const Ok(null);

  @override
  Future<Result<void>> removeSwitch(String deviceId) async => const Ok(null);

  @override
  Future<Result<List<LocalScene>>> loadSavedScenes() async =>
      const Ok(<LocalScene>[]);

  @override
  Future<Result<void>> saveScenes(List<LocalScene> scenes) async =>
      const Ok(null);

  @override
  Future<Result<void>> wipeAll() async => const Ok(null);
}

final class _InMemoryTestVault
    implements IDeviceVaultRepository, IAccountScopedDeviceVault {
  final Map<String, List<SwitchDevice>> _byNamespace =
      <String, List<SwitchDevice>>{};
  String _ns = 'default';

  @override
  void bindNamespace(String? ns) {
    _ns = (ns != null && ns.trim().isNotEmpty) ? ns.trim() : 'default';
  }

  @override
  Future<Result<List<SwitchDevice>>> loadSavedSwitches() async =>
      Ok(List<SwitchDevice>.unmodifiable(_byNamespace[_ns] ?? const <SwitchDevice>[]));

  @override
  Future<Result<void>> upsertSwitch(SwitchDevice device) async {
    final cur = List<SwitchDevice>.of(_byNamespace[_ns] ?? const <SwitchDevice>[]);
    final idx = cur.indexWhere((d) => d.deviceId == device.deviceId);
    if (idx >= 0) {
      cur[idx] = device;
    } else {
      cur.insert(0, device);
    }
    _byNamespace[_ns] = cur;
    return const Ok(null);
  }

  @override
  Future<Result<void>> removeSwitch(String deviceId) async {
    final cur = (_byNamespace[_ns] ?? const <SwitchDevice>[])
        .where((d) => d.deviceId != deviceId)
        .toList();
    _byNamespace[_ns] = cur;
    return const Ok(null);
  }

  @override
  Future<Result<List<LocalScene>>> loadSavedScenes() async =>
      const Ok(<LocalScene>[]);

  @override
  Future<Result<void>> saveScenes(List<LocalScene> scenes) async =>
      const Ok(null);

  @override
  Future<Result<void>> wipeAll() async {
    _byNamespace.clear();
    return const Ok(null);
  }
}

Map<String, dynamic> _buildSampleDevicesPayload({
  String switchName = 'Interruptor Cocina',
  bool switchOn = false,
  bool includeGlp = true,
}) {
  final nowIso = DateTime.now().toUtc().toIso8601String();
  final items = <Map<String, dynamic>>[
    <String, dynamic>{
      'id': _switchId,
      'tenantId': _tenantId,
      'name': switchName,
      'chipId': 'SW-COCINA-01',
      'model': 'Interruptor 2CH',
      'groupName': 'Cocina',
      'operationalStatus': 'Online',
      'capabilities': <String>['Switch', 'Telemetry'],
      'lastCommunication': nowIso,
      'latestMetrics': <String, dynamic>{
        'switch_1': switchOn ? 'on' : 'off',
        'switch_2': 'off',
        'power_w': 125.4,
        'voltage_v': 220.8,
        'current_a': 0.57,
      },
    },
    <String, dynamic>{
      'id': _trackerId,
      'tenantId': _tenantId,
      'name': 'Camión Reparto 01',
      'chipId': 'GPS-TRK-01',
      'model': 'Rastreador GPS',
      'groupName': 'Flota Norte',
      'operationalStatus': 'Moving',
      'capabilities': <String>['Gps', 'Telemetry'],
      'lastCommunication': nowIso,
      'latestPosition': <String, dynamic>{
        'latitude': 18.4861,
        'longitude': -69.9312,
        'speedKph': 54.0,
        'heading': 92.0,
        'recordedAt': nowIso,
      },
    },
    if (includeGlp)
      <String, dynamic>{
        'id': _glpSensorId,
        'tenantId': _tenantId,
        'name': 'Tanque Estacionario GLP',
        'chipId': 'GLP-SNS-01',
        'model': 'Sensor GLP',
        'groupName': 'Planta',
        'operationalStatus': 'Online',
        'capabilities': <String>['Sensor', 'Telemetry', 'Location'],
        'lastCommunication': nowIso,
        'latestMetrics': <String, dynamic>{
          'tank_level_pct': 78.0,
          'pressure_bar': 8.2,
          'temperature_c': 27.4,
          'battery_pct': 93.0,
        },
        'latestPosition': <String, dynamic>{
          'latitude': 18.4864,
          'longitude': -69.9315,
          'recordedAt': nowIso,
        },
      },
  ];
  return <String, dynamic>{'items': items, 'totalCount': items.length};
}

Widget _wrapWithTheme(Widget child, [UiPreferencesController? prefs]) {
  final controller =
      prefs ?? UiPreferencesController(initialLanguage: AppLanguage.es);
  return UiPreferencesScope(
    controller: controller,
    child: MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: child,
    ),
  );
}

void main() {
  group('Unified Mobile + IoT.Api + SignalR + Map + 11-State Provisioning', () {
    test(
      'PresentationLabels & error sanitizer expose zero forbidden protocol/vendor terms',
      () {
        final forbidden = RegExp(
          r'psc-b67|gatt|uuid|0xbbb0|0xfff6|zeroconf|10\.10\.7\.1|192\.168\.4\.1|8081|mqtt|aes-128|sha-256|gpio13|cse7766|chipid|mapbox',
          caseSensitive: false,
        );

        for (final stage in OnboardingVisualStage.values) {
          expect(
            forbidden.hasMatch(
              PresentationLabels.onboardingStageTitle(
                stage,
                language: AppLanguage.es,
              ),
            ),
            isFalse,
          );
          expect(
            forbidden.hasMatch(
              PresentationLabels.onboardingStageSubtitle(
                stage,
                language: AppLanguage.es,
              ),
            ),
            isFalse,
          );
          expect(
            forbidden.hasMatch(
              PresentationLabels.onboardingStageTitle(
                stage,
                language: AppLanguage.en,
              ),
            ),
            isFalse,
          );
        }

        for (final method in ProvisioningMethodId.values) {
          expect(
            forbidden.hasMatch(
              PresentationLabels.provisioningMethodTitle(
                method,
                language: AppLanguage.es,
              ),
            ),
            isFalse,
          );
          expect(
            forbidden.hasMatch(
              PresentationLabels.provisioningMethodSubtitle(
                method,
                language: AppLanguage.es,
              ),
            ),
            isFalse,
          );
        }

        final sanitized = PresentationLabels.sanitizeUserFacingError(
          'SocketException on http://10.10.7.1:8081/zeroconf/switch MQTT GATT 0xBBB0 PSC-B67-GL',
          language: AppLanguage.es,
        );
        expect(forbidden.hasMatch(sanitized), isFalse);

        expect(
          PresentationLabels.sanitizeCandidateName(
            'IOT-1000ae6123',
            '1000ae6123',
          ),
          isNot(contains('IOT-')),
        );
      },
    );

    test(
      'IotApiClient automatically rotates expired access token via POST /auth/refresh on 401',
      () async {
        var refreshCalled = 0;
        var devicesCalls = 0;

        final mockHttp = MockClient((request) async {
          if (request.url.path.endsWith('/auth/refresh')) {
            refreshCalled++;
            return http.Response(
              jsonEncode(<String, dynamic>{
                'token': 'fresh-jwt-token',
                'refreshToken': 'fresh-refresh-token',
                'username': 'operador',
                'email': 'operador@empresa.com',
                'tenantId': _tenantId,
                'role': 'Operator',
              }),
              200,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
          }

          if (request.url.path.endsWith('/devices')) {
            devicesCalls++;
            final authHeader = request.headers['authorization'] ?? '';
            if (authHeader == 'Bearer expired-jwt') {
              return http.Response('{"detail":"Token expired"}', 401);
            }
            if (authHeader == 'Bearer fresh-jwt-token') {
              return http.Response(
                jsonEncode(_buildSampleDevicesPayload()),
                200,
                headers: const <String, String>{
                  'content-type': 'application/json',
                },
              );
            }
          }

          return http.Response('Not Found', 404);
        });

        final storage = InMemorySessionStorage(
          initialSession: UserSession(
            token: 'expired-jwt',
            refreshToken: 'valid-refresh-token',
            userId: 'user-1',
            fullName: 'Operador Demo',
            username: 'operador',
            email: 'operador@empresa.com',
            tenantId: _tenantId,
            role: 'Operator',
            expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 5)),
          ),
        );

        final client = IotApiClient(
          sessionStorage: storage,
          httpClient: mockHttp,
          initialBaseUrl: 'http://localhost:5000/api/v1',
        );
        client.setSessionInMemory(await storage.readSession());

        final res = await client.getDevices();
        expect(res.isOk, isTrue);
        expect(refreshCalled, 1);
        expect(devicesCalls, 2);
        expect(res.valueOrNull!.length, 3);
        expect((await storage.readSession())?.token, 'fresh-jwt-token');
      },
    );

    testWidgets(
      'End-to-end Intro -> Login -> Unified Home -> SignalR Real-Time Map & Clustering -> Detail Rename/Unbind -> Logout',
      (tester) async {
        var switchOn = false;
        var currentSwitchName = 'Interruptor Cocina';
        var glpBound = true;
        var logoutCalled = false;
        final dispatchedCommands = <Map<String, dynamic>>[];

        final mockHttp = MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/auth/login') && request.method == 'POST') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'token': 'valid-jwt',
                'refreshToken': 'valid-refresh',
                'username': 'jorge',
                'email': 'jorge@plataforma.io',
                'fullName': 'Jorge Operador',
                'tenantId': _tenantId,
                'role': 'TenantAdmin',
              }),
              200,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
          }

          if (path.endsWith('/auth/logout') && request.method == 'POST') {
            logoutCalled = true;
            return http.Response('{}', 200);
          }

          if (path.endsWith('/devices') && request.method == 'GET') {
            return http.Response(
              jsonEncode(
                _buildSampleDevicesPayload(
                  switchName: currentSwitchName,
                  switchOn: switchOn,
                  includeGlp: glpBound,
                ),
              ),
              200,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
          }

          if (path.endsWith('/devices/$_switchId/commands') &&
              request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            dispatchedCommands.add(body);
            switchOn = !switchOn;
            return http.Response(
              jsonEncode(<String, dynamic>{
                'commandId': 'cmd-1',
                'status': 'Sent',
              }),
              202,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
          }

          if (path.endsWith('/devices/$_switchId') &&
              request.method == 'PATCH') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            currentSwitchName = (body['name'] ?? currentSwitchName).toString();
            final updated = (_buildSampleDevicesPayload(
              switchName: currentSwitchName,
              switchOn: switchOn,
              includeGlp: glpBound,
            )['items'] as List<dynamic>)
                .first;
            return http.Response(
              jsonEncode(updated),
              200,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
          }

          if (path.endsWith('/devices/$_glpSensorId') &&
              request.method == 'DELETE') {
            glpBound = false;
            return http.Response('', 204);
          }

          return http.Response('{}', 200);
        });

        final storage = InMemorySessionStorage(initialIntroSeen: false);
        late final AuthController authController;
        final apiClient = IotApiClient(
          sessionStorage: storage,
          httpClient: mockHttp,
          initialBaseUrl: 'http://localhost:5000/api/v1',
          onUnauthorizedLogout: () => authController.handleForcedUnauthorized(),
        );
        authController = AuthController(
          apiClient: apiClient,
          sessionStorage: storage,
        );

        final signalR = FleetSignalRService();
        final ble = _FakeBleRepo();
        final sc = _FakeSmartConfigRepo();
        final ap = _FakeSoftApRepo();
        final ac = _FakeAcousticRepo();
        final lan = _EmptyLanRepo();
        final vault = _EmptyVaultRepo();

        final localFleet = SwitchFleetController(
          discoverUseCase: DiscoverLanSwitchesUseCase(
            lanRepository: lan,
            vaultRepository: vault,
          ),
          controlUseCase: ControlLanSwitchUseCase(
            lanRepository: lan,
            vaultRepository: vault,
          ),
        );
        final sessionCtrl = ProvisioningSessionController(
          quickPairingUseCase: ProvisionQuickPairingUseCase(
            bleRepository: ble,
            smartConfigRepository: sc,
            lanRepository: lan,
            vaultRepository: vault,
          ),
          softApUseCase: ProvisionCompatibleSoftApUseCase(
            softApRepository: ap,
            lanRepository: lan,
            vaultRepository: vault,
          ),
          soundWaveUseCase: ProvisionSoundWaveUseCase(
            acousticRepository: ac,
            lanRepository: lan,
            vaultRepository: vault,
          ),
          onboardingUseCase: ParseOnboardingPayloadUseCase(
            QrNfcMatterParserAdapter(),
          ),
          smartConfigRepository: sc,
        );
        final platformFleet = PlatformFleetController(
          apiClient: apiClient,
          realtimeService: signalR,
          localSwitchController: localFleet,
        );
        final provisioningManager = ProvisioningManager(
          apiClient: apiClient,
          strategies: <IProvisioningStrategy>[
            BleProvisioningStrategy(ble),
            SoftApProvisioningStrategy(ap),
            SmartConfigProvisioningStrategy(sc),
            LocalNetworkProvisioningStrategy(lan),
            const ManualClaimProvisioningStrategy(),
          ],
          onlinePollAttempts: 1,
          onlinePollInterval: const Duration(milliseconds: 10),
        );

        await tester.pumpWidget(
          IotApp(
            fleetController: localFleet,
            sessionController: sessionCtrl,
            uiPreferencesController: UiPreferencesController(
              initialLanguage: AppLanguage.es,
            ),
            authController: authController,
            platformFleetController: platformFleet,
            provisioningManager: provisioningManager,
            skipSignalRNegotiation: true,
            offlineMapTiles: true,
          ),
        );
        await tester.pumpAndSettle();

        // 1. Intro walkthrough -> Skip to Login
        expect(find.text('Omitir'), findsOneWidget);
        await tester.tap(find.text('Omitir'));
        await tester.pumpAndSettle();

        // 2. Login screen -> Authenticate against IoT.Api
        await tester.enterText(
          find.byKey(const Key('auth_login_username_field')),
          'jorge@plataforma.io',
        );
        await tester.enterText(
          find.byKey(const Key('auth_login_password_field')),
          'ClaveSegura123!',
        );
        await tester.tap(find.byKey(const Key('auth_login_submit_btn')));
        await tester.pumpAndSettle();

        // 3. Unified Home displays all 3 devices (Switch, Vehicle Tracker, GLP Sensor)
        expect(find.text('Interruptor Cocina'), findsOneWidget);
        expect(find.text('Camión Reparto 01'), findsOneWidget);
        expect(find.text('Tanque Estacionario GLP'), findsOneWidget);

        // Toggle switch channel 1 directly from Home
        await tester.tap(find.byKey(const Key('home_toggle_$_switchId')));
        await tester.pumpAndSettle();
        expect(dispatchedCommands, isNotEmpty);

        // 4. Open Switch Detail -> Directly renders focused SwitchDetailScreen
        //    (clean control panel + timer dock; settings live inside '...' Ajustes del dispositivo)
        await tester.tap(find.text('Interruptor Cocina'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('switch_detail_channel_1_btn')),
            findsOneWidget);
        expect(find.byKey(const Key('switch_detail_channel_2_btn')),
            findsOneWidget);
        expect(find.text('Programación'), findsOneWidget);
        expect(find.text('Temporizador'), findsOneWidget);
        expect(find.text('Ciclo'), findsOneWidget);
        expect(
            find.textContaining('Horarios, temporizadores y ajustes avanzados'),
            findsNothing);
        expect(find.text('FUNCIONES Y AJUSTES'), findsNothing);
        expect(find.text('Estado de encendido'), findsNothing);

        // Open Ajustes del dispositivo ('...') and verify behavior settings & rename
        await tester.tap(find.byKey(const Key('switch_detail_settings_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Ajustes del dispositivo'), findsOneWidget);
        expect(find.text('Estado de encendido'), findsOneWidget);
        expect(find.text('Auto-apagado'), findsOneWidget);
        expect(find.text('Indicador de red'), findsOneWidget);

        await tester.tap(find.byKey(const Key('device_detail_edit_btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('device_detail_rename_input')),
          'Interruptor Principal',
        );
        await tester.tap(
          find.byKey(const Key('device_detail_save_rename_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Interruptor Principal'), findsWidgets);

        // Pop DeviceSettingsScreen and SwitchDetailScreen back to Home
        Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.byType(PlatformDeviceDetailScreen)))
            .pop();
        await tester.pumpAndSettle();

        // 5. Navigate to Mapa tab -> Verify clustering at default zoom (12.5 < 14) & zero "Mapbox" text
        await tester.tap(find.text('Mapa').last);
        await tester.pumpAndSettle();
        expect(find.textContaining('Mapbox'), findsNothing);
        expect(
          find.byKey(const Key('map_cluster_marker_2')),
          findsOneWidget,
        );

        // Tap cluster to zoom in and reveal individual markers
        await tester.tap(find.byKey(const Key('map_cluster_marker_2')));
        await tester.pumpAndSettle();

        // Push live SignalR position update via `\x1e`-framed JSON Hub Protocol
        signalR.handleRawFrameForTesting(
          '${jsonEncode(<String, dynamic>{
                "type": 1,
                "target": "DevicePositionUpdated",
                "arguments": <dynamic>[
                  <String, dynamic>{
                    "deviceId": _trackerId,
                    "latitude": 18.4910,
                    "longitude": -69.9250,
                    "speed": 72.5,
                    "course": 180.0,
                    "timestamp": DateTime.now().toUtc().toIso8601String(),
                  },
                ],
              })}\x1e',
        );
        await tester.pumpAndSettle();

        // Tap tracker marker to inspect live position card
        await tester.tap(
          find.byKey(const Key('map_device_marker_$_trackerId')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Posición en tiempo real'), findsOneWidget);

        // 6. Return to Inicio -> Open GLP Sensor Detail -> Unbind via DELETE /api/v1/devices/{id}
        await tester.tap(find.text('Inicio'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tanque Estacionario GLP'));
        await tester.pumpAndSettle();
        expect(find.textContaining('78.0 %'), findsWidgets);

        await tester.tap(find.byKey(const Key('device_detail_unbind_btn')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('device_detail_confirm_unbind_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Tanque Estacionario GLP'), findsNothing);

        // 7. Navigate to Perfil -> Logout cleanly back to AuthLoginScreen
        await tester.tap(find.text('Perfil'));
        await tester.pumpAndSettle();
        expect(find.text('Jorge Operador'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const Key('profile_logout_button')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const Key('profile_logout_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('profile_confirm_logout_button')),
        );
        await tester.pumpAndSettle();

        expect(logoutCalled, isTrue);
        expect(
          find.byKey(const Key('auth_login_username_field')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'ProvisioningManager & UnifiedOnboardingScreen drive standardized 11 states including Dispositivo agregado & Dispositivo ya vinculado',
      (tester) async {
        var simulateAlreadyBound = false;
        final recordedStages = <OnboardingVisualStage>[];

        final mockHttp = MockClient((request) async {
          if (request.url.path.endsWith('/devices/provision')) {
            if (simulateAlreadyBound) {
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'detail':
                      "ChipId 'ESP32A1B2C3' ya está registrado en la plataforma.",
                }),
                409,
                headers: const <String, String>{
                  'content-type': 'application/json',
                },
              );
            }
            return http.Response(
              jsonEncode(<String, dynamic>{
                'created': true,
                'deviceKey': '9a8b7c6d-1111-4222-8333-444455556666',
                'bindToken': 'bind-tok-1',
                'credentials': <String, dynamic>{
                  'deviceId': _switchId,
                  'chipId': 'ESP32A1B2C3',
                  'brokerHost': 'iot.empresa.com',
                  'brokerPort': 8883,
                  'mqttUsername': 'dev_user',
                  'mqttPasswordPlaintext': 'dev_secret',
                },
                'bundles': <String, dynamic>{
                  'bleSchemaAJson': '{"ssid":"Hogar_2.4G"}',
                },
              }),
              200,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
          }

          if (request.url.path.endsWith('/devices/$_switchId')) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'id': _switchId,
                'tenantId': _tenantId,
                'name': 'Luz Entrada',
                'chipId': 'ESP32A1B2C3',
                'deviceType': 'SmartSwitch',
                'status': 'Online',
                'isOnline': true,
                'attributes': <String, dynamic>{'room': 'Sala'},
              }),
              200,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
          }

          return http.Response('{"items":[]}', 200);
        });

        final storage = InMemorySessionStorage(
          initialSession: const UserSession(
            token: 'jwt-ok',
            userId: 'user-1',
            fullName: 'Jorge Operador',
            username: 'jorge',
            email: 'jorge@plataforma.io',
            tenantId: _tenantId,
            role: 'TenantAdmin',
          ),
        );
        final apiClient = IotApiClient(
          sessionStorage: storage,
          httpClient: mockHttp,
          initialBaseUrl: 'http://localhost:5000/api/v1',
        );
        apiClient.setSessionInMemory(await storage.readSession());

        final ble = _FakeBleRepo();
        final manager = ProvisioningManager(
          apiClient: apiClient,
          strategies: <IProvisioningStrategy>[
            BleProvisioningStrategy(ble),
            const ManualClaimProvisioningStrategy(),
          ],
          onlinePollAttempts: 1,
          onlinePollInterval: const Duration(milliseconds: 10),
        );
        manager.addListener(() {
          if (recordedStages.isEmpty || recordedStages.last != manager.stage) {
            recordedStages.add(manager.stage);
          }
        });

        final fleet = PlatformFleetController(
          apiClient: apiClient,
          realtimeService: FleetSignalRService(),
        );

        await tester.pumpWidget(
          _wrapWithTheme(
            UnifiedOnboardingScreen(
              provisioningManager: manager,
              platformFleetController: fleet,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter 2.4 GHz Wi-Fi credentials & start BLE Quick Pairing
        await tester.enterText(
          find.byKey(const Key('onboarding_wifi_ssid_field')),
          'Hogar_2.4G',
        );
        await tester.enterText(
          find.byKey(const Key('onboarding_wifi_pass_field')),
          'MiWifi24Ghz',
        );
        await tester.enterText(
          find.byKey(const Key('onboarding_device_name_field')),
          'Luz Entrada',
        );
        await tester.ensureVisible(
          find.byKey(const Key('onboarding_start_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('onboarding_start_btn')));
        await tester.pumpAndSettle();

        expect(manager.stage, OnboardingVisualStage.deviceAdded);
        expect(find.text('Dispositivo agregado'), findsOneWidget);
        expect(
          recordedStages,
          containsAllInOrder(<OnboardingVisualStage>[
            OnboardingVisualStage.searching,
            OnboardingVisualStage.deviceFound,
            OnboardingVisualStage.connecting,
            OnboardingVisualStage.configuringWifi,
            OnboardingVisualStage.sendingCredentials,
            OnboardingVisualStage.awaitingConnection,
            OnboardingVisualStage.registeringDevice,
            OnboardingVisualStage.deviceAdded,
          ]),
        );

        // Verify already-bound conflict maps cleanly to `Dispositivo ya vinculado`
        simulateAlreadyBound = true;
        final conflictOutcome = await manager.executeProvisioning(
          const ProvisioningRequestContext(
            method: ProvisioningMethodId.bleQuickPair,
            wifiSsid: 'Hogar_2.4G',
            wifiPassword: 'MiWifi24Ghz',
          ),
        );
        expect(conflictOutcome.isErr, isTrue);
        expect(manager.stage, OnboardingVisualStage.alreadyBound);
        expect(
          PresentationLabels.onboardingStageTitle(
            manager.stage,
            language: AppLanguage.es,
          ),
          'Dispositivo ya vinculado',
        );
      },
    );

    testWidgets(
      'FleetMapScreen renders empty-state & filter pills without exposing Mapbox branding',
      (tester) async {
        final storage = InMemorySessionStorage();
        final apiClient = IotApiClient(
          sessionStorage: storage,
          httpClient:
              MockClient((_) async => http.Response('{"items":[]}', 200)),
        );
        final fleet = PlatformFleetController(
          apiClient: apiClient,
          realtimeService: FleetSignalRService(),
        );

        await tester.pumpWidget(
          _wrapWithTheme(
            Scaffold(
              body: FleetMapScreen(
                platformFleetController: fleet,
                offlineTiles: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Mapbox'), findsNothing);
        expect(
          find.textContaining(
            'Aún no hay dispositivos con ubicación reportada',
          ),
          findsOneWidget,
        );
      },
    );

    test(
      'BLE Schema A Relay advertisement & PlatformDevice classify as Smart Switch instead of GPS Tracker',
      () {
        final inferred = BleGattProvisioningAdapter.inferModelFromAdvertisement(
          'RELAY-B81B05BBBC2C',
          const <String>{BleGattProvisioningAdapter.schemaAServiceUuid},
        );
        expect(inferred, 'Relay-Wifi');

        const relayDevice = PlatformDevice(
          id: 'dev-relay-1',
          chipId: 'B81B05BBBC2C',
          name: 'sala1',
          model: 'Relay-Wifi',
          capabilities: <String>['Switch'],
        );
        expect(relayDevice.isSwitch, isTrue);
        expect(relayDevice.isGps, isFalse);
        expect(relayDevice.primaryCategory, PlatformDeviceCategory.smartSwitch);

        expect(
          ProvisionedDeviceBundle.resolveEffectiveBrokerHost(
            'localhost',
            '192.168.100.149',
          ),
          '192.168.100.149',
        );
        expect(
          ProvisionedDeviceBundle.resolveEffectiveBrokerHost(
            '192.168.2.178',
            '192.168.100.149',
          ),
          '192.168.100.149',
        );
        expect(
          ProvisionedDeviceBundle.resolveEffectiveBrokerHost(
            'broker.example.com',
            '192.168.100.149',
          ),
          'broker.example.com',
        );
      },
    );

    testWidgets(
      'SwitchDetailScreen transitions between #1A1A1A OFF stage and #FFFFFF ON stage and controls multi-actuator switches',
      (tester) async {
        final sentCommands = <Map<String, dynamic>>[];
        final storage = InMemorySessionStorage(
          initialSession: UserSession(
            token: 'jwt-test',
            refreshToken: 'refresh-test',
            expiresAt: DateTime.now().toUtc().add(const Duration(hours: 2)),
            userId: 'u-1',
            username: 'admin',
            email: 'admin@iot.local',
            fullName: 'Admin',
            tenantId: 't-1',
            role: 'Admin',
          ),
        );

        final apiClient = IotApiClient(
          sessionStorage: storage,
          httpClient: MockClient((req) async {
            if (req.url.path.endsWith('/api/v1/devices') &&
                req.method == 'GET') {
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'items': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'id': 'sw-1ch',
                      'serialNumber': 'CHIP1CH',
                      'name': 'led1',
                      'model': 'Relay-Wifi',
                      'operationalStatus': 'Online',
                      'capabilities': <String>['Switch'],
                      'latestMetrics': <String, dynamic>{
                        'switch_1': 0.0,
                        'channel_count': 1.0,
                      },
                    },
                    <String, dynamic>{
                      'id': 'sw-3ch',
                      'serialNumber': 'CHIP3CH',
                      'name': 'Panel Triple',
                      'model': 'Relay-Wifi',
                      'operationalStatus': 'Online',
                      'capabilities': <String>['Switch'],
                      'channelCount': 3,
                      'latestMetrics': <String, dynamic>{
                        'CHIP3CH-01_state_binary': 0.0,
                        'CHIP3CH-02_state_binary': 0.0,
                        'CHIP3CH-03_state_binary': 0.0,
                        'devices_count': 3.0,
                      },
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path.contains('/commands') && req.method == 'POST') {
              sentCommands.add(jsonDecode(req.body) as Map<String, dynamic>);
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'id': 'cmd-${sentCommands.length}',
                  'status': 'Dispatched',
                }),
                202,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        final fleet = PlatformFleetController(
          apiClient: apiClient,
          realtimeService: FleetSignalRService(),
        );
        await fleet.refreshDevices();

        // 1. Single-channel switch starts OFF -> dark #363636 stage + "Apagado"
        await tester.pumpWidget(
          _wrapWithTheme(
            SwitchDetailScreen(
              deviceId: 'sw-1ch',
              platformDeviceId: 'sw-1ch',
              platformFleetController: fleet,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Apagado'), findsOneWidget);
        expect(find.byKey(const Key('switch_detail_auto_btn')), findsOneWidget);
        expect(find.byKey(const Key('switch_detail_info_btn')), findsOneWidget);
        expect(find.byKey(const Key('switch_detail_all_on_btn')), findsNothing);
        final offContainers = tester
            .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
            .toList();
        expect(
          offContainers.any(
            (c) =>
                (c.decoration as BoxDecoration?)?.color ==
                const Color(0xFF363636),
          ),
          isTrue,
        );

        // Tap channel 1 -> turns ON -> illuminated #FFFFFF stage + "Encendido"
        await tester.tap(find.byKey(const Key('switch_detail_channel_1_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Encendido'), findsOneWidget);
        final onContainers = tester
            .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
            .toList();
        expect(
          onContainers.any(
            (c) =>
                (c.decoration as BoxDecoration?)?.color ==
                const Color(0xFFFFFFFF),
          ),
          isTrue,
        );

        // 2. Multi-actuator 3-channel switch auto-detects 3 channels + All ON / All OFF
        await tester.pumpWidget(
          _wrapWithTheme(
            SwitchDetailScreen(
              deviceId: 'sw-3ch',
              platformDeviceId: 'sw-3ch',
              platformFleetController: fleet,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('switch_detail_channel_1_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('switch_detail_channel_2_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('switch_detail_channel_3_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('switch_detail_all_on_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('switch_detail_all_off_btn')),
          findsOneWidget,
        );

        // Tap channel 3 individually -> sends channel 3 command
        await tester.tap(find.byKey(const Key('switch_detail_channel_3_btn')));
        await tester.pumpAndSettle();
        expect(sentCommands.last['commandName'], 'set_channel');
        final decodedCh3Payload = jsonDecode(
          sentCommands.last['payloadJson'] as String,
        ) as Map<String, dynamic>;
        expect(decodedCh3Payload['channel'], 3);

        // Tap All ON -> sends SET_POWER_ALL (on) and marks all 3 channels Encendido
        await tester.tap(find.byKey(const Key('switch_detail_all_on_btn')));
        await tester.pumpAndSettle();
        expect(sentCommands.last['commandName'], 'SET_POWER_ALL');
        expect(find.text('Encendido'), findsNWidgets(3));

        // Tap All OFF -> sends SET_POWER_ALL (off) and marks all 3 channels Apagado
        await tester.tap(find.byKey(const Key('switch_detail_all_off_btn')));
        await tester.pumpAndSettle();
        expect(sentCommands.last['commandName'], 'SET_POWER_ALL');
        expect(find.text('Apagado'), findsNWidgets(3));
      },
    );

    testWidgets(
      'Programación, Temporizador y Ciclo open isolated dedicated screens (no mixed tabs) and persist via PUT /devices/{id}/timers',
      (tester) async {
        var persistedTimers = <Map<String, dynamic>>[];

        final storage = InMemorySessionStorage(
          initialSession: const UserSession(
            token: 'jwt-timers',
            userId: 'u-1',
            fullName: 'Jorge',
            username: 'jorge',
            email: 'jorge@iot.local',
            tenantId: _tenantId,
            role: 'Admin',
          ),
        );
        final apiClient = IotApiClient(
          sessionStorage: storage,
          initialBaseUrl: 'http://localhost:5000/api/v1',
          httpClient: MockClient((req) async {
            if (req.url.path.endsWith('/devices') && req.method == 'GET') {
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'items': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'id': _switchId,
                      'serialNumber': 'B81B05BBBC2C',
                      'name': 'Luz Sala',
                      'model': 'Relay-Wifi',
                      'operationalStatus': 'Online',
                      'capabilities': <String>['Switch'],
                      'channelCount': 2,
                      'wifiSsid': 'Casa_24G',
                      'localIp': '192.168.2.50',
                      'latestMetrics': <String, dynamic>{
                        'B81B05BBBC2C-01_state_binary': 0.0,
                        'B81B05BBBC2C-02_state_binary': 0.0,
                        'devices_count': 2.0,
                      },
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path.endsWith('/devices/$_switchId/timers')) {
              if (req.method == 'GET') {
                return http.Response(
                  jsonEncode(<String, dynamic>{'timers': persistedTimers}),
                  200,
                );
              }
              if (req.method == 'PUT') {
                final body = jsonDecode(req.body) as Map<String, dynamic>;
                persistedTimers = (body['timers'] as List<dynamic>)
                    .cast<Map<String, dynamic>>();
                return http.Response(
                  jsonEncode(<String, dynamic>{
                    'timers': persistedTimers,
                    'deliveredViaMqtt': true,
                  }),
                  200,
                );
              }
            }
            return http.Response('{}', 200);
          }),
        );

        final fleet = PlatformFleetController(
          apiClient: apiClient,
          realtimeService: FleetSignalRService(),
        );
        await fleet.refreshDevices();

        // 1. Open SwitchDetailScreen -> tap Programación
        await tester.pumpWidget(
          _wrapWithTheme(
            SwitchDetailScreen(
              deviceId: _switchId,
              platformDeviceId: _switchId,
              platformFleetController: fleet,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('switch_detail_schedule_btn')));
        await tester.pumpAndSettle();

        // Must be inside SwitchScheduleScreen ONLY — never rendering Temporizador or Ciclo tabs
        expect(find.byType(SwitchScheduleScreen), findsOneWidget);
        expect(find.byType(SwitchCountdownScreen), findsNothing);
        expect(find.byType(SwitchLoopTimerScreen), findsNothing);
        expect(find.text('Temporizador'), findsNothing);
        expect(find.text('Ciclo'), findsNothing);

        // Add a recurring schedule via the wheel editor, which transitions to the configured Schedule list view
        await tester.ensureVisible(find.byKey(const Key('schedule_save_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('schedule_save_btn')));
        await tester.pumpAndSettle();

        expect(persistedTimers, hasLength(1));
        expect(persistedTimers.first['type'], 'repeat');
        expect(find.byKey(const Key('schedule_add_btn')), findsOneWidget);
        expect(find.text('06:00'), findsOneWidget);

        // Pop back to SwitchDetailScreen
        Navigator.of(tester.element(find.byType(SwitchScheduleScreen))).pop();
        await tester.pumpAndSettle();

        // 2. Tap Temporizador -> isolated SwitchCountdownScreen
        await tester.tap(find.byKey(const Key('switch_detail_timer_btn')));
        await tester.pumpAndSettle();

        expect(find.byType(SwitchCountdownScreen), findsOneWidget);
        expect(find.byType(SwitchScheduleScreen), findsNothing);
        expect(find.text('Ciclo'), findsNothing);

        await tester.ensureVisible(find.byKey(const Key('countdown_save_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('countdown_save_btn')));
        await tester.pumpAndSettle();

        expect(persistedTimers, hasLength(2));
        expect(persistedTimers.any((t) => t['type'] == 'once'), isTrue);

        Navigator.of(tester.element(find.byType(SwitchCountdownScreen))).pop();
        await tester.pumpAndSettle();

        // 3. Tap Ciclo -> isolated SwitchLoopTimerScreen
        await tester.tap(find.byKey(const Key('switch_detail_loop_btn')));
        await tester.pumpAndSettle();

        expect(find.byType(SwitchLoopTimerScreen), findsOneWidget);
        expect(find.byType(SwitchScheduleScreen), findsNothing);
        expect(find.text('Temporizador'), findsNothing);

        await tester.ensureVisible(find.byKey(const Key('loop_save_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('loop_save_btn')));
        await tester.pumpAndSettle();

        expect(persistedTimers, hasLength(3));
        expect(persistedTimers.any((t) => t['type'] == 'duration'), isTrue);
      },
    );

    testWidgets(
      'DeviceWifiUpdateScreen blocks Wi-Fi changes when phone is on another Wi-Fi and dispatches POST /devices/{id}/wifi on same Wi-Fi',
      (tester) async {
        Map<String, dynamic>? postedWifiPayload;

        final storage = InMemorySessionStorage(
          initialSession: const UserSession(
            token: 'jwt-wifi',
            userId: 'u-1',
            fullName: 'Jorge',
            username: 'jorge',
            email: 'jorge@iot.local',
            tenantId: _tenantId,
            role: 'Admin',
          ),
        );
        final apiClient = IotApiClient(
          sessionStorage: storage,
          initialBaseUrl: 'http://localhost:5000/api/v1',
          httpClient: MockClient((req) async {
            if (req.url.path.endsWith('/devices') && req.method == 'GET') {
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'items': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'id': _switchId,
                      'serialNumber': 'B81B05BBBC2C',
                      'name': 'Luz Sala',
                      'model': 'Relay-Wifi',
                      'operationalStatus': 'Online',
                      'capabilities': <String>['Switch'],
                      'wifiSsid': 'Casa_24G',
                      'localIp': '192.168.2.50',
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path.endsWith('/devices/$_switchId/wifi') &&
                req.method == 'POST') {
              postedWifiPayload = jsonDecode(req.body) as Map<String, dynamic>;
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'status': 'Dispatched',
                  'targetSsid': postedWifiPayload!['ssid'],
                }),
                202,
              );
            }
            return http.Response('{}', 200);
          }),
        );
        apiClient.setSessionInMemory(await storage.readSession());

        final fleet = PlatformFleetController(
          apiClient: apiClient,
          realtimeService: FleetSignalRService(),
        );
        await fleet.refreshDevices();

        final fakeWifiScanner = _ControllableWifiScanner(
          currentSsid: 'RedVecino',
          currentIpv4: '10.0.0.25',
        );
        final credStore = SavedWifiCredentialStore();
        credStore.bindAccountSession(tenantId: _tenantId, userId: 'u-1');

        final manager = ProvisioningManager(
          apiClient: apiClient,
          strategies: const <IProvisioningStrategy>[
            ManualClaimProvisioningStrategy(),
          ],
          wifiScanner: fakeWifiScanner,
          credentialStore: credStore,
        );

        // 1. Phone is on "RedVecino" while device is on "Casa_24G" -> MUST block
        await tester.pumpWidget(
          _wrapWithTheme(
            DeviceWifiUpdateScreen(
              deviceId: _switchId,
              platformDeviceId: _switchId,
              platformFleetController: fleet,
              provisioningManager: manager,
              lanProbeOverride: (_) async => (
                reachable: false,
                ssid: null,
                localIp: null,
                lanProof: null,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('wifi_update_submit_btn')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        final blockedBtn = tester.widget<ButtonStyleButton>(
          find.byKey(const Key('wifi_update_submit_btn')),
        );
        expect(blockedBtn.onPressed, isNull);
        expect(postedWifiPayload, isNull);

        // 2. Connect phone to same "Casa_24G" network & tap verify -> unlocks MQTT 5 update
        fakeWifiScanner
          ..currentSsid = 'Casa_24G'
          ..currentIpv4 = '192.168.2.160';

        await tester.pumpWidget(
          _wrapWithTheme(
            DeviceWifiUpdateScreen(
              deviceId: _switchId,
              platformDeviceId: _switchId,
              platformFleetController: fleet,
              provisioningManager: manager,
              lanProbeOverride: (_) async => (
                reachable: true,
                ssid: 'Casa_24G',
                localIp: '192.168.2.50',
                lanProof: '0123456789abcdef0123456789abcdef',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('wifi_update_verify_btn')));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('wifi_update_ssid_input')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(
          find.byKey(const Key('wifi_update_ssid_input')),
          'Casa_Nueva_24G',
        );
        await tester.enterText(
          find.byKey(const Key('wifi_update_password_input')),
          'ClaveSegura2026',
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('wifi_update_submit_btn')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        final unlockedBtn = tester.widget<ButtonStyleButton>(
          find.byKey(const Key('wifi_update_submit_btn')),
        );
        expect(unlockedBtn.onPressed, isNotNull);
        await tester.tap(find.byKey(const Key('wifi_update_submit_btn')));
        await tester.pumpAndSettle();

        expect(postedWifiPayload, isNotNull);
        expect(postedWifiPayload!['ssid'], 'Casa_Nueva_24G');
        expect(postedWifiPayload!['password'], 'ClaveSegura2026');
        expect(postedWifiPayload!['clientWifiSsid'], 'Casa_24G');
        expect(
          postedWifiPayload!['lanProof'],
          '0123456789abcdef0123456789abcdef',
        );
      },
    );

    testWidgets(
      'Desired vs Reported state correlates commandId, blocks stale ON bounce, syncs PHYSICAL_BUTTON, and deletes timers without actuating relay',
      (tester) async {
        final sentCommands = <Map<String, dynamic>>[];
        var putTimersCalls = 0;
        final storage = InMemorySessionStorage(
          initialSession: UserSession(
            token: 'jwt-test',
            refreshToken: 'refresh-test',
            expiresAt: DateTime.now().toUtc().add(const Duration(hours: 2)),
            userId: 'u-1',
            username: 'admin',
            email: 'admin@iot.local',
            fullName: 'Admin',
            tenantId: 't-1',
            role: 'Admin',
          ),
        );

        final apiClient = IotApiClient(
          sessionStorage: storage,
          httpClient: MockClient((req) async {
            if (req.url.path.endsWith('/api/v1/devices') &&
                req.method == 'GET') {
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'items': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'id': _switchId,
                      'chipId': 'B81B05BBBC2C',
                      'name': 'led1',
                      'model': 'Relay-Wifi',
                      'operationalStatus': 'Online',
                      'capabilities': <String>['Switch'],
                      'latestMetrics': <String, dynamic>{
                        'switch': true,
                        'switch_1': true,
                        'channel_count': 1,
                        'state_version': 3,
                      },
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path.endsWith('/timers') && req.method == 'GET') {
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'timers': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'id': 'tmr-1',
                      'enabled': true,
                      'type': 'once',
                      'at': '2026-11-04T20:00:00Z',
                      'action': <String, dynamic>{'switch': 'on', 'outlet': 0},
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path.endsWith('/timers') && req.method == 'PUT') {
              putTimersCalls += 1;
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              return http.Response(
                jsonEncode(<String, dynamic>{'timers': body['timers']}),
                200,
              );
            }
            if (req.url.path.contains('/commands') && req.method == 'POST') {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              sentCommands.add(body);
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'commandId': 'cmd-corr-1',
                  'status': 'Sent',
                }),
                202,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        final signalR = FleetSignalRService(enableAutoReconnect: false);
        final fleet = PlatformFleetController(
          apiClient: apiClient,
          realtimeService: signalR,
        );
        await fleet.refreshDevices();

        await tester.pumpWidget(
          _wrapWithTheme(
            SwitchDetailScreen(
              deviceId: _switchId,
              platformDeviceId: _switchId,
              platformFleetController: fleet,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Screen entry must NOT send any power command
        expect(sentCommands, isEmpty);
        expect(find.text('Encendido'), findsOneWidget);

        // 1. User requests OFF -> HTTP 202 transitions phase to Ejecutando (not Confirmed yet)
        await tester.tap(find.byKey(const Key('switch_detail_channel_1_btn')));
        await tester.pumpAndSettle();

        expect(sentCommands.length, 1);
        expect(sentCommands.first['allowOfflineQueueing'], isFalse);
        expect(sentCommands.first['clientRequestId'], isNotEmpty);
        expect(
          fleet.commandStateFor(_switchId)?.phase,
          CommandExecutionPhase.executing,
        );
        expect(find.text('Enviando comando'), findsNothing);
        expect(find.text('Ejecutando'), findsNothing);

        // 2. Device confirms OFF via SignalR CommandStatusUpdated (stateVersion: 4)
        signalR.handleRawFrameForTesting(
          '${jsonEncode(<String, dynamic>{
                "type": 1,
                "target": "CommandStatusUpdated",
                "arguments": <dynamic>[
                  <String, dynamic>{
                    "commandId": "cmd-corr-1",
                    "deviceId": _switchId,
                    "status": "Confirmed",
                    "resultJson": jsonEncode(<String, dynamic>{
                      "reportedState": false,
                      "stateVersion": 4,
                      "switches": <Map<String, dynamic>>[
                        <String, dynamic>{"outlet": 0, "switch": "off"},
                      ],
                    }),
                    "timestamp": "2026-11-04T18:00:01Z",
                  },
                ],
              })}\x1e',
        );
        await tester.pumpAndSettle();
        expect(
          fleet.commandStateFor(_switchId)?.phase,
          CommandExecutionPhase.confirmed,
        );
        expect(find.text('Confirmado'), findsNothing);
        expect(find.text('Apagado'), findsOneWidget);

        // 3. Stale out-of-order ON frame with older state_version=3 MUST be discarded
        signalR.handleRawFrameForTesting(
          '${jsonEncode(<String, dynamic>{
                "type": 1,
                "target": "TelemetryReceived",
                "arguments": <dynamic>[
                  <String, dynamic>{
                    "deviceId": _switchId,
                    "chipId": "B81B05BBBC2C",
                    "metrics": <String, dynamic>{
                      "switch": true,
                      "switch_1": true,
                      "state_version": 3,
                    },
                    "recordedAt": "2026-11-04T18:00:02Z",
                  },
                ],
              })}\x1e',
        );
        await tester.pumpAndSettle();
        expect(find.text('Apagado'), findsOneWidget);

        // 4. Deleting the timer must NOT send any power command or turn relay ON
        final devOff = fleet.findById(_switchId)!;
        final delRes = await fleet.saveDeviceTimers(devOff, const <ScheduledTimer>[]);
        expect(delRes.isOk, isTrue);
        expect(putTimersCalls, 1);
        expect(sentCommands.length, 1);
        expect(fleet.findById(_switchId)!.isChannelOn(1), isFalse);
        expect(fleet.findById(_switchId)!.timers, isEmpty);

        // 5. Physical wall button press (state_version=5, source=PHYSICAL_BUTTON) updates UI immediately
        signalR.handleRawFrameForTesting(
          '${jsonEncode(<String, dynamic>{
                "type": 1,
                "target": "TelemetryReceived",
                "arguments": <dynamic>[
                  <String, dynamic>{
                    "deviceId": _switchId,
                    "chipId": "B81B05BBBC2C",
                    "metrics": <String, dynamic>{
                      "switch": true,
                      "switch_1": true,
                      "source": "PHYSICAL_BUTTON",
                      "state_version": 5,
                    },
                    "recordedAt": "2026-11-04T18:00:05Z",
                  },
                ],
              })}\x1e',
        );
        await tester.pumpAndSettle();
        expect(find.text('Encendido'), findsOneWidget);

        fleet.dispose();
        await signalR.dispose();
      },
    );

    testWidgets(
      'DeviceSettingsScreen shows Software Update only when compatible update exists and FirmwareOtaScreen hides technical URLs and hashes',
      (tester) async {
        var updateAvailableOnServer = false;
        var applyAvailableCalled = false;
        final storage = InMemorySessionStorage(
          initialSession: UserSession(
            token: 'jwt-test',
            refreshToken: 'refresh-test',
            expiresAt: DateTime.now().toUtc().add(const Duration(hours: 2)),
            userId: 'u-1',
            username: 'admin',
            email: 'admin@iot.local',
            fullName: 'Admin',
            tenantId: 't-1',
            role: 'Admin',
          ),
        );

        final apiClient = IotApiClient(
          sessionStorage: storage,
          httpClient: MockClient((req) async {
            if (req.url.path.endsWith('/api/v1/devices') &&
                req.method == 'GET') {
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'items': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'id': _switchId,
                      'chipId': 'B81B05BBBC2C',
                      'name': 'led1',
                      'model': 'Relay-Wifi',
                      'operationalStatus': 'Online',
                      'capabilities': <String>['Switch'],
                      'latestMetrics': <String, dynamic>{
                        'switch': false,
                        'fw_version': '0.0.9',
                      },
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path.endsWith('/firmware/devices/$_switchId/available') &&
                req.method == 'GET') {
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'deviceId': _switchId,
                  'currentVersion': '0.0.9',
                  'updateAvailable': updateAvailableOnServer,
                  'availableVersion': updateAvailableOnServer ? '0.0.10' : null,
                  'releaseNotes': updateAvailableOnServer
                      ? 'Mejoras y correcciones disponibles.'
                      : null,
                  'channel': 'stable',
                }),
                200,
              );
            }
            if (req.url.path
                    .endsWith('/firmware/devices/$_switchId/apply-available') &&
                req.method == 'POST') {
              applyAvailableCalled = true;
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'message': 'Actualización de software iniciada.',
                }),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        final signalR = FleetSignalRService(enableAutoReconnect: false);
        final fleet = PlatformFleetController(
          apiClient: apiClient,
          realtimeService: signalR,
        );
        await fleet.refreshDevices();

        // Case A: updateAvailable == false -> Software Update option MUST NOT appear
        await tester.pumpWidget(
          _wrapWithTheme(
            DeviceSettingsScreen(
              deviceId: _switchId,
              platformDeviceId: _switchId,
              platformFleetController: fleet,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('device_settings_software_update_tile')),
          findsNothing,
        );

        // Case B: updateAvailable == true -> Software Update appears cleanly
        updateAvailableOnServer = true;
        await fleet.checkDeviceFirmwareAvailability(fleet.findById(_switchId)!);
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('device_settings_software_update_tile')),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(
          find.byKey(const Key('device_settings_software_update_tile')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('device_settings_software_update_tile')),
          findsOneWidget,
        );
        expect(find.textContaining('Nueva versión: 0.0.10'), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('device_settings_software_update_tile')),
        );
        await tester.pumpAndSettle();

        // FirmwareOtaScreen shows clean user-friendly view with ZERO URL or SHA-256 inputs
        expect(find.text('Actualización disponible'), findsOneWidget);
        expect(find.text('Nueva versión: 0.0.10'), findsOneWidget);
        expect(find.text('Mejoras y correcciones disponibles.'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(find.textContaining('paquete'), findsNothing);
        expect(find.textContaining('integridad'), findsNothing);
        expect(find.textContaining('SHA'), findsNothing);
        expect(find.textContaining('http'), findsNothing);

        await tester.tap(find.byKey(const Key('firmware_ota_apply_btn')));
        await tester.pump();
        expect(applyAvailableCalled, isTrue);

        // Live OTA progress stages update via SignalR without exposing technical internals
        signalR.handleRawFrameForTesting(
          '${jsonEncode(<String, dynamic>{
                "type": 1,
                "target": "DeviceOtaProgressUpdated",
                "arguments": <dynamic>[
                  <String, dynamic>{
                    "deviceId": _switchId,
                    "chipId": "B81B05BBBC2C",
                    "version": "0.0.10",
                    "percentage": 92,
                    "status": "Verifying",
                    "completed": false,
                  },
                ],
              })}\x1e',
        );
        await tester.pump();
        expect(find.text('Verificando paquete'), findsWidgets);

        signalR.handleRawFrameForTesting(
          '${jsonEncode(<String, dynamic>{
                "type": 1,
                "target": "DeviceOtaProgressUpdated",
                "arguments": <dynamic>[
                  <String, dynamic>{
                    "deviceId": _switchId,
                    "chipId": "B81B05BBBC2C",
                    "version": "0.0.10",
                    "percentage": 100,
                    "status": "Completed",
                    "completed": true,
                  },
                ],
              })}\x1e',
        );
        await tester.pumpAndSettle();
        expect(find.text('Actualización completada'), findsWidgets);

        fleet.dispose();
        await signalR.dispose();
      },
    );

    testWidgets(
      'unbindDevice calls POST /devices/{id}/unlink, triggers LAN /zeroconf/unlink fallback when MQTT is offline, and removes devices on SignalR Unlinked',
      (tester) async {
        var unlinkApiCalls = 0;
        Map<String, dynamic>? lanUnlinkBody;
        final storage = InMemorySessionStorage(
          initialSession: UserSession(
            token: 'jwt-test',
            refreshToken: 'refresh-test',
            expiresAt: DateTime.now().toUtc().add(const Duration(hours: 2)),
            userId: 'u-1',
            username: 'admin',
            email: 'admin@iot.local',
            fullName: 'Admin',
            tenantId: 't-1',
            role: 'Admin',
          ),
        );

        const secondId = '22222222-3333-4444-8555-666666666666';
        const proofHex = '0123456789abcdef0123456789abcdef';

        final apiClient = IotApiClient(
          sessionStorage: storage,
          httpClient: MockClient((req) async {
            if (req.url.path.endsWith('/api/v1/devices') &&
                req.method == 'GET') {
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'items': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'id': _switchId,
                      'chipId': 'B81B05BBBC2C',
                      'name': 'led1',
                      'model': 'Relay-Wifi',
                      'operationalStatus': 'Offline',
                      'localIp': '192.168.2.115',
                      'capabilities': <String>['Switch'],
                    },
                    <String, dynamic>{
                      'id': secondId,
                      'chipId': 'AABBCCDDEEFF',
                      'name': 'led2',
                      'model': 'Relay-Wifi',
                      'operationalStatus': 'Online',
                      'capabilities': <String>['Switch'],
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path.endsWith('/api/v1/devices/$_switchId/unlink') &&
                req.method == 'POST') {
              unlinkApiCalls += 1;
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'deviceId': _switchId,
                  'chipId': 'B81B05BBBC2C',
                  'unlinked': true,
                  'factoryResetDispatchedViaMqtt': false,
                  'offlineTombstoneRegistered': true,
                  'localIp': '192.168.2.115',
                  'unlinkProof': proofHex,
                }),
                200,
              );
            }
            if (req.url.host == '192.168.2.115' &&
                req.url.port == 8081 &&
                req.url.path == '/zeroconf/unlink' &&
                req.method == 'POST') {
              lanUnlinkBody = jsonDecode(req.body) as Map<String, dynamic>;
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'error': 0,
                  'data': <String, dynamic>{'unlinked': true},
                }),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        final signalR = FleetSignalRService(enableAutoReconnect: false);
        final fleet = PlatformFleetController(
          apiClient: apiClient,
          realtimeService: signalR,
        );
        await fleet.refreshDevices();
        expect(fleet.devices.length, 2);

        final res = await fleet.unbindDevice(fleet.findById(_switchId)!);
        expect(res.isOk, isTrue);
        expect(unlinkApiCalls, 1);
        expect(lanUnlinkBody, isNotNull);
        expect(
          (lanUnlinkBody!['data'] as Map<String, dynamic>)['unlink_proof'],
          proofHex,
        );
        expect(fleet.findById(_switchId), isNull);
        expect(fleet.devices.length, 1);

        // Remote unlink from Web UI pushes SignalR DeviceStatusUpdated(status: Unlinked)
        signalR.handleRawFrameForTesting(
          '${jsonEncode(<String, dynamic>{
                "type": 1,
                "target": "DeviceStatusUpdated",
                "arguments": <dynamic>[
                  <String, dynamic>{
                    "deviceId": secondId,
                    "chipId": "AABBCCDDEEFF",
                    "status": "Unlinked",
                    "timestamp": "2026-11-04T20:00:00Z",
                  },
                ],
              })}\x1e',
        );
        await tester.pump();
        expect(fleet.findById(secondId), isNull);
        expect(fleet.devices, isEmpty);

        fleet.dispose();
        await signalR.dispose();
      },
    );

    testWidgets(
      'DeviceSettingsScreen projects Current Version, DisplayAsScreen, LAN control, and Logs',
      (tester) async {
        final patchPayloads = <Map<String, dynamic>>[];
        var storedDisplayAs = 'switch';
        var storedLanControl = true;

        final storage = InMemorySessionStorage(
          initialSession: UserSession(
            token: 'jwt-test',
            refreshToken: 'refresh-test',
            expiresAt: DateTime.now().toUtc().add(const Duration(hours: 2)),
            userId: 'u-1',
            username: 'admin',
            email: 'admin@iot.local',
            fullName: 'Admin',
            tenantId: 't-1',
            role: 'Admin',
          ),
        );

        final apiClient = IotApiClient(
          sessionStorage: storage,
          initialBaseUrl: 'http://10.0.2.2:5000/api/v1',
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/v1/devices' && req.method == 'GET') {
              return http.Response(
                jsonEncode(<Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': _switchId,
                    'chipId': 'B81B05BBBC2C',
                    'name': 'Aire Sala',
                    'room': 'Sala',
                    'displayAs': storedDisplayAs,
                    'lanControlEnabled': storedLanControl,
                    'pushNoticeEnabled': true,
                    'offlineAlertEnabled': true,
                    'firmwareVersion': '1.0.6',
                    'model': 'Relay-WiFi-1CH',
                    'operationalStatus': 'Online',
                    'capabilities': <String>['Switch'],
                    'latestMetrics': <String, dynamic>{'switch': true},
                  },
                ]),
                200,
              );
            }
            if (req.url.path == '/api/v1/devices/$_switchId' &&
                req.method == 'PATCH') {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              patchPayloads.add(body);
              if (body['displayAs'] != null) {
                storedDisplayAs = body['displayAs'].toString();
              }
              if (body['lanControlEnabled'] is bool) {
                storedLanControl = body['lanControlEnabled'] as bool;
              }
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'id': _switchId,
                  'chipId': 'B81B05BBBC2C',
                  'name': 'Aire Sala',
                  'room': 'Sala',
                  'displayAs': storedDisplayAs,
                  'lanControlEnabled': storedLanControl,
                  'pushNoticeEnabled': true,
                  'offlineAlertEnabled': true,
                  'firmwareVersion': '1.0.6',
                  'model': 'Relay-WiFi-1CH',
                  'operationalStatus': 'Online',
                  'capabilities': <String>['Switch'],
                  'latestMetrics': <String, dynamic>{'switch': true},
                }),
                200,
              );
            }
            if (req.url.path.endsWith('/firmware/available')) {
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'deviceId': _switchId,
                  'currentVersion': '1.0.6',
                  'updateAvailable': false,
                }),
                200,
              );
            }
            if (req.url.path.endsWith('/events') && req.method == 'GET') {
              return http.Response(
                jsonEncode(<Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'ev-1',
                    'deviceId': _switchId,
                    'eventType': 'command',
                    'severity': 'info',
                    'title': 'Encendido ejecutado',
                    'message': 'Canal 1 confirmado en estado ON.',
                    'timestampUtc': '2026-11-07T14:00:00Z',
                  },
                ]),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        final signalR = FleetSignalRService(enableAutoReconnect: false);
        final fleet = PlatformFleetController(
          apiClient: apiClient,
          realtimeService: signalR,
        );
        await fleet.refreshDevices();

        await tester.pumpWidget(
          _wrapWithTheme(
            DeviceSettingsScreen(
              deviceId: _switchId,
              platformDeviceId: _switchId,
              platformFleetController: fleet,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Versión actual: 1.0.6'), findsOneWidget);
        expect(find.text('Última versión'), findsOneWidget);
        expect(find.text('Mostrar como'), findsOneWidget);
        expect(find.text('Interruptor'), findsOneWidget);
        expect(find.text('Control LAN'), findsOneWidget);

        // Open DisplayAsScreen -> select Ventilador -> tap Guardar
        await tester.tap(find.byKey(const Key('device_settings_display_as_tile')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('display_as_option_fan')), findsOneWidget);
        await tester.tap(find.byKey(const Key('display_as_option_fan')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('display_as_save_btn')));
        await tester.pumpAndSettle();

        expect(patchPayloads.any((p) => p['displayAs'] == 'fan'), isTrue);
        expect(find.text('Ventilador'), findsOneWidget);

        // Toggle LAN control -> persists false
        await tester.tap(
          find.byKey(const Key('device_settings_lan_control_switch')),
        );
        await tester.pumpAndSettle();
        expect(
          patchPayloads.any((p) => p['lanControlEnabled'] == false),
          isTrue,
        );

        // Open Smart Scene -> verifies Scenes / Log tabs and empty state
        await tester.tap(
          find.byKey(const Key('device_settings_smart_scene_tile')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Escena inteligente'), findsOneWidget);
        expect(find.text('Escenas'), findsOneWidget);
        expect(find.text('Registro'), findsOneWidget);
        expect(
          find.text('Sin escenas. Toca "+" para crear una.'),
          findsOneWidget,
        );
        Navigator.of(tester.element(find.byType(DeviceSmartSceneScreen))).pop();
        await tester.pumpAndSettle();

        // Scroll to Device Info 5-row section and verify Manufacturer, Model, ID, MAC, FW Name
        await tester.ensureVisible(
          find.byKey(const Key('device_info_fw_name_row')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Fabricante'), findsOneWidget);
        expect(find.text('Vesis'), findsOneWidget);
        expect(find.text('B8:1B:05:BB:BC:2C'), findsOneWidget);
        expect(find.text('RELAY-WIFI-1CH'), findsOneWidget);

        // Open Logs -> displays real event from /api/v1/events in date-grouped timeline
        await tester.ensureVisible(
          find.byKey(const Key('device_settings_logs_tile')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('device_settings_logs_tile')));
        await tester.pumpAndSettle();
        expect(find.text('ON'), findsOneWidget);
        expect(find.text('Encendido ejecutado'), findsOneWidget);
        expect(find.text('Canal 1 confirmado en estado ON.'), findsOneWidget);

        fleet.dispose();
        await signalR.dispose();
      },
    );

    test(
      'AuthController preserves saved server URL over compiled IOT_API_BASE_URL, remembers account credentials, keeps session across LAN IP migration, and ProvisioningManager persists deviceKey/apiKey into IDeviceVaultRepository',
      () async {
        String lastRequestedHost = '';
        final mockHttp = MockClient((request) async {
          lastRequestedHost = request.url.host;
          if (request.url.path.endsWith('/auth/login')) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'token': 'jwt-lan-token',
                'refreshToken': 'refresh-lan-token',
                'expiresAt': DateTime.now()
                    .toUtc()
                    .add(const Duration(hours: 2))
                    .toIso8601String(),
                'user': <String, dynamic>{
                  'id': 'u-admin',
                  'username': 'admin',
                  'email': 'admin@iot.caribe',
                  'fullName': 'Admin Caribe',
                  'tenantId': _tenantId,
                  'role': 'Admin',
                },
              }),
              200,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
          }
          if (request.url.path.endsWith('/devices/provision')) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'created': true,
                'deviceKey': '99f34da7-c634-4cbc-b471-917ebf61267a',
                'bindToken': 'bt_322afc5d406e4eed',
                'credentials': <String, dynamic>{
                  'deviceId': _switchId,
                  'chipId': 'B81B05BBBC2C',
                  'brokerHost': '192.168.100.32',
                  'brokerPort': 1883,
                  'mqttUsername': 'iotk_device_secret',
                  'mqttPasswordPlaintext': 'iotk_device_secret',
                },
                'bundles': <String, dynamic>{
                  'bleSchemaAJson':
                      '{"mqtt_broker":"192.168.100.32","mqtt_user":"iotk_device_secret","device_key":"99f34da7-c634-4cbc-b471-917ebf61267a","bind_token":"bt_322afc5d406e4eed"}',
                },
              }),
              200,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
          }
          if (request.url.path.endsWith('/devices/$_switchId')) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'id': _switchId,
                'tenantId': _tenantId,
                'name': 'ked1',
                'chipId': 'B81B05BBBC2C',
                'model': 'Relay-Wifi',
                'operationalStatus': 'Online',
                'isOnline': true,
              }),
              200,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
          }
          if (request.url.path.endsWith('/devices')) {
            return http.Response('{"items":[]}', 200);
          }
          return http.Response('{}', 200);
        });

        final storage = InMemorySessionStorage(
          initialApiBaseUrl: 'http://10.0.0.148:5000/api/v1',
        );
        final apiClient = IotApiClient(
          sessionStorage: storage,
          httpClient: mockHttp,
          initialBaseUrl: 'http://192.168.2.171:5000/api/v1',
        );
        final auth = AuthController(
          apiClient: apiClient,
          sessionStorage: storage,
          compiledApiBaseUrlOverride: 'http://192.168.2.171:5000/api/v1',
        );

        // 1. Saved server URL (`10.0.0.148`) MUST win over compiled default (`192.168.2.171`)
        await auth.initialize();
        expect(auth.apiBaseUrl, 'http://10.0.0.148:5000/api/v1');

        // 2. Login saves remembered account credentials in ISessionStorage
        final loginRes = await auth.login(
          usernameOrEmail: 'admin',
          password: 'ClaveSegura123!',
        );
        expect(loginRes.isOk, isTrue);
        final remembered = await storage.readSavedAccountCredentials();
        expect(remembered, isNotNull);
        expect(remembered!.usernameOrEmail, 'admin');
        expect(remembered.password, 'ClaveSegura123!');

        // 3. Migrating server IP to another LAN IP (`10.0.0.200`) on same backend keeps session alive
        await auth.updateServerBaseUrl('http://10.0.0.200:5000/api/v1');
        expect(auth.status, AuthStatus.authenticated);
        expect(auth.session, isNotNull);
        expect(lastRequestedHost, '10.0.0.200');

        // 4. Same-/24 stale broker IP (`10.0.0.99`) is rewritten to active API host (`10.0.0.200`),
        //    and ProvisioningManager persists `deviceKey` + `apiKey` into IDeviceVaultRepository
        final vault = _InMemoryTestVault();
        final fakeBle = _FakeBleRepo()
          ..candidates = const <DiscoveredCandidate>[
            DiscoveredCandidate(
              id: 'B81B05BBBC2C',
              displayName: 'Interruptor B81B05BBBC2C',
              transport: CandidateTransport.bleGatt,
              ipAddress: '10.0.0.150',
              model: 'Relay-Wifi',
            ),
          ];
        final wifiScanner = _ControllableWifiScanner(
          currentSsid: 'Tia Yessi',
          currentIpv4: '10.0.0.149',
        );
        final mgr = ProvisioningManager(
          apiClient: apiClient,
          wifiScanner: wifiScanner,
          deviceVault: vault,
          onlinePollAttempts: 1,
          onlinePollInterval: Duration.zero,
          strategies: <IProvisioningStrategy>[
            BleProvisioningStrategy(fakeBle),
          ],
        );
        await mgr.bindAccountSession(tenantId: _tenantId, userId: 'u-admin');

        final provOut = await mgr.executeProvisioning(
          const ProvisioningRequestContext(
            method: ProvisioningMethodId.bleQuickPair,
            wifiSsid: 'Tia Yessi',
            wifiPassword: 'WifiPass123',
            customDeviceName: 'ked1',
            roomName: 'Sala',
          ),
        );
        expect(provOut.isOk, isTrue);

        final savedSwitchesRes = await vault.loadSavedSwitches();
        final savedSwitches = savedSwitchesRes.valueOrNull ?? const <SwitchDevice>[];
        expect(savedSwitches, hasLength(1));
        expect(savedSwitches.first.deviceId, 'B81B05BBBC2C');
        expect(
          savedSwitches.first.deviceKey,
          '99f34da7-c634-4cbc-b471-917ebf61267a',
        );
        expect(savedSwitches.first.selfApiKey, 'iotk_device_secret');
        expect(savedSwitches.first.hostIp, '10.0.0.150');
        expect(fakeBle.lastProvisionedCredentials?.serverName, '10.0.0.200');
      },
    );

    testWidgets(
      'bindSession uses rotated JWT for SignalR handshake and FirmwareOtaScreen advances progress via /firmware/devices/{id}/status polling without SignalR frames',
      (tester) async {
        String? negotiatedBearerHeader;
        var applyCalled = false;
        var otaStatusPolls = 0;

        final expiredSession = UserSession(
          token: 'jwt-expired-old',
          refreshToken: 'refresh-valid-token',
          expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 5)),
          userId: 'u-admin',
          username: 'admin',
          email: 'admin@iot.caribe',
          fullName: 'Admin',
          tenantId: _tenantId,
          role: 'Admin',
        );
        final storage = InMemorySessionStorage(initialSession: expiredSession);

        final mockHttp = MockClient((req) async {
          final auth = req.headers['Authorization'] ?? '';
          if (req.url.path.endsWith('/api/v1/devices') && req.method == 'GET') {
            if (auth == 'Bearer jwt-expired-old') {
              return http.Response('{"error":"token_expired"}', 401);
            }
            return http.Response(
              jsonEncode(<String, dynamic>{
                'items': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': _switchId,
                    'chipId': 'B81B05BBBC2C',
                    'name': 'Led1',
                    'model': 'Relay-Wifi',
                    'firmwareVersion': 'v0.0.12',
                    'operationalStatus': 'Online',
                    'capabilities': <String>['Switch'],
                  },
                ],
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/api/v1/auth/refresh') &&
              req.method == 'POST') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'token': 'jwt-rotated-fresh',
                'refreshToken': 'refresh-rotated-2',
                'expiresAt': DateTime.now()
                    .toUtc()
                    .add(const Duration(hours: 1))
                    .toIso8601String(),
                'user': <String, dynamic>{
                  'id': 'u-admin',
                  'username': 'admin',
                  'email': 'admin@iot.caribe',
                  'fullName': 'Admin',
                  'tenantId': _tenantId,
                  'role': 'Admin',
                },
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/hubs/fleet/negotiate')) {
            negotiatedBearerHeader = auth;
            if (auth != 'Bearer jwt-rotated-fresh') {
              return http.Response('', 401);
            }
            return http.Response(
              jsonEncode(<String, dynamic>{'connectionToken': 'conn-ota-1'}),
              200,
            );
          }
          if (req.url.path
                  .endsWith('/api/v1/firmware/devices/$_switchId/available') &&
              req.method == 'GET') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'deviceId': _switchId,
                'currentVersion': 'v0.0.12',
                'updateAvailable': true,
                'availableVersion': 'v0.0.14',
                'releaseNotes': 'OTA streaming fix',
              }),
              200,
            );
          }
          if (req.url.path.endsWith(
                '/api/v1/firmware/devices/$_switchId/apply-available',
              ) &&
              req.method == 'POST') {
            applyCalled = true;
            return http.Response('{"message":"started"}', 200);
          }
          if (req.url.path
                  .endsWith('/api/v1/firmware/devices/$_switchId/status') &&
              req.method == 'GET') {
            if (!applyCalled) {
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'deviceId': _switchId,
                  'chipId': 'B81B05BBBC2C',
                  'deviceName': 'Led1',
                  'currentFirmwareVersion': 'v0.0.12',
                  'otaInProgress': false,
                  'otaLastChunkSent': 0,
                  'otaTotalChunks': 0,
                  'percentage': 0,
                  'otaCompleted': false,
                }),
                200,
              );
            }
            otaStatusPolls += 1;
            if (otaStatusPolls == 1) {
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'deviceId': _switchId,
                  'chipId': 'B81B05BBBC2C',
                  'deviceName': 'Led1',
                  'currentFirmwareVersion': 'v0.0.12',
                  'otaInProgress': true,
                  'otaTargetVersion': '0.0.14',
                  'otaLastChunkSent': 632,
                  'otaTotalChunks': 854,
                  'percentage': 74,
                  'otaCompleted': false,
                }),
                200,
              );
            }
            if (otaStatusPolls == 2) {
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'deviceId': _switchId,
                  'chipId': 'B81B05BBBC2C',
                  'deviceName': 'Led1',
                  'currentFirmwareVersion': 'v0.0.12',
                  'otaInProgress': true,
                  'otaTargetVersion': '0.0.14',
                  'otaLastChunkSent': 854,
                  'otaTotalChunks': 854,
                  'percentage': 100,
                  'otaCompleted': false,
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode(<String, dynamic>{
                'deviceId': _switchId,
                'chipId': 'B81B05BBBC2C',
                'deviceName': 'Led1',
                'currentFirmwareVersion': 'v0.0.14',
                'otaInProgress': false,
                'otaTargetVersion': '0.0.14',
                'otaLastChunkSent': 854,
                'otaTotalChunks': 854,
                'percentage': 100,
                'otaCompleted': true,
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        });

        final apiClient = IotApiClient(
          sessionStorage: storage,
          httpClient: mockHttp,
          initialBaseUrl: 'http://10.0.0.148:5000/api/v1',
        );
        apiClient.setSessionInMemory(expiredSession);

        Uri? capturedWsUri;
        final signalR = FleetSignalRService(
          httpClient: mockHttp,
          channelFactory: (uri) {
            capturedWsUri = uri;
            throw StateError('no_live_socket_in_unit_test');
          },
          enableAutoReconnect: false,
        );
        final fleet = PlatformFleetController(
          apiClient: apiClient,
          realtimeService: signalR,
        );

        await fleet.bindSession(
          expiredSession,
          serverOrigin: 'http://10.0.0.148:5000',
        );

        // 1. SignalR negotiate & WebSocket URI MUST use the freshly rotated token, not expiredSession.token
        expect(negotiatedBearerHeader, 'Bearer jwt-rotated-fresh');
        expect(capturedWsUri?.queryParameters['access_token'], 'jwt-rotated-fresh');

        // 2. Open FirmwareOtaScreen (default EN) and trigger update without sending any SignalR frames
        await tester.pumpWidget(
          _wrapWithTheme(
            FirmwareOtaScreen(
              deviceId: 'B81B05BBBC2C',
              platformDeviceId: _switchId,
              platformFleetController: fleet,
            ),
            UiPreferencesController(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('New version: v0.0.14'), findsOneWidget);

        await tester.tap(find.byKey(const Key('firmware_ota_apply_btn')));
        await tester.pump();

        // Poll 1 -> 74% Downloading
        await tester.pump(const Duration(seconds: 2));
        expect(find.text('74%'), findsOneWidget);

        // Poll 2 -> 854/854 InProgress clamped to 99% (not prematurely Completed!)
        await tester.pump(const Duration(seconds: 2));
        expect(find.text('99%'), findsOneWidget);
        expect(find.text('Update completed'), findsNothing);

        // Poll 3 -> otaCompleted: true -> Update completed!
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(find.text('Update completed'), findsWidgets);

        fleet.dispose();
        await signalR.dispose();
      },
    );
  });
}

final class _ControllableWifiScanner implements IWifiScannerService {
  _ControllableWifiScanner({
    required this.currentSsid,
    required this.currentIpv4,
  });

  String? currentSsid;
  String? currentIpv4;

  @override
  Future<WifiEnvironmentSnapshot> getEnvironment() async {
    return WifiEnvironmentSnapshot(
      platform: 'android',
      scanSupported: true,
      wifiEnabled: true,
      bluetoothEnabled: true,
      locationServiceEnabled: true,
      hasFineLocationPermission: true,
      hasNearbyWifiPermission: true,
      hasBluetoothPermissions: true,
      currentSsid: currentSsid,
      currentIpv4: currentIpv4,
    );
  }

  @override
  Future<bool> requestWifiScanPermissions() async => true;

  @override
  Future<WifiScanOutcome> scanNetworks({bool forceRefresh = false}) async {
    return const WifiScanOutcome(
      networks: <ScannedWifiNetwork>[
        ScannedWifiNetwork(
          ssid: 'Casa_Nueva_24G',
          securityType: WifiSecurityType.wpa2,
          rssi: -48,
          is24Ghz: true,
        ),
      ],
      scanSupported: true,
      wifiEnabled: true,
      locationServiceEnabled: true,
      permissionGranted: true,
    );
  }

  @override
  Future<Result<void>> connectToHotspot({
    required String ssid,
    String? password,
    bool isOpen = false,
    Duration timeout = const Duration(seconds: 22),
  }) async =>
      const Ok(null);

  @override
  Future<void> disconnectHotspot() async {}

  @override
  Future<void> acquireMulticastLock() async {}

  @override
  Future<void> releaseMulticastLock() async {}

  @override
  Future<void> openSystemSettings(String target) async {}
}
