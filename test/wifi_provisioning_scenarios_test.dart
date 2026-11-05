import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iot_app/application/controllers/platform_fleet_controller.dart';
import 'package:iot_app/application/diagnostics/provisioning_diagnostic_logger.dart';
import 'package:iot_app/core/errors/app_failure.dart';
import 'package:iot_app/core/result/result.dart';
import 'package:iot_app/domain/entities/device_configuration_state.dart';
import 'package:iot_app/domain/entities/discovered_candidate.dart';
import 'package:iot_app/domain/entities/provisioning_credentials.dart';
import 'package:iot_app/domain/entities/provisioning_machine_state.dart';
import 'package:iot_app/domain/entities/user_session.dart';
import 'package:iot_app/domain/entities/wifi_network_entities.dart';
import 'package:iot_app/domain/ports/provisioning_strategy.dart';
import 'package:iot_app/domain/repositories/i_ble_provisioning_repository.dart';
import 'package:iot_app/domain/repositories/i_softap_provisioning_repository.dart';
import 'package:iot_app/infrastructure/api/iot_api_client.dart';
import 'package:iot_app/infrastructure/ble/ble_gatt_provisioning_adapter.dart';
import 'package:iot_app/infrastructure/provisioning/provisioning_manager.dart';
import 'package:iot_app/infrastructure/realtime/fleet_signalr_service.dart';
import 'package:iot_app/infrastructure/smartconfig/esptouch_airkiss_udp_adapter.dart';
import 'package:iot_app/infrastructure/softap/compatible_softap_http_adapter.dart';
import 'package:iot_app/infrastructure/storage/saved_wifi_credential_store.dart';
import 'package:iot_app/infrastructure/wifi/native_wifi_scanner_adapter.dart';
import 'package:iot_app/presentation/l10n/app_strings.dart';
import 'package:iot_app/presentation/screens/unified_onboarding_screen.dart';
import 'package:iot_app/presentation/theme/app_theme.dart';

final class _FakeSecureBackend implements ISecureKeyValueBackend {
  final Map<String, String> rawEntries = <String, String>{};

  @override
  Future<String?> read(String key) async => rawEntries[key];

  @override
  Future<void> write(String key, String value) async {
    rawEntries[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    rawEntries.remove(key);
  }
}

final class _FakeWifiScanner implements IWifiScannerService {
  _FakeWifiScanner({
    this.wifiEnabled = true,
    this.bluetoothEnabled = true,
    this.currentSsid,
    this.currentBssid,
    this.networks = const <ScannedWifiNetwork>[],
  });

  bool scanSupported = true;
  bool wifiEnabled;
  bool bluetoothEnabled;
  bool locationServiceEnabled = true;
  bool permissionGranted = true;
  String? currentSsid;
  String? currentBssid;
  List<ScannedWifiNetwork> networks;
  final List<String> openedSettingsTargets = <String>[];
  bool hotspotConnected = false;
  bool requireWpa2HotspotPassphrase = false;
  final List<({String ssid, String? password, bool isOpen})> hotspotConnectCalls =
      <({String ssid, String? password, bool isOpen})>[];

  @override
  Future<WifiEnvironmentSnapshot> getEnvironment() async {
    return WifiEnvironmentSnapshot(
      platform: scanSupported ? 'android' : 'ios',
      scanSupported: scanSupported,
      wifiEnabled: wifiEnabled,
      bluetoothEnabled: bluetoothEnabled,
      locationServiceEnabled: locationServiceEnabled,
      hasFineLocationPermission: permissionGranted,
      hasNearbyWifiPermission: permissionGranted,
      hasBluetoothPermissions: permissionGranted,
      hotspotBound: hotspotConnected,
      currentSsid: currentSsid,
      currentBssid: currentBssid,
      currentIpv4: hotspotConnected ? '192.168.4.2' : '192.168.100.50',
    );
  }

  @override
  Future<bool> requestWifiScanPermissions() async {
    permissionGranted = true;
    return true;
  }

  @override
  Future<WifiScanOutcome> scanNetworks({bool forceRefresh = false}) async {
    return WifiScanOutcome(
      networks: wifiEnabled && scanSupported
          ? networks
          : const <ScannedWifiNetwork>[],
      scanSupported: scanSupported,
      wifiEnabled: wifiEnabled,
      locationServiceEnabled: locationServiceEnabled,
      permissionGranted: permissionGranted,
    );
  }

  @override
  Future<Result<void>> connectToHotspot({
    required String ssid,
    String? password,
    bool isOpen = false,
    Duration timeout = const Duration(seconds: 35),
  }) async {
    hotspotConnectCalls.add((ssid: ssid, password: password, isOpen: isOpen));
    if (requireWpa2HotspotPassphrase) {
      final expected = ssid.toUpperCase().startsWith('GLP-')
          ? 'glp12345'
          : '12345678';
      if (isOpen || password != expected) {
        return Err(
          ConnectionLostFailure(
            'WPA2 specifier mismatch for "$ssid"',
          ),
        );
      }
    }
    hotspotConnected = true;
    return const Ok(null);
  }

  @override
  Future<void> disconnectHotspot() async {
    hotspotConnected = false;
  }

  @override
  Future<void> acquireMulticastLock() async {}

  @override
  Future<void> releaseMulticastLock() async {}

  @override
  Future<void> openSystemSettings(String target) async {
    openedSettingsTargets.add(target);
  }
}

final class _ConfigurableBleRepo
    implements IBleProvisioningRepository, IBleConfigurationInspector {
  _ConfigurableBleRepo({
    this.candidates = const <DiscoveredCandidate>[],
  });

  List<DiscoveredCandidate> candidates;
  DeviceStateInspection? detailedInspection;
  AppFailure? nextTransferFailure;
  Duration transferDelay = Duration.zero;
  int transferCalls = 0;
  int stopScanCalls = 0;
  ProvisioningCredentials? lastSentCredentials;

  @override
  Future<Result<List<DiscoveredCandidate>>> scanProvisionableDevices({
    Duration timeout = const Duration(seconds: 6),
  }) async {
    return Ok(candidates);
  }

  @override
  Future<Result<DeviceStateInspection>> inspectCandidateConfiguration(
    DiscoveredCandidate candidate,
  ) async {
    if (detailedInspection != null) {
      return Ok(detailedInspection!);
    }
    if (candidate.inspection != null) {
      return Ok(candidate.inspection!);
    }
    return const Ok(
      DeviceStateInspection(
        status: DeviceConfigurationStatus.unconfigured,
        hasWifiCredentials: false,
        inFactoryMode: true,
        inProvisioningMode: true,
      ),
    );
  }

  @override
  Future<Result<DiscoveredCandidate>> provisionOverBleGatt({
    required DiscoveredCandidate candidate,
    required ProvisioningCredentials credentials,
  }) async {
    transferCalls++;
    lastSentCredentials = credentials;
    if (transferDelay > Duration.zero) {
      await Future<void>.delayed(transferDelay);
    }
    if (nextTransferFailure != null) {
      final err = nextTransferFailure!;
      nextTransferFailure = null;
      return Err(err);
    }
    return Ok(candidate);
  }

  @override
  Future<void> stopScan() async {
    stopScanCalls++;
  }
}

final class _StatefulSoftApRepo implements ISoftApProvisioningRepository {
  _StatefulSoftApRepo({required this.scanner});

