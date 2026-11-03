import 'package:flutter/material.dart';

import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/switch_device.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import 'power_statistics_screen.dart';
import 'schedule_timer_screen.dart';

/// Smart Center tab (`Tab 2` — Energy Dashboard, LAN Group
/// Relay Control, and Fleet-Wide Autonomous UTC Timer Overview).
class SmartCenterScreen extends StatelessWidget {
  const SmartCenterScreen({
    super.key,
    required this.fleetController,
  });

  final SwitchFleetController fleetController;

  Future<void> _setFleetState(
    BuildContext context,
    List<SwitchDevice> switches, {
    required bool turnOn,
  }) async {
    var count = 0;
    for (final sw in switches) {
      if (sw.hostIp.isEmpty) continue;
      if (sw.relayOn != turnOn) {
        final res = await fleetController.toggleRelay(sw);
        if (res.isOk) count++;
      }
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'LAN Group ${turnOn ? "ON" : "OFF"}: $count switch(es) updated.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return ListenableBuilder(
      listenable: fleetController,
      builder: (context, _) {
        final switches = fleetController.switches;
        double totalW = 0.0;
        double totalDayKwh = 0.0;
        double totalMonthKwh = 0.0;
        int meteredCount = 0;

        final allTimers = <(SwitchDevice, ScheduledTimer)>[];
        for (final sw in switches) {
          final t = sw.telemetry;
          if (t != null) {
            meteredCount++;
            totalW += t.activePowerW;
            totalDayKwh += t.dayKwh;
            totalMonthKwh += t.monthKwh;
          }
          for (final timer in sw.timers) {
            allTimers.add((sw, timer));
          }
        }

        return ListView(
          padding: const EdgeInsets.all(AppTokens.spaceLg),
          children: <Widget>[
            // 1. Fleet Energy Dashboard Hero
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
                          s.isEs
                              ? 'Panel de consumo eléctrico'
                              : 'Energy Consumption Overview',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.spaceLg),
                  Text(
                    '${totalW.toStringAsFixed(1)} W',
                    style: const TextStyle(
                      fontFamily: AppTokens.fontNumbers,
                      fontSize: 34,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.isEs
                        ? 'Hoy: ${totalDayKwh.toStringAsFixed(2)} kWh • Mes: ${totalMonthKwh.toStringAsFixed(2)} kWh • Medidores: $meteredCount'
                        : 'Today: ${totalDayKwh.toStringAsFixed(2)} kWh • Month: ${totalMonthKwh.toStringAsFixed(2)} kWh • Meters: $meteredCount',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: Colors.white.withValues(alpha: 0.92),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.spaceLg),

            // 2. Quick LAN Group Relay Control (`All ON` / `All OFF`)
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
                  Text(
                    s.isEs
                        ? 'Control general de encendido'
                        : 'Master Power Control',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceMd),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: switches.isEmpty
                              ? null
                              : () => _setFleetState(
                                    context,
                                    switches,
                                    turnOn: false,
                                  ),
                          icon: const Icon(Icons.power_off_rounded, size: 18),
                          label: Text(s.isEs ? 'Apagar todos' : 'All OFF'),
                        ),
                      ),
                      const SizedBox(width: AppTokens.spaceMd),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: switches.isEmpty
                              ? null
                              : () => _setFleetState(
                                    context,
                                    switches,
                                    turnOn: true,
                                  ),
                          icon: const Icon(Icons.power_rounded, size: 18),
                          label: Text(s.isEs ? 'Encender todos' : 'All ON'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.spaceLg),

            // 3. Per-Switch Power Consumption Cards -> Opens `PowerStatisticsScreen`
            if (switches.isNotEmpty) ...<Widget>[
              Text(
                s.powerStatsTitle,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: AppTokens.spaceSm),
              for (final sw in switches) ...<Widget>[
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
                        AppAssets.catAmmeter,
                        width: 32,
                        height: 32,
                      ),
                      title: Text(
                        sw.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        sw.telemetry != null
                            ? '${sw.telemetry!.activePowerW.toStringAsFixed(1)} W • ${sw.telemetry!.voltageV.toStringAsFixed(1)} V • ${sw.telemetry!.dayKwh.toStringAsFixed(2)} kWh'
                            : (s.isEs
                                ? 'Toca para ver detalles de consumo'
                                : 'Tap for energy details'),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => PowerStatisticsScreen(
                            deviceId: sw.deviceId,
                            fleetController: fleetController,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppTokens.spaceMd),
            ],

            // 4. Autonomous UTC Timers Summary -> Opens `ScheduleTimerScreen`
            Text(
              '${s.scheduleAction} UTC (${allTimers.length})',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            if (allTimers.isEmpty)
              Container(
                padding: const EdgeInsets.all(AppTokens.spaceLg),
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  border: Border.all(color: p.dividerLine),
                ),
                child: Text(
                  s.isEs
                      ? 'Sin temporizadores UTC activos en la flota.'
                      : 'No active autonomous UTC timers across your switches.',
                  style: TextStyle(fontSize: 13, color: p.textSecondary),
                ),
              )
            else
              for (final (sw, timer) in allTimers) ...<Widget>[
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
                        AppAssets.uiid32Cycle,
                        width: 28,
                        height: 28,
                      ),
                      title: Text(
                        '${sw.name} • ${timer.atExpression}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${timer.type.wireValue.toUpperCase()} -> ${timer.targetSwitchOn ? "ON" : "OFF"}',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ScheduleTimerScreen(
                            deviceId: sw.deviceId,
                            fleetController: fleetController,
                            initialType: timer.type,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
          ],
        );
      },
    );
  }
}

