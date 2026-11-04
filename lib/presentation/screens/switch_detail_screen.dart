import 'package:flutter/material.dart';

import '../../application/controllers/platform_fleet_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/platform_device.dart';
import '../../domain/entities/switch_device.dart';
import '../../infrastructure/provisioning/provisioning_manager.dart';
import '../l10n/app_strings.dart';
import '../l10n/presentation_labels.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import '../widgets/power_telemetry_strip.dart';
import 'device_settings_screen.dart';
import 'power_statistics_screen.dart';
import 'schedule_timer_screen.dart';

/// Official full-featured Smart Switch control screen unifying Cloud (`IoT.Api`
/// + SignalR + MQTT) and local LAN (`:8081/zeroconf/*`) in a single view:
/// - Tactile central ON/OFF power stage (1..4 channels)
/// - Live electrical telemetry strip & energy statistics
/// - 4-Action Dock (`Programación`, `Temporizador`, `Ciclo`, `Pulso`)
/// - Quick hardware controls (`Estado al energizar`, `Modo pulso`, `LED de red`)
/// - Full `DeviceSettingsScreen` (`Nombre y espacio`, `Wi-Fi`, `OTA`, `Desvincular`)
class SwitchDetailScreen extends StatelessWidget {
  const SwitchDetailScreen({
    super.key,
    required this.deviceId,
    this.fleetController,
    this.platformFleetController,
    this.platformDeviceId,
    this.provisioningManager,
  });

  final String deviceId;
  final SwitchFleetController? fleetController;
  final PlatformFleetController? platformFleetController;
  final String? platformDeviceId;
  final ProvisioningManager? provisioningManager;