  final _FakeWifiScanner scanner;
  ProvisioningCredentials? lastPostedCredentials;

  @override
  Future<Result<void>> connectToDeviceSoftAp({
    required String softApSsid,
    String softApPassword = '',
    WifiSecurityType? hotspotSecurityType,
  }) {
    return scanner.connectToHotspot(
      ssid: softApSsid,
      password: softApPassword,
      isOpen: softApPassword.isEmpty,
    );
  }

  @override
  Future<Result<DiscoveredCandidate>> fetchSoftApDeviceIdentity({
    String gatewayIp = '192.168.4.1',
    int port = 80,
  }) async {
    if (!scanner.hotspotConnected) {
      return const Err(TransportFailure('Not connected to hotspot'));
    }
    return Ok(
      DiscoveredCandidate(
        id: 'B81B05BBBC2C',
        displayName: 'Interruptor B81B05BBBC2C',
        transport: CandidateTransport.softAp,
        ipAddress: '192.168.4.1',
        model: 'Relay-Wifi',
        inspection: DeviceStateInspection.fromBleManufacturerStateByte(
          0x00,
          model: 'Relay-Wifi',
        ),
      ),
    );
  }

  @override
  Future<Result<void>> postSoftApCredentials({
    required ProvisioningCredentials credentials,
    String gatewayIp = '192.168.4.1',
    int port = 80,
  }) async {
    lastPostedCredentials = credentials;
    return const Ok(null);
  }

  @override
  Future<Result<void>> restoreHomeWifiConnection() async {
    await scanner.disconnectHotspot();
    return const Ok(null);
  }
}

Widget _wrapUi(Widget child) {
  return UiPreferencesScope(
    controller: UiPreferencesController(initialLanguage: AppLanguage.es),
    child: MaterialApp(
      theme: AppTheme.light(),
      home: child,
    ),
  );
}

Future<IotApiClient> _buildAuthenticatedApiClient({
  required MockClient httpClient,
  String tenantId = 'tenant-alpha',
  String userId = 'user-1',
}) async {
  final storage = InMemorySessionStorage();
  final session = UserSession(
    token: 'jwt-$userId',
    tenantId: tenantId,
    userId: userId,
    username: userId,
    email: '$userId@iot.local',
    fullName: 'User $userId',
    role: 'Admin',
  );
  await storage.writeSession(session);
  final client = IotApiClient(
    sessionStorage: storage,
    httpClient: httpClient,
    initialBaseUrl: 'http://192.168.100.149:8080/api/v1',
  );
  client.setSessionInMemory(session);
  return client;
}

MockClient _standardProvisionMockHttp({
  void Function(Map<String, dynamic> body)? onProvisionBody,
  bool Function()? shouldFailBackend,
  bool Function()? isDeviceConnectedToHotspotWithoutInternet,
}) {
  return MockClient((req) async {
    if (isDeviceConnectedToHotspotWithoutInternet != null &&
        isDeviceConnectedToHotspotWithoutInternet()) {
      throw http.ClientException(
        'No internet while bound to temporary device SoftAP',
      );
    }
    if (shouldFailBackend != null && shouldFailBackend()) {
      return http.Response('Service Unavailable', 503);
    }

    if (req.method == 'POST' && req.url.path.endsWith('/devices/provision')) {
      final decoded = jsonDecode(req.body) as Map<String, dynamic>;
      onProvisionBody?.call(decoded);
      final chipId = (decoded['chipId'] ?? 'B81B05BBBC2C').toString();
      return http.Response(
        jsonEncode(<String, dynamic>{
          'created': true,
          'deviceKey': '0123456789abcdef0123456789abcdef',
          'bindToken': 'bind-tok-1',
          'credentials': <String, dynamic>{
            'deviceId': 'dev-uuid-$chipId',
            'chipId': chipId,
            'brokerHost': '192.168.100.149',
            'brokerPort': 1883,
            'mqttUsername': 'api-key-$chipId',
            'mqttPasswordPlaintext': 'api-key-$chipId',
          },
          'bundles': const <String, dynamic>{},
        }),
        200,
        headers: const <String, String>{'content-type': 'application/json'},
      );
    }

    if (req.method == 'GET' && req.url.path.contains('/devices/dev-uuid-')) {
      final id = req.url.pathSegments.last;
      return http.Response(
        jsonEncode(<String, dynamic>{
          'id': id,
          'chipId': 'B81B05BBBC2C',
          'name': 'Interruptor Sala',
          'model': 'Relay-Wifi',
          'operationalStatus': 'Online',
          'capabilities': const <String>['Switch'],
        }),
        200,
        headers: const <String, String>{'content-type': 'application/json'},
      );
    }

    if (req.method == 'PATCH' && req.url.path.contains('/devices/')) {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode(<String, dynamic>{
          'id': req.url.pathSegments.last,
          'chipId': 'B81B05BBBC2C',
          'name': body['name'] ?? 'Interruptor Sala',
          'model': body['model'] ?? 'Relay-Wifi',
          'operationalStatus': 'Online',
          'capabilities': const <String>['Switch'],
        }),
        200,
        headers: const <String, String>{'content-type': 'application/json'},
      );
    }

    return http.Response('{}', 200);
  });
}

