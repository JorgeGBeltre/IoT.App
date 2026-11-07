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
import '../widgets/display_as_catalog.dart';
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

  Future<void> _showAssignLocationDialog(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev,
  ) async {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final customCtrl = TextEditingController(text: device.room);
    var selectedRoom = device.room;
    final rooms = _availableRooms();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: p.cardSurface,
          title: Text(s.isEs ? 'Asignar ubicación' : 'Assign Location'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: rooms.map((r) {
                    return ChoiceChip(
                      label: Text(r),
                      selected: selectedRoom == r,
                      onSelected: (_) {
                        setDialogState(() {
                          selectedRoom = r;
                          customCtrl.text = r;
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                TextField(
                  key: const Key('device_settings_location_input'),
                  controller: customCtrl,
                  onChanged: (v) =>
                      setDialogState(() => selectedRoom = v.trim()),
                  decoration: InputDecoration(
                    labelText: s.isEs
                        ? 'Ubicación personalizada (ej. Sala, Cocina)'
                        : 'Custom location (e.g. Living Room)',
                  ),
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
              key: const Key('device_settings_save_location_btn'),
              onPressed: () async {
                final cleanRoom = customCtrl.text.trim();
                Navigator.of(ctx).pop();
                if (platformDev != null &&
                    widget.platformFleetController != null) {
                  await widget.platformFleetController!
                      .updateDevicePreferences(
                    platformDev,
                    room: cleanRoom,
                  );
                } else if (widget.fleetController != null) {
                  await widget.fleetController!.renameAndAssignRoom(
                    device,
                    name: device.name,
                    room: cleanRoom,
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

  Future<void> _updatePreferenceFlags(
    SwitchDevice device,
    PlatformDevice? platformDev, {
    String? displayAs,
    bool? lanControlEnabled,
    bool? pushNoticeEnabled,
    bool? offlineAlertEnabled,
  }) async {
    if (platformDev != null && widget.platformFleetController != null) {
      final res = await widget.platformFleetController!.updateDevicePreferences(
        platformDev,
        displayAs: displayAs,
        lanControlEnabled: lanControlEnabled,
        pushNoticeEnabled: pushNoticeEnabled,
        offlineAlertEnabled: offlineAlertEnabled,
      );
      if (!mounted) return;
      if (res case Err(:final failure)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(failure.toString())),
        );
      }
      return;
    }
    widget.fleetController?.upsertProvisionedSwitch(
      device.copyWith(
        displayAs: displayAs,
        lanControlEnabled: lanControlEnabled,
      ),
    );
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

        final rawCurrentVer = (fwAvailability?.currentVersion.isNotEmpty == true
                ? fwAvailability!.currentVersion
                : (platformDev?.firmwareVersion.isNotEmpty == true
                    ? platformDev!.firmwareVersion
                    : device.firmwareVersion))
            .replaceFirst(RegExp(r'^v', caseSensitive: false), '')
            .trim();
        final versionLabel = rawCurrentVer.isNotEmpty ? rawCurrentVer : '1.0.0';

        final displayAsOpt = resolveDisplayAsOption(
          platformDev?.displayAs.isNotEmpty == true
              ? platformDev!.displayAs
              : device.displayAs,
        );
        final lanEnabled =
            platformDev?.lanControlEnabled ?? device.lanControlEnabled;
        final pushNoticeEnabled = platformDev?.pushNoticeEnabled ?? true;
        final offlineAlertEnabled = platformDev?.offlineAlertEnabled ?? true;
        final wifiLabel = (platformDev?.effectiveWifiSsid.isNotEmpty == true
                ? platformDev!.effectiveWifiSsid
                : (device.ssid ?? ''))
            .trim();

        final groupedCanvasBg =
            p.isDark ? p.pageBg : const Color(0xFFF4F5F7);
        final headerBg = p.isDark ? p.cardSurface : const Color(0xFFFFFFFF);
        final dividerColor =
            p.isDark ? p.dividerLine : const Color(0xFFEEEEEE);

        return Scaffold(
          backgroundColor: groupedCanvasBg,
          appBar: AppBar(
            backgroundColor: headerBg,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            centerTitle: true,
            title: Text(
              s.deviceSettingsTitle,
              style: TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
          ),
          body: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: AppTokens.space2xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                // =========================================================
                // 1. Basic info / Información básica
                // =========================================================
                _CleanSectionBand(
                  label: s.isEs ? 'Información básica' : 'Basic info',
                ),
                _CleanGroupedBlock(
                  dividerColor: dividerColor,
                  children: <Widget>[
                    _CleanSettingsRow(
                      rowKey: const Key('device_detail_edit_btn'),
                      title: s.isEs ? 'Nombre' : 'Name',
                      trailingText: device.name,
                      onTap: () =>
                          _showRenameDialog(context, device, platformDev),
                    ),
                    if (showSoftwareUpdate)
                      _CleanSettingsRow(
                        rowKey:
                            const Key('device_settings_software_update_tile'),
                        title: s.isEs
                            ? 'Versión actual: $versionLabel'
                            : 'Current Version: $versionLabel',
                        trailingText: nextVersionLabel != null &&
                                nextVersionLabel.isNotEmpty
                            ? (s.isEs
                                ? 'Nueva versión: $nextVersionLabel'
                                : 'New version: $nextVersionLabel')
                            : (s.isEs
                                ? 'Actualización disponible'
                                : 'Update available'),
                        highlightDot: true,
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
                      )
                    else
                      _CleanSettingsRow(
                        rowKey:
                            const Key('device_settings_current_version_tile'),
                        title: s.isEs
                            ? 'Versión actual: $versionLabel'
                            : 'Current Version: $versionLabel',
                        trailingText:
                            s.isEs ? 'Última versión' : 'Latest Version',
                        onTap: () async {
                          if (platformDev != null &&
                              widget.platformFleetController != null) {
                            await widget.platformFleetController!
                                .checkDeviceFirmwareAvailability(platformDev);
                            if (!context.mounted) return;
                            final refreshed = widget.platformFleetController!
                                .firmwareAvailabilityFor(platformDev.id);
                            if (refreshed?.updateAvailable == true) {
                              return;
                            }
                          }
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                s.isEs
                                    ? 'El dispositivo ya cuenta con la última versión ($versionLabel).'
                                    : 'The device is already on the latest version ($versionLabel).',
                              ),
                            ),
                          );
                        },
                      ),
                    _CleanSettingsRow(
                      rowKey: const Key('device_settings_display_as_tile'),
                      title: s.isEs ? 'Mostrar como' : 'Display As',
                      trailingText: displayAsOpt.label(isEs: s.isEs),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => DisplayAsScreen(
                            initialDisplayAs: displayAsOpt.key,
                            onSave: (pickedKey) => _updatePreferenceFlags(
                              device,
                              platformDev,
                              displayAs: pickedKey,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                // =========================================================
                // 2. Shortcuts / Accesos rápidos
                // =========================================================
                _CleanSectionBand(
                  label: s.isEs ? 'Accesos rápidos' : 'Shortcuts',
                ),
                _CleanGroupedBlock(
                  dividerColor: dividerColor,
                  children: <Widget>[
                    _CleanSettingsRow(
                      rowKey: const Key('device_settings_assign_location_tile'),
                      title:
                          s.isEs ? 'Asignar ubicación' : 'Assign Location',
                      trailingText: device.room.isNotEmpty
                          ? device.room
                          : (s.isEs ? 'Sin asignar' : 'Unassigned'),
                      onTap: () => _showAssignLocationDialog(
                        context,
                        device,
                        platformDev,
                      ),
                    ),
                    _CleanSettingsToggleRow(
                      switchKey:
                          const Key('device_settings_lan_control_switch'),
                      title: s.isEs ? 'Control LAN' : 'LAN control',
                      value: lanEnabled,
                      onChanged: (val) => _updatePreferenceFlags(
                        device,
                        platformDev,
                        lanControlEnabled: val,
                      ),
                    ),
                  ],
                ),

                // =========================================================
                // 3. Device Options / Opciones del dispositivo
                // =========================================================
                _CleanSectionBand(
                  label: s.isEs ? 'Opciones del dispositivo' : 'Device options',
                ),
                _CleanGroupedBlock(
                  dividerColor: dividerColor,
                  children: <Widget>[
                    _CleanSettingsToggleRow(
                      switchKey:
                          const Key('device_settings_push_notice_switch'),
                      title: s.isEs
                          ? 'Notificaciones de actividad'
                          : 'Push Notice',
                      value: pushNoticeEnabled,
                      onChanged: (val) => _updatePreferenceFlags(
                        device,
                        platformDev,
                        pushNoticeEnabled: val,
                      ),
                    ),
                    _CleanSettingsToggleRow(
                      switchKey:
                          const Key('device_settings_offline_alert_switch'),
                      title:
                          s.isEs ? 'Alerta de desconexión' : 'Offline Alert',
                      value: offlineAlertEnabled,
                      onChanged: (val) => _updatePreferenceFlags(
                        device,
                        platformDev,
                        offlineAlertEnabled: val,
                      ),
                    ),
                    _CleanSettingsRow(
                      rowKey: const Key('device_settings_logs_tile'),
                      title: s.isEs ? 'Registros' : 'Logs',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => DeviceLogsScreen(
                            deviceName: device.name,
                            platformDevice: platformDev,
                            platformFleetController:
                                widget.platformFleetController,
                          ),
                        ),
                      ),
                    ),
                    _CleanSettingsToggleRow(
                      switchKey:
                          const Key('device_settings_network_led_switch'),
                      title: s.networkIndicatorTitle,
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
                    _CleanSettingsRow(
                      rowKey: const Key('device_settings_power_on_tile'),
                      title: s.powerOnStateTitle,
                      trailingText: formatStartupModeLabel(
                        device.startupMode,
                        isEs: s.isEs,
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
                    _CleanSettingsRow(
                      rowKey: const Key('device_settings_inching_tile'),
                      title: s.inchingTitle,
                      trailingText: device.pulse.enabled
                          ? '${(device.pulse.widthMs / 1000).toStringAsFixed(1)} s'
                          : (s.isEs ? 'Inactivo' : 'Off'),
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
                    _CleanSettingsRow(
                      rowKey: const Key('device_settings_change_wifi_tile'),
                      title: s.wifiUpdateTitle,
                      trailingText: wifiLabel.isNotEmpty
                          ? wifiLabel
                          : (s.isEs ? 'Configurar' : 'Configure'),
                      onTap: () => Navigator.of(context).push(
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
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 22),

                // =========================================================
                // 4. Clean Unlink / Delete Action Card
                // =========================================================
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.spaceLg,
                  ),
                  child: Material(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      key: const Key('device_detail_unbind_btn'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _confirmRemove(context, device, platformDev),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        alignment: Alignment.center,
                        child: Text(
                          s.isEs ? 'Desvincular equipo' : 'Unlink Device',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: p.statusDanger,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Dedicated `Display As` (`Mostrar como`) selection screen with 12 rounded
/// white appliance cards, pastel icon badges, and top-right `Guardar` / `Save`.
class DisplayAsScreen extends StatefulWidget {
  const DisplayAsScreen({
    super.key,
    required this.initialDisplayAs,
    required this.onSave,
  });

  final String initialDisplayAs;
  final Future<void> Function(String selectedKey) onSave;

  @override
  State<DisplayAsScreen> createState() => _DisplayAsScreenState();
}

class _DisplayAsScreenState extends State<DisplayAsScreen> {
  late String _selectedKey;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selectedKey = normalizeDisplayAsKey(widget.initialDisplayAs);
  }

  Future<void> _handleSave() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.onSave(_selectedKey);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final canvasBg = p.isDark ? p.pageBg : const Color(0xFFF4F5F7);
    final headerBg = p.isDark ? p.cardSurface : const Color(0xFFFFFFFF);

    return Scaffold(
      backgroundColor: canvasBg,
      appBar: AppBar(
        backgroundColor: headerBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Text(
          s.isEs ? 'Mostrar como' : 'Display As',
          style: TextStyle(
            fontSize: 17.5,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        actions: <Widget>[
          TextButton(
            key: const Key('display_as_save_btn'),
            onPressed: _saving ? null : _handleSave,
            child: _saving
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: p.brandPrimary,
                    ),
                  )
                : Text(
                    s.isEs ? 'Guardar' : 'Save',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
          itemCount: kDisplayAsOptions.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final opt = kDisplayAsOptions[index];
            final isSelected = opt.key == _selectedKey;
            return Material(
              color: p.cardSurface,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                key: Key('display_as_option_${opt.key}'),
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() => _selectedKey = opt.key),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 13,
                  ),
                  child: Row(
                    children: <Widget>[
                      DisplayAsIconBadge(
                        displayAs: opt.key,
                        size: 42,
                        iconSize: 22,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          opt.label(isEs: s.isEs),
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      if (isSelected)
                        const Icon(
                          Icons.check_rounded,
                          size: 22,
                          color: Color(0xFF3598FF),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Real device activity & command log history screen (`GET /api/v1/events`).
class DeviceLogsScreen extends StatefulWidget {
  const DeviceLogsScreen({
    super.key,
    required this.deviceName,
    this.platformDevice,
    this.platformFleetController,
  });

  final String deviceName;
  final PlatformDevice? platformDevice;
  final PlatformFleetController? platformFleetController;

  @override
  State<DeviceLogsScreen> createState() => _DeviceLogsScreenState();
}

class _DeviceLogsScreenState extends State<DeviceLogsScreen> {
  List<DeviceEventLogItem> _events = const <DeviceEventLogItem>[];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final pDev = widget.platformDevice;
    final ctrl = widget.platformFleetController;
    if (pDev == null || ctrl == null) {
      if (mounted) {
        setState(() {
          _events = const <DeviceEventLogItem>[];
          _loading = false;
        });
      }
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await ctrl.loadDeviceEvents(pDev);
    if (!mounted) return;
    res.fold(
      onOk: (list) => setState(() {
        _events = list;
        _loading = false;
      }),
      onErr: (f) => setState(() {
        _error = f.toString();
        _loading = false;
      }),
    );
  }

  String _formatLocalTime(DateTime utc) {
    final l = utc.toLocal();
    final dd = l.day.toString().padLeft(2, '0');
    final mm = l.month.toString().padLeft(2, '0');
    final hh = l.hour.toString().padLeft(2, '0');
    final min = l.minute.toString().padLeft(2, '0');
    final sec = l.second.toString().padLeft(2, '0');
    return '$dd/$mm/${l.year} $hh:$min:$sec';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final canvasBg = p.isDark ? p.pageBg : const Color(0xFFF4F5F7);
    final headerBg = p.isDark ? p.cardSurface : const Color(0xFFFFFFFF);

    return Scaffold(
      backgroundColor: canvasBg,
      appBar: AppBar(
        backgroundColor: headerBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Text(
          s.isEs ? 'Registros' : 'Logs',
          style: TextStyle(
            fontSize: 17.5,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: s.isEs ? 'Actualizar' : 'Refresh',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded, size: 21),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? ListView(
                    padding: const EdgeInsets.all(24),
                    children: <Widget>[
                      const SizedBox(height: 48),
                      Icon(
                        Icons.error_outline_rounded,
                        size: 40,
                        color: p.statusDanger,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: p.textSecondary),
                      ),
                    ],
                  )
                : _events.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.all(24),
                        children: <Widget>[
                          const SizedBox(height: 60),
                          Icon(
                            Icons.history_rounded,
                            size: 44,
                            color: p.textHint,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            s.isEs
                                ? 'No hay registros recientes para ${widget.deviceName}.'
                                : 'No recent activity logs for ${widget.deviceName}.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
                        itemCount: _events.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, idx) {
                          final ev = _events[idx];
                          final sev = ev.severity.toLowerCase();
                          final Color dotColor = sev == 'critical'
                              ? p.statusDanger
                              : (sev == 'warning'
                                  ? p.statusWarning
                                  : const Color(0xFF3598FF));
                          return Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: p.cardSurface,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: dotColor,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        ev.title.isNotEmpty
                                            ? ev.title
                                            : ev.eventType.toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      _formatLocalTime(ev.timestampUtc),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontFamily: AppTokens.fontNumbers,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                                if (ev.message.isNotEmpty) ...<Widget>[
                                  const SizedBox(height: 6),
                                  Text(
                                    ev.message,
                                    style: TextStyle(
                                      fontSize: 13,
                                      height: 1.35,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
      ),
    );
  }
}

class _CleanSectionBand extends StatelessWidget {
  const _CleanSectionBand({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w400,
          color: p.isDark ? p.textSecondary : const Color(0xFF8C9198),
        ),
      ),
    );
  }
}

class _CleanGroupedBlock extends StatelessWidget {
  const _CleanGroupedBlock({
    required this.children,
    required this.dividerColor,
  });

  final List<Widget> children;
  final Color dividerColor;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final spaced = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      spaced.add(children[i]);
      if (i < children.length - 1) {
        spaced.add(
          Divider(
            color: dividerColor,
            height: 1,
            thickness: 1,
            indent: 18,
            endIndent: 18,
          ),
        );
      }
    }
    return Material(
      color: p.isDark ? p.cardSurface : const Color(0xFFFFFFFF),
      child: Column(children: spaced),
    );
  }
}

class _CleanSettingsRow extends StatelessWidget {
  const _CleanSettingsRow({
    required this.title,
    this.rowKey,
    this.trailingText,
    this.highlightDot = false,
    this.onTap,
  });

  final Key? rowKey;
  final String title;
  final String? trailingText;
  final bool highlightDot;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final valueColor = highlightDot
        ? const Color(0xFF3598FF)
        : (p.isDark ? p.textSecondary : const Color(0xFF8C9198));
    final chevronColor =
        p.isDark ? p.textHint : const Color(0xFFC4C8CE);

    return InkWell(
      key: rowKey,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w400,
                  color: p.isDark ? p.textPrimary : const Color(0xFF1A1D21),
                ),
              ),
            ),
            if (highlightDot) ...<Widget>[
              Container(
                width: 7,
                height: 7,
                decoration: const BoxDecoration(
                  color: Color(0xFFF1524B),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
            ],
            if (trailingText != null && trailingText!.isNotEmpty)
              Flexible(
                child: Text(
                  trailingText!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight:
                        highlightDot ? FontWeight.w600 : FontWeight.w400,
                    color: valueColor,
                  ),
                ),
              ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: chevronColor,
            ),
          ],
        ),
      ),
    );
  }
}

class _CleanSettingsToggleRow extends StatelessWidget {
  const _CleanSettingsToggleRow({
    required this.title,
    required this.value,
    required this.onChanged,
    this.switchKey,
  });

  final Key? switchKey;
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w400,
                color: p.isDark ? p.textPrimary : const Color(0xFF1A1D21),
              ),
            ),
          ),
          Switch(
            key: switchKey,
            value: value,
            onChanged: onChanged,
            activeThumbColor: const Color(0xFF1E90FF),
            activeTrackColor: const Color(0xFFB6DCFF),
            inactiveThumbColor: Colors.white,
            inactiveTrackColor:
                p.isDark ? const Color(0xFF3E4552) : const Color(0xFFE2E5EA),
            trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
          ),
        ],
      ),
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
