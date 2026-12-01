import 'package:flutter/material.dart';

import '../../application/controllers/provisioning_session_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/matter_setup_payload.dart';
import '../../domain/entities/provisioning_mode.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import 'provisioning_wizard_screen.dart';

/// Matter commissioning preparation and pairing screen.
class MatterCommissioningScreen extends StatelessWidget {
  const MatterCommissioningScreen({
    super.key,
    required this.payload,
    required this.sessionController,
    required this.fleetController,
    required this.onProvisioned,
  });

  final OnboardingPayload payload;
  final ProvisioningSessionController sessionController;
  final SwitchFleetController fleetController;
  final VoidCallback onProvisioned;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final matter = payload.matterPayload;

    return Scaffold(
      appBar: AppBar(title: Text(s.matterTitle)),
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
                Image.asset(
                  AppAssets.addMatterDevice,
                  height: 118,
                  fit: BoxFit.contain,
                ),
                const SizedBox(height: AppTokens.spaceMd),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Image.asset(AppAssets.matterLogo, width: 26, height: 26),
                    const SizedBox(width: AppTokens.spaceSm),
                    Text(
                      s.isEs
                          ? 'Dispositivo Matter detectado'
                          : 'Discovered Matter Device',
                      style: TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Text(
                  s.isEs
                      ? 'Vinculación puenteada hacia Wi-Fi de 2.4 GHz / Bluetooth (sin Border Router Thread/PASE nativo en esta versión).'
                      : 'Bridged commissioning onto 2.4 GHz Wi-Fi / Bluetooth (native Thread/PASE Border Router not included in this build).',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: p.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceLg),
          if (matter != null)
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceLg),
              decoration: BoxDecoration(
                color: p.cardSurface,
                borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                border: Border.all(color: p.dividerLine),
              ),
              child: Column(
                children: <Widget>[
                  _InfoRow(
                    label: s.isEs ? 'Fabricante' : 'Manufacturer ID',
                    value: '${matter.vendorId}',
                  ),
                  _InfoRow(
                    label: s.isEs ? 'Producto' : 'Product ID',
                    value: '${matter.productId}',
                  ),
                  _InfoRow(
                    label: s.isEs ? 'Código identificador' : 'Identifier',
                    value: '${matter.discriminator}',
                  ),
                  _InfoRow(
                    label: s.isEs ? 'PIN de configuración' : 'Setup PIN',
                    value: '${matter.setupPinCode}',
                  ),
                  _InfoRow(
                    label: s.isEs ? 'Métodos disponibles' : 'Available methods',
                    value: <String>[
                      if (matter.supportsBle) 'Bluetooth',
                      if (matter.supportsSoftAp) 'Wi-Fi',
                      if (matter.supportsOnNetworkMdns)
                        s.isEs ? 'Red local' : 'Local network',
                    ].join(' • '),
                  ),
                ],
              ),
            ),
          const SizedBox(height: AppTokens.spaceXl),
          FilledButton(
            onPressed: () {
              Navigator.of(context).pushReplacement(
                MaterialPageRoute<void>(
                  builder: (_) => ProvisioningWizardScreen(
                    mode: ProvisioningMode.quickPairingFused,
                    sessionController: sessionController,
                    fleetController: fleetController,
                    initialDeviceKey: payload.deviceKey,
                    initialWifiSsid: payload.wifiSsid,
                    initialWifiPassword: payload.wifiPassword,
                    onProvisioned: onProvisioned,
                  ),
                ),
              );
            },
            child: Text(
              s.isEs
                  ? 'Comisionar en WiFi 2.4GHz'
                  : 'Commission on 2.4GHz WiFi',
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(label, style: TextStyle(fontSize: 13, color: p.textSecondary)),
          Text(
            value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

