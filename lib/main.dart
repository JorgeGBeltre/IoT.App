import 'package:flutter/material.dart';

import 'application/controllers/auth_controller.dart';
import 'application/controllers/platform_fleet_controller.dart';
import 'application/controllers/provisioning_session_controller.dart';
import 'application/controllers/switch_fleet_controller.dart';
import 'application/use_cases/control_lan_switch_use_case.dart';
import 'application/use_cases/discover_lan_switches_use_case.dart';
import 'application/use_cases/parse_onboarding_payload_use_case.dart';
import 'application/use_cases/provision_compatible_softap_use_case.dart';
import 'application/use_cases/provision_quick_pairing_use_case.dart';
import 'application/use_cases/provision_soundwave_use_case.dart';
import 'domain/ports/provisioning_strategy.dart';
import 'infrastructure/acoustic/fsk_soundwave_adapter.dart';
import 'infrastructure/api/iot_api_client.dart';
import 'infrastructure/ble/ble_gatt_provisioning_adapter.dart';
import 'infrastructure/lan/mdns_zeroconf_lan_adapter.dart';
import 'infrastructure/onboarding/qr_nfc_matter_parser_adapter.dart';
import 'infrastructure/provisioning/provisioning_manager.dart';
import 'infrastructure/realtime/fleet_signalr_service.dart';
import 'infrastructure/smartconfig/esptouch_airkiss_udp_adapter.dart';
import 'infrastructure/softap/compatible_softap_http_adapter.dart';
import 'infrastructure/storage/saved_wifi_credential_store.dart';
import 'infrastructure/storage/secure_device_vault_adapter.dart';
import 'infrastructure/wifi/native_wifi_scanner_adapter.dart';
import 'presentation/l10n/app_strings.dart';
import 'presentation/screens/dashboard_screen.dart';
import 'presentation/screens/splash_gate_screen.dart';
import 'presentation/theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Composition Root (Infrastructure -> Use Cases -> Controllers -> Presentation)
  final wifiScanner = NativeWifiScannerAdapter();
  final wifiCredentialStore = SavedWifiCredentialStore();
  final bleRepo = BleGattProvisioningAdapter();
  final smartConfigRepo = EspTouchAirKissUdpAdapter(wifiScanner: wifiScanner);
  final softApRepo = CompatibleSoftApHttpAdapter(wifiScanner: wifiScanner);
  final acousticRepo = FskSoundWaveAdapter();
  final qrNfcRepo = QrNfcMatterParserAdapter();
  final lanRepo = MdnsZeroconfLanAdapter(wifiScanner: wifiScanner);
  final vaultRepo = SecureDeviceVaultAdapter();
  final sessionStorage = SecureSessionStorageAdapter();

  late final AuthController authController;
  late final SwitchFleetController fleetController;
  late final ProvisioningSessionController sessionController;
  final realtimeService = FleetSignalRService();
  final apiClient = IotApiClient(
    sessionStorage: sessionStorage,
    onUnauthorizedLogout: () => authController.handleForcedUnauthorized(),
    onSessionRefreshed: (refreshed) {
      authController.handleSessionRefreshed(refreshed);
      realtimeService.updateAccessToken(refreshed.token);
    },
  );
  authController = AuthController(
    apiClient: apiClient,
    sessionStorage: sessionStorage,
    // Al cerrar sesión o recibir 401 definitivo, desvincular el espacio de nombres
    // en memoria sin destruir el vault cifrado por cuenta (`wipeStoredVault: false`).
    onLogout: () async {
      fleetController.clearSessionState();
      sessionController.resetSession();
      vaultRepo.bindNamespace(null);
      await wifiCredentialStore.unbindAccountSession(wipeStoredVault: false);
    },
  );
  authController.addListener(() {
    final activeSession = authController.session;
    vaultRepo.bindNamespace(
      activeSession != null
          ? '${activeSession.tenantId}_${activeSession.userId}'
          : null,
    );
  });

  final quickPairingUseCase = ProvisionQuickPairingUseCase(
    bleRepository: bleRepo,
    smartConfigRepository: smartConfigRepo,
    lanRepository: lanRepo,
    vaultRepository: vaultRepo,
  );
  final softApUseCase = ProvisionCompatibleSoftApUseCase(
    softApRepository: softApRepo,
    lanRepository: lanRepo,
    vaultRepository: vaultRepo,
  );
  final soundWaveUseCase = ProvisionSoundWaveUseCase(
    acousticRepository: acousticRepo,
    lanRepository: lanRepo,
    vaultRepository: vaultRepo,
  );
  final onboardingUseCase = ParseOnboardingPayloadUseCase(qrNfcRepo);
  final discoverLanUseCase = DiscoverLanSwitchesUseCase(
    lanRepository: lanRepo,
    vaultRepository: vaultRepo,
  );
  final controlLanUseCase = ControlLanSwitchUseCase(
    lanRepository: lanRepo,
    vaultRepository: vaultRepo,
  );

  sessionController = ProvisioningSessionController(
    quickPairingUseCase: quickPairingUseCase,
    softApUseCase: softApUseCase,
    soundWaveUseCase: soundWaveUseCase,
    onboardingUseCase: onboardingUseCase,
    smartConfigRepository: smartConfigRepo,
  );
  fleetController = SwitchFleetController(
    discoverUseCase: discoverLanUseCase,
    controlUseCase: controlLanUseCase,
  );
  final platformFleetController = PlatformFleetController(
    apiClient: apiClient,
    realtimeService: realtimeService,
    localSwitchController: fleetController,
    lanAdapter: lanRepo,
  );
  final provisioningManager = ProvisioningManager(
    apiClient: apiClient,
    wifiScanner: wifiScanner,
    credentialStore: wifiCredentialStore,
    deviceVault: vaultRepo,
    localSwitchController: fleetController,
    strategies: <IProvisioningStrategy>[
      BleProvisioningStrategy(bleRepo),
      SoftApProvisioningStrategy(softApRepo),
      SmartConfigProvisioningStrategy(smartConfigRepo),
      LocalNetworkProvisioningStrategy(lanRepo),
      const ManualClaimProvisioningStrategy(),
    ],
  );
  final uiPrefsController = UiPreferencesController();

  runApp(
    IotApp(
      fleetController: fleetController,
      sessionController: sessionController,
      uiPreferencesController: uiPrefsController,
      authController: authController,
      platformFleetController: platformFleetController,
      provisioningManager: provisioningManager,
    ),
  );
}

