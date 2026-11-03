import 'package:flutter/material.dart';

import '../../application/controllers/provisioning_session_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/discovered_candidate.dart';
import '../../domain/entities/provisioning_mode.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import '../widgets/led_blink_guide_card.dart';
import 'provisioning_wizard_screen.dart';

/// Proximity Bluetooth device discovery screen.
class BluetoothPairScreen extends StatefulWidget {
  const BluetoothPairScreen({
    super.key,
    required this.sessionController,
    required this.fleetController,
    required this.onProvisioned,
  });

  final ProvisioningSessionController sessionController;
  final SwitchFleetController fleetController;
  final VoidCallback onProvisioned;

  @override
  State<BluetoothPairScreen> createState() => _BluetoothPairScreenState();
}

class _BluetoothPairScreenState extends State<BluetoothPairScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.sessionController.scanBlePeripherals();
    });
  }

  void _openWifiStep([DiscoveredCandidate? selected]) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ProvisioningWizardScreen(
          mode: ProvisioningMode.bleGattOnly,
          preferredBleCandidate: selected,
          sessionController: widget.sessionController,
          fleetController: widget.fleetController,
          onProvisioned: widget.onProvisioned,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return ListenableBuilder(
      listenable: widget.sessionController,
      builder: (context, _) {
        final scanning = widget.sessionController.isScanningBleList;
        final candidates = widget.sessionController.bleCandidates;

        return Scaffold(
          appBar: AppBar(
            title: Text(s.blePairingTitle),
            actions: <Widget>[
              IconButton(
                tooltip: s.isEs ? 'Reescanear BLE' : 'Rescan BLE',
                onPressed: scanning
                    ? null
                    : widget.sessionController.scanBlePeripherals,
                icon: scanning
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: p.brandPrimary,
                        ),
                      )
                    : const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(AppTokens.spaceLg),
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
                      height: 140,
                      child: Image.asset(
                        AppAssets.bleGuidance,
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                    Text(
                      s.isEs
                          ? 'Buscando dispositivos cercanos en modo emparejamiento por Bluetooth.'
                          : 'Searching for nearby devices in Bluetooth pairing mode.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: p.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              const LedBlinkGuideCard(mode: ProvisioningMode.bleGattOnly),
              const SizedBox(height: AppTokens.spaceLg),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    s.isEs
                        ? 'Periféricos detectados (${candidates.length})'
                        : 'Discovered Peripherals (${candidates.length})',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  if (scanning)
                    Text(
                      s.isEs ? 'Buscando...' : 'Scanning...',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: p.brandPrimary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceSm),
              if (candidates.isEmpty)
                Container(
                  padding: const EdgeInsets.all(AppTokens.spaceXl),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                    border: Border.all(color: p.dividerLine),
                  ),
                  child: Column(
                    children: <Widget>[
                      Image.asset(
                        AppAssets.fuseBleDevice,
                        width: 44,
                        height: 44,
                      ),
                      const SizedBox(height: AppTokens.spaceSm),
                      Text(
                        scanning
                            ? (s.isEs
                                ? 'Escaneando anuncios BLE cercanos...'
                                : 'Scanning nearby BLE advertisements...')
                            : (s.isEs
                                ? 'Aún no se detectaron anuncios BLE. Puedes reescanear o pasar al siguiente paso para escanear durante el emparejamiento.'
                                : 'No BLE peripherals detected yet. Rescan or continue to scan during pairing.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: p.textSecondary),
                      ),
                    ],
                  ),
                )
              else
                for (final c in candidates) ...<Widget>[
                  Container(
                    margin: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                    decoration: BoxDecoration(
                      color: p.cardSurface,
                      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                      border: Border.all(color: p.dividerLine),
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        leading: Image.asset(
                          AppAssets.fuseBleDevice,
                          width: 34,
                          height: 34,
                        ),
                        title: Text(
                          c.displayName,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          c.rssi != null
                              ? (s.isEs
                                  ? 'Señal cercana (${c.rssi} dBm)'
                                  : 'Nearby signal (${c.rssi} dBm)')
                              : (s.isEs ? 'Listo para vincular' : 'Ready to pair'),
                          style:
                              TextStyle(fontSize: 12, color: p.textSecondary),
                        ),
                        trailing: Icon(
                          Icons.chevron_right_rounded,
                          color: p.brandPrimary,
                        ),
                        onTap: () => _openWifiStep(c),
                      ),
                    ),
                  ),
                ],
              const SizedBox(height: AppTokens.spaceXl),
              FilledButton(
                onPressed: () => _openWifiStep(),
                child: Text(
                  s.isEs
                      ? 'Seleccionar WiFi 2.4GHz'
                      : 'Continue to 2.4GHz WiFi',
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

