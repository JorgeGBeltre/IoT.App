import 'package:flutter/material.dart';

import '../../application/controllers/provisioning_session_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/provisioning_mode.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import 'device_introduce_screen.dart';

/// Device category catalog screen for `IoT.App`.
class AllDeviceCatalogScreen extends StatefulWidget {
  const AllDeviceCatalogScreen({
    super.key,
    required this.sessionController,
    required this.fleetController,
    required this.onProvisioned,
  });

  final ProvisioningSessionController sessionController;
  final SwitchFleetController fleetController;
  final VoidCallback onProvisioned;

  @override
  State<AllDeviceCatalogScreen> createState() => _AllDeviceCatalogScreenState();
}

class _AllDeviceCatalogScreenState extends State<AllDeviceCatalogScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    final categories = <({
      String title,
      String models,
      String asset,
      ProvisioningMode defaultMode,
    })>[
      (
        title: s.isEs ? 'Interruptores inteligentes' : 'Smart Switches',
        models: s.isEs
            ? 'Interruptores de pared y relés de 1 a 4 canales'
            : '1 to 4 channel wall switches and smart relays',
        asset: AppAssets.switchCategory,
        defaultMode: ProvisioningMode.quickPairingFused,
      ),
      (
        title: s.isEs ? 'Enchufes inteligentes' : 'Smart Plugs & Sockets',
        models: s.isEs
            ? 'Tomacorrientes con control remoto y medición'
            : 'Remote-controlled plugs & outlets',
        asset: AppAssets.socketCategory,
        defaultMode: ProvisioningMode.quickPairingFused,
      ),
      (
        title: s.isEs ? 'Disyuntores y relés DIN' : 'Smart Breakers & DIN Relays',
        models: s.isEs
            ? 'Interruptores para riel DIN y tableros eléctricos'
            : 'DIN-rail smart relays and circuit breakers',
        asset: AppAssets.catBreaker,
        defaultMode: ProvisioningMode.quickPairingFused,
      ),
      (
        title: s.isEs ? 'Medidores de energía' : 'Energy Meters',
        models: s.isEs
            ? 'Monitores de potencia, voltaje, corriente y consumo'
            : 'Active power, voltage, current, and consumption meters',
        asset: AppAssets.catAmmeter,
        defaultMode: ProvisioningMode.quickPairingFused,
      ),
      (
        title: s.isEs ? 'Bombillas inteligentes' : 'Smart Bulbs',
        models: s.isEs
            ? 'Iluminación regulable y multicolor'
            : 'Dimmable & tunable smart bulbs',
        asset: AppAssets.catBulb,
        defaultMode: ProvisioningMode.bleGattOnly,
      ),
      (
        title: s.isEs ? 'Tiras de iluminación' : 'Light Strips',
        models: s.isEs
            ? 'Tiras luminosas ambientales y decorativas'
            : 'Ambient & decorative light strips',
        asset: AppAssets.catLightStrip,
        defaultMode: ProvisioningMode.bleGattOnly,
      ),
      (
        title: s.isEs ? 'Control remoto universal' : 'Universal RF Hub',
        models: s.isEs
            ? 'Puente para mandos y sensores inalámbricos'
            : 'Hub for wireless remotes and sensors',
        asset: AppAssets.catRfBridge,
        defaultMode: ProvisioningMode.compatibleSoftAp,
      ),
      (
        title: s.isEs ? 'Central de hogar inteligente' : 'Smart Home Hub',
        models: s.isEs
            ? 'Puente concentrador para sensores y accesorios'
            : 'Central hub for sensors and accessories',
        asset: AppAssets.catZigbee,
        defaultMode: ProvisioningMode.quickPairingFused,
      ),
      (
        title: s.isEs ? 'Motores de cortina' : 'Curtain & Shutter Motors',
        models: s.isEs
            ? 'Automatización de persianas y cortinas'
            : 'Automated blinds and curtain motors',
        asset: AppAssets.catCurtain,
        defaultMode: ProvisioningMode.quickPairingFused,
      ),
      (
        title: s.isEs ? 'Ventilador inteligente' : 'Smart Ceiling Fan',
        models: s.isEs
            ? 'Controlador de ventilación e iluminación'
            : 'Ceiling fan & light controller',
        asset: AppAssets.catSmartFan,
        defaultMode: ProvisioningMode.soundWaveAcoustic,
      ),
    ];

    final filtered = categories.where((c) {
      if (_query.trim().isEmpty) return true;
      final q = _query.toLowerCase();
      return c.title.toLowerCase().contains(q) ||
          c.models.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(title: Text(s.allCategoriesTitle)),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.spaceLg,
              AppTokens.spaceSm,
              AppTokens.spaceLg,
              AppTokens.spaceMd,
            ),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: s.isEs
                    ? 'Buscar categoría o tipo de dispositivo...'
                    : 'Search category or device type...',
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.spaceLg,
                0,
                AppTokens.spaceLg,
                AppTokens.spaceXl,
              ),
              itemCount: filtered.length,
              separatorBuilder: (_, __) =>
                  const SizedBox(height: AppTokens.spaceMd),
              itemBuilder: (context, idx) {
                final item = filtered[idx];
                return Container(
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
                  child: Material(
                    type: MaterialType.transparency,
                    borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppTokens.spaceLg,
                        vertical: 8,
                      ),
                      leading: Container(
                        width: 48,
                        height: 48,
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: p.brandTintFill.withValues(
                            alpha: p.isDark ? 0.85 : 0.65,
                          ),
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusMd),
                        ),
                        child: Image.asset(item.asset, fit: BoxFit.contain),
                      ),
                      title: Text(
                        item.title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          item.models,
                          style:
                              TextStyle(fontSize: 12, color: p.textSecondary),
                        ),
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        color: p.textHint,
                      ),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => DeviceIntroduceScreen(
                              mode: item.defaultMode,
                              deviceCategoryName: item.title,
                              sessionController: widget.sessionController,
                              fleetController: widget.fleetController,
                              onProvisioned: widget.onProvisioned,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

