import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

/// Official Smart Switch operational control screen unifying Cloud (`IoT.Api`
/// + SignalR + MQTT) and local LAN (`:8081/zeroconf/*`):
/// - Reactive full-screen OFF (`#1A1A1A`) / ON (`#FFFFFF` + `#CCE0FF`) stage
/// - Automatic `1..16` actuator/relay channel detection and control
/// - Live electrical telemetry strip & energy statistics (when supported)
/// - Bottom action bar (`Programación`, `Temporizador`, `Ciclo`, plus
///   `Encender todo` / `Apagar todo` on multi-channel switches)
/// - Dedicated `...` trigger opening `DeviceSettingsScreen` (`Ajustes del dispositivo`)
class SwitchDetailScreen extends StatefulWidget {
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

  // Stage design tokens aligned with tactile switch reference
  static const Color _inkPrimary = Color(0xFF010A14);
  static const Color _stageLightBg = Color(0xFFFFFFFF);
  static const Color _stageDarkOffBg = Color(0xFF1A1A1A);
  static const Color _stageDarkThemeLitBg = Color(0xFF101929);
  static const Color _squircleOnFill = Color(0xFFCCE0FF);
  static const Color _squircleOffFill = Color(0xFF333333);
  static const Color _iconOffColor = Color(0xFF888888);
  static const Color _dockOffText = Color(0xFFCCCCCC);
  static const Color _lightBodyText = Color(0xFF2F3640);

  @override
  State<SwitchDetailScreen> createState() => _SwitchDetailScreenState();
}

