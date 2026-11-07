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
import '../widgets/display_as_catalog.dart';
import '../widgets/power_telemetry_strip.dart';
import 'device_settings_screen.dart';
import 'power_statistics_screen.dart';
import 'schedule_timer_screen.dart';

/// Smart Switch operational control screen unifying Cloud (`IoT.Api` + SignalR
/// + MQTT) and local LAN (`:8081/zeroconf/*`):
/// - Clean top header with device title, `𝑖` technical sheet, and `...` settings
/// - Reactive full-screen OFF (`#363636`) / ON (`#FFFFFF`) stage
/// - Double-layered physical rocker squircle keycap (`#64AEFF` + `#FFFFFF` ON,
///   `#474747` + `#EAEAEA` OFF) across `1..16` channels
/// - Flat bottom dock (`Auto`, `Programación`, `Temporizador`, `Ciclo`, plus
///   `Encender todo` / `Apagar todo` on multi-channel switches) with circular
///   red `#F1524B` active count badges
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

  static const Color stageLightBg = Color(0xFFFFFFFF);
  static const Color stageDarkOffBg = Color(0xFF363636);
  static const Color stageDarkThemeLitBg = Color(0xFF161E2C);

  static const Color _bezelOnColor = Color(0xFF64AEFF);
  static const Color _bezelOffColor = Color(0xFF474747);
  static const Color _keycapOnColor = Color(0xFFFFFFFF);
  static const Color _keycapOffColor = Color(0xFFEAEAEA);
  static const Color _glyphOnColor = Color(0xFF64AEFF);
  static const Color _glyphOffColor = Color(0xFFC2C2C2);
  static const Color _dockIconLightStage = Color(0xFFB0B5BC);
  static const Color _dockTextLightStage = Color(0xFF8C929B);
  static const Color _dockIconDarkStage = Color(0xFFA6A6A6);
  static const Color _dockTextDarkStage = Color(0xFFAFAFAF);
  static const Color _badgeRed = Color(0xFFF1524B);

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

  void _openInchingAuto(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InchingSettingsScreen(
          deviceId: device.deviceId,
          fleetController: widget.fleetController,
          platformFleetController: widget.platformFleetController,
          platformDeviceId: platformDev?.id,
        ),
      ),
    );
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

  void _showDeviceInfoSheet(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev, {
    required bool isOnlineAny,
    required bool isEs,
  }) {
    final p = context.palette;
    final displayOpt = resolveDisplayAsOption(
      platformDev?.displayAs.isNotEmpty == true
          ? platformDev!.displayAs
          : device.displayAs,
    );
    final fwLabel = (platformDev?.firmwareVersion.isNotEmpty == true
            ? platformDev!.firmwareVersion
            : device.firmwareVersion)
        .replaceFirst(RegExp(r'^v', caseSensitive: false), '');
    final wifiLabel = (platformDev?.effectiveWifiSsid.isNotEmpty == true
            ? platformDev!.effectiveWifiSsid
            : (device.ssid ?? ''))
        .trim();
    final ipLabel = (platformDev?.effectiveLocalIp.isNotEmpty == true
            ? platformDev!.effectiveLocalIp
            : device.hostIp)
        .trim();
    final chipLabel = (platformDev?.chipId.isNotEmpty == true
            ? platformDev!.chipId
            : device.deviceId)
        .trim();

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        Widget row(String label, String value, {bool mono = false}) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  label,
                  style: TextStyle(fontSize: 13.5, color: p.textSecondary),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      fontFamily: mono ? AppTokens.fontNumbers : null,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: p.dividerLine,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    DisplayAsIconBadge(
                      displayAs: displayOpt.key,
                      size: 42,
                      iconSize: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            device.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isOnlineAny
                                ? (isEs ? 'En línea' : 'Online')
                                : (isEs ? 'Sin conexión' : 'Offline'),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: isOnlineAny
                                  ? p.statusOnline
                                  : p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Divider(color: p.dividerLine, height: 1),
                const SizedBox(height: 6),
                row(
                  isEs ? 'Mostrar como' : 'Display As',
                  displayOpt.label(isEs: isEs),
                ),
                row(isEs ? 'Modelo' : 'Model', device.model),
                if (fwLabel.isNotEmpty)
                  row(
                    isEs ? 'Versión actual' : 'Current Version',
                    fwLabel,
                    mono: true,
                  ),
                row(
                  isEs ? 'Identificador' : 'Device ID',
                  chipLabel,
                  mono: true,
                ),
                row(
                  isEs ? 'Ubicación' : 'Location',
                  device.room.isNotEmpty
                      ? device.room
                      : (isEs ? 'Sin asignar' : 'Unassigned'),
                ),
                if (wifiLabel.isNotEmpty)
                  row(isEs ? 'Red Wi-Fi' : 'Wi-Fi Network', wifiLabel),
                if (ipLabel.isNotEmpty)
                  row(isEs ? 'Dirección IP local' : 'Local IP', ipLabel, mono: true),
              ],
            ),
          ),
        );
      },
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
            ? SwitchDetailScreen.stageDarkOffBg
            : (p.isDark
                ? SwitchDetailScreen.stageDarkThemeLitBg
                : SwitchDetailScreen.stageLightBg);

        // Clean top header bar: crisp white in Light mode even when stage is #363636 OFF
        final headerBg = p.isDark
            ? const Color(0xFF20252E)
            : const Color(0xFFFFFFFF);
        final headerFg = p.isDark ? Colors.white : const Color(0xFF1A1D21);
        final headerSubFg =
            p.isDark ? const Color(0xFF94A3B8) : const Color(0xFF7B818A);

        final stagePrimaryText =
            isDarkSurface ? Colors.white : const Color(0xFF2F3640);
        final stageSecondaryText = isDarkSurface
            ? const Color(0xFFA8AEB8)
            : const Color(0xFF8C929B);
        final dockIconColor = isDarkSurface
            ? SwitchDetailScreen._dockIconDarkStage
            : SwitchDetailScreen._dockIconLightStage;
        final dockLabelColor = isDarkSurface
            ? SwitchDetailScreen._dockTextDarkStage
            : SwitchDetailScreen._dockTextLightStage;

        final hasPowerTelemetry = device.telemetry != null;

        final activeRepeatCount = device.timers
            .where((t) => t.type == TimerRepeatType.repeat && t.enabled)
            .length;
        final activeOnceCount = device.timers
            .where((t) => t.type == TimerRepeatType.once && t.enabled)
            .length;
        final activeLoopCount = device.timers
            .where((t) => t.type == TimerRepeatType.duration && t.enabled)
            .length;
        final activeAutoCount = device.pulse.enabled ? 1 : 0;

        return Scaffold(
          backgroundColor: stageBg,
          appBar: AppBar(
            backgroundColor: headerBg,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            systemOverlayStyle: p.isDark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
            iconTheme: IconThemeData(color: headerFg),
            titleSpacing: 4,
            title: Text(
              device.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w500,
                color: headerFg,
              ),
            ),
            actions: <Widget>[
              IconButton(
                key: const Key('switch_detail_info_btn'),
                tooltip: s.isEs ? 'Información del equipo' : 'Device Info',
                onPressed: () => _showDeviceInfoSheet(
                  context,
                  device,
                  enrichedPlatform,
                  isOnlineAny: isOnlineAny,
                  isEs: s.isEs,
                ),
                icon: Text(
                  'i',
                  style: TextStyle(
                    fontSize: 21,
                    fontStyle: FontStyle.italic,
                    fontWeight: FontWeight.w700,
                    fontFamily: 'serif',
                    color: headerSubFg,
                  ),
                ),
              ),
              IconButton(
                key: const Key('switch_detail_settings_btn'),
                tooltip: s.deviceSettingsTitle,
                onPressed: () =>
                    _openSettings(context, device, enrichedPlatform),
                icon: Icon(
                  Icons.more_horiz_rounded,
                  size: 24,
                  color: headerSubFg,
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: AnimatedContainer(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeInOutCubic,
            decoration: BoxDecoration(color: stageBg),
            child: SafeArea(
              top: false,
              child: RefreshIndicator(
                onRefresh: () => _refreshStatus(device, enrichedPlatform),
                child: LayoutBuilder(
                  builder: (context, viewport) {
                    return SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(
                        AppTokens.spaceLg,
                        AppTokens.spaceMd,
                        AppTokens.spaceLg,
                        AppTokens.spaceLg,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: (viewport.maxHeight -
                                  AppTokens.spaceMd -
                                  AppTokens.spaceLg)
                              .clamp(0.0, double.infinity),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            // Subtle room / offline banner only when relevant
                            if (!isOnlineAny || device.room.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Row(
                                  children: <Widget>[
                                    if (device.room.isNotEmpty)
                                      Text(
                                        device.room,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          color: stageSecondaryText,
                                        ),
                                      ),
                                    const Spacer(),
                                    if (!isOnlineAny)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isDarkSurface
                                              ? Colors.white.withValues(alpha: 0.08)
                                              : const Color(0xFFF3F4F6),
                                          borderRadius: BorderRadius.circular(
                                            AppTokens.radiusPill,
                                          ),
                                        ),
                                        child: Text(
                                          s.isEs ? 'Sin conexión' : 'Offline',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: stageSecondaryText,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              )
                            else
                              const SizedBox(height: 8),

                            // Central Double-Layered Physical Rocker Squircle Stage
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
                                      outerSize: 174,
                                      outerRadius: 46,
                                      iconSize: 46,
                                      labelColor: stagePrimaryText,
                                      secondaryLabelColor: stageSecondaryText,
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
                                          outerSize: 122,
                                          outerRadius: 32,
                                          iconSize: 34,
                                          labelColor: stagePrimaryText,
                                          secondaryLabelColor:
                                              stageSecondaryText,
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
                                          outerSize: 122,
                                          outerRadius: 32,
                                          iconSize: 34,
                                          labelColor: stagePrimaryText,
                                          secondaryLabelColor:
                                              stageSecondaryText,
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
                                      spacing: 22,
                                      runSpacing: 22,
                                      children: List<Widget>.generate(
                                        channelCount,
                                        (idx) {
                                          final ch = idx + 1;
                                          return SizedBox(
                                            width: channelCount <= 4
                                                ? 136
                                                : 108,
                                            child:
                                                _TactileSquircleSwitchControl(
                                              buttonKey: Key(
                                                'switch_detail_channel_${ch}_btn',
                                              ),
                                              channelNumber: ch,
                                              isOn: channelStates[idx],
                                              busy: isBusy,
                                              isEs: s.isEs,
                                              outerSize:
                                                  channelCount <= 4 ? 108 : 92,
                                              outerRadius: 28,
                                              iconSize:
                                                  channelCount <= 4 ? 30 : 26,
                                              labelColor: stagePrimaryText,
                                              secondaryLabelColor:
                                                  stageSecondaryText,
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

                            // Flat Bottom Action Dock (Auto, Schedule, Timer, Loop + Multi-CH)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppTokens.spaceSm,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  _ActionDockButton(
                                    buttonKey: const Key(
                                      'switch_detail_auto_btn',
                                    ),
                                    customIconBuilder: (color) => CustomPaint(
                                      size: const Size.square(26),
                                      painter: _AutoPulseIconPainter(
                                        color: color,
                                      ),
                                    ),
                                    label: 'Auto',
                                    iconColor: dockIconColor,
                                    labelColor: dockLabelColor,
                                    badgeCount: activeAutoCount,
                                    onTap: () => _openInchingAuto(
                                      context,
                                      device,
                                      enrichedPlatform,
                                    ),
                                  ),
                                  _ActionDockButton(
                                    buttonKey: const Key(
                                      'switch_detail_schedule_btn',
                                    ),
                                    icon: Icons.alarm_outlined,
                                    label: s.scheduleAction,
                                    iconColor: dockIconColor,
                                    labelColor: dockLabelColor,
                                    badgeCount: activeRepeatCount,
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
                                    icon: Icons.timer_outlined,
                                    label: s.timerAction,
                                    iconColor: dockIconColor,
                                    labelColor: dockLabelColor,
                                    badgeCount: activeOnceCount,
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
                                    icon: Icons.repeat_rounded,
                                    label: s.loopTimerAction,
                                    iconColor: dockIconColor,
                                    labelColor: dockLabelColor,
                                    badgeCount: activeLoopCount,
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
                                      icon: Icons.power_rounded,
                                      label: s.isEs
                                          ? 'Encender todo'
                                          : 'All ON',
                                      iconColor: dockIconColor,
                                      labelColor: dockLabelColor,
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
                                      icon: Icons.power_off_outlined,
                                      label: s.isEs
                                          ? 'Apagar todo'
                                          : 'All OFF',
                                      iconColor: dockIconColor,
                                      labelColor: dockLabelColor,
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
                                      iconColor: dockIconColor,
                                      labelColor: dockLabelColor,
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
    required this.outerSize,
    required this.outerRadius,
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
  final double outerSize;
  final double outerRadius;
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

    final innerSize = outerSize * 0.805;
    final innerRadius = outerRadius * 0.785;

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
              width: outerSize,
              height: outerSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isOn
                    ? SwitchDetailScreen._bezelOnColor
                    : SwitchDetailScreen._bezelOffColor,
                borderRadius: BorderRadius.circular(outerRadius),
                boxShadow: <BoxShadow>[
                  if (isOn)
                    BoxShadow(
                      color: SwitchDetailScreen._bezelOnColor
                          .withValues(alpha: 0.30),
                      blurRadius: 28,
                      offset: const Offset(0, 8),
                    )
                  else
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.24),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                ],
              ),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                width: innerSize,
                height: innerSize,
                decoration: BoxDecoration(
                  color: isOn
                      ? SwitchDetailScreen._keycapOnColor
                      : SwitchDetailScreen._keycapOffColor,
                  borderRadius: BorderRadius.circular(innerRadius),
                  boxShadow: <BoxShadow>[
                    if (isOn)
                      BoxShadow(
                        color: const Color(0xFF2B7DE9).withValues(alpha: 0.22),
                        blurRadius: 12,
                        offset: const Offset(0, 3),
                      )
                    else
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.22),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                  ],
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    TweenAnimationBuilder<Color?>(
                      tween: ColorTween(
                        end: isOn
                            ? SwitchDetailScreen._glyphOnColor
                            : SwitchDetailScreen._glyphOffColor,
                      ),
                      duration: const Duration(milliseconds: 240),
                      builder: (context, iconColor, _) {
                        return CustomPaint(
                          size: Size.square(iconSize),
                          painter: _PowerSymbolPainter(
                            color: iconColor ?? SwitchDetailScreen._glyphOffColor,
                          ),
                        );
                      },
                    ),
                    if (busy)
                      SizedBox(
                        width: innerSize - 22,
                        height: innerSize - 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: isOn
                              ? SwitchDetailScreen._glyphOnColor
                              : const Color(0xFF7B818A),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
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
          duration: const Duration(milliseconds: 240),
          style: TextStyle(
            fontSize: channelNumber == null ? 13.5 : 13.0,
            fontWeight: FontWeight.w500,
            color: secondaryLabelColor,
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

class _PowerSymbolPainter extends CustomPainter {
  const _PowerSymbolPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / 16.0;
    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0 * unit
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    final center = Offset(8.0 * unit, 8.3 * unit);
    final arcRadius = 6.1 * unit;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: arcRadius),
      -math.pi / 3.6,
      (3.1 * math.pi) / 2,
      false,
      strokePaint,
    );

    canvas.drawLine(
      Offset(8.0 * unit, 1.3 * unit),
      Offset(8.0 * unit, 7.6 * unit),
      strokePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _PowerSymbolPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Thin circular `(A)` icon painter for the `Auto` (pulse/inching) dock item.
class _AutoPulseIconPainter extends CustomPainter {
  const _AutoPulseIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / 24.0;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.55 * unit
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    final center = Offset(12 * unit, 12 * unit);
    final r = 9.0 * unit;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: r),
      -math.pi * 0.82,
      math.pi * 1.48,
      false,
      stroke,
    );

    // Subtle arrow head on the right side of the circular loop
    canvas.drawLine(
      Offset(20.6 * unit, 8.8 * unit),
      Offset(21.4 * unit, 11.8 * unit),
      stroke,
    );
    canvas.drawLine(
      Offset(18.5 * unit, 11.1 * unit),
      Offset(21.4 * unit, 11.8 * unit),
      stroke,
    );

    // Crisp capital "A" inside
    final aPath = Path()
      ..moveTo(9.1 * unit, 16.0 * unit)
      ..lineTo(12.0 * unit, 8.2 * unit)
      ..lineTo(14.9 * unit, 16.0 * unit)
      ..moveTo(10.1 * unit, 13.5 * unit)
      ..lineTo(13.9 * unit, 13.5 * unit);
    canvas.drawPath(aPath, stroke);
  }

  @override
  bool shouldRepaint(covariant _AutoPulseIconPainter oldDelegate) =>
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
    required this.iconColor,
    required this.labelColor,
    this.buttonKey,
    this.onTap,
    this.icon,
    this.assetPath,
    this.customIconBuilder,
    this.badgeCount = 0,
  });

  final Key? buttonKey;
  final String label;
  final Color iconColor;
  final Color labelColor;
  final VoidCallback? onTap;
  final IconData? icon;
  final String? assetPath;
  final Widget Function(Color color)? customIconBuilder;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        key: buttonKey,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: <Widget>[
                  SizedBox(
                    width: 32,
                    height: 32,
                    child: Center(
                      child: customIconBuilder != null
                          ? customIconBuilder!(iconColor)
                          : assetPath != null
                              ? Image.asset(
                                  assetPath!,
                                  width: 24,
                                  height: 24,
                                  fit: BoxFit.contain,
                                )
                              : Icon(icon, size: 26, color: iconColor),
                    ),
                  ),
                  if (badgeCount > 0)
                    Positioned(
                      right: -6,
                      top: -4,
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: 17,
                          minHeight: 17,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          color: SwitchDetailScreen._badgeRed,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          badgeCount > 9 ? '9+' : '$badgeCount',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            height: 1.0,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                  color: labelColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
