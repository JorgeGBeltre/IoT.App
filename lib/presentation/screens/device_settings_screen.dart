import 'dart:async';

import 'package:flutter/material.dart';

import '../../application/controllers/platform_fleet_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../core/result/result.dart';
import '../../core/validators/provisioning_validators.dart';
import '../../domain/entities/platform_device.dart';
import '../../domain/entities/switch_device.dart';
import '../../domain/entities/wifi_network_entities.dart';
import '../../infrastructure/lan/mdns_zeroconf_lan_adapter.dart';
import '../../infrastructure/provisioning/provisioning_manager.dart';
import '../l10n/app_strings.dart';
import '../l10n/presentation_labels.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import 'firmware_ota_screen.dart';
import 'unified_onboarding_screen.dart';

String formatStartupModeLabel(StartupMode mode, {required bool isEs}) {
  return switch (mode) {
    StartupMode.on => isEs ? 'Encendido' : 'Power ON',
    StartupMode.off => isEs ? 'Apagado' : 'Power OFF',
    StartupMode.stay => isEs ? 'Último estado' : 'Last state',
  };
}

String formatStartupModeDescription(StartupMode mode, {required bool isEs}) {
  return switch (mode) {
    StartupMode.on => isEs
        ? 'Enciende automáticamente al volver la energía eléctrica.'
        : 'Automatically turns ON when power is restored.',
    StartupMode.off => isEs
        ? 'Permanece apagado por seguridad tras un corte eléctrico.'
        : 'Remains OFF safely after a power outage.',
    StartupMode.stay => isEs
        ? 'Recupera el estado exacto que tenía antes del corte.'
        : 'Restores the exact state it had before power loss.',
  };
}

