import 'dart:typed_data';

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
import 'package:iot_app/domain/entities/matter_setup_payload.dart';
import 'package:iot_app/domain/entities/provisioning_credentials.dart';
import 'package:iot_app/domain/entities/provisioning_mode.dart';
import 'package:iot_app/domain/entities/switch_device.dart';
import 'package:iot_app/domain/entities/wifi_network_entities.dart';
import 'package:iot_app/domain/repositories/i_acoustic_pairing_repository.dart';
import 'package:iot_app/domain/repositories/i_ble_provisioning_repository.dart';
import 'package:iot_app/domain/repositories/i_device_vault_repository.dart';
import 'package:iot_app/domain/repositories/i_lan_switch_repository.dart';
import 'package:iot_app/domain/repositories/i_smartconfig_repository.dart';
import 'package:iot_app/domain/repositories/i_softap_provisioning_repository.dart';
import 'package:iot_app/infrastructure/onboarding/qr_nfc_matter_parser_adapter.dart';
import 'package:iot_app/main.dart';
import 'package:iot_app/presentation/l10n/app_strings.dart';
import 'package:iot_app/presentation/screens/all_device_catalog_screen.dart';
import 'package:iot_app/presentation/screens/bluetooth_pair_screen.dart';
import 'package:iot_app/presentation/screens/compatible_ap_pair_screen.dart';
import 'package:iot_app/presentation/screens/device_introduce_screen.dart';
import 'package:iot_app/presentation/screens/device_settings_screen.dart';
import 'package:iot_app/presentation/screens/fast_pair_error_screen.dart';
import 'package:iot_app/presentation/screens/firmware_ota_screen.dart';
import 'package:iot_app/presentation/screens/fuse_pairing_screen.dart';
import 'package:iot_app/presentation/screens/home_search_screen.dart';
import 'package:iot_app/presentation/screens/manual_pair_screen.dart';
import 'package:iot_app/presentation/screens/matter_commissioning_screen.dart';
import 'package:iot_app/presentation/screens/onboarding_scanner_screen.dart';
import 'package:iot_app/presentation/screens/power_statistics_screen.dart';
import 'package:iot_app/presentation/screens/profile_center_screen.dart';
import 'package:iot_app/presentation/screens/provisioning_hub_screen.dart';
import 'package:iot_app/presentation/screens/provisioning_wizard_screen.dart';
import 'package:iot_app/presentation/screens/rename_success_screen.dart';
import 'package:iot_app/presentation/screens/room_manager_screen.dart';
import 'package:iot_app/presentation/screens/scene_editor_screen.dart';
import 'package:iot_app/presentation/screens/scene_log_screen.dart';
import 'package:iot_app/presentation/screens/schedule_timer_screen.dart';
import 'package:iot_app/presentation/screens/soundwave_pair_screen.dart';
import 'package:iot_app/presentation/screens/switch_detail_screen.dart';
import 'package:iot_app/presentation/theme/app_theme.dart';
import 'package:iot_app/presentation/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeBleRepo implements IBleProvisioningRepository {
  @override
  Future<Result<List<DiscoveredCandidate>>> scanProvisionableDevices({
    Duration timeout = const Duration(seconds: 6),
  }) async {
    return const Ok(<DiscoveredCandidate>[
      DiscoveredCandidate(
        id: '1000ae6123',
        displayName: 'Interruptor ae6123',
        transport: CandidateTransport.bleGatt,
        rssi: -52,
        serviceUuid: '4fafc201-1fb5-459e-8fcc-c5c9c331914b',
        model: 'Smart Switch',
      ),
    ]);
  }

  @override
  Future<Result<DiscoveredCandidate>> provisionOverBleGatt({
    required DiscoveredCandidate candidate,
    required ProvisioningCredentials credentials,
  }) async =>
      Ok(candidate);

  @override
  Future<void> stopScan() async {}
}

final class _FakeSmartConfigRepo implements ISmartConfigRepository {
  @override
  Future<Result<({String? ssid, String? bssid, String? localIpv4})>>
      readActiveWifiContext() async {
    return const Ok((
      ssid: 'Casa_2.4G',
      bssid: 'AA:BB:CC:DD:EE:FF',
      localIpv4: '192.168.1.20',
    ));
  }