class _SwitchDetailScreenState extends State<SwitchDetailScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pfc = widget.platformFleetController;
      final pDev = pfc?.findById(widget.platformDeviceId ?? widget.deviceId);
      if (pfc != null && pDev != null) {
        unawaited(pfc.loadDeviceTimers(pDev));
      }
    });
  }

  void _openTimers(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev,
    TimerRepeatType type,
  ) {
    final Widget destination = switch (type) {
      TimerRepeatType.repeat => SwitchScheduleScreen(
          deviceId: device.deviceId,
          fleetController: widget.fleetController,
          platformFleetController: widget.platformFleetController,
          platformDeviceId: platformDev?.id,
        ),
      TimerRepeatType.once => SwitchCountdownScreen(
          deviceId: device.deviceId,
          fleetController: widget.fleetController,
          platformFleetController: widget.platformFleetController,
          platformDeviceId: platformDev?.id,
        ),
      TimerRepeatType.duration => SwitchLoopTimerScreen(
          deviceId: device.deviceId,
          fleetController: widget.fleetController,
          platformFleetController: widget.platformFleetController,
          platformDeviceId: platformDev?.id,
        ),
    };
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => destination),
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
          fleetController: widget.fleetController,
          platformFleetController: widget.platformFleetController,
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
          fleetController: widget.fleetController,
          platformFleetController: widget.platformFleetController,
          platformDeviceId: platformDev?.id,
          provisioningManager: widget.provisioningManager,
        ),
      ),
    );
  }

  Future<void> _refreshStatus(
    SwitchDevice device,
    PlatformDevice? platformDev,
  ) async {
    if (platformDev != null && widget.platformFleetController != null) {
      await widget.platformFleetController!.refreshSwitchState(platformDev);
    } else if (widget.fleetController != null) {
      await widget.fleetController!.refreshDevice(device);
    }
  }

  Future<void> _toggleChannel(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev,
    int channel,
  ) async {
    final lang = UiPreferencesScope.of(context).language;
    if (platformDev != null && widget.platformFleetController != null) {
      final res = await widget.platformFleetController!.toggleSwitchChannel(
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

    if (widget.fleetController != null) {
      final res = await widget.fleetController!.toggleRelay(
        device,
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
    }
  }

  Future<void> _setAllChannels(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev,
    bool turnOn,
  ) async {
    final lang = UiPreferencesScope.of(context).language;
    if (platformDev != null && widget.platformFleetController != null) {
      final res = await widget.platformFleetController!.setAllSwitchChannels(
        platformDev,
        turnOn: turnOn,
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

    if (widget.fleetController != null) {
      final res = await widget.fleetController!.setAllChannels(
        device,
        turnOn: turnOn,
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
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final uiPrefs = UiPreferencesScope.of(context);
    final s = uiPrefs.strings;
    final lang = uiPrefs.language;

    final listenables = <Listenable>[
      if (widget.fleetController != null) widget.fleetController!,
      if (widget.platformFleetController != null)
        widget.platformFleetController!,
    ];

    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) {
        final platformDev = widget.platformFleetController?.findById(
          widget.platformDeviceId ?? widget.deviceId,
        );
        final localDev = widget.fleetController?.findById(
          platformDev?.chipId.isNotEmpty == true
              ? platformDev!.chipId
              : widget.deviceId,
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
                (widget.platformFleetController?.isBusy(enrichedPlatform.id) ??
                    false)) ||
            (widget.fleetController?.isBusy(device.deviceId) ?? false);
        final commandState = enrichedPlatform != null
            ? widget.platformFleetController?.commandStateFor(
                enrichedPlatform.id,
              )
            : null;

        final isOnlineCloud = enrichedPlatform?.isOnline ?? false;
        final isOnlineAny = isOnlineCloud || device.onlineLan;
        final channelCount =
            (enrichedPlatform?.channelCount ?? device.channelCount)
                .clamp(1, 16);

        final channelStates = List<bool>.generate(
          channelCount,
          (idx) => enrichedPlatform != null
              ? enrichedPlatform.isChannelOn(idx + 1)
              : device.isChannelOn(idx + 1),
        );
        final anyOn = channelStates.any((on) => on);
        final allOff = !anyOn;
        final isDarkSurface = allOff || p.isDark;

        final stageBg = allOff
            ? SwitchDetailScreen._stageDarkOffBg
            : (p.isDark
                ? SwitchDetailScreen._stageDarkThemeLitBg
                : SwitchDetailScreen._stageLightBg);
        final primaryTextColor =
            isDarkSurface ? Colors.white : SwitchDetailScreen._lightBodyText;
        final secondaryTextColor = isDarkSurface
            ? const Color(0xFFA8B0BC)
            : const Color(0xFF6B7280);
        final pillSurfaceColor = isDarkSurface
            ? Colors.white.withValues(alpha: 0.08)
            : const Color(0xFFF1F5F9);
        final dockForegroundColor = allOff
            ? SwitchDetailScreen._dockOffText
            : (p.isDark ? const Color(0xFFE2E8F0) : SwitchDetailScreen._inkPrimary);

        final hasPowerTelemetry = device.telemetry != null;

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

        final effectiveTheme = Theme.of(context).copyWith(
          extensions: <ThemeExtension<dynamic>>[
            isDarkSurface ? IotAppPalette.dark : p,
          ],
        );

        return Theme(
          data: effectiveTheme,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 360),
            curve: Curves.easeInOutCubic,
            color: stageBg,
            child: Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                scrolledUnderElevation: 0,
                systemOverlayStyle: isDarkSurface
                    ? SystemUiOverlayStyle.light
                    : SystemUiOverlayStyle.dark,
                iconTheme: IconThemeData(color: primaryTextColor),
                titleSpacing: 4,
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      device.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: primaryTextColor,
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
                            color: isOnlineAny
                                ? p.statusOnline
                                : secondaryTextColor,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            channelCount > 1
                                ? '$statusText • ${s.isEs ? "$channelCount canales" : "$channelCount channels"}'
                                : statusText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: isOnlineAny
                                  ? p.statusOnline
                                  : secondaryTextColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                actions: <Widget>[
                  IconButton(
                    key: const Key('switch_detail_settings_btn'),
                    tooltip: s.deviceSettingsTitle,
                    onPressed: () =>
                        _openSettings(context, device, enrichedPlatform),
                    icon: Icon(
                      Icons.more_horiz_rounded,
                      size: 24,
                      color: primaryTextColor,
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
              ),
              body: SafeArea(
                top: false,
                child: RefreshIndicator(
                  onRefresh: () => _refreshStatus(device, enrichedPlatform),
                  child: LayoutBuilder(
                    builder: (context, viewport) {
                      return SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(
                          AppTokens.spaceLg,
                          AppTokens.spaceSm,
                          AppTokens.spaceLg,
                          AppTokens.spaceLg,
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: (viewport.maxHeight -
                                    AppTokens.spaceSm -
                                    AppTokens.spaceLg)
                                .clamp(0.0, double.infinity),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: <Widget>[
                              // Top metadata strip (Room + relative timestamp)
                              if (device.room.isNotEmpty ||
                                  secondaryMeta != null)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: AppTokens.spaceXs,
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      if (device.room.isNotEmpty)
                                        AnimatedContainer(
                                          duration:
                                              const Duration(milliseconds: 300),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 11,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: pillSurfaceColor,
                                            borderRadius: BorderRadius.circular(
                                              AppTokens.radiusPill,
                                            ),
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
                                                device.room,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: primaryTextColor,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      const Spacer(),
                                      if (secondaryMeta != null)
                                        Text(
                                          secondaryMeta,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                            color: secondaryTextColor,
                                          ),
                                        ),
                                    ],
                                  ),
                                )
                              else
                                const SizedBox(height: AppTokens.spaceXs),

                              // Central Tactile Switch Stage (1..16 Actuators)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: AppTokens.space2xl,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    if (channelCount == 1)
                                      _TactileSquircleSwitchControl(
                                        buttonKey: const Key(
                                          'switch_detail_channel_1_btn',
                                        ),
                                        channelNumber: null,
                                        isOn: channelStates[0],
                                        busy: isBusy,
                                        isEs: s.isEs,
                                        buttonSize: 132,
                                        borderRadius: 34,
                                        iconSize: 54,
                                        labelColor: primaryTextColor,
                                        secondaryLabelColor: secondaryTextColor,
                                        onTap: () => _toggleChannel(
                                          context,
                                          device,
                                          enrichedPlatform,
                                          1,
                                        ),
                                      )
                                    else if (channelCount == 2)
                                      Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          _TactileSquircleSwitchControl(
                                            buttonKey: const Key(
                                              'switch_detail_channel_1_btn',
                                            ),
                                            channelNumber: 1,
                                            isOn: channelStates[0],
                                            busy: isBusy,
                                            isEs: s.isEs,
                                            buttonSize: 96,
                                            borderRadius: 26,
                                            iconSize: 42,
                                            labelColor: primaryTextColor,
                                            secondaryLabelColor:
                                                secondaryTextColor,
                                            onTap: () => _toggleChannel(
                                              context,
                                              device,
                                              enrichedPlatform,
                                              1,
                                            ),
                                          ),
                                          const SizedBox(height: 24),
                                          _TactileSquircleSwitchControl(
                                            buttonKey: const Key(
                                              'switch_detail_channel_2_btn',
                                            ),
                                            channelNumber: 2,
                                            isOn: channelStates[1],
                                            busy: isBusy,
                                            isEs: s.isEs,
                                            buttonSize: 96,
                                            borderRadius: 26,
                                            iconSize: 42,
                                            labelColor: primaryTextColor,
                                            secondaryLabelColor:
                                                secondaryTextColor,
                                            onTap: () => _toggleChannel(
                                              context,
                                              device,
                                              enrichedPlatform,
                                              2,
                                            ),
                                          ),
                                        ],
                                      )
                                    else
                                      Wrap(
                                        alignment: WrapAlignment.center,
                                        spacing: 24,
                                        runSpacing: 22,
                                        children: List<Widget>.generate(
                                          channelCount,
                                          (idx) {
                                            final ch = idx + 1;
                                            return SizedBox(
                                              width: channelCount <= 4
                                                  ? 132
                                                  : 104,
                                              child:
                                                  _TactileSquircleSwitchControl(
                                                buttonKey: Key(
                                                  'switch_detail_channel_${ch}_btn',
                                                ),
                                                channelNumber: ch,
                                                isOn: channelStates[idx],
                                                busy: isBusy,
                                                isEs: s.isEs,
                                                buttonSize:
                                                    channelCount <= 4 ? 92 : 80,
                                                borderRadius: 25,
                                                iconSize:
                                                    channelCount <= 4 ? 40 : 34,
                                                labelColor: primaryTextColor,
                                                secondaryLabelColor:
                                                    secondaryTextColor,
                                                onTap: () => _toggleChannel(
                                                  context,
                                                  device,
                                                  enrichedPlatform,
                                                  ch,
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    if (commandState != null &&
                                        commandState.phase !=
                                            CommandExecutionPhase.idle) ...<Widget>[
                                      const SizedBox(height: AppTokens.spaceMd),
                                      _CommandLifecycleBadge(
                                        state: commandState,
                                        isEs: s.isEs,
                                        isDarkSurface: isDarkSurface,
                                      ),
                                    ],
                                    if (hasPowerTelemetry) ...<Widget>[
                                      const SizedBox(height: AppTokens.space2xl),
                                      InkWell(
                                        borderRadius: BorderRadius.circular(
                                          AppTokens.radiusMd,
                                        ),
                                        onTap: () => _openPowerStats(
                                          context,
                                          device,
                                          enrichedPlatform,
                                        ),
                                        child: PowerTelemetryStrip(
                                          telemetry: device.telemetry!,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),

                              // Bottom Action Bar (Schedule, Timer, Loop + All ON / All OFF)
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 300),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppTokens.spaceXs,
                                  vertical: AppTokens.spaceMd,
                                ),
                                decoration: BoxDecoration(
                                  color: isDarkSurface
                                      ? Colors.white.withValues(alpha: 0.04)
                                      : const Color(0xFFF8FAFC),
                                  borderRadius:
                                      BorderRadius.circular(AppTokens.radiusLg),
                                  border: Border.all(
                                    color: isDarkSurface
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Row(
                                  children: <Widget>[
                                    _ActionDockButton(
                                      buttonKey: const Key(
                                        'switch_detail_schedule_btn',
                                      ),
                                      icon: Icons.calendar_month_rounded,
                                      label: s.scheduleAction,
                                      foregroundColor: dockForegroundColor,
                                      tileBackgroundColor: pillSurfaceColor,
                                      active: device.timers.any(
                                        (t) =>
                                            t.type == TimerRepeatType.repeat &&
                                            t.enabled,
                                      ),
                                      onTap: () => _openTimers(
                                        context,
                                        device,
                                        enrichedPlatform,
                                        TimerRepeatType.repeat,
                                      ),
                                    ),
                                    _ActionDockButton(
                                      buttonKey: const Key(
                                        'switch_detail_timer_btn',
                                      ),
                                      icon: Icons.access_time_rounded,
                                      label: s.timerAction,
                                      foregroundColor: dockForegroundColor,
                                      tileBackgroundColor: pillSurfaceColor,
                                      active: device.timers.any(
                                        (t) =>
                                            t.type == TimerRepeatType.once &&
                                            t.enabled,
                                      ),
                                      onTap: () => _openTimers(
                                        context,
                                        device,
                                        enrichedPlatform,
                                        TimerRepeatType.once,
                                      ),
                                    ),
                                    _ActionDockButton(
                                      buttonKey: const Key(
                                        'switch_detail_loop_btn',
                                      ),
                                      icon: Icons.sync_rounded,
                                      label: s.loopTimerAction,
                                      foregroundColor: dockForegroundColor,
                                      tileBackgroundColor: pillSurfaceColor,
                                      active: device.timers.any(
                                        (t) =>
                                            t.type ==
                                                TimerRepeatType.duration &&
                                            t.enabled,
                                      ),
                                      onTap: () => _openTimers(
                                        context,
                                        device,
                                        enrichedPlatform,
                                        TimerRepeatType.duration,
                                      ),
                                    ),
                                    if (channelCount > 1) ...<Widget>[
                                      _ActionDockButton(
                                        buttonKey: const Key(
                                          'switch_detail_all_on_btn',
                                        ),
                                        icon: Icons.lightbulb_rounded,
                                        label: s.isEs
                                            ? 'Encender todo'
                                            : 'All ON',
                                        foregroundColor: dockForegroundColor,
                                        tileBackgroundColor: pillSurfaceColor,
                                        active:
                                            channelStates.every((on) => on),
                                        onTap: isBusy
                                            ? null
                                            : () => _setAllChannels(
                                                  context,
                                                  device,
                                                  enrichedPlatform,
                                                  true,
                                                ),
                                      ),
                                      _ActionDockButton(
                                        buttonKey: const Key(
                                          'switch_detail_all_off_btn',
                                        ),
                                        icon: Icons.lightbulb_outline_rounded,
                                        label: s.isEs
                                            ? 'Apagar todo'
                                            : 'All OFF',
                                        foregroundColor: dockForegroundColor,
                                        tileBackgroundColor: pillSurfaceColor,
                                        onTap: isBusy
                                            ? null
                                            : () => _setAllChannels(
                                                  context,
                                                  device,
                                                  enrichedPlatform,
                                                  false,
                                                ),
                                      ),
                                    ] else if (hasPowerTelemetry)
                                      _ActionDockButton(
                                        assetPath: AppAssets.uiid32PowerStats,
                                        label: s.powerStatsAction,
                                        foregroundColor: dockForegroundColor,
                                        tileBackgroundColor: pillSurfaceColor,
                                        onTap: () => _openPowerStats(
                                          context,
                                          device,
                                          enrichedPlatform,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TactileSquircleSwitchControl extends StatelessWidget {
  const _TactileSquircleSwitchControl({
    required this.buttonKey,
    required this.channelNumber,
    required this.isOn,
    required this.busy,
    required this.isEs,
    required this.buttonSize,
    required this.borderRadius,
    required this.iconSize,
    required this.labelColor,
    required this.secondaryLabelColor,
    required this.onTap,
  });

  final Key buttonKey;
  final int? channelNumber;
  final bool isOn;
  final bool busy;
  final bool isEs;
  final double buttonSize;
  final double borderRadius;
  final double iconSize;
  final Color labelColor;
  final Color secondaryLabelColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final stateText = isOn
        ? (isEs ? 'Encendido' : 'ON')
        : (isEs ? 'Apagado' : 'OFF');
    final channelTitle = channelNumber != null
        ? (isEs ? 'Canal $channelNumber' : 'Channel $channelNumber')
        : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Semantics(
          button: true,
          toggled: isOn,
          label: channelTitle != null ? '$channelTitle, $stateText' : stateText,
          child: GestureDetector(
            key: buttonKey,
            onTap: busy ? null : onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              width: buttonSize,
              height: buttonSize,
              decoration: BoxDecoration(
                color: isOn
                    ? SwitchDetailScreen._squircleOnFill
                    : SwitchDetailScreen._squircleOffFill,
                borderRadius: BorderRadius.circular(borderRadius),
                boxShadow: <BoxShadow>[
                  if (isOn)
                    BoxShadow(
                      color: const Color(0xFF498FFF).withValues(alpha: 0.28),
                      blurRadius: 24,
                      offset: const Offset(0, 6),
                    )
                  else
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                ],
              ),
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  TweenAnimationBuilder<Color?>(
                    tween: ColorTween(
                      end: isOn
                          ? SwitchDetailScreen._inkPrimary
                          : SwitchDetailScreen._iconOffColor,
                    ),
                    duration: const Duration(milliseconds: 260),
                    builder: (context, iconColor, _) {
                      return CustomPaint(
                        size: Size.square(iconSize),
                        painter: _PowerSymbolPainter(
                          color: iconColor ?? SwitchDetailScreen._iconOffColor,
                        ),
                      );
                    },
                  ),
                  if (busy)
                    SizedBox(
                      width: buttonSize - 18,
                      height: buttonSize - 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: isOn
                            ? SwitchDetailScreen._inkPrimary
                            : Colors.white70,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (channelTitle != null) ...<Widget>[
          Text(
            channelTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: secondaryLabelColor,
            ),
          ),
          const SizedBox(height: 2),
        ],
        AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 260),
          style: TextStyle(
            fontSize: channelNumber == null ? 18.5 : 15.5,
            fontWeight: FontWeight.w700,
            color: labelColor,
          ),
          child: Text(
            stateText,
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}

/// Crisp vector power symbol matching the `0 0 16 16` geometry
/// (`M7.5 1v7h1V1z` + `M3.05 3.05a7 7 0 1 0 9.9 0l-.7.7a6 6 0 1 1-8.5 0z`).
class _PowerSymbolPainter extends CustomPainter {
  const _PowerSymbolPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / 16.0;
    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15 * unit
      ..strokeCap = StrokeCap.butt
      ..isAntiAlias = true;

    final center = Offset(8.0 * unit, 8.0 * unit);
    final arcRadius = 6.5 * unit;

    // Open ring from top-right (-45 deg) sweeping +270 deg clockwise to top-left (-135 deg)
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: arcRadius),
      -math.pi / 4,
      (3 * math.pi) / 2,
      false,
      strokePaint,
    );

    // Top vertical stem (x = 8.0, y = 1.0 .. 8.0)
    canvas.drawLine(
      Offset(8.0 * unit, 1.0 * unit),
      Offset(8.0 * unit, 8.0 * unit),
      strokePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _PowerSymbolPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _CommandLifecycleBadge extends StatelessWidget {
  const _CommandLifecycleBadge({
    required this.state,
    required this.isEs,
    required this.isDarkSurface,
  });

  final CommandLifecycleState state;
  final bool isEs;
  final bool isDarkSurface;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (Color accent, IconData icon) = switch (state.phase) {
      CommandExecutionPhase.idle => (p.textSecondary, Icons.info_outline),
      CommandExecutionPhase.sending => (p.brandPrimary, Icons.north_east_rounded),
      CommandExecutionPhase.executing => (p.brandPrimary, Icons.sync_rounded),
      CommandExecutionPhase.confirmed => (
          p.statusOnline,
          Icons.check_circle_outline_rounded,
        ),
      CommandExecutionPhase.error => (
          p.statusDanger,
          Icons.error_outline_rounded,
        ),
      CommandExecutionPhase.timeout => (
          const Color(0xFFD97706),
          Icons.schedule_rounded,
        ),
    };

    return AnimatedContainer(
      key: const Key('switch_command_phase_badge'),
      duration: const Duration(milliseconds: 220),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDarkSurface ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        border: Border.all(
          color: accent.withValues(alpha: isDarkSurface ? 0.35 : 0.25),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 14, color: accent),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              state.phase.label(isEs: isEs),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isDarkSurface ? Colors.white : accent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionDockButton extends StatelessWidget {
  const _ActionDockButton({
    required this.label,
    required this.foregroundColor,
    required this.tileBackgroundColor,
    this.buttonKey,
    this.onTap,
    this.icon,
    this.assetPath,
    this.active = false,
  });

  final Key? buttonKey;
  final String label;
  final Color foregroundColor;
  final Color tileBackgroundColor;
  final VoidCallback? onTap;
  final IconData? icon;
  final String? assetPath;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final effectiveFg = active ? p.brandPrimary : foregroundColor;

    return Expanded(
      child: InkWell(
        key: buttonKey,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  Container(
                    width: 42,
                    height: 42,
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      color: active ? p.brandTintFill : tileBackgroundColor,
                    ),
                    child: assetPath != null
                        ? Image.asset(assetPath!, fit: BoxFit.contain)
                        : Icon(icon, size: 22, color: effectiveFg),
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
                          border: Border.all(
                            color: p.cardSurface,
                            width: 1.5,
                          ),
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
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  color: effectiveFg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