/// Device settings screen (`...` menu on Switch Detail) plus dedicated
/// power-on state, pulse/inching, and Wi-Fi update sub-views.
class DeviceSettingsScreen extends StatefulWidget {
  const DeviceSettingsScreen({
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

  @override
  State<DeviceSettingsScreen> createState() => _DeviceSettingsScreenState();
}

class _DeviceSettingsScreenState extends State<DeviceSettingsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pfc = widget.platformFleetController;
      final pDev = pfc?.findById(widget.platformDeviceId ?? widget.deviceId);
      if (pfc != null && pDev != null) {
        unawaited(pfc.checkDeviceFirmwareAvailability(pDev));
      }
    });
  }

  List<String> _availableRooms() {
    if (widget.platformFleetController != null) {
      return widget.platformFleetController!.availableRooms;
    }
    if (widget.fleetController != null) {
      return widget.fleetController!.availableRooms;
    }
    return SwitchFleetController.defaultRooms;
  }

  Future<void> _showRenameDialog(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev,
  ) async {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final nameCtrl = TextEditingController(text: device.name);
    var selectedRoom = device.room;
    final rooms = _availableRooms();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: p.cardSurface,
          title: Text(s.isEs ? 'Nombre y espacio' : 'Name & Room'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                TextField(
                  key: const Key('device_detail_rename_input'),
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    labelText: s.isEs ? 'Nombre del equipo' : 'Device Name',
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                Text(
                  s.isEs ? 'Espacio asignado' : 'Assigned Room',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: rooms.map((r) {
                    return ChoiceChip(
                      label: Text(r),
                      selected: selectedRoom == r,
                      onSelected: (_) => setDialogState(() => selectedRoom = r),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(s.cancel),
            ),
            FilledButton(
              key: const Key('device_detail_save_rename_btn'),
              onPressed: () async {
                final cleanName = nameCtrl.text.trim();
                Navigator.of(ctx).pop();
                if (cleanName.isEmpty) return;
                if (platformDev != null &&
                    widget.platformFleetController != null) {
                  await widget.platformFleetController!.renameAndMoveRoom(
                    platformDev,
                    name: cleanName,
                    room: selectedRoom,
                  );
                } else if (widget.fleetController != null) {
                  await widget.fleetController!.renameAndAssignRoom(
                    device,
                    name: cleanName,
                    room: selectedRoom,
                  );
                }
              },
              child: Text(s.isEs ? 'Guardar' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmRemove(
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
              ? '¿Deseas desvincular "${device.name}" de tu cuenta? El equipo borrará sus credenciales guardadas y entrará automáticamente en modo de emparejamiento rápido (Quick Pairing).'
              : 'Do you want to unlink "${device.name}" from your account? The device will clear its saved credentials and return to factory Quick Pairing mode.',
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

    if (platformDev != null && widget.platformFleetController != null) {
      final res = await widget.platformFleetController!.unbindDevice(
        platformDev,
      );
      if (!context.mounted) return;
      if (res.isOk) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(res.failureOrNull.toString())),
        );
      }
      return;
    }

    await widget.fleetController?.removeSwitch(device.deviceId);
    if (!context.mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final listenables = <Listenable>[
      if (widget.fleetController != null) widget.fleetController!,
      if (widget.platformFleetController != null)
        widget.platformFleetController!,
    ];

    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) {
        final rawPlatformDev = widget.platformFleetController?.findById(
          widget.platformDeviceId ?? widget.deviceId,
        );
        final localDev = widget.fleetController?.findById(
          rawPlatformDev?.chipId.isNotEmpty == true
              ? rawPlatformDev!.chipId
              : widget.deviceId,
        );
        final platformDev = (rawPlatformDev != null &&
                localDev != null &&
                rawPlatformDev.localSwitch == null)
            ? rawPlatformDev.copyWith(localSwitch: localDev)
            : rawPlatformDev;
        final device = platformDev?.toSwitchDevice() ?? localDev;
        if (device == null) {
          return Scaffold(
            appBar: AppBar(title: Text(s.deviceSettingsTitle)),
            body: Center(
              child: Text(
                s.isEs ? 'Interruptor no disponible.' : 'Switch removed.',
              ),
            ),
          );
        }

        final fwAvailability = platformDev != null
            ? widget.platformFleetController?.firmwareAvailabilityFor(
                platformDev.id,
              )
            : null;
        final otaProgress = platformDev != null
            ? widget.platformFleetController?.otaProgressFor(platformDev.id)
            : null;
        final showSoftwareUpdate = platformDev != null &&
            ((fwAvailability?.updateAvailable == true) ||
                (otaProgress != null &&
                    otaProgress.stage != DeviceOtaStage.idle &&
                    otaProgress.stage != DeviceOtaStage.completed));
        final nextVersionLabel =
            fwAvailability?.availableVersion ?? otaProgress?.version;

        final isOnlineCloud = platformDev?.isOnline ?? false;
        final isOnlineAny = isOnlineCloud || device.onlineLan;
        final connectionSummary = device.onlineLan && isOnlineCloud
            ? (s.isEs
                ? 'Conectado en nube y red local directa'
                : 'Connected via cloud & local network')
            : device.onlineLan
                ? (s.isEs
                    ? 'Disponible en red local • Respuesta inmediata'
                    : 'Available on local network • Instant response')
                : isOnlineCloud
                    ? (s.isEs
                        ? 'Conectado en línea mediante servidor'
                        : 'Connected online via server')
                    : (s.isEs ? 'Sin conexión actual' : 'Currently offline');

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(title: Text(s.deviceSettingsTitle)),
          body: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.spaceLg,
                AppTokens.spaceLg,
                AppTokens.spaceLg,
                AppTokens.space2xl,
              ),
              children: <Widget>[
              _SectionHeader(
                label: s.isEs ? 'IDENTIDAD Y CONEXIÓN' : 'IDENTITY & CONNECTION',
              ),
              const SizedBox(height: AppTokens.spaceSm),
              _SettingsGroupCard(
                children: <Widget>[
                  ListTile(
                    key: const Key('device_detail_edit_btn'),
                    leading: _SettingsIconBadge(
                      child: Image.asset(
                        AppAssets.icRename,
                        width: 20,
                        height: 20,
                      ),
                    ),
                    title: Text(
                      s.isEs ? 'Nombre y espacio' : 'Name & Room',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${device.name}${device.room.isNotEmpty ? " • ${device.room}" : ""}',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () =>
                        _showRenameDialog(context, device, platformDev),
                  ),
                  Divider(color: p.dividerLine, height: 1),
                  ListTile(
                    leading: _SettingsIconBadge(
                      child: Image.asset(
                        AppAssets.deviceSettingLan,
                        width: 22,
                        height: 22,
                      ),
                    ),
                    title: Text(
                      s.isEs ? 'Estado de conectividad' : 'Connection Status',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(connectionSummary),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isOnlineAny
                            ? p.statusOnline.withValues(alpha: 0.14)
                            : p.elevatedInput,
                        borderRadius:
                            BorderRadius.circular(AppTokens.radiusPill),
                      ),
                      child: Text(
                        isOnlineAny
                            ? (s.isEs ? 'EN LÍNEA' : 'ONLINE')
                            : (s.isEs ? 'DESCONECTADO' : 'OFFLINE'),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color:
                              isOnlineAny ? p.statusOnline : p.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceLg),

              _SectionHeader(
                label: s.isEs
                    ? 'COMPORTAMIENTO DEL INTERRUPTOR'
                    : 'SWITCH BEHAVIOR',
              ),
              const SizedBox(height: AppTokens.spaceSm),
              _SettingsGroupCard(
                children: <Widget>[
                  SwitchListTile.adaptive(
                    secondary: _SettingsIconBadge(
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
                          ? 'Mantiene encendido el LED indicador de red'
                          : 'Keeps the network status LED illuminated',
                    ),
                    value: device.sledOnline,
                    onChanged: (val) async {
                      if (platformDev != null &&
                          widget.platformFleetController != null) {
                        await widget.platformFleetController!
                            .setSwitchStatusLed(
                          platformDev,
                          enabled: val,
                        );
                      } else {
                        await widget.fleetController?.setStatusLed(
                          device,
                          enabled: val,
                        );
                      }
                    },
                  ),
                  Divider(color: p.dividerLine, height: 1),
                  ListTile(
                    leading: _SettingsIconBadge(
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
                      s.isEs
                          ? 'Al restablecerse la energía eléctrica'
                          : 'Behavior when AC power is restored',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _ValuePill(
                          label: formatStartupModeLabel(
                            device.startupMode,
                            isEs: s.isEs,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PowerOnStateScreen(
                          deviceId: device.deviceId,
                          fleetController: widget.fleetController,
                          platformFleetController:
                              widget.platformFleetController,
                          platformDeviceId: platformDev?.id,
                        ),
                      ),
                    ),
                  ),
                  Divider(color: p.dividerLine, height: 1),
                  ListTile(
                    leading: _SettingsIconBadge(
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
                          ? 'Apagado automático tras cada encendido'
                          : 'Automatic turn-off pulse timer',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _ValuePill(
                          label: device.pulse.enabled
                              ? '${(device.pulse.widthMs / 1000).toStringAsFixed(1)} s'
                              : (s.isEs ? 'Inactivo' : 'Off'),
                          highlighted: device.pulse.enabled,
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => InchingSettingsScreen(
                          deviceId: device.deviceId,
                          fleetController: widget.fleetController,
                          platformFleetController:
                              widget.platformFleetController,
                          platformDeviceId: platformDev?.id,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceLg),

              _SectionHeader(
                label: s.isEs ? 'RED Y MANTENIMIENTO' : 'NETWORK & MAINTENANCE',
              ),
              const SizedBox(height: AppTokens.spaceSm),
              _SettingsGroupCard(
                children: <Widget>[
                  ListTile(
                    key: const Key('device_settings_change_wifi_tile'),
                    leading: _SettingsIconBadge(
                      child: Image.asset(
                        AppAssets.wifiInputIcon,
                        width: 19,
                        height: 19,
                      ),
                    ),
                    title: Text(
                      s.wifiUpdateTitle,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      (platformDev?.effectiveWifiSsid ?? device.ssid)
                                  ?.isNotEmpty ==
                              true
                          ? (platformDev?.effectiveWifiSsid ?? device.ssid)!
                          : (s.isEs
                              ? 'Cambiar red Wi-Fi 2.4 GHz por MQTT 5'
                              : 'Change 2.4 GHz Wi-Fi network over MQTT 5'),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => DeviceWifiUpdateScreen(
                            deviceId: device.deviceId,
                            platformDeviceId: platformDev?.id,
                            fleetController: widget.fleetController,
                            provisioningManager: widget.provisioningManager,
                            platformFleetController:
                                widget.platformFleetController,
                          ),
                        ),
                      );
                    },
                  ),
                  if (showSoftwareUpdate) ...<Widget>[
                    Divider(color: p.dividerLine, height: 1),
                    ListTile(
                      key: const Key('device_settings_software_update_tile'),
                      leading: _SettingsIconBadge(
                        selected: true,
                        child: Image.asset(
                          AppAssets.otaUpgradable,
                          width: 20,
                          height: 20,
                        ),
                      ),
                      title: Text(
                        s.localOtaTitle,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        nextVersionLabel != null && nextVersionLabel.isNotEmpty
                            ? (s.isEs
                                ? 'Nueva versión: $nextVersionLabel'
                                : 'New version: $nextVersionLabel')
                            : (s.isEs
                                ? 'Actualización disponible'
                                : 'Update available'),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          _ValuePill(
                            label: s.isEs ? 'Disponible' : 'Available',
                            highlighted: true,
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.chevron_right_rounded),
                        ],
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => FirmwareOtaScreen(
                            deviceId: device.deviceId,
                            platformDeviceId: platformDev.id,
                            fleetController: widget.fleetController,
                            platformFleetController:
                                widget.platformFleetController,
                          ),
                        ),
                      ),
                    ),
                  ],
                  Divider(color: p.dividerLine, height: 1),
                  Padding(
                    padding: const EdgeInsets.all(AppTokens.spaceLg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            Text(
                              s.isEs ? 'Identificador' : 'Device ID',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textSecondary,
                              ),
                            ),
                            Text(
                              device.deviceId,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                fontFamily: AppTokens.fontNumbers,
                                color: p.textPrimary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            Text(
                              s.isEs ? 'Modelo' : 'Model',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textSecondary,
                              ),
                            ),
                            Text(
                              device.model,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: p.textPrimary,
                              ),
                            ),
                          ],
                        ),
                        if (device.firmwareVersion.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: <Widget>[
                              Text(
                                s.isEs ? 'Software' : 'Firmware',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textSecondary,
                                ),
                              ),
                              Text(
                                device.firmwareVersion.startsWith('v')
                                    ? device.firmwareVersion
                                    : 'v${device.firmwareVersion}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  fontFamily: AppTokens.fontNumbers,
                                  color: p.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (device.rssiDbm != null) ...<Widget>[
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: <Widget>[
                              Text(
                                s.isEs ? 'Señal Wi-Fi' : 'Wi-Fi Signal',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textSecondary,
                                ),
                              ),
                              Text(
                                '${device.rssiDbm} dBm',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  fontFamily: AppTokens.fontNumbers,
                                  color: p.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceXl),

              OutlinedButton.icon(
                key: const Key('device_detail_unbind_btn'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.statusDanger,
                  side: BorderSide(color: p.statusDanger.withValues(alpha: 0.7)),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  ),
                ),
                onPressed: () =>
                    _confirmRemove(context, device, platformDev),
                icon: const Icon(Icons.link_off_rounded, size: 20),
                label: Text(
                  s.isEs ? 'Desvincular equipo' : 'Unlink Device',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: AppTokens.spaceLg),
            ],
            ),
          ),
        );
      },
    );
  }
}

/// Dedicated Power-On State configuration screen (`ON` / `OFF` / `STAY`).
class PowerOnStateScreen extends StatelessWidget {
  const PowerOnStateScreen({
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
        final rawPlatformDev = platformFleetController?.findById(
          platformDeviceId ?? deviceId,
        );
        final localDev = fleetController?.findById(
          rawPlatformDev?.chipId.isNotEmpty == true
              ? rawPlatformDev!.chipId
              : deviceId,
        );
        final platformDev = (rawPlatformDev != null &&
                localDev != null &&
                rawPlatformDev.localSwitch == null)
            ? rawPlatformDev.copyWith(localSwitch: localDev)
            : rawPlatformDev;
        final device = platformDev?.toSwitchDevice() ?? localDev;
        if (device == null) {
          return Scaffold(appBar: AppBar(title: Text(s.powerOnStateTitle)));
        }

        final options = <({StartupMode mode, String title, String asset})>[
          (
            mode: StartupMode.on,
            title: s.isEs ? 'Encendido al energizar' : 'Power-on: ON',
            asset: AppAssets.startupSwitchOn,
          ),
          (
            mode: StartupMode.off,
            title: s.isEs ? 'Apagado al energizar' : 'Power-on: OFF',
            asset: AppAssets.startupSwitchOff,
          ),
          (
            mode: StartupMode.stay,
            title: s.isEs
                ? 'Conservar último estado'
                : 'Restore Last State',
            asset: AppAssets.uiid32Cycle,
          ),
        ];

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(title: Text(s.powerOnStateTitle)),
          body: ListView.separated(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            itemCount: options.length,
            separatorBuilder: (_, __) =>
                const SizedBox(height: AppTokens.spaceMd),
            itemBuilder: (context, idx) {
              final opt = options[idx];
              final selected = device.startupMode == opt.mode;

              return Container(
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  border: Border.all(
                    color: selected ? p.brandPrimary : p.dividerLine,
                    width: selected ? 1.6 : 1.0,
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
                      vertical: 10,
                    ),
                    leading: _SettingsIconBadge(
                      selected: selected,
                      child: Image.asset(opt.asset, width: 24, height: 24),
                    ),
                    title: Text(
                      opt.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        formatStartupModeDescription(opt.mode, isEs: s.isEs),
                      ),
                    ),
                    trailing: selected
                        ? Image.asset(
                            AppAssets.isSelectCheck,
                            width: 24,
                            height: 24,
                          )
                        : Icon(
                            Icons.radio_button_unchecked_rounded,
                            color: p.textHint,
                          ),
                    onTap: () async {
                      if (platformDev != null &&
                          platformFleetController != null) {
                        await platformFleetController!.setSwitchStartupMode(
                          platformDev,
                          opt.mode,
                        );
                      } else {
                        await fleetController?.setStartupMode(device, opt.mode);
                      }
                    },
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// Dedicated Inching / Auto-Off Pulse configuration screen (`500 ms` intervals).
class InchingSettingsScreen extends StatefulWidget {
  const InchingSettingsScreen({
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

  @override
  State<InchingSettingsScreen> createState() => _InchingSettingsScreenState();
}

class _InchingSettingsScreenState extends State<InchingSettingsScreen> {
  final TextEditingController _msCtrl = TextEditingController();
  bool _initialized = false;

  @override
  void dispose() {
    _msCtrl.dispose();
    super.dispose();
  }

  Future<void> _applyPulse(
    SwitchDevice device,
    PlatformDevice? platformDev,
    bool enabled,
    int ms,
  ) async {
    final s = UiPreferencesScope.of(context).strings;
    final check = ProvisioningValidators.validatePulseWidthMs(ms);
    if (check case Err(:final failure)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.toString())),
      );
      return;
    }
    _msCtrl.text = ms.toString();
    final cfg = PulseConfig(enabled: enabled, widthMs: ms);

    Result<Object?> res;
    if (platformDev != null && widget.platformFleetController != null) {
      res = await widget.platformFleetController!
          .setSwitchPulseConfig(platformDev, cfg);
    } else if (widget.fleetController != null) {
      res = await widget.fleetController!.setPulseConfig(device, cfg);
    } else {
      return;
    }

    if (!mounted) return;
    res.fold(
      onOk: (_) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            enabled
                ? (s.isEs
                    ? 'Modo pulso activado (${(ms / 1000).toStringAsFixed(1)} s).'
                    : 'Inching ON ($ms ms).')
                : (s.isEs ? 'Modo pulso desactivado.' : 'Inching disabled.'),
          ),
        ),
      ),
      onErr: (f) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(f.toString())),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    const presetsMs = <int>[500, 1000, 2000, 5000, 10000, 30000, 60000];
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
        final device = platformDev?.toSwitchDevice() ??
            widget.fleetController?.findById(widget.deviceId);
        if (device == null) {
          return Scaffold(appBar: AppBar(title: Text(s.inchingTitle)));
        }

        if (!_initialized) {
          _msCtrl.text = device.pulse.widthMs.toString();
          _initialized = true;
        }

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(title: Text(s.inchingTitle)),
          body: ListView(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            children: <Widget>[
              _SettingsGroupCard(
                children: <Widget>[
                  SwitchListTile.adaptive(
                    title: Text(
                      s.inchingAction,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(s.inchingRangeHint),
                    value: device.pulse.enabled,
                    onChanged: (enabled) {
                      final ms = int.tryParse(_msCtrl.text.trim()) ??
                          device.pulse.widthMs;
                      _applyPulse(device, platformDev, enabled, ms);
                    },
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceLg),
              Container(
                padding: const EdgeInsets.all(AppTokens.spaceLg),
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  border: Border.all(color: p.dividerLine),
                  boxShadow: p.cardShadows,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      s.isEs
                          ? 'Duración rápida del pulso'
                          : 'Quick Pulse Presets',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: presetsMs.map((preset) {
                        final label = preset < 1000
                            ? '$preset ms'
                            : '${preset ~/ 1000} s';
                        final selected =
                            device.pulse.enabled && device.pulse.widthMs == preset;
                        return ChoiceChip(
                          label: Text(label),
                          selected: selected,
                          onSelected: (_) =>
                              _applyPulse(device, platformDev, true, preset),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: AppTokens.spaceLg),
                    TextField(
                      controller: _msCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: s.isEs
                            ? 'Duración personalizada en ms (múltiplo de 500)'
                            : 'Custom duration in ms (multiple of 500)',
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () {
                          final ms = int.tryParse(_msCtrl.text.trim()) ?? 1000;
                          _applyPulse(device, platformDev, true, ms);
                        },
                        child: Text(
                          s.isEs
                              ? 'Guardar duración del pulso'
                              : 'Save Pulse Width',
                        ),
                      ),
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

typedef LanHttpProbeCallback = Future<
    ({
      bool reachable,
      String? ssid,
      String? localIp,
      String? lanProof,
    })> Function(String hostIp);

/// Dedicated `DeviceWifiUpdateScreen` enforcing same-local-Wi-Fi verification
/// before dispatching new Wi-Fi credentials over MQTT 5.0 (`POST /api/v1/devices/{id}/wifi`).
class DeviceWifiUpdateScreen extends StatefulWidget {
  const DeviceWifiUpdateScreen({
    super.key,
    required this.deviceId,
    this.platformDeviceId,
    this.fleetController,
    this.provisioningManager,
    this.platformFleetController,
    this.lanProbeOverride,
  });

  final String deviceId;
  final String? platformDeviceId;
  final SwitchFleetController? fleetController;
  final ProvisioningManager? provisioningManager;
  final PlatformFleetController? platformFleetController;
  final LanHttpProbeCallback? lanProbeOverride;

  @override
  State<DeviceWifiUpdateScreen> createState() => _DeviceWifiUpdateScreenState();
}

class _DeviceWifiUpdateScreenState extends State<DeviceWifiUpdateScreen> {
  final TextEditingController _ssidCtrl = TextEditingController();
  final TextEditingController _pwdCtrl = TextEditingController();
  bool _obscure = true;
  bool _isOpenNetwork = false;
  bool _inspecting = false;
  bool _submitting = false;

  WifiEnvironmentSnapshot? _env;
  List<ScannedWifiNetwork> _scannedNetworks = const <ScannedWifiNetwork>[];
  Set<String> _savedSsidsLower = const <String>{};
  WifiSecurityType _selectedSecurity = WifiSecurityType.wpa2;
  String? _selectedBssid;

  bool _lanReachable = false;
  String? _lanSsid;
  String? _lanLocalIp;
  String? _lanProof;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_inspectLocalNetworkAndScan(forceScan: false));
      }
    });
  }

  @override
  void dispose() {
    _ssidCtrl.dispose();
    _pwdCtrl.dispose();
    super.dispose();
  }

  (PlatformDevice?, SwitchDevice?) _resolveDevices() {
    final rawPlatform = widget.platformFleetController?.findById(
      widget.platformDeviceId ?? widget.deviceId,
    );
    final localDev = widget.fleetController?.findById(
      rawPlatform?.chipId.isNotEmpty == true
          ? rawPlatform!.chipId
          : widget.deviceId,
    );
    final platformDev = (rawPlatform != null &&
            localDev != null &&
            rawPlatform.localSwitch == null)
        ? rawPlatform.copyWith(localSwitch: localDev)
        : rawPlatform;
    final switchDev = platformDev?.toSwitchDevice() ?? localDev;
    return (platformDev, switchDev);
  }

  Future<void> _inspectLocalNetworkAndScan({required bool forceScan}) async {
    if (_inspecting) return;
    setState(() => _inspecting = true);
    try {
      final (platformDev, switchDev) = _resolveDevices();
      final pm = widget.provisioningManager;
      WifiEnvironmentSnapshot? env;
      var networks = const <ScannedWifiNetwork>[];
      var savedLower = <String>{};

      if (pm != null) {
        env = await pm.wifiScanner.getEnvironment();
        await pm.refreshWifiNetworks(
          forceRefresh: forceScan,
          requestPermissionsIfNeeded: forceScan,
        );
        env = pm.wifiEnvironment ?? env;
        networks = pm.availableWifiNetworks
            .where((n) => !n.isDeviceHotspot && !n.is5Ghz)
            .toList(growable: false);
        final saved = await pm.credentialStore.listSavedProfiles();
        savedLower = saved.map((p) => p.ssid.trim().toLowerCase()).toSet();
      }

      final candidateIp =
          (platformDev?.effectiveLocalIp ?? switchDev?.hostIp ?? '').trim();
      var reachable = false;
      String? lanSsid;
      String? lanIp;
      String? lanProof;

      if (candidateIp.isNotEmpty) {
        final probeFn =
            widget.lanProbeOverride ?? MdnsZeroconfLanAdapter.probeDirectHttpInfo;
        final probe = await probeFn(candidateIp);
        reachable = probe.reachable;
        lanSsid = probe.ssid;
        lanIp = probe.localIp;
        lanProof = probe.lanProof;
      }

      if (!mounted) return;
      setState(() {
        _env = env;
        _scannedNetworks = networks;
        _savedSsidsLower = savedLower;
        _lanReachable = reachable;
        _lanSsid = lanSsid;
        _lanLocalIp = lanIp;
        _lanProof = lanProof;
      });
    } finally {
      if (mounted) {
        setState(() => _inspecting = false);
      }
    }
  }

  static bool _sameIpv4Subnet24(String a, String b) {
    final partsA = a.trim().split('.');
    final partsB = b.trim().split('.');
    if (partsA.length != 4 || partsB.length != 4) return true;
    for (var i = 0; i < 4; i++) {
      final oa = int.tryParse(partsA[i]);
      final ob = int.tryParse(partsB[i]);
      if (oa == null || ob == null || oa < 0 || oa > 255 || ob < 0 || ob > 255) {
        return true;
      }
      if (i < 3 && oa != ob) {
        return false;
      }
    }
    return true;
  }

  ({bool allowed, String message, String? deviceSsid, String? phoneSsid})
      _evaluateSameWifiPolicy({
    required PlatformDevice? platformDev,
    required SwitchDevice device,
    required bool isEs,
  }) {
    // Pure local LAN mode (unit/widget tests without cloud controller)
    if (widget.platformFleetController == null &&
        widget.provisioningManager == null &&
        widget.fleetController != null) {
      if (!device.onlineLan) {
        return (
          allowed: false,
          message: isEs
              ? 'El interruptor no está accesible en la red local.'
              : 'The switch is not reachable on the local network.',
          deviceSsid: device.ssid,
          phoneSsid: null,
        );
      }
      return (
        allowed: true,
        message: isEs
            ? 'Misma red local verificada.'
            : 'Same local network verified.',
        deviceSsid: device.ssid,
        phoneSsid: device.ssid,
      );
    }

    final isOnlineCloud = platformDev?.isOnline ?? false;
    final isOnlineLan = device.onlineLan || _lanReachable;
    final deviceSsid = (_lanSsid?.trim().isNotEmpty == true
            ? _lanSsid!.trim()
            : null) ??
        platformDev?.effectiveWifiSsid ??
        (device.ssid?.trim().isNotEmpty == true ? device.ssid!.trim() : null);
    final phoneSsid = (_env?.currentSsid?.trim().isNotEmpty == true)
        ? _env!.currentSsid!.trim()
        : null;

    if (!isOnlineCloud && !isOnlineLan) {
      return (
        allowed: false,
        message: isEs
            ? 'El dispositivo está sin conexión. Debe estar en línea en tu misma red Wi-Fi para recibir credenciales por MQTT 5.'
            : 'The device is offline. It must be online on your same Wi-Fi network to adopt credentials via MQTT 5.',
        deviceSsid: deviceSsid,
        phoneSsid: phoneSsid,
      );
    }

    if (_env != null && !_env!.wifiEnabled) {
      return (
        allowed: false,
        message: isEs
            ? 'El Wi-Fi de tu teléfono está desactivado o usas datos móviles. Conéctate a la misma red Wi-Fi del dispositivo para cambiarla.'
            : 'Your phone Wi-Fi is off or on cellular data. Connect to the same Wi-Fi network as the device first.',
        deviceSsid: deviceSsid,
        phoneSsid: phoneSsid,
      );
    }

    if (phoneSsid != null &&
        deviceSsid != null &&
        phoneSsid.toLowerCase() != deviceSsid.toLowerCase()) {
      return (
        allowed: false,
        message: isEs
            ? 'No estás en la misma red Wi-Fi. El dispositivo está en "$deviceSsid" y tu teléfono en "$phoneSsid".'
            : 'Not on the same Wi-Fi network. Device is on "$deviceSsid" while your phone is on "$phoneSsid".',
        deviceSsid: deviceSsid,
        phoneSsid: phoneSsid,
      );
    }

    final phoneIp = _env?.currentIpv4?.trim();
    final devIp = (_lanLocalIp?.trim().isNotEmpty == true
            ? _lanLocalIp!.trim()
            : null) ??
        platformDev?.effectiveLocalIp ??
        (device.hostIp.trim().isNotEmpty ? device.hostIp.trim() : null);
    if (phoneIp != null &&
        phoneIp.isNotEmpty &&
        devIp != null &&
        devIp.isNotEmpty &&
        !_sameIpv4Subnet24(phoneIp, devIp)) {
      return (
        allowed: false,
        message: isEs
            ? 'Tu teléfono ($phoneIp) no está en el mismo segmento de red local que el dispositivo ($devIp).'
            : 'Your phone ($phoneIp) is not on the same local subnet as the device ($devIp).',
        deviceSsid: deviceSsid,
        phoneSsid: phoneSsid,
      );
    }

    final ssidMatched = phoneSsid != null &&
        deviceSsid != null &&
        phoneSsid.toLowerCase() == deviceSsid.toLowerCase();
    final lanVerified = _lanReachable || device.onlineLan;

    if (!ssidMatched && !lanVerified) {
      return (
        allowed: false,
        message: isEs
            ? 'No se pudo comprobar que tu teléfono esté en la misma red Wi-Fi local del dispositivo. Conéctate al mismo Wi-Fi y toca Verificar.'
            : 'Could not verify that your phone shares the same local Wi-Fi network as the device. Connect to the same Wi-Fi and tap Verify.',
        deviceSsid: deviceSsid,
        phoneSsid: phoneSsid,
      );
    }

    return (
      allowed: true,
      message: isEs
          ? 'Misma red Wi-Fi local verificada • Envío cifrado por MQTT 5.0'
          : 'Same local Wi-Fi verified • Dispatched over MQTT 5.0',
      deviceSsid: deviceSsid,
      phoneSsid: phoneSsid,
    );
  }

  Future<void> _selectScannedNetwork(ScannedWifiNetwork net) async {
    setState(() {
      _ssidCtrl.text = net.ssid;
      _isOpenNetwork = !net.isProtected;
      _selectedSecurity = net.securityType;
      _selectedBssid = net.bssid;
      if (_isOpenNetwork) {
        _pwdCtrl.clear();
      }
    });
    if (!net.isProtected) return;
    final store = widget.provisioningManager?.credentialStore;
    if (store == null) return;
    final saved = await store.findCredential(
      ssid: net.ssid,
      securityType: net.securityType,
      bssid: net.bssid,
    );
    if (!mounted) return;
    if (saved != null && _ssidCtrl.text.trim() == net.ssid) {
      setState(() {
        _pwdCtrl.text = saved.password;
      });
    }
  }

  Future<void> _submitWifiChange({
    required PlatformDevice? platformDev,
    required SwitchDevice device,
    required String? verifiedPhoneSsid,
  }) async {
    final uiPrefs = UiPreferencesScope.of(context);
    final s = uiPrefs.strings;
    final lang = uiPrefs.language;
    final targetSsid = _ssidCtrl.text.trim();
    final targetPwd = _isOpenNetwork ? '' : _pwdCtrl.text;

    final ssidValidation = ProvisioningValidators.validateSsid(targetSsid);
    if (ssidValidation case Err(:final failure)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            PresentationLabels.sanitizeUserFacingError(
              failure.toString(),
              language: lang,
            ),
          ),
        ),
      );
      return;
    }
    if (!_isOpenNetwork) {
      if (targetPwd.length < 8) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.isEs
                  ? 'La contraseña Wi-Fi debe tener al menos 8 caracteres.'
                  : 'Wi-Fi password must be at least 8 characters.',
            ),
          ),
        );
        return;
      }
      final pwdValidation = ProvisioningValidators.validateWifiPassword(targetPwd);
      if (pwdValidation case Err(:final failure)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              PresentationLabels.sanitizeUserFacingError(
                failure.toString(),
                language: lang,
              ),
            ),
          ),
        );
        return;
      }
    }

    setState(() => _submitting = true);
    try {
      if (platformDev != null && widget.platformFleetController != null) {
        final effectiveClientSsid = verifiedPhoneSsid ??
            (_lanReachable ? _lanSsid : null) ??
            (device.onlineLan ? device.ssid : null);
        final res = await widget.platformFleetController!.changeDeviceWifi(
          platformDev,
          ssid: targetSsid,
          password: targetPwd,
          clientWifiSsid: effectiveClientSsid,
          lanProof: _lanProof ?? device.lanProof,
        );
        if (!mounted) return;
        await res.fold(
          onOk: (_) async {
            final store = widget.provisioningManager?.credentialStore;
            if (store != null) {
              await store.saveOrUpdateCredential(
                ssid: targetSsid,
                password: targetPwd,
                securityType: _isOpenNetwork
                    ? WifiSecurityType.open
                    : _selectedSecurity,
                bssid: _selectedBssid,
              );
            }
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  s.isEs
                      ? 'Credenciales enviadas por MQTT 5. El dispositivo adoptará "$targetSsid".'
                      : 'Credentials sent via MQTT 5. The device will adopt "$targetSsid".',
                ),
              ),
            );
            Navigator.of(context).pop();
          },
          onErr: (f) async {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  PresentationLabels.sanitizeUserFacingError(
                    f.toString(),
                    language: lang,
                  ),
                ),
              ),
            );
          },
        );
        return;
      }

      if (widget.fleetController != null) {
        final res = await widget.fleetController!.updateDeviceWifi(
          device,
          ssid: targetSsid,
          password: targetPwd,
        );
        if (!mounted) return;
        res.fold(
          onOk: (_) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  s.isEs
                      ? 'Red Wi-Fi actualizada correctamente.'
                      : 'Wi-Fi network updated.',
                ),
              ),
            );
            Navigator.of(context).pop();
          },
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
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final listenables = <Listenable>[
      if (widget.fleetController != null) widget.fleetController!,
      if (widget.platformFleetController != null)
        widget.platformFleetController!,
    ];

    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) {
        final (platformDev, device) = _resolveDevices();
        if (device == null) {
          return Scaffold(
            backgroundColor: p.pageBg,
            appBar: AppBar(title: Text(s.wifiUpdateTitle)),
            body: Center(
              child: Text(
                s.isEs ? 'Interruptor no encontrado.' : 'Switch not found.',
              ),
            ),
          );
        }

        final policy = _evaluateSameWifiPolicy(
          platformDev: platformDev,
          device: device,
          isEs: s.isEs,
        );
        final isDeviceOnline =
            (platformDev?.isOnline ?? false) || device.onlineLan || _lanReachable;

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(
            title: Text(s.wifiUpdateTitle),
            actions: <Widget>[
              IconButton(
                key: const Key('wifi_update_verify_btn'),
                tooltip: s.isEs ? 'Verificar red local' : 'Verify local network',
                onPressed: _inspecting
                    ? null
                    : () => _inspectLocalNetworkAndScan(forceScan: true),
                icon: _inspecting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.spaceLg,
                AppTokens.spaceLg,
                AppTokens.spaceLg,
                AppTokens.space2xl,
              ),
              children: <Widget>[
                // Same-Wi-Fi Verification Banner
                Container(
                  key: const Key('wifi_update_policy_banner'),
                  padding: const EdgeInsets.all(AppTokens.spaceLg),
                  decoration: BoxDecoration(
                    color: policy.allowed
                        ? p.statusOnline.withValues(alpha: 0.10)
                        : p.statusDanger.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                    border: Border.all(
                      color: policy.allowed
                          ? p.statusOnline.withValues(alpha: 0.35)
                          : p.statusDanger.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(
                            policy.allowed
                                ? Icons.verified_user_rounded
                                : Icons.gpp_maybe_rounded,
                            size: 20,
                            color: policy.allowed
                                ? p.statusOnline
                                : p.statusDanger,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              policy.allowed
                                  ? (s.isEs
                                      ? 'Validación de red local aprobada'
                                      : 'Local Wi-Fi validation passed')
                                  : (s.isEs
                                      ? 'Cambio de red bloqueado fuera de la red local'
                                      : 'Wi-Fi change blocked outside local network'),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        policy.message,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: <Widget>[
                          _ValuePill(
                            label: s.isEs
                                ? 'Dispositivo: ${policy.deviceSsid ?? "Sin SSID"}'
                                : 'Device: ${policy.deviceSsid ?? "Unknown"}',
                            highlighted: policy.allowed,
                          ),
                          if (policy.phoneSsid != null)
                            _ValuePill(
                              label: s.isEs
                                  ? 'Teléfono: ${policy.phoneSsid}'
                                  : 'Phone: ${policy.phoneSsid}',
                              highlighted: policy.allowed,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Nearby 2.4 GHz Wi-Fi Networks Picker
                if (_scannedNetworks.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppTokens.spaceLg),
                  _SectionHeader(
                    label: s.isEs
                        ? 'REDES WI-FI 2.4 GHZ DETECTADAS'
                        : 'DETECTED 2.4 GHZ WI-FI NETWORKS',
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
                  _SettingsGroupCard(
                    children: <Widget>[
                      for (var i = 0; i < _scannedNetworks.length; i++) ...<
                          Widget>[
                        if (i > 0) Divider(color: p.dividerLine, height: 1),
                        Builder(
                          builder: (context) {
                            final net = _scannedNetworks[i];
                            final isSelected =
                                _ssidCtrl.text.trim() == net.ssid;
                            final isRemembered = _savedSsidsLower
                                .contains(net.ssid.trim().toLowerCase());
                            return ListTile(
                              dense: true,
                              selected: isSelected,
                              leading: Icon(
                                net.signalBars >= 3
                                    ? Icons.wifi_rounded
                                    : Icons.wifi_2_bar_rounded,
                                color: isSelected
                                    ? p.brandPrimary
                                    : p.textSecondary,
                              ),
                              title: Text(
                                net.ssid,
                                style: TextStyle(
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                ),
                              ),
                              subtitle: isRemembered
                                  ? Text(
                                      s.isEs
                                          ? 'Contraseña guardada disponible'
                                          : 'Saved password available',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: p.brandPrimary,
                                      ),
                                    )
                                  : null,
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  if (net.isProtected)
                                    Icon(
                                      Icons.lock_outline_rounded,
                                      size: 16,
                                      color: p.textSecondary,
                                    ),
                                  if (isSelected) ...<Widget>[
                                    const SizedBox(width: 6),
                                    Icon(
                                      Icons.check_circle_rounded,
                                      size: 18,
                                      color: p.brandPrimary,
                                    ),
                                  ],
                                ],
                              ),
                              onTap: () => _selectScannedNetwork(net),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ],

                const SizedBox(height: AppTokens.spaceLg),
                _SectionHeader(
                  label: s.isEs
                      ? 'NUEVA RED WI-FI DE DESTINO'
                      : 'TARGET WI-FI NETWORK',
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Container(
                  padding: const EdgeInsets.all(AppTokens.spaceLg),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                    border: Border.all(color: p.dividerLine),
                    boxShadow: p.cardShadows,
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        TextField(
                          key: const Key('wifi_update_ssid_input'),
                          controller: _ssidCtrl,
                          enabled: policy.allowed && !_submitting,
                          decoration: InputDecoration(
                            labelText: s.wifiSsidLabel,
                            hintText:
                                s.isEs ? 'Red Wi-Fi 2.4 GHz' : '2.4 GHz SSID',
                            prefixIcon: Padding(
                              padding: const EdgeInsets.all(13),
                              child: Image.asset(
                                AppAssets.wifiInputIcon,
                                width: 20,
                                height: 20,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceSm),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: _isOpenNetwork,
                          onChanged: (!policy.allowed || _submitting)
                              ? null
                              : (val) => setState(() {
                                    _isOpenNetwork = val;
                                    if (val) _pwdCtrl.clear();
                                  }),
                          title: Text(
                            s.isEs
                                ? 'Red abierta (sin contraseña)'
                                : 'Open network (no password)',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (!_isOpenNetwork) ...<Widget>[
                          const SizedBox(height: AppTokens.spaceSm),
                          TextField(
                            key: const Key('wifi_update_password_input'),
                            controller: _pwdCtrl,
                            enabled: policy.allowed && !_submitting,
                            obscureText: _obscure,
                            decoration: InputDecoration(
                              labelText: s.wifiPasswordLabel,
                              prefixIcon: Padding(
                                padding: const EdgeInsets.all(13),
                                child: Image.asset(
                                  AppAssets.pwdInputIcon,
                                  width: 20,
                                  height: 20,
                                ),
                              ),
                              suffixIcon: IconButton(
                                onPressed: () =>
                                    setState(() => _obscure = !_obscure),
                                icon: Image.asset(
                                  _obscure
                                      ? AppAssets.pwdInvisibleIcon
                                      : AppAssets.pwdVisibleIcon,
                                  width: 22,
                                  height: 18,
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: AppTokens.spaceMd),
                        Text(
                          s.isEs
                              ? 'El interruptor intentará conectarse a la nueva red y volverá automáticamente a la red anterior si falla la autenticación.'
                              : 'The switch will adopt the new network and automatically roll back to the previous Wi-Fi if association fails.',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.35,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: AppTokens.spaceXl),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const Key('wifi_update_submit_btn'),
                    onPressed: (!policy.allowed || _submitting)
                        ? null
                        : () => _submitWifiChange(
                              platformDev: platformDev,
                              device: device,
                              verifiedPhoneSsid: policy.phoneSsid,
                            ),
                    icon: _submitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.wifi_protected_setup_rounded),
                    label: Text(
                      s.isEs
                          ? 'Cambiar red Wi-Fi por MQTT 5'
                          : 'Update Wi-Fi via MQTT 5',
                    ),
                  ),
                ),

                if (!isDeviceOnline &&
                    widget.provisioningManager != null &&
                    widget.platformFleetController != null) ...<Widget>[
                  const SizedBox(height: AppTokens.spaceLg),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).pushReplacement(
                        MaterialPageRoute<void>(
                          builder: (_) => UnifiedOnboardingScreen(
                            provisioningManager: widget.provisioningManager!,
                            platformFleetController:
                                widget.platformFleetController!,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.bluetooth_searching_rounded),
                    label: Text(
                      s.isEs
                          ? 'Recuperar conexión por proximidad / punto de acceso'
                          : 'Recover offline device via proximity / hotspot',
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: p.textSecondary,
        ),
      ),
    );
  }
}

class _SettingsIconBadge extends StatelessWidget {
  const _SettingsIconBadge({
    required this.child,
    this.selected = false,
  });

  final Widget child;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected ? p.brandTintFill : p.elevatedInput,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
      ),
      child: child,
    );
  }
}

class _ValuePill extends StatelessWidget {
  const _ValuePill({
    required this.label,
    this.highlighted = false,
  });

  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: highlighted ? p.brandTintFill : p.elevatedInput,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: highlighted ? p.brandPrimary : p.textSecondary,
        ),
      ),
    );
  }
}

class _SettingsGroupCard extends StatelessWidget {
  const _SettingsGroupCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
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
        child: Column(children: children),
      ),
    );
  }
}
