import 'package:flutter/material.dart';

import '../../application/controllers/provisioning_session_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/provisioning_mode.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import '../widgets/mode_selector_card.dart';
import 'all_device_catalog_screen.dart';
import 'bluetooth_pair_screen.dart';
import 'compatible_ap_pair_screen.dart';
import 'device_introduce_screen.dart';
import 'manual_pair_screen.dart';
import 'onboarding_scanner_screen.dart';
import 'soundwave_pair_screen.dart';

/// `IoT.App` Add Device hub routing to every supported onboarding screen.
class ProvisioningHubScreen extends StatelessWidget {
  const ProvisioningHubScreen({
    super.key,
    required this.sessionController,
    required this.fleetController,
    required this.onProvisioned,
  });

  final ProvisioningSessionController sessionController;
  final SwitchFleetController fleetController;
  final VoidCallback onProvisioned;

  void _openScanner(BuildContext context, {bool focusMatter = false}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OnboardingScannerScreen(
          sessionController: sessionController,
          fleetController: fleetController,
          onProvisioned: onProvisioned,
          initialFocusMatter: focusMatter,
        ),
      ),
    );
  }

  void _openIntroduce(BuildContext context, ProvisioningMode mode) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DeviceIntroduceScreen(
          mode: mode,
          sessionController: sessionController,
          fleetController: fleetController,
          onProvisioned: onProvisioned,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    final gridItems = <({
      String title,
      String subtitle,
      String iconAsset,
      VoidCallback onTap,
    })>[
      (
        title: s.scanQrTitle,
        subtitle: s.scanQrSubtitle,
        iconAsset: AppAssets.scanQrIcon,
        onTap: () => _openScanner(context),
      ),
      (
        title: s.blePairingTitle,
        subtitle: s.blePairingSubtitle,
        iconAsset: AppAssets.blePairIcon,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => BluetoothPairScreen(
              sessionController: sessionController,
              fleetController: fleetController,
              onProvisioned: onProvisioned,
            ),
          ),
        ),
      ),
      (
        title: s.voicePairingTitle,
        subtitle: s.voicePairingSubtitle,
        iconAsset: AppAssets.voicePairIcon,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => SoundWavePairScreen(
              sessionController: sessionController,
              fleetController: fleetController,
              onProvisioned: onProvisioned,
            ),
          ),
        ),
      ),
      (
        title: s.espTouchTitle,
        subtitle: s.espTouchSubtitle,
        iconAsset: AppAssets.fuseEspDevice,
        onTap: () =>
            _openIntroduce(context, ProvisioningMode.espTouchSmartConfig),
      ),
      (
        title: s.matterTitle,
        subtitle: s.matterSubtitle,
        iconAsset: AppAssets.matterLogo,
        onTap: () => _openScanner(context, focusMatter: true),
      ),
      (
        title: s.nfcTitle,
        subtitle: s.nfcSubtitle,
        iconAsset: p.isDark ? AppAssets.nfcLogoDark : AppAssets.nfcLogo,
        onTap: () => _openScanner(context),
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(s.addDevice)),
      body: ListView(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        children: <Widget>[
          // 1. Quick Pairing Hero Banner (`fast_pair_bg.png`)
          QuickPairHeroCard(
            title: s.quickPairingTitle,
            subtitle: s.quickPairingSubtitle,
            onTap: () =>
                _openIntroduce(context, ProvisioningMode.quickPairingFused),
          ),
          const SizedBox(height: AppTokens.spaceLg),

          // 2. 2-Column Pairing Mode Grid (`Scan QR`, `Bluetooth`, `Sound`, `ESP-Touch`, `Matter`, `NFC`)
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCols = constraints.maxWidth >= 320;
              final tileWidth = twoCols
                  ? (constraints.maxWidth - AppTokens.spaceMd) / 2
                  : constraints.maxWidth;

              return Wrap(
                spacing: AppTokens.spaceMd,
                runSpacing: AppTokens.spaceMd,
                children: gridItems.map((item) {
                  return SizedBox(
                    width: tileWidth,
                    child: ModeSelectorCard(
                      title: item.title,
                      subtitle: item.subtitle,
                      assetIconPath: item.iconAsset,
                      compactGrid: true,
                      onTap: item.onTap,
                    ),
                  );
                }).toList(),
              );
            },
          ),
          const SizedBox(height: AppTokens.spaceLg),

          // 3. Temporary Wi-Fi Hotspot Mode
          ModeSelectorCard(
            title: s.compatibleApTitle,
            subtitle: s.compatibleApSubtitle,
            assetIconPath: AppAssets.apPairIcon,
            trailingArrowAsset: AppAssets.apModeArrow,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CompatibleApPairScreen(
                  sessionController: sessionController,
                  fleetController: fleetController,
                  onProvisioned: onProvisioned,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),

          // 4. Add by Device Category
          ModeSelectorCard(
            title: s.allCategoriesTitle,
            subtitle: s.isEs
                ? 'Interruptores, enchufes, medidores de energía, iluminación y sensores'
                : 'Switches, plugs, energy meters, lighting, and sensors',
            assetIconPath: AppAssets.switchCategory,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => AllDeviceCatalogScreen(
                  sessionController: sessionController,
                  fleetController: fleetController,
                  onProvisioned: onProvisioned,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),

          // 5. Manual Pairing by Device Code
          ModeSelectorCard(
            title: s.manualPairTitle,
            subtitle: s.isEs
                ? 'Vincular con el código del dispositivo o en tu red local'
                : 'Pair using the device code or on your local network',
            assetIconPath: AppAssets.manualPairIcon,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ManualPairScreen(
                  fleetController: fleetController,
                  onProvisioned: onProvisioned,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