class IotApp extends StatelessWidget {
  const IotApp({
    super.key,
    required this.fleetController,
    required this.sessionController,
    required this.uiPreferencesController,
    this.authController,
    this.platformFleetController,
    this.provisioningManager,
    this.skipSignalRNegotiation = false,
    this.offlineMapTiles = false,
  });

  final SwitchFleetController fleetController;
  final ProvisioningSessionController sessionController;
  final UiPreferencesController uiPreferencesController;
  final AuthController? authController;
  final PlatformFleetController? platformFleetController;
  final ProvisioningManager? provisioningManager;
  final bool skipSignalRNegotiation;
  final bool offlineMapTiles;

  @override
  Widget build(BuildContext context) {
    final useUnifiedPlatformGate = authController != null &&
        platformFleetController != null &&
        provisioningManager != null;

    return UiPreferencesScope(
      controller: uiPreferencesController,
      child: ListenableBuilder(
        listenable: uiPreferencesController,
        builder: (context, _) {
          return MaterialApp(
            title: 'IoT.App',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: uiPreferencesController.themeMode,
            home: useUnifiedPlatformGate
                ? SplashGateScreen(
                    authController: authController!,
                    platformFleetController: platformFleetController!,
                    fleetController: fleetController,
                    sessionController: sessionController,
                    provisioningManager: provisioningManager!,
                    skipSignalRNegotiation: skipSignalRNegotiation,
                    offlineMapTiles: offlineMapTiles,
                  )
                : DashboardScreen(
                    fleetController: fleetController,
                    sessionController: sessionController,
                  ),
          );
        },
      ),
    );
  }
}