void main() {
  group('Mandatory Wi-Fi Provisioning & Smart Credential Scenarios (1..16)',
      () {
    testWidgets(
      'Scenarios 1, 2, 3, 4 & 5: First-time HOME1 save, auto-fill on return, RESTAURANT coexistence, password update, per-account isolation, and zero backend password leak',
      (tester) async {
        final secureBackend = _FakeSecureBackend();
        final vault = SavedWifiCredentialStore(backend: secureBackend);
        Map<String, dynamic>? lastProvisionRequestBody;

        final apiClient = await _buildAuthenticatedApiClient(
          httpClient: _standardProvisionMockHttp(
            onProvisionBody: (b) => lastProvisionRequestBody = b,
          ),
          tenantId: 'tenant-1',
          userId: 'jorge',
        );

        final scanner = _FakeWifiScanner(
          currentSsid: 'HOME1',
          currentBssid: 'AA:11:22:33:44:55',
          networks: const <ScannedWifiNetwork>[
            ScannedWifiNetwork(
              ssid: 'HOME1',
              bssid: 'AA:11:22:33:44:55',
              securityType: WifiSecurityType.wpa2,
              rssi: -48,
              frequencyMhz: 2412,
              is24Ghz: true,
              isConnected: true,
            ),
            ScannedWifiNetwork(
              ssid: 'RESTAURANT',
              bssid: 'BB:11:22:33:44:55',
              securityType: WifiSecurityType.wpa2,
              rssi: -61,
              frequencyMhz: 2437,
              is24Ghz: true,
            ),
          ],
        );

        final bleRepo = _ConfigurableBleRepo(
          candidates: <DiscoveredCandidate>[
            DiscoveredCandidate(
              id: 'B81B05BBBC2C',
              displayName: 'Interruptor B81B05BBBC2C',
              transport: CandidateTransport.bleGatt,
              rssi: -46,
              model: 'Relay-Wifi',
              inspection: DeviceStateInspection.fromBleManufacturerStateByte(
                0x00,
                model: 'Relay-Wifi',
              ),
            ),
          ],
        );

        final logger = ProvisioningDiagnosticLogger(printToDebug: false);
        final manager = ProvisioningManager(
          apiClient: apiClient,
          wifiScanner: scanner,
          credentialStore: vault,
          diagnosticLogger: logger,
          strategies: <IProvisioningStrategy>[BleProvisioningStrategy(bleRepo)],
          onlinePollAttempts: 1,
          onlinePollInterval: Duration.zero,
        );
        final fleet = PlatformFleetController(
          apiClient: apiClient,
          realtimeService: FleetSignalRService(),
        );

        // --- Scenario 1: First time configuring HOME1 -> prompts password & saves encrypted ---
        await tester.pumpWidget(
          _wrapUi(
            UnifiedOnboardingScreen(
              provisioningManager: manager,
              platformFleetController: fleet,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('onboarding_wifi_pass_field')),
          findsOneWidget,
        );
        expect(find.text('Credenciales disponibles'), findsNothing);

        await tester.enterText(
          find.byKey(const Key('onboarding_wifi_pass_field')),
          '12345678',
        );
        await tester
            .ensureVisible(find.byKey(const Key('onboarding_start_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('onboarding_start_btn')));
        await tester.pumpAndSettle();

        expect(manager.machineState, ProvisioningMachineState.completed);
        expect(bleRepo.lastSentCredentials?.ssid, 'HOME1');
        expect(bleRepo.lastSentCredentials?.password, '12345678');

        // Verify Wi-Fi password was NEVER transmitted to backend or written in logs
        expect(lastProvisionRequestBody?['wifiPassword'], isNull);
        expect(
          logger.entries.any((e) => e.toFormattedLine().contains('12345678')),
          isFalse,
        );

        // --- Scenario 2: Re-open onboarding on HOME1 -> auto-retrieves credentials without asking ---
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          _wrapUi(
            UnifiedOnboardingScreen(
              provisioningManager: manager,
              platformFleetController: fleet,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Credenciales disponibles'), findsOneWidget);
        expect(
            find.byKey(const Key('onboarding_wifi_pass_field')), findsNothing);
        expect(find.text('Continuar'), findsOneWidget);

        await tester
            .ensureVisible(find.byKey(const Key('onboarding_start_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('onboarding_start_btn')));
        await tester.pumpAndSettle();
        expect(bleRepo.lastSentCredentials?.password, '12345678');

        // --- Scenario 3: Switch to RESTAURANT -> prompts password & saves without overwriting HOME1 ---
        scanner.currentSsid = 'RESTAURANT';
        scanner.currentBssid = 'BB:11:22:33:44:55';
        scanner.networks = const <ScannedWifiNetwork>[
          ScannedWifiNetwork(
            ssid: 'RESTAURANT',
            bssid: 'BB:11:22:33:44:55',
            securityType: WifiSecurityType.wpa2,
            rssi: -50,
            frequencyMhz: 2437,
            is24Ghz: true,
            isConnected: true,
          ),
          ScannedWifiNetwork(
            ssid: 'HOME1',
            bssid: 'AA:11:22:33:44:99', // Roamed mesh BSSID!
            securityType: WifiSecurityType.wpa2,
            rssi: -68,
            frequencyMhz: 2412,
            is24Ghz: true,
          ),
        ];

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          _wrapUi(
            UnifiedOnboardingScreen(
              provisioningManager: manager,
              platformFleetController: fleet,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('onboarding_wifi_pass_field')),
            findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('onboarding_wifi_pass_field')),
          '09437891',
        );
        await tester
            .ensureVisible(find.byKey(const Key('onboarding_start_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('onboarding_start_btn')));
        await tester.pumpAndSettle();

        expect(bleRepo.lastSentCredentials?.ssid, 'RESTAURANT');
        expect(bleRepo.lastSentCredentials?.password, '09437891');
        expect(manager.savedWifiProfiles.length, 2);

        // --- Scenario 4: Return to HOME1 (even with roamed mesh BSSID) -> retrieves HOME1 credentials ---
        final home1Resolved = await vault.findCredential(
          ssid: 'HOME1',
          securityType: WifiSecurityType.wpa3, // WPA2/WPA3 transition router
          bssid: 'AA:11:22:33:44:99',
        );
        expect(home1Resolved, isNotNull);
        expect(home1Resolved!.password, '12345678');

        // --- Scenario 5: Password modified for HOME1 -> updates without creating duplicate ---
        await manager.saveOrUpdateWifiCredential(
          ssid: 'HOME1',
          password: 'NuevaClaveSegura99',
          securityType: WifiSecurityType.wpa2,
        );
        expect(manager.savedWifiProfiles.length, 2);
        final updatedHome1 = await vault.findCredential(
          ssid: 'HOME1',
          securityType: WifiSecurityType.wpa2,
        );
        expect(updatedHome1?.password, 'NuevaClaveSegura99');

        // --- Account Isolation Check: User B on same phone cannot read User A's saved Wi-Fi ---
        await manager.unbindAccountSession();
        expect(await vault.listSavedProfiles(), isEmpty);
        await manager.bindAccountSession(tenantId: 'tenant-2', userId: 'otro');
        expect(await vault.findCredential(ssid: 'HOME1'), isNull);
        expect(await vault.findCredential(ssid: 'RESTAURANT'), isNull);
      },
    );

    testWidgets(
      'Scenarios 6 & 7: Hidden network manual entry & Open network (zero password required)',
      (tester) async {
        final vault = SavedWifiCredentialStore(backend: _FakeSecureBackend());
        final apiClient = await _buildAuthenticatedApiClient(
          httpClient: _standardProvisionMockHttp(),
        );
        final scanner = _FakeWifiScanner(
          networks: const <ScannedWifiNetwork>[
            ScannedWifiNetwork(
              ssid: 'LOBBY_FREE_WIFI',
              securityType: WifiSecurityType.open,
              rssi: -50,
              frequencyMhz: 2412,
              is24Ghz: true,
              isConnected: true,
            ),
          ],
        );
        final bleRepo = _ConfigurableBleRepo(
          candidates: <DiscoveredCandidate>[
            DiscoveredCandidate(
              id: 'B81B05BBBC2C',
              displayName: 'Interruptor B81B05BBBC2C',
              transport: CandidateTransport.bleGatt,
              model: 'Relay-Wifi',
              inspection: DeviceStateInspection.fromBleManufacturerStateByte(
                0x00,
                model: 'Relay-Wifi',
              ),
            ),
          ],
        );
        final manager = ProvisioningManager(
          apiClient: apiClient,
          wifiScanner: scanner,
          credentialStore: vault,
          diagnosticLogger: ProvisioningDiagnosticLogger(printToDebug: false),
          strategies: <IProvisioningStrategy>[BleProvisioningStrategy(bleRepo)],
          onlinePollAttempts: 1,
          onlinePollInterval: Duration.zero,
        );
        final fleet = PlatformFleetController(
          apiClient: apiClient,
          realtimeService: FleetSignalRService(),
        );

        // --- Scenario 7: Open network does NOT request password ---
        await tester.pumpWidget(
          _wrapUi(
            UnifiedOnboardingScreen(
              provisioningManager: manager,
              platformFleetController: fleet,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('onboarding_open_wifi_banner')),
            findsOneWidget);
        expect(
            find.byKey(const Key('onboarding_wifi_pass_field')), findsNothing);

        await tester
            .ensureVisible(find.byKey(const Key('onboarding_start_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('onboarding_start_btn')));
        await tester.pumpAndSettle();

        expect(bleRepo.lastSentCredentials?.ssid, 'LOBBY_FREE_WIFI');
        expect(bleRepo.lastSentCredentials?.password, '');

        // --- Scenario 6: Hidden network persisted & retrieved ---
        final resHidden = await manager.executeProvisioning(
          const ProvisioningRequestContext(
            method: ProvisioningMethodId.bleQuickPair,
            wifiSsid: 'RED_OCULTA_LAB',
            wifiPassword: 'HiddenSecret24',
            wifiSecurityType: WifiSecurityType.wpa2,
            isHiddenWifi: true,
          ),
        );
        expect(resHidden.isOk, isTrue);
        final savedHidden = await vault.findCredential(ssid: 'RED_OCULTA_LAB');
        expect(savedHidden?.profile.isHidden, isTrue);
        expect(savedHidden?.password, 'HiddenSecret24');
      },
    );

    testWidgets(
      'Scenarios 8, 9 & 11: Automatic Quick Pairing for unconfigured (Case A), compatible methods for configured (Case B), and non-destructive recovery for disconnected (Case C)',
      (tester) async {
        final apiClient = await _buildAuthenticatedApiClient(
          httpClient: _standardProvisionMockHttp(),
        );
        final scanner = _FakeWifiScanner(currentSsid: 'HOME1');

        // Verify BLE Manufacturer Data decoding (`0xFFFF -> 'V','S', 0x00`)
        final parsedAdvState =
            BleGattProvisioningAdapter.extractInspectionFromManufacturerData(
          const <int, List<int>>{
            0xFFFF: <int>[0x56, 0x53, 0x00],
          },
          model: 'Relay-Wifi',
        );
        expect(parsedAdvState?.status, DeviceConfigurationStatus.unconfigured);

        // --- Scenario 8: Unconfigured device -> enters QuickPairing automatically ---
        final bleRepo = _ConfigurableBleRepo(
          candidates: <DiscoveredCandidate>[
            DiscoveredCandidate(
              id: 'B81B05BBBC2C',
              displayName: 'Interruptor B81B05BBBC2C',
              transport: CandidateTransport.bleGatt,
              model: 'Relay-Wifi',
              inspection: parsedAdvState,
            ),
          ],
        );
        final manager = ProvisioningManager(
          apiClient: apiClient,
          wifiScanner: scanner,
          credentialStore:
              SavedWifiCredentialStore(backend: _FakeSecureBackend()),
          diagnosticLogger: ProvisioningDiagnosticLogger(printToDebug: false),
          strategies: <IProvisioningStrategy>[
            BleProvisioningStrategy(bleRepo),
            const ManualClaimProvisioningStrategy(),
          ],
        );
        final fleet = PlatformFleetController(
          apiClient: apiClient,
          realtimeService: FleetSignalRService(),
        );

        await tester.pumpWidget(
          _wrapUi(
            UnifiedOnboardingScreen(
              provisioningManager: manager,
              platformFleetController: fleet,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(manager.machineState, ProvisioningMachineState.quickPairing);
        expect(
          manager.activeOnboardingCase,
          DeviceOnboardingCase.caseAUnconfiguredAutoQuickPair,
        );
        expect(manager.recommendedMethod, ProvisioningMethodId.bleQuickPair);
        // Method selector cards are hidden in Case A because Quick Pairing was chosen automatically
        expect(
          find.byKey(const Key('onboarding_method_manualClaimCode')),
          findsNothing,
        );

        // --- Scenario 9: Configured online device -> presents compatible methods (Case B) ---
        bleRepo.detailedInspection = DeviceStateInspection.fromPayloadMap(
          const <String, dynamic>{
            'device_id': 'B81B05BBBC2C',
            'device_type': 'Relay-Wifi',
            'config_state': 'wifi_connected',
            'has_wifi_credentials': true,
            'has_broker_credentials': true,
            'wifi_connected': true,
            'configured_ssid': 'HOME1',
            'methods': <String>['ble', 'softap', 'lan'],
          },
        );
        bleRepo.candidates = <DiscoveredCandidate>[
          DiscoveredCandidate(
            id: 'B81B05BBBC2C',
            displayName: 'Interruptor B81B05BBBC2C',
            transport: CandidateTransport.bleGatt,
            model: 'Relay-Wifi',
            inspection: DeviceStateInspection.fromBleManufacturerStateByte(
              0x04,
              model: 'Relay-Wifi',
            ),
          ),
        ];

        await manager.discoverAndClassifyNearbyDevice();
        await tester.pumpAndSettle();

        expect(manager.machineState, ProvisioningMachineState.methodSelection);
        expect(
          manager.activeOnboardingCase,
          DeviceOnboardingCase.caseBConfiguredSelectMethod,
        );
        expect(
          find.byKey(const Key('onboarding_method_bleQuickPair')),
          findsOneWidget,
        );

        // --- Scenario 11: Configured device disconnected (`connection_failed`) -> Case C recovery without factory reset ---
        bleRepo.detailedInspection = DeviceStateInspection.fromPayloadMap(
          const <String, dynamic>{
            'device_id': 'B81B05BBBC2C',
            'device_type': 'Relay-Wifi',
            'config_state': 'connection_failed',
            'has_wifi_credentials': true,
            'has_broker_credentials': true,
            'wifi_connected': false,
            'configured_ssid': 'ROUTER_VIEJO',
            'last_wifi_error': 'ap_not_found',
            'methods': <String>['ble', 'softap'],
          },
        );
        bleRepo.candidates = <DiscoveredCandidate>[
          DiscoveredCandidate(
            id: 'B81B05BBBC2C',
            displayName: 'Interruptor B81B05BBBC2C',
            transport: CandidateTransport.bleGatt,
            model: 'Relay-Wifi',
            inspection: DeviceStateInspection.fromBleManufacturerStateByte(
              0x03,
              model: 'Relay-Wifi',
            ),
          ),
        ];

        await manager.discoverAndClassifyNearbyDevice();
        await tester.pumpAndSettle();

        expect(
          manager.machineState,
          ProvisioningMachineState.recoveryReconfiguration,
        );
        expect(
          manager.activeOnboardingCase,
          DeviceOnboardingCase.caseCDisconnectedRecovery,
        );
        expect(find.textContaining('ROUTER_VIEJO'), findsOneWidget);
        expect(
            find.textContaining('sin restablecer de fábrica'), findsOneWidget);
      },
    );

    test(
      'Scenarios 10, 12, 13 & 14: Invalid Wi-Fi credentials retry, Bluetooth disabled, Wi-Fi disabled, and concurrency / cancellation cleanup',
      () async {
        final vault = SavedWifiCredentialStore(backend: _FakeSecureBackend());
        final apiClient = await _buildAuthenticatedApiClient(
          httpClient: _standardProvisionMockHttp(),
        );
        final scanner = _FakeWifiScanner(
          currentSsid: 'HOME1',
          wifiEnabled: true,
          bluetoothEnabled: false,
        );
        final bleRepo = _ConfigurableBleRepo(
          candidates: <DiscoveredCandidate>[
            DiscoveredCandidate(
              id: 'B81B05BBBC2C',
              displayName: 'Interruptor B81B05BBBC2C',
              transport: CandidateTransport.bleGatt,
              model: 'Relay-Wifi',
              inspection:
                  DeviceStateInspection.fromBleManufacturerStateByte(0x00),
            ),
          ],
        );
        final manager = ProvisioningManager(
          apiClient: apiClient,
          wifiScanner: scanner,
          credentialStore: vault,
          diagnosticLogger: ProvisioningDiagnosticLogger(printToDebug: false),
          strategies: <IProvisioningStrategy>[BleProvisioningStrategy(bleRepo)],
          onlinePollAttempts: 1,
          onlinePollInterval: Duration.zero,
        );

        // --- Scenario 12: Bluetooth disabled ---
        await manager.discoverAndClassifyNearbyDevice();
        expect(
            manager.machineState, ProvisioningMachineState.bluetoothDisabled);
        expect(manager.lastFailure, isA<BluetoothDisabledFailure>());

        // --- Scenario 13: Wi-Fi disabled ---
        scanner.bluetoothEnabled = true;
        scanner.wifiEnabled = false;
        await manager.refreshWifiNetworks();
        expect(manager.machineState, ProvisioningMachineState.wifiDisabled);
        expect(manager.lastFailure, isA<WifiDisabledFailure>());

        // --- Scenario 10: Invalid Wi-Fi credentials reported by firmware BLE notify ---
        scanner.wifiEnabled = true;
        final ackFailure = BleGattProvisioningAdapter.classifyBleAckFailure(
          '{"ack":"error","status":"ERROR:WIFI_FAILED","reason":"auth_failed"}',
        );
        expect(ackFailure, isA<InvalidCredentialsFailure>());
        bleRepo.nextTransferFailure = ackFailure;

        final failedRes = await manager.executeProvisioning(
          const ProvisioningRequestContext(
            method: ProvisioningMethodId.bleQuickPair,
            wifiSsid: 'HOME1',
            wifiPassword: 'ClaveIncorrecta',
          ),
        );
        expect(failedRes.isErr, isTrue);
        expect(
            manager.machineState, ProvisioningMachineState.invalidCredentials);
        // Invalid password must NOT be saved in vault
        expect(await vault.findCredential(ssid: 'HOME1'), isNull);

        // Immediate retry with corrected password succeeds cleanly
        final retryOk = await manager.executeProvisioning(
          const ProvisioningRequestContext(
            method: ProvisioningMethodId.bleQuickPair,
            wifiSsid: 'HOME1',
            wifiPassword: 'ClaveCorrecta24',
          ),
        );
        expect(retryOk.isOk, isTrue);
        expect(manager.machineState, ProvisioningMachineState.completed);
        expect(
          (await vault.findCredential(ssid: 'HOME1'))?.password,
          'ClaveCorrecta24',
        );

        // --- Scenario 14: Concurrent invocation blocked + interruption cleanup ---
        bleRepo.transferDelay = const Duration(milliseconds: 120);
        final firstRun = manager.executeProvisioning(
          const ProvisioningRequestContext(
            method: ProvisioningMethodId.bleQuickPair,
            wifiSsid: 'HOME1',
            wifiPassword: 'ClaveCorrecta24',
          ),
        );
        final duplicateRun = await manager.executeProvisioning(
          const ProvisioningRequestContext(
            method: ProvisioningMethodId.bleQuickPair,
            wifiSsid: 'HOME1',
            wifiPassword: 'ClaveCorrecta24',
          ),
        );
        expect(duplicateRun.isErr, isTrue);
        expect(duplicateRun.failureOrNull, isA<ValidationFailure>());

        await manager.cancelActive();
        expect(manager.machineState, ProvisioningMachineState.cancelled);
        expect(bleRepo.stopScanCalls, greaterThanOrEqualTo(1));
        await firstRun;
      },
    );

    test(
      'Scenarios 15 & 16 + SmartConfig JSON ACK: Hotspot without Internet deadlock-free provisioning & Backend temporary outage idempotent retry',
      () async {
        var backendOffline = false;
        var provisionEndpointCalls = 0;

        final scanner = _FakeWifiScanner(currentSsid: 'HOME1');
        final softApRepo = _StatefulSoftApRepo(scanner: scanner);
        final apiClient = await _buildAuthenticatedApiClient(
          httpClient: _standardProvisionMockHttp(
            onProvisionBody: (_) => provisionEndpointCalls++,
            shouldFailBackend: () => backendOffline,
            isDeviceConnectedToHotspotWithoutInternet: () =>
                scanner.hotspotConnected,
          ),
        );

        final bleRepo = _ConfigurableBleRepo(
          candidates: <DiscoveredCandidate>[
            DiscoveredCandidate(
              id: 'B81B05BBBC2C',
              displayName: 'Interruptor B81B05BBBC2C',
              transport: CandidateTransport.bleGatt,
              model: 'Relay-Wifi',
              inspection:
                  DeviceStateInspection.fromBleManufacturerStateByte(0x00),
            ),
          ],
        );

        final manager = ProvisioningManager(
          apiClient: apiClient,
          wifiScanner: scanner,
          credentialStore:
              SavedWifiCredentialStore(backend: _FakeSecureBackend()),
          diagnosticLogger: ProvisioningDiagnosticLogger(printToDebug: false),
          strategies: <IProvisioningStrategy>[
            BleProvisioningStrategy(bleRepo),
            SoftApProvisioningStrategy(softApRepo),
          ],
          onlinePollAttempts: 1,
          onlinePollInterval: Duration.zero,
        );

        // --- Scenario 15A: Hotspot with SSID `VESIS-B81B05BBBC2C` pre-mints cloud credentials BEFORE joining no-Internet hotspot ---
        final resHotspot = await manager.executeProvisioning(
          const ProvisioningRequestContext(
            method: ProvisioningMethodId.wifiHotspot,
            wifiSsid: 'HOME1',
            wifiPassword: '12345678',
            hotspotSsid: 'VESIS-B81B05BBBC2C',
          ),
        );
        expect(resHotspot.isOk, isTrue);
        expect(scanner.hotspotConnected, isFalse); // Restored Home Wi-Fi!
        expect(
          softApRepo.lastPostedCredentials?.selfApiKey,
          'api-key-B81B05BBBC2C',
        );

        // --- Scenario 15B: Phone already manually connected to no-Internet hotspot -> defers cloud registration until Home Wi-Fi restores ---
        scanner.hotspotConnected = true;
        final resManualHotspot = await manager.executeProvisioning(
          const ProvisioningRequestContext(
            method: ProvisioningMethodId.wifiHotspot,
            wifiSsid: 'HOME1',
            wifiPassword: '12345678',
          ),
        );
        expect(resManualHotspot.isOk, isTrue);
        expect(scanner.hotspotConnected, isFalse);

        // --- Scenario 16: Backend temporarily unreachable after local transfer -> retry registers once without re-flashing ---
        scanner.hotspotConnected =
            true; // Force post-transfer cloud registration
        backendOffline = true;
        final beforeCalls = provisionEndpointCalls;

        final outageRes = await manager.executeProvisioning(
          const ProvisioningRequestContext(
            method: ProvisioningMethodId.wifiHotspot,
            wifiSsid: 'HOME1',
            wifiPassword: '12345678',
          ),
        );
        expect(outageRes.isErr, isTrue);
        expect(
          manager.machineState,
          ProvisioningMachineState.backendRegistrationFailed,
        );
        expect(manager.hasPendingBackendRegistration, isTrue);

        // Backend comes back online -> retryPendingBackendRegistration registers ONCE without re-connecting SoftAP
        backendOffline = false;
        final recoveredRes = await manager.retryPendingBackendRegistration();
        expect(recoveredRes.isOk, isTrue);
        expect(manager.machineState, ProvisioningMachineState.completed);
        expect(provisionEndpointCalls, beforeCalls + 1);

        // Verify SmartConfig JSON ACK datagram parser extracts real 12-char ChipId & port 8081
        final jsonAckBytes = Uint8List.fromList(
          utf8.encode(
            '{"ack":"smartconfig_connected","device_id":"B81B05BBBC2C","chip_id":"B81B05BBBC2C","device_type":"Relay-Wifi","ip":"192.168.100.88","port":8081}',
          ),
        );
        final parsedAck = EspTouchAirKissUdpAdapter.parseAckDatagram(
          jsonAckBytes,
          expectedFirstByte: 22,
        );
        expect(parsedAck?.id, 'B81B05BBBC2C');
        expect(parsedAck?.ipAddress, '192.168.100.88');
        expect(parsedAck?.port, 8081);
        expect(parsedAck?.model, 'Relay-Wifi');

        // Verify BLE Schema A payload builder ALWAYS injects local phone Wi-Fi credentials
        // over empty server `bleSchemaAJson` fields while preserving `bind_token`.
        final mergedBleJson = BleGattProvisioningAdapter.buildSchemaAPayloadJson(
          credentials: const ProvisioningCredentials(
            ssid: 'HOME1',
            password: 'LocalOnlySecret',
            deviceKey: 'dev-key-1',
            selfApiKey: 'iotk_123',
            serverName: '192.168.100.149',
            serverPort: 1883,
          ),
          resolvedDeviceId: 'B81B05BBBC2C',
          prebuiltSchemaAJson:
              '{"wifi_ssid":"","wifi_pass":"","mqtt_broker":"192.168.100.149","mqtt_port":1883,"bind_token":"bt_keep_me"}',
        );
        final decodedBle = jsonDecode(mergedBleJson) as Map<String, dynamic>;
        expect(decodedBle['wifi_ssid'], 'HOME1');
        expect(decodedBle['ssid'], 'HOME1');
        expect(decodedBle['wifi_pass'], 'LocalOnlySecret');
        expect(decodedBle['pass'], 'LocalOnlySecret');
        expect(decodedBle['bind_token'], 'bt_keep_me');
      },
    );

    test(
      'Scenario 17: Real CompatibleSoftApHttpAdapter uses WPA2 12345678 on first attempt for VESIS-<ChipID>, retries transient post-DHCP socket readiness, and delivers bind_token',
      () async {
        final scanner = _FakeWifiScanner(
          currentSsid: 'Familia beltre',
          networks: const <ScannedWifiNetwork>[
            ScannedWifiNetwork(
              ssid: 'Familia beltre',
              securityType: WifiSecurityType.wpa2,
              is24Ghz: true,
              isConnected: true,
            ),
            ScannedWifiNetwork(
              ssid: 'VESIS-B81B05BBBC2C',
              securityType: WifiSecurityType.wpa2,
              is24Ghz: true,
            ),
          ],
        )..requireWpa2HotspotPassphrase = true;

        var deviceGetCount = 0;
        Map<String, dynamic>? receivedApPostJson;

        final softApHttp = MockClient((req) async {
          if (req.url.host == '192.168.4.1' && req.url.path == '/device') {
            deviceGetCount++;
            if (deviceGetCount == 1) {
              throw http.ClientException(
                'Transient DHCP route settling on 192.168.4.1',
              );
            }
            return http.Response(
              jsonEncode(<String, dynamic>{
                'deviceid': 'B81B05BBBC2C',
                'device_id': 'B81B05BBBC2C',
                'chipid': 'B81B05BBBC2C',
                'device_type': 'Relay-Wifi',
                'model': 'Relay-Wifi',
                'channel_count': 1,
                'version': 'v0.0.10',
                'config_state': 'unconfigured',
                'provisioning_mode': true,
              }),
              200,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
          }
          if (req.url.host == '192.168.4.1' && req.url.path == '/ap') {
            receivedApPostJson = jsonDecode(req.body) as Map<String, dynamic>;
            return http.Response('{"error":0,"ack":"received"}', 200);
          }
          return http.Response('Not Found', 404);
        });

        final realSoftApAdapter = CompatibleSoftApHttpAdapter(
          httpClient: softApHttp,
          wifiScanner: scanner,
          probeRetryRounds: 3,
          probeRetryDelay: Duration.zero,
        );

        final apiClient = await _buildAuthenticatedApiClient(
          httpClient: _standardProvisionMockHttp(
            isDeviceConnectedToHotspotWithoutInternet: () =>
                scanner.hotspotConnected,
          ),
        );

        final manager = ProvisioningManager(
          apiClient: apiClient,
          wifiScanner: scanner,
          credentialStore:
              SavedWifiCredentialStore(backend: _FakeSecureBackend()),
          diagnosticLogger: ProvisioningDiagnosticLogger(printToDebug: false),
          strategies: <IProvisioningStrategy>[
            SoftApProvisioningStrategy(realSoftApAdapter),
          ],
          onlinePollAttempts: 1,
          onlinePollInterval: Duration.zero,
        );

        await manager.refreshWifiNetworks();
        final res = await manager.executeProvisioning(
          const ProvisioningRequestContext(
            method: ProvisioningMethodId.wifiHotspot,
            wifiSsid: 'Familia beltre',
            wifiPassword: 'HomeSecretPassword',
            hotspotSsid: 'VESIS-B81B05BBBC2C',
            customDeviceName: 'led1',
            roomName: 'Sala',
          ),
        );

        expect(res.isOk, isTrue);
        // Must succeed on the VERY FIRST `connectToHotspot` call with WPA2 `12345678` (`isOpen: false`)!
        expect(scanner.hotspotConnectCalls.length, 1);
        expect(scanner.hotspotConnectCalls.first.ssid, 'VESIS-B81B05BBBC2C');
        expect(scanner.hotspotConnectCalls.first.password, '12345678');
        expect(scanner.hotspotConnectCalls.first.isOpen, isFalse);
        expect(scanner.hotspotConnected, isFalse);

        // Verified transient retry succeeded on round #2 and `/ap` received full credentials + `bind_token`.
        expect(deviceGetCount, 2);
        expect(receivedApPostJson, isNotNull);
        expect(receivedApPostJson!['ssid'], 'Familia beltre');
        expect(receivedApPostJson!['password'], 'HomeSecretPassword');
        expect(receivedApPostJson!['mqtt_broker'], '192.168.100.149');
        expect(receivedApPostJson!['mqtt_port'], 1883);
        expect(receivedApPostJson!['apikey'], 'api-key-B81B05BBBC2C');
        expect(
          receivedApPostJson!['devicekey'],
          '0123456789abcdef0123456789abcdef',
        );
        expect(receivedApPostJson!['bind_token'], 'bind-tok-1');

        // Also verify GLP-* SoftAP uses canonical `glp12345` WPA2 passphrase on first attempt.
        scanner.hotspotConnectCalls.clear();
        final glpRes = await realSoftApAdapter.connectToDeviceSoftAp(
          softApSsid: 'GLP-CONFIG-1234',
        );
        expect(glpRes.isOk, isTrue);
        expect(scanner.hotspotConnectCalls.single.password, 'glp12345');
        expect(scanner.hotspotConnectCalls.single.isOpen, isFalse);
      },
    );

    testWidgets(
      'Scenario 18: 7-byte multi-family identification (codes 1..6), cellular APN provisioning without Wi-Fi, and 1-tap adopt_only when APN is auto-detected',
      (tester) async {
        // 1. Verify 7-byte BLE Manufacturer Data decoding across device families:
        //    [0x56 ('V'), 0x53 ('S'), stateByte, deviceCode, provFlags]
        final relay3Ch =
            BleGattProvisioningAdapter.extractInspectionFromManufacturerData(
          const <int, List<int>>{
            0xFFFF: <int>[0x56, 0x53, 0x00, 0x01, 0x90], // 3ch, wifi, supWifi
          },
        )!;
        expect(relay3Ch.deviceFamily, DeviceFamilyId.relayWifi);
        expect(relay3Ch.credentialMode, DeviceCredentialMode.wifi);
        expect(relay3Ch.channelCount, 3);
        expect(relay3Ch.accountBound, isFalse);

        final gpsNeedsApn =
            BleGattProvisioningAdapter.extractInspectionFromManufacturerData(
          const <int, List<int>>{
            0xFFFF: <int>[0x56, 0x53, 0x00, 0x02, 0x11], // gps_esp32, apn
          },
        )!;
        expect(gpsNeedsApn.deviceFamily, DeviceFamilyId.gpsEsp32);
        expect(gpsNeedsApn.credentialMode, DeviceCredentialMode.apn);
        expect(gpsNeedsApn.supportsWifi, isTrue);
        expect(gpsNeedsApn.accountBound, isFalse);
        expect(
          gpsNeedsApn.onboardingCase,
          DeviceOnboardingCase.caseAUnconfiguredAutoQuickPair,
        );

        final glpAutoApn =
            BleGattProvisioningAdapter.extractInspectionFromManufacturerData(
          <int, List<int>>{
            // Raw 7-byte frame with 0xFF,0xFF prefix: glp_pressure (0x04), adopt_only (2) + apnAuto (0x04) + cellConn (0x08) + supWifi (0x10) = 0x1E
            0x0000: <int>[0xFF, 0xFF, 0x56, 0x53, 0x04, 0x04, 0x1E],
          },
        )!;
        expect(glpAutoApn.deviceFamily, DeviceFamilyId.glpPressure);
        expect(glpAutoApn.credentialMode, DeviceCredentialMode.adoptOnly);
        expect(glpAutoApn.apnAutoDetected, isTrue);
        expect(glpAutoApn.cellularConnected, isTrue);
        expect(glpAutoApn.adoptReady, isTrue);
        expect(
          glpAutoApn.onboardingCase,
          DeviceOnboardingCase.caseAUnconfiguredAutoQuickPair,
        );

        final toourAdv =
            BleGattProvisioningAdapter.extractInspectionFromManufacturerData(
          const <int, List<int>>{
            0xFFFF: <int>[0x56, 0x53, 0x00, 0x05, 0x11], // toour_iot, apn
          },
        )!;
        expect(toourAdv.deviceFamily, DeviceFamilyId.toourIot);
        expect(toourAdv.credentialMode, DeviceCredentialMode.apn);

        final fligoAutoAdv =
            BleGattProvisioningAdapter.extractInspectionFromManufacturerData(
          const <int, List<int>>{
            0xFFFF: <int>[0x56, 0x53, 0x04, 0x06, 0x16], // fligo_iot, adopt_only + apnAuto
          },
        )!;
        expect(fligoAutoAdv.deviceFamily, DeviceFamilyId.fligoIot);
        expect(fligoAutoAdv.credentialMode, DeviceCredentialMode.adoptOnly);

        final esp8266SoftApJson = DeviceStateInspection.fromPayloadMap(
          const <String, dynamic>{
            'device_family': 'gps_esp8266',
            'device_code': 3,
            'deviceid': 'AABBCCDDEEFF',
            'credential_mode': 'adopt_only',
            'apn_auto_detected': true,
            'cellular_connected': true,
            'apn': 'internet.claro.com.do',
            'account_bound': false,
            'provisioning_mode': true,
          },
        );
        expect(esp8266SoftApJson.deviceFamily, DeviceFamilyId.gpsEsp8266);
        expect(esp8266SoftApJson.credentialMode, DeviceCredentialMode.adoptOnly);
        expect(esp8266SoftApJson.configuredApn, 'internet.claro.com.do');

        // 2. End-to-end UI flow for `GPS-ESP32` requiring APN (even with phone Wi-Fi OFF on mobile data!)
        Map<String, dynamic>? lastProvisionBody;
        final apiClient = await _buildAuthenticatedApiClient(
          httpClient: _standardProvisionMockHttp(
            onProvisionBody: (b) => lastProvisionBody = b,
          ),
        );
        final scanner = _FakeWifiScanner(
          wifiEnabled: false,
          bluetoothEnabled: true,
        );
        final bleRepo = _ConfigurableBleRepo(
          candidates: <DiscoveredCandidate>[
            DiscoveredCandidate(
              id: 'CC50E3998877',
              displayName: 'Rastreador CC50E3998877',
              transport: CandidateTransport.bleGatt,
              model: 'GPS-ESP32',
              inspection: gpsNeedsApn,
            ),
          ],
        )..detailedInspection = DeviceStateInspection.fromPayloadMap(
            const <String, dynamic>{
              'device_family': 'gps_esp32',
              'device_code': 2,
              'device_id': 'CC50E3998877',
              'credential_mode': 'apn',
              'requires_apn': true,
              'supports_wifi': true,
              'supports_apn': true,
              'apn_auto_detected': false,
              'account_bound': false,
              'config_state': 'unconfigured',
              'provisioning_mode': true,
            },
          );

        final manager = ProvisioningManager(
          apiClient: apiClient,
          wifiScanner: scanner,
          credentialStore:
              SavedWifiCredentialStore(backend: _FakeSecureBackend()),
          diagnosticLogger: ProvisioningDiagnosticLogger(printToDebug: false),
          strategies: <IProvisioningStrategy>[BleProvisioningStrategy(bleRepo)],
          onlinePollAttempts: 1,
          onlinePollInterval: Duration.zero,
        );
        final fleet = PlatformFleetController(
          apiClient: apiClient,
          realtimeService: FleetSignalRService(),
        );

        await tester.pumpWidget(
          _wrapUi(
            UnifiedOnboardingScreen(
              provisioningManager: manager,
              platformFleetController: fleet,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Phone Wi-Fi is OFF, yet cellular BLE device enters QuickPairing APN UI cleanly!
        expect(manager.machineState, ProvisioningMachineState.quickPairing);
        expect(find.byKey(const Key('onboarding_apn_section')), findsOneWidget);
        expect(find.text('Rastreador GPS LTE + Corte'), findsOneWidget);
        expect(
          find.byKey(const Key('onboarding_wifi_pass_field')),
          findsNothing,
        );

        // Select Claro carrier chip + optional APN credentials & emergency phone
        await tester.tap(find.byKey(const Key('onboarding_apn_chip_claro')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('onboarding_apn_auth_toggle')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('onboarding_apn_user_field')),
          'claro',
        );
        await tester.enterText(
          find.byKey(const Key('onboarding_apn_pass_field')),
          'ApnSecretPass99',
        );
        await tester.enterText(
          find.byKey(const Key('onboarding_emergency_phone_field')),
          '+18095551234',
        );

        await tester
            .ensureVisible(find.byKey(const Key('onboarding_start_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('onboarding_start_btn')));
        await tester.pumpAndSettle();

        expect(manager.machineState, ProvisioningMachineState.completed);
        expect(bleRepo.lastSentCredentials?.ssid, isEmpty);
        expect(
          bleRepo.lastSentCredentials?.apn,
          'internet.claro.com.do',
        );
        expect(bleRepo.lastSentCredentials?.apnUser, 'claro');
        expect(bleRepo.lastSentCredentials?.apnPassword, 'ApnSecretPass99');
        expect(bleRepo.lastSentCredentials?.emergencyPhone, '+18095551234');

        // Backend received capabilities `[Gps, Switch]` + non-secret params, NEVER `apn_pass`!
        expect(
          lastProvisionBody?['capabilities'],
          const <String>['Gps', 'Switch'],
        );
        final sentParams =
            lastProvisionBody?['deviceParameters'] as Map<String, dynamic>?;
        expect(sentParams?['device_family'], 'gps_esp32');
        expect(sentParams?['credential_mode'], 'apn');
        expect(sentParams?['apn'], 'internet.claro.com.do');
        expect(sentParams?['apn_user'], 'claro');
        expect(sentParams?.containsKey('apn_pass'), isFalse);

        // Verify Schema A JSON omits empty `ssid`/`wifi_ssid` so stored Wi-Fi is never wiped
        final apnOnlyBleJson = jsonDecode(
          BleGattProvisioningAdapter.buildSchemaAPayloadJson(
            credentials: bleRepo.lastSentCredentials!,
            resolvedDeviceId: 'CC50E3998877',
            prebuiltSchemaAJson:
                '{"wifi_ssid":"","wifi_pass":"","bind_token":"bt_gps_1"}',
          ),
        ) as Map<String, dynamic>;
        expect(apnOnlyBleJson.containsKey('ssid'), isFalse);
        expect(apnOnlyBleJson.containsKey('wifi_ssid'), isFalse);
        expect(apnOnlyBleJson['apn'], 'internet.claro.com.do');
        expect(apnOnlyBleJson['apn_pass'], 'ApnSecretPass99');
        expect(apnOnlyBleJson['bind_token'], 'bind-tok-1');

        // 3. End-to-end UI flow for `Fligo-IoT` that auto-detected its APN -> 1-tap `adopt_only`!
        bleRepo.candidates = <DiscoveredCandidate>[
          DiscoveredCandidate(
            id: 'DD66778899AA',
            displayName: 'Validador Fligo DD66778899AA',
            transport: CandidateTransport.bleGatt,
            model: 'Fligo-IoT',
            inspection: fligoAutoAdv,
          ),
        ];
        bleRepo.detailedInspection = DeviceStateInspection.fromPayloadMap(
          const <String, dynamic>{
            'device_family': 'fligo_iot',
            'device_code': 6,
            'device_id': 'DD66778899AA',
            'credential_mode': 'adopt_only',
            'apn_auto_detected': true,
            'cellular_connected': true,
            'adopt_ready': true,
            'apn': 'internet.altice.com.do',
            'account_bound': false,
            'config_state': 'wifi_connected',
            'provisioning_mode': true,
          },
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          _wrapUi(
            UnifiedOnboardingScreen(
              provisioningManager: manager,
              platformFleetController: fleet,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('onboarding_adopt_only_card')),
          findsOneWidget,
        );
        expect(
          find.textContaining('internet.altice.com.do'),
          findsWidgets,
        );
        expect(find.text('Vincular a mi cuenta'), findsOneWidget);

        await tester
            .ensureVisible(find.byKey(const Key('onboarding_start_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('onboarding_start_btn')));
        await tester.pumpAndSettle();

        expect(manager.machineState, ProvisioningMachineState.completed);
        expect(bleRepo.lastSentCredentials?.ssid, isEmpty);
        expect(
          lastProvisionBody?['capabilities'],
          const <String>['Gps', 'NfcTicket', 'QrReader'],
        );
        expect(
          (lastProvisionBody?['deviceParameters']
              as Map<String, dynamic>?)?['credential_mode'],
          'adopt_only',
        );
      },
    );
  });
}
