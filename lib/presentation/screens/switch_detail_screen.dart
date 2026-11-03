import 'package:flutter/material.dart';

import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/switch_device.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import '../widgets/power_telemetry_strip.dart';
import 'device_settings_screen.dart';
import 'power_statistics_screen.dart';
import 'schedule_timer_screen.dart';

/// Smart switch detail & control screen with central ON/OFF power stage,
/// live energy metrics strip, 4-action bottom dock, and settings menu.
class SwitchDetailScreen extends StatelessWidget {
  const SwitchDetailScreen({
    super.key,
    required this.deviceId,
    required this.fleetController,
  });

  final String deviceId;
  final SwitchFleetController fleetController;

  void _openTimers(BuildContext context, TimerRepeatType type) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ScheduleTimerScreen(
          deviceId: deviceId,
          fleetController: fleetController,
          initialType: type,
        ),
      ),
    );
  }

  void _openPowerStats(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PowerStatisticsScreen(
          deviceId: deviceId,
          fleetController: fleetController,
        ),
      ),
    );
  }

  void _openSettings(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DeviceSettingsScreen(
          deviceId: deviceId,
          fleetController: fleetController,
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
        final device = fleetController.findById(deviceId);
        if (device == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Switch Removed')),
            body: const Center(
              child: Text('This switch is no longer in the vault.'),
            ),
          );
        }

        final isBusy = fleetController.isBusy(device.deviceId);

        return Scaffold(
          appBar: AppBar(
            title: Column(
              children: <Widget>[
                Text(device.name),
                Text(
                  '${device.room.isNotEmpty ? "${device.room} • " : ""}${device.onlineLan ? (s.isEs ? "En línea" : "Online") : (s.isEs ? "Sin conexión" : "Offline")}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: p.brandPrimary,
                  ),
                ),
              ],
            ),
            actions: <Widget>[
              IconButton(
                tooltip: s.isEs ? 'Actualizar estado' : 'Refresh status',
                onPressed: () => fleetController.refreshDevice(device),
                icon: const Icon(Icons.refresh_rounded),
              ),
              IconButton(
                tooltip: s.deviceSettingsTitle,
                onPressed: () => _openSettings(context),
                icon: const Icon(Icons.more_horiz_rounded),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            children: <Widget>[
              // 1. Central Power Stage (`detail_on.png` / `detail_off.png`)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.spaceXl,
                  vertical: AppTokens.space2xl,
                ),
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
                    Semantics(
                      button: true,
                      toggled: device.relayOn,
                      label: s.tapToToggleHint,
                      child: GestureDetector(
                        onTap: isBusy
                            ? null
                            : () async {
                                final res =
                                    await fleetController.toggleRelay(device);
                                if (!context.mounted) return;
                                res.fold(
                                  onOk: (_) {},
                                  onErr: (f) => ScaffoldMessenger.of(context)
                                      .showSnackBar(
                                    SnackBar(content: Text(f.toString())),
                                  ),
                                );
                              },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          width: 204,
                          height: 204,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: device.relayOn
                                ? p.brandTintFill
                                : p.elevatedInput,
                            boxShadow: device.relayOn
                                ? <BoxShadow>[
                                    BoxShadow(
                                      color: p.brandPrimary
                                          .withValues(alpha: 0.30),
                                      blurRadius: 28,
                                      spreadRadius: 4,
                                    ),
                                  ]
                                : const <BoxShadow>[],
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: <Widget>[
                              Image.asset(
                                device.relayOn
                                    ? AppAssets.uiid32DetailOn
                                    : AppAssets.uiid32DetailOff,
                                width: 170,
                                height: 170,
                                fit: BoxFit.contain,
                              ),
                              if (isBusy)
                                CircularProgressIndicator(
                                  strokeWidth: 3,
                                  color: p.brandPrimary,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceLg),
                    Text(
                      device.relayOn ? s.relayOnLabel : s.relayOffLabel,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                        color:
                            device.relayOn ? p.brandPrimary : p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${device.model} • v${device.firmwareVersion}${device.rssiDbm != null ? " • ${device.rssiDbm} dBm" : ""}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      s.tapToToggleHint,
                      style: TextStyle(fontSize: 12, color: p.textHint),
                    ),
                    const SizedBox(height: AppTokens.spaceXl),
                    InkWell(
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      onTap: () => _openPowerStats(context),
                      child: PowerTelemetryStrip(
                        telemetry: device.telemetry ??
                            const PowerTelemetry(
                              voltageV: 0.0,
                              currentA: 0.0,
                              activePowerW: 0.0,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),

              // 2. 4-Action Pill Dock (`Schedule`, `Timer`, `Loop Timer`, `Inching`)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.spaceMd,
                  vertical: AppTokens.spaceMd,
                ),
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
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: <Widget>[
                    _ActionDockButton(
                      icon: Icons.calendar_month_rounded,
                      label: s.scheduleAction,
                      active: device.timers.any(
                        (t) => t.type == TimerRepeatType.repeat && t.enabled,
                      ),
                      onTap: () => _openTimers(context, TimerRepeatType.repeat),
                    ),
                    _ActionDockButton(
                      icon: Icons.timer_outlined,
                      label: s.timerAction,
                      active: device.timers.any(
                        (t) => t.type == TimerRepeatType.once && t.enabled,
                      ),
                      onTap: () => _openTimers(context, TimerRepeatType.once),
                    ),
                    _ActionDockButton(
                      assetPath: AppAssets.uiid32Cycle,
                      label: s.loopTimerAction,
                      active: device.timers.any(
                        (t) => t.type == TimerRepeatType.duration && t.enabled,
                      ),
                      onTap: () =>
                          _openTimers(context, TimerRepeatType.duration),
                    ),
                    _ActionDockButton(
                      icon: Icons.bolt_outlined,
                      label: s.inchingAction,
                      active: device.pulse.enabled,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => InchingSettingsScreen(
                            deviceId: device.deviceId,
                            fleetController: fleetController,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.spaceLg),

              // 3. Quick Navigation Rows into Dedicated Sub-Views
              Container(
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
                  child: Column(
                    children: <Widget>[
                      ListTile(
                        leading: Image.asset(
                          AppAssets.uiid32PowerStats,
                          width: 24,
                          height: 24,
                        ),
                        title: Text(
                          s.powerStatsTitle,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          s.isEs
                              ? 'Potencia, voltaje, corriente y consumo acumulado'
                              : 'Power, voltage, current, and energy usage',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _openPowerStats(context),
                      ),
                      Divider(color: p.dividerLine, height: 1),
                      ListTile(
                        leading: Image.asset(
                          device.startupMode == StartupMode.on
                              ? AppAssets.startupSwitchOn
                              : AppAssets.startupSwitchOff,
                          width: 24,
                          height: 24,
                        ),
                        title: Text(
                          s.powerOnStateTitle,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle:
                            Text(device.startupMode.wireValue.toUpperCase()),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => PowerOnStateScreen(
                              deviceId: device.deviceId,
                              fleetController: fleetController,
                            ),
                          ),
                        ),
                      ),
                      Divider(color: p.dividerLine, height: 1),
                      ListTile(
                        leading: Image.asset(
                          AppAssets.deviceSettingLan,
                          width: 24,
                          height: 24,
                        ),
                        title: Text(
                          s.deviceSettingsTitle,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          s.isEs
                              ? 'Indicador luminoso, Wi-Fi, habitación y actualización'
                              : 'Status light, Wi-Fi, room, and software update',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _openSettings(context),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ActionDockButton extends StatelessWidget {
  const _ActionDockButton({
    required this.label,
    required this.onTap,
    this.icon,
    this.assetPath,
    this.active = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final String? assetPath;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final fg = active ? p.brandPrimary : p.textSecondary;

    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: active ? p.brandTintFill : p.elevatedInput,
                ),
                child: assetPath != null
                    ? Image.asset(assetPath!, fit: BoxFit.contain)
                    : Icon(icon, size: 20, color: fg),
              ),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