  void _openTimers(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev,
    TimerRepeatType type,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ScheduleTimerScreen(
          deviceId: device.deviceId,
          fleetController: fleetController,
          platformFleetController: platformFleetController,
          platformDeviceId: platformDev?.id,
          initialType: type,
        ),
      ),
    );
  }

  void _openPowerStats(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PowerStatisticsScreen(
          deviceId: device.deviceId,
          fleetController: fleetController,
          platformFleetController: platformFleetController,
          platformDeviceId: platformDev?.id,
        ),
      ),
    );
  }

  void _openSettings(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DeviceSettingsScreen(
          deviceId: device.deviceId,
          fleetController: fleetController,
          platformFleetController: platformFleetController,
          platformDeviceId: platformDev?.id,
          provisioningManager: provisioningManager,
        ),
      ),
    );
  }

  Future<void> _showEditIdentityDialog(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev,
  ) async {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final rooms = platformFleetController?.availableRooms ??
        fleetController?.availableRooms ??
        SwitchFleetController.defaultRooms;

    final result = await showDialog<({String name, String room})>(
      context: context,
      builder: (_) => _EditSwitchIdentityDialog(
        initialName: device.name,
        initialRoom: device.room,
        rooms: rooms,
        isEs: s.isEs,
        cardColor: p.cardSurface,
      ),
    );

    if (result == null || result.name.isEmpty) return;

    if (platformDev != null && platformFleetController != null) {
      await platformFleetController!.renameAndMoveRoom(
        platformDev,
        name: result.name,
        room: result.room,
      );
    } else if (fleetController != null) {
      await fleetController!.renameAndAssignRoom(
        device,
        name: result.name,
        room: result.room,
      );
    }
  }

  Future<void> _confirmUnbind(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev,
  ) async {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.cardSurface,
        title: Text(s.isEs ? 'Desvincular equipo' : 'Unlink Device'),
        content: Text(
          s.isEs
              ? '¿Deseas desvincular "${device.name}" de tu cuenta? Podrás volver a agregarlo en cualquier momento.'
              : 'Do you want to unlink "${device.name}" from your account? You can add it again anytime.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            key: const Key('device_detail_confirm_unbind_btn'),
            style: FilledButton.styleFrom(backgroundColor: p.statusDanger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.isEs ? 'Desvincular' : 'Unlink'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    if (platformDev != null && platformFleetController != null) {
      final res = await platformFleetController!.unbindDevice(platformDev);
      if (res.isOk && context.mounted) {
        Navigator.of(context).pop();
      }
      return;
    }

    await fleetController?.removeSwitch(device.deviceId);
    if (context.mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _toggleChannel(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev,
    int channel,
  ) async {
    final lang = UiPreferencesScope.of(context).language;
    if (platformDev != null && platformFleetController != null) {
      final res = await platformFleetController!.toggleSwitchChannel(
        platformDev,
        channel: channel,
      );
      if (!context.mounted) return;
      res.fold(
        onOk: (_) {},
        onErr: (f) => ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              PresentationLabels.sanitizeUserFacingError(
                f.toString(),
                language: lang,
              ),
            ),
          ),
        ),
      );
      return;
    }

    if (fleetController != null) {
      final res = await fleetController!.toggleRelay(device);
      if (!context.mounted) return;
      res.fold(
        onOk: (_) {},
        onErr: (f) => ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              PresentationLabels.sanitizeUserFacingError(
                f.toString(),
                language: lang,
              ),
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final uiPrefs = UiPreferencesScope.of(context);
    final s = uiPrefs.strings;
    final lang = uiPrefs.language;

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
        final localDev = fleetController?.findById(
          platformDev?.chipId.isNotEmpty == true
              ? platformDev!.chipId
              : deviceId,
        );
        final enrichedPlatform = (platformDev != null &&
                localDev != null &&
                platformDev.localSwitch == null)
            ? platformDev.copyWith(localSwitch: localDev)
            : platformDev;

        final device = enrichedPlatform?.toSwitchDevice() ?? localDev;
        if (device == null) {
          return Scaffold(
            backgroundColor: p.pageBg,
            appBar: AppBar(),
            body: Center(
              child: Text(
                s.isEs
                    ? 'Este interruptor ya no está vinculado.'
                    : 'This switch is no longer available.',
                style: TextStyle(color: p.textSecondary),
              ),
            ),
          );
        }

        final isBusy = (enrichedPlatform != null &&
                (platformFleetController?.isBusy(enrichedPlatform.id) ??
                    false)) ||
            (fleetController?.isBusy(device.deviceId) ?? false);

        final isOnlineCloud = enrichedPlatform?.isOnline ?? false;
        final isOnlineAny = isOnlineCloud || device.onlineLan;
        final channelCount = enrichedPlatform?.channelCount ?? 1;
        final isPrimaryOn = enrichedPlatform != null
            ? enrichedPlatform.isChannelOn(1)
            : device.relayOn;

        final statusText = device.onlineLan && isOnlineCloud
            ? (s.isEs ? 'En línea • Red local' : 'Online • Local LAN')
            : device.onlineLan
                ? (s.isEs ? 'En línea (Red local)' : 'Online (LAN)')
                : isOnlineCloud
                    ? PresentationLabels.formatOperationalStatus(
                        enrichedPlatform!.operationalStatus,
                        language: lang,
                      )
                    : (s.isEs ? 'Sin conexión' : 'Offline');

        final secondaryMeta = enrichedPlatform?.lastCommunication != null
            ? PresentationLabels.formatRelativeUpdate(
                enrichedPlatform!.lastCommunication,
                language: lang,
              )
            : (device.rssiDbm != null ? '${device.rssiDbm} dBm' : null);

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(
            titleSpacing: 4,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  device.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isOnlineAny ? p.statusOnline : p.textHint,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color:
                              isOnlineAny ? p.statusOnline : p.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            actions: <Widget>[
              IconButton(
                key: const Key('device_detail_edit_btn'),
                tooltip: s.isEs ? 'Editar nombre y espacio' : 'Edit name & room',
                onPressed: isBusy
                    ? null
                    : () => _showEditIdentityDialog(
                          context,
                          device,
                          enrichedPlatform,
                        ),
                icon: Icon(
                  Icons.edit_outlined,
                  size: 20,
                  color: p.textSecondary,
                ),
              ),
              IconButton(
                tooltip: s.isEs ? 'Actualizar estado' : 'Refresh status',
                onPressed: isBusy
                    ? null
                    : () {
                        if (enrichedPlatform != null &&
                            platformFleetController != null) {
                          platformFleetController!
                              .refreshSwitchState(enrichedPlatform);
                        } else {
                          fleetController?.refreshDevice(device);
                        }
                      },
                icon: Icon(
                  Icons.refresh_rounded,
                  size: 20,
                  color: p.textSecondary,
                ),
              ),
              IconButton(
                tooltip: s.deviceSettingsTitle,
                onPressed: () =>
                    _openSettings(context, device, enrichedPlatform),
                icon: Icon(
                  Icons.tune_rounded,
                  size: 20,
                  color: p.textPrimary,
                ),
              ),
              IconButton(
                key: const Key('device_detail_unbind_btn'),
                tooltip: s.isEs ? 'Desvincular equipo' : 'Unlink device',
                onPressed: isBusy
                    ? null
                    : () => _confirmUnbind(context, device, enrichedPlatform),
                icon: Icon(
                  Icons.link_off_rounded,
                  size: 20,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.spaceLg,
              AppTokens.spaceSm,
              AppTokens.spaceLg,
              AppTokens.space2xl,
            ),
            children: <Widget>[
              // 1. Hero Power Control Stage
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
                    // Context metadata strip (Room + Last Seen / Signal)
                    Row(
                      children: <Widget>[
                        InkWell(
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusPill),
                          onTap: isBusy
                              ? null
                              : () => _showEditIdentityDialog(
                                    context,
                                    device,
                                    enrichedPlatform,
                                  ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: p.elevatedInput,
                              borderRadius:
                                  BorderRadius.circular(AppTokens.radiusPill),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  Icons.meeting_room_outlined,
                                  size: 14,
                                  color: p.brandPrimary,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  device.room.isNotEmpty
                                      ? device.room
                                      : (s.isEs
                                          ? 'Asignar espacio'
                                          : 'Assign room'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (secondaryMeta != null)
                          Text(
                            secondaryMeta,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: p.textSecondary,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.spaceXl),

                    if (channelCount <= 1) ...<Widget>[
                      Semantics(
                        button: true,
                        toggled: isPrimaryOn,
                        label: s.tapToToggleHint,
                        child: GestureDetector(
                          key: const Key('switch_detail_channel_1_btn'),
                          onTap: isBusy
                              ? null
                              : () => _toggleChannel(
                                    context,
                                    device,
                                    enrichedPlatform,
                                    1,
                                  ),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            width: 220,
                            height: 220,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isPrimaryOn
                                  ? p.brandTintFill.withValues(
                                      alpha: p.isDark ? 0.65 : 0.85,
                                    )
                                  : p.elevatedInput,
                              border: Border.all(
                                color: isPrimaryOn
                                    ? p.brandPrimary.withValues(alpha: 0.45)
                                    : p.dividerLine,
                                width: 1.5,
                              ),
                              boxShadow: isPrimaryOn
                                  ? <BoxShadow>[
                                      BoxShadow(
                                        color: p.brandPrimary
                                            .withValues(alpha: 0.24),
                                        blurRadius: 32,
                                        spreadRadius: 3,
                                      ),
                                    ]
                                  : const <BoxShadow>[],
                            ),
                            child: Stack(
                              alignment: Alignment.center,
                              children: <Widget>[
                                Image.asset(
                                  isPrimaryOn
                                      ? AppAssets.uiid32DetailOn
                                      : AppAssets.uiid32DetailOff,
                                  width: 174,
                                  height: 174,
                                  fit: BoxFit.contain,
                                ),
                                if (isBusy)
                                  SizedBox(
                                    width: 186,
                                    height: 186,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.8,
                                      color: p.brandPrimary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceLg),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: isPrimaryOn
                              ? p.brandTintFill
                              : p.elevatedInput,
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusPill),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isPrimaryOn
                                    ? p.brandPrimary
                                    : p.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 7),
                            Text(
                              isPrimaryOn ? s.relayOnLabel : s.relayOffLabel,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                                color: isPrimaryOn
                                    ? p.brandPrimary
                                    : p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        isPrimaryOn
                            ? (s.isEs
                                ? 'Toca el botón central para apagar'
                                : 'Tap center button to turn OFF')
                            : (s.isEs
                                ? 'Toca el botón central para encender'
                                : 'Tap center button to turn ON'),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: p.textSecondary,
                        ),
                      ),
                    ] else ...<Widget>[
                      Wrap(
                        spacing: AppTokens.spaceMd,
                        runSpacing: AppTokens.spaceMd,
                        children: List<Widget>.generate(channelCount, (idx) {
                          final ch = idx + 1;
                          final chOn =
                              enrichedPlatform?.isChannelOn(ch) ?? false;
                          return _MultiChannelPowerTile(
                            key: Key('switch_detail_channel_${ch}_btn'),
                            channelNumber: ch,
                            isOn: chOn,
                            busy: isBusy,
                            isEs: s.isEs,
                            onTap: () => _toggleChannel(
                              context,
                              device,
                              enrichedPlatform,
                              ch,
                            ),
                          );
                        }),
                      ),
                    ],

                    const SizedBox(height: AppTokens.spaceXl),
                    InkWell(
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      onTap: () =>
                          _openPowerStats(context, device, enrichedPlatform),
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
                  horizontal: AppTokens.spaceSm,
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
                  children: <Widget>[
                    _ActionDockButton(
                      icon: Icons.calendar_month_rounded,
                      label: s.scheduleAction,
                      active: device.timers.any(
                        (t) => t.type == TimerRepeatType.repeat && t.enabled,
                      ),
                      onTap: () => _openTimers(
                        context,
                        device,
                        enrichedPlatform,
                        TimerRepeatType.repeat,
                      ),
                    ),
                    _ActionDockButton(
                      icon: Icons.timer_outlined,
                      label: s.timerAction,
                      active: device.timers.any(
                        (t) => t.type == TimerRepeatType.once && t.enabled,
                      ),
                      onTap: () => _openTimers(
                        context,
                        device,
                        enrichedPlatform,
                        TimerRepeatType.once,
                      ),
                    ),
                    _ActionDockButton(
                      assetPath: AppAssets.uiid32Cycle,
                      label: s.loopTimerAction,
                      active: device.timers.any(
                        (t) => t.type == TimerRepeatType.duration && t.enabled,
                      ),
                      onTap: () => _openTimers(
                        context,
                        device,
                        enrichedPlatform,
                        TimerRepeatType.duration,
                      ),
                    ),
                    _ActionDockButton(
                      icon: Icons.bolt_rounded,
                      label: s.inchingAction,
                      active: device.pulse.enabled,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => InchingSettingsScreen(
                            deviceId: device.deviceId,
                            fleetController: fleetController,
                            platformFleetController: platformFleetController,
                            platformDeviceId: enrichedPlatform?.id,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.spaceLg),

              // 3. Quick Hardware & Configuration Group
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 8),
                child: Text(
                  s.isEs ? 'FUNCIONES Y AJUSTES' : 'CONTROLS & SETTINGS',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: p.textSecondary,
                  ),
                ),
              ),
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
                        leading: _QuickRowIcon(
                          child: Image.asset(
                            device.startupMode == StartupMode.on
                                ? AppAssets.startupSwitchOn
                                : AppAssets.startupSwitchOff,
                            width: 22,
                            height: 22,
                          ),
                        ),
                        title: Text(
                          s.powerOnStateTitle,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          formatStartupModeDescription(
                            device.startupMode,
                            isEs: s.isEs,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            _TrailingStateChip(
                              label: formatStartupModeLabel(
                                device.startupMode,
                                isEs: s.isEs,
                              ),
                              active: device.startupMode != StartupMode.off,
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right_rounded),
                          ],
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => PowerOnStateScreen(
                              deviceId: device.deviceId,
                              fleetController: fleetController,
                              platformFleetController: platformFleetController,
                              platformDeviceId: enrichedPlatform?.id,
                            ),
                          ),
                        ),
                      ),
                      Divider(color: p.dividerLine, height: 1),
                      ListTile(
                        leading: _QuickRowIcon(
                          child: Icon(
                            Icons.bolt_rounded,
                            size: 20,
                            color: p.brandPrimary,
                          ),
                        ),
                        title: Text(
                          s.inchingTitle,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          s.isEs
                              ? 'Apagado automático temporizado'
                              : 'Timed automatic turn-off',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            _TrailingStateChip(
                              label: device.pulse.enabled
                                  ? '${(device.pulse.widthMs / 1000).toStringAsFixed(1)} s'
                                  : (s.isEs ? 'Inactivo' : 'Off'),
                              active: device.pulse.enabled,
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right_rounded),
                          ],
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => InchingSettingsScreen(
                              deviceId: device.deviceId,
                              fleetController: fleetController,
                              platformFleetController: platformFleetController,
                              platformDeviceId: enrichedPlatform?.id,
                            ),
                          ),
                        ),
                      ),
                      Divider(color: p.dividerLine, height: 1),
                      SwitchListTile.adaptive(
                        secondary: _QuickRowIcon(
                          child: Icon(
                            Icons.lightbulb_outline_rounded,
                            size: 20,
                            color: p.brandPrimary,
                          ),
                        ),
                        title: Text(
                          s.networkIndicatorTitle,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          s.isEs
                              ? 'Luz indicadora de conexión en el equipo'
                              : 'Connection indicator LED on device',
                        ),
                        value: device.sledOnline,
                        onChanged: isBusy
                            ? null
                            : (val) async {
                                if (enrichedPlatform != null &&
                                    platformFleetController != null) {
                                  await platformFleetController!
                                      .setSwitchStatusLed(
                                    enrichedPlatform,
                                    enabled: val,
                                  );
                                } else {
                                  await fleetController?.setStatusLed(
                                    device,
                                    enabled: val,
                                  );
                                }
                              },
                      ),
                      Divider(color: p.dividerLine, height: 1),
                      ListTile(
                        leading: _QuickRowIcon(
                          child: Image.asset(
                            AppAssets.uiid32PowerStats,
                            width: 20,
                            height: 20,
                          ),
                        ),
                        title: Text(
                          s.powerStatsTitle,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          s.isEs
                              ? 'Potencia, voltaje, corriente e historial'
                              : 'Power, voltage, current & energy usage',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _openPowerStats(
                          context,
                          device,
                          enrichedPlatform,
                        ),
                      ),
                      Divider(color: p.dividerLine, height: 1),
                      ListTile(
                        leading: _QuickRowIcon(
                          child: Image.asset(
                            AppAssets.deviceSettingLan,
                            width: 21,
                            height: 21,
                          ),
                        ),
                        title: Text(
                          s.deviceSettingsTitle,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          s.isEs
                              ? 'Nombre, espacio, Wi-Fi, firmware y cuenta'
                              : 'Name, room, Wi-Fi, firmware & account',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () =>
                            _openSettings(context, device, enrichedPlatform),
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

class _MultiChannelPowerTile extends StatelessWidget {
  const _MultiChannelPowerTile({
    super.key,
    required this.channelNumber,
    required this.isOn,
    required this.busy,
    required this.isEs,
    required this.onTap,
  });

  final int channelNumber;
  final bool isOn;
  final bool busy;
  final bool isEs;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return SizedBox(
      width: 146,
      child: Material(
        color: isOn ? p.brandTintFill : p.elevatedInput,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          onTap: busy ? null : onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.spaceMd,
              vertical: AppTokens.spaceLg,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              border: Border.all(
                color: isOn ? p.brandPrimary : p.dividerLine,
                width: isOn ? 1.4 : 1.0,
              ),
            ),
            child: Column(
              children: <Widget>[
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: isOn ? p.brandGradient : null,
                    color: isOn ? null : p.cardSurface,
                  ),
                  child: Icon(
                    Icons.power_settings_new_rounded,
                    color: isOn ? Colors.white : p.textSecondary,
                    size: 24,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  isEs ? 'Canal $channelNumber' : 'Channel $channelNumber',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  isOn
                      ? (isEs ? 'ENCENDIDO' : 'ON')
                      : (isEs ? 'APAGADO' : 'OFF'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isOn ? p.brandPrimary : p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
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
              Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  Container(
                    width: 44,
                    height: 44,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      color: active ? p.brandTintFill : p.elevatedInput,
                    ),
                    child: assetPath != null
                        ? Image.asset(assetPath!, fit: BoxFit.contain)
                        : Icon(icon, size: 21, color: fg),
                  ),
                  if (active)
                    Positioned(
                      right: -2,
                      top: -2,
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: p.statusOnline,
                          border: Border.all(color: p.cardSurface, width: 1.5),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  color: active ? p.brandPrimary : p.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickRowIcon extends StatelessWidget {
  const _QuickRowIcon({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: p.elevatedInput,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
      ),
      child: child,
    );
  }
}

class _TrailingStateChip extends StatelessWidget {
  const _TrailingStateChip({
    required this.label,
    this.active = false,
  });

  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: active ? p.brandTintFill : p.elevatedInput,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: active ? p.brandPrimary : p.textSecondary,
        ),
      ),
    );
  }
}

class _EditSwitchIdentityDialog extends StatefulWidget {
  const _EditSwitchIdentityDialog({
    required this.initialName,
    required this.initialRoom,
    required this.rooms,
    required this.isEs,
    required this.cardColor,
  });

  final String initialName;
  final String initialRoom;
  final List<String> rooms;
  final bool isEs;
  final Color cardColor;

  @override
  State<_EditSwitchIdentityDialog> createState() =>
      _EditSwitchIdentityDialogState();
}

class _EditSwitchIdentityDialogState extends State<_EditSwitchIdentityDialog> {
  late final TextEditingController _nameCtrl;
  late String _selectedRoom;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialName);
    _selectedRoom = widget.initialRoom;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final es = widget.isEs;
    return AlertDialog(
      backgroundColor: widget.cardColor,
      title: Text(es ? 'Editar equipo' : 'Edit Device'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              key: const Key('device_detail_rename_input'),
              controller: _nameCtrl,
              decoration: InputDecoration(
                labelText: es ? 'Nombre del equipo' : 'Device name',
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            DropdownButtonFormField<String>(
              initialValue: widget.rooms.contains(_selectedRoom)
                  ? _selectedRoom
                  : null,
              decoration: InputDecoration(
                labelText: es ? 'Espacio o habitación' : 'Room or area',
              ),
              items: <DropdownMenuItem<String>>[
                for (final r in widget.rooms)
                  DropdownMenuItem<String>(value: r, child: Text(r)),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _selectedRoom = v);
              },
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(es ? 'Cancelar' : 'Cancel'),
        ),
        FilledButton(
          key: const Key('device_detail_save_rename_btn'),
          onPressed: () => Navigator.of(context).pop((
            name: _nameCtrl.text.trim(),
            room: _selectedRoom,
          )),
          child: Text(es ? 'Guardar' : 'Save'),
        ),
      ],
    );
  }
}
