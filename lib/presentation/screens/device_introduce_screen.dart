import 'package:flutter/material.dart';

import '../../application/controllers/provisioning_session_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/provisioning_mode.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import '../widgets/led_blink_guide_card.dart';
import 'compatible_ap_pair_screen.dart';
import 'provisioning_wizard_screen.dart';
import 'soundwave_pair_screen.dart';

/// Hardware preparation view shown before starting onboarding.
class DeviceIntroduceScreen extends StatefulWidget {
  const DeviceIntroduceScreen({
    super.key,
    required this.mode,
    required this.sessionController,
    required this.fleetController,
    required this.onProvisioned,
    this.deviceCategoryName,
  });

  final ProvisioningMode mode;
  final ProvisioningSessionController sessionController;
  final SwitchFleetController fleetController;
  final VoidCallback onProvisioned;
  final String? deviceCategoryName;

  @override
  State<DeviceIntroduceScreen> createState() => _DeviceIntroduceScreenState();
}

class _DeviceIntroduceScreenState extends State<DeviceIntroduceScreen> {
  bool _ledConfirmed = false;

  void _continueToCredentials() {
    final targetRoute = switch (widget.mode) {
      ProvisioningMode.compatibleSoftAp => MaterialPageRoute<void>(
          builder: (_) => CompatibleApPairScreen(
            sessionController: widget.sessionController,
            fleetController: widget.fleetController,
            onProvisioned: widget.onProvisioned,
          ),
        ),
      ProvisioningMode.soundWaveAcoustic => MaterialPageRoute<void>(
          builder: (_) => SoundWavePairScreen(
            sessionController: widget.sessionController,
            fleetController: widget.fleetController,
            onProvisioned: widget.onProvisioned,
          ),
        ),
      _ => MaterialPageRoute<void>(
          builder: (_) => ProvisioningWizardScreen(
            mode: widget.mode,
            sessionController: widget.sessionController,
            fleetController: widget.fleetController,
            onProvisioned: widget.onProvisioned,
          ),
        ),
    };

    Navigator.of(context).pushReplacement(targetRoute);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    final heroAsset = switch (widget.mode) {
      ProvisioningMode.bleGattOnly => AppAssets.bleGuidance,
      ProvisioningMode.soundWaveAcoustic => AppAssets.voiceGuidance,
      ProvisioningMode.compatibleSoftAp => AppAssets.apConnectHotspotGif,
      _ => AppAssets.normalIntroduce,
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.deviceCategoryName ?? s.prepareDeviceTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(AppTokens.spaceXl),
            decoration: BoxDecoration(
              color: p.cardSurface,
              borderRadius: BorderRadius.circular(AppTokens.radiusLg),
              border: Border.all(
                color: p.isDark
                    ? p.dividerLine
                    : p.dividerLine.withValues(alpha: 0.55),
              ),
              boxShadow: p.cardShadows,
            ),
            child: Column(
              children: <Widget>[
                SizedBox(
                  height: 175,
                  child: Image.asset(heroAsset, fit: BoxFit.contain),
                ),
                const SizedBox(height: AppTokens.spaceLg),
                Text(
                  s.prepareDeviceTitle,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Text(
                  s.isEs
                      ? 'Conecta el interruptor a la alimentación y mantén pulsado el botón físico GPIO0 durante 5 segundos hasta observar el patrón de parpadeo:'
                      : 'Power on the switch and press and hold the physical GPIO0 button for 5 seconds until the status LED matches this pattern:',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.4,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceLg),
          LedBlinkGuideCard(mode: widget.mode),
          const SizedBox(height: AppTokens.spaceLg),
          Container(
            decoration: BoxDecoration(
              color: p.cardSurface,
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              border: Border.all(color: p.dividerLine),
            ),
            child: Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              clipBehavior: Clip.antiAlias,
              child: CheckboxListTile(
                value: _ledConfirmed,
                activeColor: p.brandPrimary,
                onChanged: (v) => setState(() => _ledConfirmed = v ?? false),
                title: Text(
                  s.isEs
                      ? 'El indicador LED parpadea correctamente'
                      : 'The indicator LED is blinking properly',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppTokens.spaceXl),
          FilledButton(
            onPressed: _ledConfirmed ? _continueToCredentials : null,
            child: Text(s.startPairingCta),
          ),
        ],
      ),
    );
  }
}

