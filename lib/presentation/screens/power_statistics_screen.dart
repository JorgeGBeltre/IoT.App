import 'package:flutter/material.dart';

import '../../application/controllers/platform_fleet_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/switch_device.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';

/// Power consumption & real-time electrical metrics screen.
class PowerStatisticsScreen extends StatelessWidget {
  const PowerStatisticsScreen({
    super.key,
    required this.deviceId,
    this.fleetController,
    this.platformFleetController,
    this.platformDeviceId,
  });

  final String deviceId;
  final SwitchFleetController? fleetController;
  final PlatformFleetController? platformFleetController;
  final String? platformDeviceId;

  static const double _maxRatedWatts = 3500.0; // 16A @ 220V rated switch limit

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final listenables = <Listenable>[
      if (fleetController != null) fleetController!,
      if (platformFleetController != null) platformFleetController!,
    ];

    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) {
        final platformDev = platformFleetController?.findById(
          platformDeviceId ?? deviceId,
        );
        final device =
            platformDev?.toSwitchDevice() ?? fleetController?.findById(deviceId);
        if (device == null) {
          return Scaffold(
            appBar: AppBar(title: Text(s.powerStatsTitle)),
            body: Center(
              child: Text(
                s.isEs ? 'Interruptor no disponible.' : 'Switch not found.',
              ),
            ),
          );
        }

        final telemetry = device.telemetry ??
            const PowerTelemetry(
              voltageV: 0.0,
              currentA: 0.0,
              activePowerW: 0.0,
            );
        final apparentVa = telemetry.voltageV * telemetry.currentA;
        final powerFactor = apparentVa > 0.5
            ? (telemetry.activePowerW / apparentVa).clamp(0.0, 1.0)
            : 1.0;
        final loadRatio =
            (telemetry.activePowerW / _maxRatedWatts).clamp(0.0, 1.0);
        final isBusy = (platformDev != null &&
                (platformFleetController?.isBusy(platformDev.id) ?? false)) ||
            (fleetController?.isBusy(device.deviceId) ?? false);

        return Scaffold(
          appBar: AppBar(
            title: Text(s.powerStatsTitle),
            actions: <Widget>[
              IconButton(
                tooltip: s.isEs ? 'Actualizar lecturas' : 'Refresh readings',
                onPressed: isBusy
                    ? null
                    : () {
                        if (platformDev != null &&
                            platformFleetController != null) {
                          platformFleetController!
                              .refreshSwitchState(platformDev);
                        } else {
                          fleetController?.refreshDevice(device);
                        }
                      },
                icon: isBusy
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
              // 1. Brand Gradient Live Active Power Hero
              Container(
                padding: const EdgeInsets.all(AppTokens.spaceXl),
                decoration: BoxDecoration(
                  gradient: p.brandGradient,
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  boxShadow: p.cardShadows,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Image.asset(
                          AppAssets.uiid32PowerStats,
                          width: 26,
                          height: 26,
                          color: Colors.white,
                        ),
                        const SizedBox(width: AppTokens.spaceSm),
                        Expanded(
                          child: Text(
                            '${device.name} • ${s.isEs ? "Consumo en vivo" : "Live consumption"}',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.spaceLg),
                    Text(
                      '${telemetry.activePowerW.toStringAsFixed(1)} W',
                      style: const TextStyle(
                        fontFamily: AppTokens.fontNumbers,
                        fontSize: 38,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        fontFeatures: <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      s.isEs
                          ? 'Carga nominal: ${(loadRatio * 100).toStringAsFixed(1)}% de 3500 W (16 A máx.)'
                          : 'Rated load: ${(loadRatio * 100).toStringAsFixed(1)}% of 3500 W (16 A max)',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Colors.white.withValues(alpha: 0.92),
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    ClipRRect(
                      borderRadius:
                          BorderRadius.circular(AppTokens.radiusPill),
                      child: LinearProgressIndicator(
                        value: loadRatio,
                        minHeight: 7,
                        backgroundColor: Colors.white.withValues(alpha: 0.25),
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.spaceLg),

              // 2. Accumulated kWh Cards (`Today` & `Current Month`)
              Row(
                children: <Widget>[
                  Expanded(
                    child: _StatCard(
                      label: s.todayEnergyLabel,
                      value: telemetry.dayKwh.toStringAsFixed(2),
                      unit: 'kWh',
                      accentColor: p.brandPrimary,
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceMd),
                  Expanded(
                    child: _StatCard(
                      label: s.isEs ? 'Consumo mensual' : 'Month Energy',
                      value: telemetry.monthKwh.toStringAsFixed(2),
                      unit: 'kWh',
                      accentColor: p.statusOnline,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceLg),

              // 3. Instantaneous Electrical Parameters (`V`, `A`, `VA`, `PF`)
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Image.asset(AppAssets.catAmmeter, width: 28, height: 28),
                        const SizedBox(width: AppTokens.spaceSm),
                        Text(
                          s.isEs
                              ? 'Parámetros eléctricos en tiempo real'
                              : 'Real-Time Electrical Telemetry',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    _ElectricalRow(
                      label: s.voltageLabel,
                      value: '${telemetry.voltageV.toStringAsFixed(1)} V',
                    ),
                    Divider(color: p.dividerLine),
                    _ElectricalRow(
                      label: s.currentLabel,
                      value: '${telemetry.currentA.toStringAsFixed(3)} A',
                    ),
                    Divider(color: p.dividerLine),
                    _ElectricalRow(
                      label: s.isEs ? 'Potencia aparente' : 'Apparent Power',
                      value: '${apparentVa.toStringAsFixed(1)} VA',
                    ),
                    Divider(color: p.dividerLine),
                    _ElectricalRow(
                      label: s.isEs ? 'Factor de potencia' : 'Power Factor',
                      value: powerFactor.toStringAsFixed(2),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.unit,
    required this.accentColor,
  });

  final String label;
  final String value;
  final String unit;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Container(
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          RichText(
            text: TextSpan(
              children: <InlineSpan>[
                TextSpan(
                  text: value,
                  style: TextStyle(
                    fontFamily: AppTokens.fontNumbers,
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: accentColor,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                TextSpan(
                  text: ' $unit',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ElectricalRow extends StatelessWidget {
  const _ElectricalRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(fontSize: 13.5, color: p.textSecondary),
          ),
          Text(
            value,
            style: TextStyle(
              fontFamily: AppTokens.fontNumbers,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