  @override
  Future<Result<DiscoveredCandidate>> broadcastSmartConfig({
    required ProvisioningCredentials credentials,
    String? localIpv4,
    Duration timeout = const Duration(seconds: 40),
  }) async {
    return const Ok(
      DiscoveredCandidate(
        id: '1000ae6123',
        displayName: 'Interruptor Inteligente',
        transport: CandidateTransport.smartConfigAck,
        ipAddress: '192.168.1.45',
      ),
    );
  }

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
    String gatewayIp = '10.10.7.1',
    int port = 80,
  }) async {
    return const Ok(
      DiscoveredCandidate(
        id: '1000ae6123',
        displayName: 'Dispositivo ae6123',
        transport: CandidateTransport.softAp,
        model: 'Smart Switch',
      ),
    );
  }

  @override
  Future<Result<void>> postSoftApCredentials({
    required ProvisioningCredentials credentials,
    String gatewayIp = '10.10.7.1',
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

final class _FakeVaultRepo implements IDeviceVaultRepository {
  final List<SwitchDevice> _items = <SwitchDevice>[
    const SwitchDevice(
      deviceId: '1000ae6123',
      name: 'Interruptor Sala',
      room: 'Sala',
      hostIp: '192.168.1.45',
      port: 8081,
      model: 'Smart Switch',
      uiid: 32,
      firmwareVersion: '3.7.1',
      deviceKey: '8f4c2e10-9a7b-4d3c-8e1f-52a0c91b77d4',
      encryptedLan: true,
      relayOn: true,
      onlineLan: true,
      rssiDbm: -48,
      ssid: 'Casa_2.4G',
      telemetry: PowerTelemetry(
        voltageV: 221.4,
        currentA: 1.85,
        activePowerW: 409.6,
        dayKwh: 2.34,
        monthKwh: 41.80,
      ),
    ),
  ];

  List<LocalScene> _scenes = const <LocalScene>[
    LocalScene(
      id: 'sc1',
      name: 'Modo Cine',
      trigger: SceneTriggerType.tapToRun,
      actions: <SceneSwitchAction>[
        SceneSwitchAction(
          deviceId: '1000ae6123',
          deviceName: 'Interruptor Sala',
          turnOn: false,
        ),
      ],
    ),
  ];

  @override
  Future<Result<List<SwitchDevice>>> loadSavedSwitches() async =>
      Ok(List<SwitchDevice>.of(_items));

  @override
  Future<Result<void>> upsertSwitch(SwitchDevice device) async {
    final i = _items.indexWhere((e) => e.deviceId == device.deviceId);
    if (i >= 0) {
      _items[i] = device;
    } else {
      _items.add(device);
    }
    return const Ok(null);
  }

  @override
  Future<Result<void>> removeSwitch(String deviceId) async {
    _items.removeWhere((e) => e.deviceId == deviceId);
    return const Ok(null);
  }

  @override
  Future<Result<List<LocalScene>>> loadSavedScenes() async => Ok(_scenes);

  @override
  Future<Result<void>> saveScenes(List<LocalScene> scenes) async {
    _scenes = List<LocalScene>.of(scenes);
    return const Ok(null);
  }

  @override
  Future<Result<void>> wipeAll() async {
    _items.clear();
    _scenes = const <LocalScene>[];
    return const Ok(null);
  }
}

final class _FakeLanRepo implements ILanSwitchRepository {
  @override
  Future<Result<List<SwitchDevice>>> discoverMdnsSwitches({
    required Map<String, String> knownKeysByDeviceId,
    Duration timeout = const Duration(seconds: 4),
  }) async =>
      const Ok(<SwitchDevice>[]);

  @override
  Future<Result<SwitchDevice>> fetchSwitchInfo(SwitchDevice device) async =>
      Ok(device.copyWith(onlineLan: true));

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

({
  SwitchFleetController fleet,
  ProvisioningSessionController session,
  UiPreferencesController uiPrefs,
}) _buildControllers({AppLanguage initialLanguage = AppLanguage.es}) {
  final ble = _FakeBleRepo();
  final sc = _FakeSmartConfigRepo();
  final ap = _FakeSoftApRepo();
  final ac = _FakeAcousticRepo();
  final qr = QrNfcMatterParserAdapter();
  final lan = _FakeLanRepo();
  final vault = _FakeVaultRepo();

  final fleet = SwitchFleetController(
    discoverUseCase: DiscoverLanSwitchesUseCase(
      lanRepository: lan,
      vaultRepository: vault,
    ),
    controlUseCase: ControlLanSwitchUseCase(
      lanRepository: lan,
      vaultRepository: vault,
    ),
  );

  final session = ProvisioningSessionController(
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
    onboardingUseCase: ParseOnboardingPayloadUseCase(qr),
    smartConfigRepository: sc,
  );

  return (
    fleet: fleet,
    session: session,
    uiPrefs: UiPreferencesController(initialLanguage: initialLanguage),
  );
}

Widget _wrapScreen(
  Widget child,
  UiPreferencesController uiPrefs,
) {
  return UiPreferencesScope(
    controller: uiPrefs,
    child: MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: uiPrefs.themeMode,
      home: child,
    ),
  );
}

void main() {
  group('Full 32-View IoT.App Screen Graph Verification', () {
    testWidgets(
      '5-Tab App Shell (Home, Scene, Smart, Message, Profile) + Search + Rooms + Dark/EN',
      (tester) async {
        final deps = _buildControllers();
        await tester.pumpWidget(
          IotApp(
            fleetController: deps.fleet,
            sessionController: deps.session,
            uiPreferencesController: deps.uiPrefs,
          ),
        );
        await tester.pumpAndSettle();

        // Tab 0: Home renders Interruptor Sala (409.6 W)
        expect(find.text('Interruptor Sala'), findsOneWidget);
        expect(find.textContaining('409.6', findRichText: true), findsOneWidget);

        // Tab 1: Scene
        await tester.tap(find.text('Escena'));
        await tester.pumpAndSettle();
        expect(find.text('Modo Cine'), findsOneWidget);

        // Tab 2: Energy Dashboard
        await tester.tap(find.text('Energía'));
        await tester.pumpAndSettle();
        expect(find.text('409.6 W'), findsOneWidget);

        // Tab 3: Activity
        await tester.tap(find.text('Actividad'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Sincronización de red local'), findsOneWidget);

        // Tab 4: Profile
        await tester.tap(find.text('Perfil'));
        await tester.pumpAndSettle();
        expect(find.text('Mis dispositivos sincronizados'), findsOneWidget);

        // Toggle language ES -> EN
        deps.uiPrefs.toggleLanguage();
        await tester.pumpAndSettle();
        expect(find.text('Profile'), findsWidgets);
      },
    );

    testWidgets(
      'All Shell Sub-Screens & All 8 UIID 32 Detail/Settings Views render cleanly',
      (tester) async {
        final deps = _buildControllers();
        await deps.fleet.discoverAndRefresh();

        final screens = <Widget>[
          HomeSearchScreen(fleetController: deps.fleet),
          RoomManagerScreen(fleetController: deps.fleet),
          SceneEditorScreen(fleetController: deps.fleet),
          SceneLogScreen(fleetController: deps.fleet),
          LanMonitorScreen(fleetController: deps.fleet, onProvisioned: () {}),
          const AppSettingsScreen(),
          SwitchDetailScreen(
            deviceId: '1000ae6123',
            fleetController: deps.fleet,
          ),
          PowerStatisticsScreen(
            deviceId: '1000ae6123',
            fleetController: deps.fleet,
          ),
          ScheduleTimerScreen(
            deviceId: '1000ae6123',
            fleetController: deps.fleet,
          ),
          SwitchScheduleScreen(
            deviceId: '1000ae6123',
            fleetController: deps.fleet,
          ),
          SwitchCountdownScreen(
            deviceId: '1000ae6123',
            fleetController: deps.fleet,
          ),
          SwitchLoopTimerScreen(
            deviceId: '1000ae6123',
            fleetController: deps.fleet,
          ),
          DeviceSettingsScreen(
            deviceId: '1000ae6123',
            fleetController: deps.fleet,
          ),
          PowerOnStateScreen(
            deviceId: '1000ae6123',
            fleetController: deps.fleet,
          ),
          InchingSettingsScreen(
            deviceId: '1000ae6123',
            fleetController: deps.fleet,
          ),
          DeviceWifiUpdateScreen(
            deviceId: '1000ae6123',
            fleetController: deps.fleet,
          ),
          FirmwareOtaScreen(
            deviceId: '1000ae6123',
            fleetController: deps.fleet,
          ),
        ];

        for (final screen in screens) {
          await tester.pumpWidget(_wrapScreen(screen, deps.uiPrefs));
          await tester.pump(const Duration(milliseconds: 120));
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'All 13 Onboarding & Provisioning Screens render with APK assets cleanly',
      (tester) async {
        final deps = _buildControllers();
        await deps.fleet.discoverAndRefresh();
        final sampleSwitch = deps.fleet.switches.first;
        final OnboardingPayload matterPayload = deps.session
            .parseQrCodeString('MT:Y.K9042C00KA0648G00')
            .valueOrNull!;

        final onboardingScreens = <Widget>[
          ProvisioningHubScreen(
            sessionController: deps.session,
            fleetController: deps.fleet,
            onProvisioned: () {},
          ),
          AllDeviceCatalogScreen(
            sessionController: deps.session,
            fleetController: deps.fleet,
            onProvisioned: () {},
          ),
          DeviceIntroduceScreen(
            mode: ProvisioningMode.quickPairingFused,
            sessionController: deps.session,
            fleetController: deps.fleet,
            onProvisioned: () {},
          ),
          ProvisioningWizardScreen(
            mode: ProvisioningMode.quickPairingFused,
            sessionController: deps.session,
            fleetController: deps.fleet,
            onProvisioned: () {},
          ),
          CompatibleApPairScreen(
            sessionController: deps.session,
            fleetController: deps.fleet,
            onProvisioned: () {},
          ),
          BluetoothPairScreen(
            sessionController: deps.session,
            fleetController: deps.fleet,
            onProvisioned: () {},
          ),
          SoundWavePairScreen(
            sessionController: deps.session,
            fleetController: deps.fleet,
            onProvisioned: () {},
          ),
          ManualPairScreen(
            fleetController: deps.fleet,
            onProvisioned: () {},
          ),
          OnboardingScannerScreen(
            sessionController: deps.session,
            fleetController: deps.fleet,
            onProvisioned: () {},
            initialFocusMatter: true,
          ),
          MatterCommissioningScreen(
            payload: matterPayload,
            sessionController: deps.session,
            fleetController: deps.fleet,
            onProvisioned: () {},
          ),
          FastPairErrorScreen(
            failureMessage: 'UDP SmartConfig timeout',
            attemptedMode: ProvisioningMode.quickPairingFused,
            onRetry: () {},
            onSwitchToCompatibleAp: () {},
          ),
          RenameSuccessScreen(
            device: sampleSwitch,
            fleetController: deps.fleet,
            onFinish: () {},
          ),
          FusePairingScreen(
            mode: ProvisioningMode.bleGattOnly,
            ssid: 'Casa_2.4G',
            password: 'password123',
            sessionController: deps.session,
            fleetController: deps.fleet,
            onProvisioned: () {},
          ),
        ];

        for (final screen in onboardingScreens) {
          await tester.pumpWidget(_wrapScreen(screen, deps.uiPrefs));
          await tester.pump(const Duration(milliseconds: 120));
          expect(tester.takeException(), isNull);
        }
        // Let FusePairingScreen complete its 2s mDNS resolution -> RenameSuccessScreen
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await deps.session.cancelActiveProvisioning();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );

    testWidgets(
      'IotApp boots in English (EN) by default and follows OS dark/light mode automatically without manual theme buttons',
      (tester) async {
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        tester.platformDispatcher.platformBrightnessTestValue =
            Brightness.light;

        final deps = _buildControllers();
        final defaultUiPrefs = UiPreferencesController();

        await tester.pumpWidget(
          IotApp(
            fleetController: deps.fleet,
            sessionController: deps.session,
            uiPreferencesController: defaultUiPrefs,
          ),
        );
        await tester.pumpAndSettle();

        expect(defaultUiPrefs.language, AppLanguage.en);
        expect(defaultUiPrefs.themeMode, ThemeMode.system);
        expect(find.text('Home'), findsOneWidget);
        expect(find.text('Scene'), findsOneWidget);
        expect(find.text('Energy'), findsOneWidget);
        expect(find.text('Activity'), findsOneWidget);
        expect(find.text('Profile'), findsOneWidget);
        expect(find.byIcon(Icons.light_mode_outlined), findsNothing);
        expect(find.byIcon(Icons.dark_mode_outlined), findsNothing);

        var navCtx = tester.element(find.text('My Devices'));
        expect(navCtx.palette.isDark, isFalse);

        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        tester.binding.handlePlatformBrightnessChanged();
        await tester.pumpAndSettle();

        navCtx = tester.element(find.text('My Devices'));
        expect(navCtx.palette.isDark, isTrue);

        await tester.tap(find.text('Profile'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('App Language'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('App Language'), findsOneWidget);
        expect(find.text('English'), findsOneWidget);
        expect(find.byIcon(Icons.light_mode_outlined), findsNothing);
        expect(find.byIcon(Icons.dark_mode_outlined), findsNothing);
      },
    );
  });
}
