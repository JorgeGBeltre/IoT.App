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
import 'schedule_timer_screen.dart';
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

  Future<void> _openAssignLocationScreen(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev,
  ) async {
    final rooms = _availableRooms();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AssignLocationScreen(
          initialRoom: device.room,
          availableRooms: rooms,
          onSave: (cleanRoom) async {
            if (platformDev != null && widget.platformFleetController != null) {
              await widget.platformFleetController!.updateDevicePreferences(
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
    String? tempUnit,
  }) async {
    if (platformDev != null && widget.platformFleetController != null) {
      final res = await widget.platformFleetController!.updateDevicePreferences(
        platformDev,
        displayAs: displayAs,
        lanControlEnabled: lanControlEnabled,
        pushNoticeEnabled: pushNoticeEnabled,
        offlineAlertEnabled: offlineAlertEnabled,
        tempUnit: tempUnit,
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
        tempUnit: tempUnit,
      ),
    );
  }

  Future<void> _showTempUnitsDialog(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev,
  ) async {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final currentUnit =
        platformDev?.effectiveTempUnit ??
        (device.tempUnit.toUpperCase() == 'F' ? 'F' : 'C');

    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: p.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 10),
                  child: Text(
                    s.isEs ? 'Unidades de temperatura' : 'Temp. Units',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                ListTile(
                  key: const Key('temp_unit_option_c'),
                  title: const Text('°C (Celsius)'),
                  trailing: currentUnit == 'C'
                      ? const Icon(
                          Icons.check_rounded,
                          color: Color(0xFF3598FF),
                        )
                      : null,
                  onTap: () => Navigator.of(ctx).pop('C'),
                ),
                ListTile(
                  key: const Key('temp_unit_option_f'),
                  title: const Text('°F (Fahrenheit)'),
                  trailing: currentUnit == 'F'
                      ? const Icon(
                          Icons.check_rounded,
                          color: Color(0xFF3598FF),
                        )
                      : null,
                  onTap: () => Navigator.of(ctx).pop('F'),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (picked == null || picked == currentUnit || !mounted) return;
    await _updatePreferenceFlags(device, platformDev, tempUnit: picked);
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
                          : (s.isEs ? 'Mi hogar' : 'My Home'),
                      onTap: () => _openAssignLocationScreen(
                        context,
                        device,
                        platformDev,
                      ),
                    ),
                    _CleanSettingsRow(
                      rowKey: const Key('device_settings_smart_scene_tile'),
                      title: s.isEs ? 'Escena inteligente' : 'Smart Scene',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => DeviceSmartSceneScreen(
                            deviceName: device.name,
                            deviceId: device.deviceId,
                            platformDevice: platformDev,
                            platformFleetController:
                                widget.platformFleetController,
                          ),
                        ),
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
                      rowKey: const Key('device_settings_temp_units_tile'),
                      title:
                          s.isEs ? 'Unidades de temperatura' : 'Temp. Units',
                      trailingText:
                          '°${platformDev?.effectiveTempUnit ?? (device.tempUnit.toUpperCase() == 'F' ? 'F' : 'C')}',
                      onTap: () =>
                          _showTempUnitsDialog(context, device, platformDev),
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

                // =========================================================
                // 4. Device Info / Información del dispositivo
                // =========================================================
                _CleanSectionBand(
                  label: s.isEs ? 'Información del dispositivo' : 'Device info',
                ),
                _CleanGroupedBlock(
                  dividerColor: dividerColor,
                  children: <Widget>[
                    _CleanReadOnlyInfoRow(
                      rowKey: const Key('device_info_manufacturer_row'),
                      title: s.isEs ? 'Fabricante' : 'Manufacturer',
                      value: platformDev?.effectiveManufacturer ?? 'Vesis',
                    ),
                    _CleanReadOnlyInfoRow(
                      rowKey: const Key('device_info_model_row'),
                      title: s.isEs ? 'Modelo del dispositivo' : 'Device Model',
                      value: device.model.trim().isNotEmpty
                          ? device.model.trim()
                          : 'Relay-WiFi',
                    ),
                    _CleanReadOnlyInfoRow(
                      rowKey: const Key('device_info_id_row'),
                      title: s.isEs ? 'ID del dispositivo' : 'Device ID',
                      value: (platformDev != null &&
                              platformDev.chipId.trim().isNotEmpty)
                          ? platformDev.chipId.trim()
                          : device.deviceId,
                    ),
                    _CleanReadOnlyInfoRow(
                      rowKey: const Key('device_info_mac_row'),
                      title: s.isEs ? 'Dirección MAC' : 'Mac address',
                      value: platformDev?.formattedMacAddress ??
                          device.deviceId,
                    ),
                    _CleanReadOnlyInfoRow(
                      rowKey: const Key('device_info_fw_name_row'),
                      title: s.isEs ? 'Nombre de firmware' : 'FW Name',
                      value: platformDev?.effectiveFwName ??
                          (device.model.trim().isEmpty ? 'IOT-ESP32' : device.model.trim().toUpperCase().replaceAll(' ', '-')),
                    ),
                  ],
                ),

                const SizedBox(height: 22),

                // =========================================================
                // 5. Clean Unlink / Delete Action Card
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

/// Real device activity & command log history screen (`GET /api/v1/events`)
/// rendered as a date-grouped vertical timeline (`27/Oct.`, `HH:mm:ss` +
/// sanitized trigger/source description on line 1, bold `ON`/`OFF` + action
/// on line 2, with a sky-blue target ring-dot on the newest entry).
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

  String _formatClockHms(DateTime utc) {
    final l = utc.toLocal();
    final hh = l.hour.toString().padLeft(2, '0');
    final min = l.minute.toString().padLeft(2, '0');
    final sec = l.second.toString().padLeft(2, '0');
    return '$hh:$min:$sec';
  }

  String _monthAbbrev(int month, {required bool isEs}) {
    const esMonths = <String>[
      'Ene.',
      'Feb.',
      'Mar.',
      'Abr.',
      'May.',
      'Jun.',
      'Jul.',
      'Ago.',
      'Sept.',
      'Oct.',
      'Nov.',
      'Dic.',
    ];
    const enMonths = <String>[
      'Jan.',
      'Feb.',
      'Mar.',
      'Apr.',
      'May.',
      'Jun.',
      'Jul.',
      'Aug.',
      'Sept.',
      'Oct.',
      'Nov.',
      'Dec.',
    ];
    final idx = (month - 1).clamp(0, 11);
    return isEs ? esMonths[idx] : enMonths[idx];
  }

  String _sanitizeSourceText(DeviceEventLogItem ev, {required bool isEs}) {
    final raw = ev.message.trim();
    if (raw.isNotEmpty) {
      final lower = raw.toLowerCase();
      if (lower.contains('google') ||
          lower.contains('alexa') ||
          lower.contains('ifttt') ||
          lower.startsWith('son') ||
          lower.startsWith('ewe')) {
        return isEs ? 'Activado desde la aplicación' : 'App triggered';
      }
      return raw;
    }
    final typeLower = ev.eventType.toLowerCase();
    if (typeLower.contains('command')) {
      return isEs ? 'Control desde la aplicación' : 'App control triggered';
    }
    if (typeLower.contains('schedule') || typeLower.contains('timer')) {
      return isEs ? 'Ejecución programada' : 'Scheduled timer triggered';
    }
    return isEs ? 'Evento del dispositivo' : 'Device event';
  }

  String _inferActionState(DeviceEventLogItem ev) {
    final combined = '${ev.title} ${ev.message}'.toUpperCase();
    if (combined.contains(' OFF') ||
        combined.endsWith('OFF') ||
        combined.contains('APAGADO') ||
        combined.contains('APAGAR')) {
      return 'OFF';
    }
    if (combined.contains(' ON') ||
        combined.endsWith('ON') ||
        combined.contains('ENCENDIDO') ||
        combined.contains('ENCENDER')) {
      return 'ON';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final canvasBg = p.isDark ? p.pageBg : const Color(0xFFFFFFFF);
    final headerBg = p.isDark ? p.cardSurface : const Color(0xFFFFFFFF);

    // Group events by local calendar day (preserving newest-first order).
    final grouped = <({DateTime dayLocal, List<DeviceEventLogItem> items})>[];
    for (final ev in _events) {
      final l = ev.timestampUtc.toLocal();
      final dayKey = DateTime(l.year, l.month, l.day);
      if (grouped.isEmpty || grouped.last.dayLocal != dayKey) {
        grouped.add((dayLocal: dayKey, items: <DeviceEventLogItem>[ev]));
      } else {
        grouped.last.items.add(ev);
      }
    }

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
                : grouped.isEmpty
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
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
                        itemCount: grouped.length,
                        itemBuilder: (context, groupIdx) {
                          final group = grouped[groupIdx];
                          final dayStr =
                              group.dayLocal.day.toString().padLeft(2, '0');
                          final monthStr = _monthAbbrev(
                            group.dayLocal.month,
                            isEs: s.isEs,
                          );

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                // Date header: `27/Oct.`
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: RichText(
                                    text: TextSpan(
                                      style: TextStyle(
                                        color: p.isDark
                                            ? p.textPrimary
                                            : const Color(0xFF1A1D21),
                                      ),
                                      children: <InlineSpan>[
                                        TextSpan(
                                          text: dayStr,
                                          style: const TextStyle(
                                            fontSize: 22,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        TextSpan(
                                          text: '/$monthStr',
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w400,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                ...List<Widget>.generate(group.items.length, (
                                  itemIdx,
                                ) {
                                  final ev = group.items[itemIdx];
                                  final isNewest =
                                      groupIdx == 0 && itemIdx == 0;
                                  final isLastInGroup =
                                      itemIdx == group.items.length - 1;
                                  final stateBadge = _inferActionState(ev);
                                  final rawTitle = ev.title.trim();
                                  final sourceDesc = _sanitizeSourceText(
                                    ev,
                                    isEs: s.isEs,
                                  );

                                  return IntrinsicHeight(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: <Widget>[
                                        // Left vertical timeline column
                                        SizedBox(
                                          width: 24,
                                          child: Column(
                                            children: <Widget>[
                                              const SizedBox(height: 3),
                                              _TimelineTargetDot(
                                                active: isNewest,
                                              ),
                                              Expanded(
                                                child: Container(
                                                  width: 1.2,
                                                  color: isLastInGroup
                                                      ? Colors.transparent
                                                      : (p.isDark
                                                            ? p.dividerLine
                                                            : const Color(
                                                                0xFFEAECEF,
                                                              )),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        // Right event details
                                        Expanded(
                                          child: Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 16,
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: <Widget>[
                                                Row(
                                                  children: <Widget>[
                                                    Text(
                                                      _formatClockHms(
                                                        ev.timestampUtc,
                                                      ),
                                                      style: TextStyle(
                                                        fontSize: 14.5,
                                                        fontWeight:
                                                            FontWeight.w400,
                                                        fontFamily: AppTokens
                                                            .fontNumbers,
                                                        color: p.isDark
                                                            ? p.textPrimary
                                                            : const Color(
                                                                0xFF1A1D21,
                                                              ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 12),
                                                    Expanded(
                                                      child: Text(
                                                        sourceDesc,
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 14,
                                                          color: p.isDark
                                                              ? p.textSecondary
                                                              : const Color(
                                                                  0xFF8C9198,
                                                                ),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 4),
                                                Wrap(
                                                  spacing: 8,
                                                  crossAxisAlignment:
                                                      WrapCrossAlignment.center,
                                                  children: <Widget>[
                                                    if (stateBadge.isNotEmpty &&
                                                        rawTitle.toUpperCase() !=
                                                            stateBadge)
                                                      Text(
                                                        stateBadge,
                                                        style: TextStyle(
                                                          fontSize: 15,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: p.isDark
                                                              ? p.textPrimary
                                                              : const Color(
                                                                  0xFF1A1D21,
                                                                ),
                                                        ),
                                                      ),
                                                    Text(
                                                      rawTitle.isNotEmpty
                                                          ? rawTitle
                                                          : (stateBadge
                                                                    .isNotEmpty
                                                                ? stateBadge
                                                                : ev.eventType
                                                                      .toUpperCase()),
                                                      style: TextStyle(
                                                        fontSize: 15,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: p.isDark
                                                            ? p.textPrimary
                                                            : const Color(
                                                                0xFF1A1D21,
                                                              ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                            ),
                          );
                        },
                      ),
      ),
    );
  }
}

class _TimelineTargetDot extends StatelessWidget {
  const _TimelineTargetDot({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    final ringColor = active
        ? const Color(0xFFD6EAFF)
        : const Color(0xFFE8EAEE);
    final coreColor = active
        ? const Color(0xFF3598FF)
        : const Color(0xFFC4C8CE);
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: ringColor,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(
          color: coreColor,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// Dedicated `Smart Scene` (`Escena inteligente`) screen for a device with
/// `Scenes` (`Escenas`) and `Log` (`Registro`) tabs, short sky-blue underline
/// indicator, vector clipboard/person empty-state illustration, and quick
/// scene creation (`+`).
class DeviceSmartSceneScreen extends StatefulWidget {
  const DeviceSmartSceneScreen({
    super.key,
    required this.deviceName,
    required this.deviceId,
    this.platformDevice,
    this.platformFleetController,
  });

  final String deviceName;
  final String deviceId;
  final PlatformDevice? platformDevice;
  final PlatformFleetController? platformFleetController;

  @override
  State<DeviceSmartSceneScreen> createState() => _DeviceSmartSceneScreenState();
}

class _DeviceSmartSceneScreenState extends State<DeviceSmartSceneScreen> {
  int _selectedTab = 0;
  final List<({String id, String name, String trigger, bool turnOn, bool enabled, DateTime createdAt})>
      _customScenes = <({
        String id,
        String name,
        String trigger,
        bool turnOn,
        bool enabled,
        DateTime createdAt,
      })>[];
  final List<({String title, String detail, DateTime timestamp})> _sceneLogs =
      <({String title, String detail, DateTime timestamp})>[];

  Future<void> _openCreateSceneSheet(BuildContext context) async {
    final s = UiPreferencesScope.of(context).strings;
    final created = await Navigator.of(context).push<
        ({String name, String trigger, bool turnOn})>(
      MaterialPageRoute<({String name, String trigger, bool turnOn})>(
        builder: (_) => SmartSceneAddScreen(
          deviceName: widget.deviceName,
          isEs: s.isEs,
        ),
      ),
    );

    if (created == null || !mounted) return;
    final now = DateTime.now();
    setState(() {
      _customScenes.insert(
        0,
        (
          id: 'sc_${now.millisecondsSinceEpoch}',
          name: created.name,
          trigger: created.trigger,
          turnOn: created.turnOn,
          enabled: true,
          createdAt: now,
        ),
      );
      _sceneLogs.insert(
        0,
        (
          title: created.name,
          detail:
              '${widget.deviceName} -> ${created.turnOn ? "ON" : "OFF"} (${created.trigger})',
          timestamp: now,
        ),
      );
    });
  }

  Future<void> _executeScene(
    ({
      String id,
      String name,
      String trigger,
      bool turnOn,
      bool enabled,
      DateTime createdAt,
    }) scene,
  ) async {
    final s = UiPreferencesScope.of(context).strings;
    final pDev = widget.platformDevice;
    final ctrl = widget.platformFleetController;
    if (pDev != null && ctrl != null) {
      await ctrl.setAllSwitchChannels(pDev, turnOn: scene.turnOn);
    }
    if (!mounted) return;
    setState(() {
      _sceneLogs.insert(
        0,
        (
          title: scene.name,
          detail:
              '${widget.deviceName}: ${scene.turnOn ? "ON" : "OFF"} (${s.isEs ? "Ejecutada" : "Executed"})',
          timestamp: DateTime.now(),
        ),
      );
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          s.isEs
              ? 'Escena "${scene.name}" ejecutada.'
              : 'Scene "${scene.name}" executed.',
        ),
      ),
    );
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
          s.isEs ? 'Escena inteligente' : 'Smart Scene',
          style: TextStyle(
            fontSize: 17.5,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('smart_scene_add_btn'),
            tooltip: s.isEs ? 'Crear escena' : 'Create scene',
            onPressed: () => _openCreateSceneSheet(context),
            icon: Icon(
              Icons.add_rounded,
              size: 26,
              color: p.isDark ? p.textPrimary : const Color(0xFF2C3137),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Sub-header tabs: `Scenes` | `Log`
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
            child: Row(
              children: <Widget>[
                _SmartSceneTabItem(
                  tabKey: const Key('smart_scene_tab_scenes'),
                  label: s.isEs ? 'Escenas' : 'Scenes',
                  selected: _selectedTab == 0,
                  onTap: () => setState(() => _selectedTab = 0),
                ),
                const SizedBox(width: 24),
                _SmartSceneTabItem(
                  tabKey: const Key('smart_scene_tab_log'),
                  label: s.isEs ? 'Registro' : 'Log',
                  selected: _selectedTab == 1,
                  onTap: () => setState(() => _selectedTab = 1),
                ),
              ],
            ),
          ),
          Expanded(
            child: _selectedTab == 0
                ? (_customScenes.isEmpty
                      ? Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 32,
                              vertical: 24,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                const SizedBox(
                                  width: 210,
                                  height: 175,
                                  child: CustomPaint(
                                    painter:
                                        _SmartSceneClipboardIllustrationPainter(),
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  s.isEs
                                      ? 'Sin escenas. Toca "+" para crear una.'
                                      : 'No scenes. Tap "+" to create one.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w400,
                                    color: p.isDark
                                        ? p.textSecondary
                                        : const Color(0xFF8C9198),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
                          itemCount: _customScenes.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, idx) {
                            final sc = _customScenes[idx];
                            return Material(
                              color: p.cardSurface,
                              borderRadius: BorderRadius.circular(14),
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                title: Text(
                                  sc.name,
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                                subtitle: Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    '${sc.trigger} • ${sc.turnOn ? "ON" : "OFF"}',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ),
                                trailing: FilledButton.tonal(
                                  onPressed: () => _executeScene(sc),
                                  child: Text(
                                    s.isEs ? 'Ejecutar' : 'Run',
                                  ),
                                ),
                              ),
                            );
                          },
                        ))
                : (_sceneLogs.isEmpty
                      ? Center(
                          child: Text(
                            s.isEs
                                ? 'Sin registros de ejecución de escenas.'
                                : 'No scene execution logs yet.',
                            style: TextStyle(
                              fontSize: 14.5,
                              color: p.isDark
                                  ? p.textSecondary
                                  : const Color(0xFF8C9198),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
                          itemCount: _sceneLogs.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, idx) {
                            final item = _sceneLogs[idx];
                            final hh = item.timestamp.hour
                                .toString()
                                .padLeft(2, '0');
                            final mm = item.timestamp.minute
                                .toString()
                                .padLeft(2, '0');
                            final ss = item.timestamp.second
                                .toString()
                                .padLeft(2, '0');
                            return Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: p.cardSurface,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                children: <Widget>[
                                  const _TimelineTargetDot(active: true),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          item.title,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          item.detail,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: p.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    '$hh:$mm:$ss',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontFamily: AppTokens.fontNumbers,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        )),
          ),
        ],
      ),
    );
  }
}

class _SmartSceneTabItem extends StatelessWidget {
  const _SmartSceneTabItem({
    required this.label,
    required this.selected,
    required this.onTap,
    this.tabKey,
  });

  final Key? tabKey;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GestureDetector(
      key: tabKey,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              fontSize: 18,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
              color: selected
                  ? (p.isDark ? p.textPrimary : const Color(0xFF1A1D21))
                  : (p.isDark ? p.textSecondary : const Color(0xFF6B7078)),
            ),
          ),
          const SizedBox(height: 5),
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: selected ? 18 : 0,
            height: 3.2,
            decoration: BoxDecoration(
              color: selected ? const Color(0xFF3598FF) : Colors.transparent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }
}

/// Custom vector painter rendering the soft sky-blue clipboard, document lines,
/// clouds, paper plane, and standing figure for the Smart Scene empty state.
class _SmartSceneClipboardIllustrationPainter extends CustomPainter {
  const _SmartSceneClipboardIllustrationPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;

    // Soft clouds in background
    final cloudPaint = Paint()
      ..color = const Color(0xFFDCE9FA)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx - 46, cy - 58), width: 36, height: 14),
        const Radius.circular(7),
      ),
      cloudPaint,
    );
    canvas.drawCircle(Offset(cx - 48, cy - 64), 9, cloudPaint);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx + 46, cy - 62), width: 32, height: 12),
        const Radius.circular(6),
      ),
      cloudPaint,
    );
    canvas.drawCircle(Offset(cx + 46, cy - 67), 7.5, cloudPaint);

    // Ground shadow oval
    final shadowPaint = Paint()
      ..color = const Color(0xFFE5EDF9)
      ..style = PaintingStyle.fill;
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx + 8, cy + 56), width: 92, height: 12),
      shadowPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx - 34, cy + 58), width: 42, height: 9),
      shadowPaint,
    );

    // Clipboard body
    final boardRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx + 10, cy + 4), width: 66, height: 86),
      const Radius.circular(9),
    );
    canvas.drawRRect(
      boardRect,
      Paint()..color = const Color(0xFF7EB4FC),
    );
    final innerBoardRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx + 10, cy + 5), width: 56, height: 74),
      const Radius.circular(6),
    );
    canvas.drawRRect(
      innerBoardRect,
      Paint()..color = const Color(0xFFADCFFC),
    );

    // Clipboard top clip
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx + 10, cy - 39), width: 22, height: 8),
        const Radius.circular(4),
      ),
      Paint()..color = const Color(0xFF5D9DF8),
    );
    canvas.drawCircle(
      Offset(cx + 10, cy - 42),
      4,
      Paint()
        ..color = const Color(0xFF5D9DF8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // White sheet of paper curving slightly at bottom
    final sheetRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx + 7, cy + 3), width: 48, height: 64),
      const Radius.circular(5),
    );
    canvas.drawRRect(sheetRect, Paint()..color = Colors.white);

    // Checklist lines on paper
    final linePaint = Paint()
      ..color = const Color(0xFFBBD7FD)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 5; i++) {
      final ly = cy - 17 + (i * 9.5);
      canvas.drawLine(Offset(cx - 9, ly), Offset(cx + 21 - (i % 2) * 6, ly), linePaint);
    }

    // Small paper plane above clipboard
    final planePath = Path()
      ..moveTo(cx - 18, cy - 46)
      ..lineTo(cx - 6, cy - 43)
      ..lineTo(cx - 14, cy - 38)
      ..close();
    canvas.drawPath(planePath, Paint()..color = const Color(0xFF8CC0FD));

    // Standing character on the left of the clipboard
    // Legs
    final legPaint = Paint()
      ..color = const Color(0xFF4B8BF5)
      ..strokeWidth = 5.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(cx - 36, cy + 25), Offset(cx - 38, cy + 54), legPaint);
    canvas.drawLine(Offset(cx - 28, cy + 25), Offset(cx - 26, cy + 54), legPaint);

    // Torso (warm amber sweater)
    final torsoRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx - 32, cy + 12), width: 18, height: 28),
      const Radius.circular(6),
    );
    canvas.drawRRect(torsoRect, Paint()..color = const Color(0xFFFFC82C));

    // Head & hair
    canvas.drawCircle(
      Offset(cx - 32, cy - 9),
      7.5,
      Paint()..color = const Color(0xFFFFDFC4),
    );
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx - 32, cy - 10), radius: 8),
      3.0,
      3.5,
      true,
      Paint()..color = const Color(0xFF1E2229),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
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

class _CleanReadOnlyInfoRow extends StatelessWidget {
  const _CleanReadOnlyInfoRow({
    required this.title,
    required this.value,
    this.rowKey,
  });

  final Key? rowKey;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      key: rowKey,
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
          const SizedBox(width: 12),
          Flexible(
            child: SelectableText(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w400,
                color: p.isDark ? p.textSecondary : const Color(0xFF8C9198),
              ),
            ),
          ),
        ],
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

/// Dedicated Inching / Auto-Off Pulse configuration screen (`500 ms` intervals)
/// matching the clean grouped design:
/// - Top-right `Guardar` / `Save` action
/// - Grouped white block with `Inching Settings` toggle + `Inching` (`0.5sec >`) duration row
/// - Muted `ⓘ` explanation caption below the white block
/// - Bottom centered sky-blue link `Which scenarios is the inching mode used for?`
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
  bool _initialized = false;
  bool _enabled = false;
  int _widthMs = 500;
  bool _saving = false;

  String _formatPulseSeconds(int widthMs, {required bool isEs}) {
    final sec = widthMs / 1000.0;
    final formatted = (widthMs % 1000 == 0 && widthMs >= 1000)
        ? sec.toStringAsFixed(1)
        : sec.toStringAsFixed(1);
    return isEs ? '$formatted s' : '${formatted}sec';
  }

  Future<void> _saveAndClose(
    SwitchDevice device,
    PlatformDevice? platformDev,
  ) async {
    if (_saving) return;
    final s = UiPreferencesScope.of(context).strings;
    final check = ProvisioningValidators.validatePulseWidthMs(_widthMs);
    if (check case Err(:final failure)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.toString())),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final cfg = PulseConfig(enabled: _enabled, widthMs: _widthMs);
      Result<Object?>? res;
      if (platformDev != null && widget.platformFleetController != null) {
        res = await widget.platformFleetController!.setSwitchPulseConfig(
          platformDev,
          cfg,
        );
      } else if (widget.fleetController != null) {
        res = await widget.fleetController!.setPulseConfig(device, cfg);
      }

      if (!mounted) return;
      if (res != null && res is Err) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(res.failureOrNull.toString())),
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _enabled
                ? (s.isEs
                      ? 'Modo pulso activado (${_formatPulseSeconds(_widthMs, isEs: true)}).'
                      : 'Inching ON (${_formatPulseSeconds(_widthMs, isEs: false)}).')
                : (s.isEs ? 'Modo pulso desactivado.' : 'Inching disabled.'),
          ),
        ),
      );
      Navigator.of(context).pop();
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _openDurationPickerSheet(
    BuildContext context, {
    required bool isEs,
  }) async {
    final p = context.palette;
    // Steps of 500 ms from 0.5 s (500 ms) to 60.0 s (60000 ms), plus common longer steps
    final stepsMs = <int>[
      for (var ms = 500; ms <= 60000; ms += 500) ms,
      120000,
      300000,
      600000,
      1800000,
      3600000,
    ];
    var tempMs = _widthMs;
    final foundIdx = stepsMs.indexOf(tempMs);
    final initialIdx = foundIdx >= 0 ? foundIdx : 0;
    final wheelCtrl = FixedExtentScrollController(initialItem: initialIdx);

    final picked = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: p.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: SizedBox(
            height: 300,
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: Text(isEs ? 'Cancelar' : 'Cancel'),
                      ),
                      Text(
                        isEs ? 'Duración del pulso' : 'Inching Duration',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      TextButton(
                        key: const Key('inching_duration_confirm_btn'),
                        onPressed: () => Navigator.of(ctx).pop(tempMs),
                        child: Text(
                          isEs ? 'Aceptar' : 'OK',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF3598FF),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListWheelScrollView.useDelegate(
                    controller: wheelCtrl,
                    itemExtent: 42,
                    physics: const FixedExtentScrollPhysics(),
                    onSelectedItemChanged: (idx) {
                      tempMs = stepsMs[idx];
                    },
                    childDelegate: ListWheelChildBuilderDelegate(
                      childCount: stepsMs.length,
                      builder: (ctx, idx) {
                        final valMs = stepsMs[idx];
                        return Center(
                          child: Text(
                            _formatPulseSeconds(valMs, isEs: isEs),
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w500,
                              color: p.textPrimary,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    wheelCtrl.dispose();
    if (picked != null && mounted) {
      setState(() => _widthMs = picked);
    }
  }

  void _showInchingScenariosSheet(BuildContext context, {required bool isEs}) {
    final p = context.palette;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  isEs
                      ? '¿En qué escenarios se utiliza el modo de pulso?'
                      : 'Which scenarios is the inching mode used for?',
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  isEs
                      ? '• Portones eléctricos y puertas de garaje que requieren un pulso seco momentáneo (0.5 s - 1.0 s) para accionar el motor.\n'
                            '• Cerraduras electromagnéticas y abrepuertas de acceso.\n'
                            '• Luces de pasillo, bombas de agua o extractores que deben apagarse automáticamente tras unos minutos de uso.'
                      : '• Garage doors and motorized gates requiring a brief dry-contact pulse (0.5sec - 1.0sec).\n'
                            '• Electric strikes and access control locks.\n'
                            '• Hallway lights, pumps, or exhaust fans that should turn off automatically after a set duration.',
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: Text(isEs ? 'Entendido' : 'Got it'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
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
        final platformDev = widget.platformFleetController?.findById(
          widget.platformDeviceId ?? widget.deviceId,
        );
        final device = platformDev?.toSwitchDevice() ??
            widget.fleetController?.findById(widget.deviceId);
        if (device == null) {
          return Scaffold(appBar: AppBar(title: Text(s.inchingTitle)));
        }

        if (!_initialized) {
          _enabled = device.pulse.enabled;
          _widthMs = device.pulse.widthMs >= 500 ? device.pulse.widthMs : 500;
          _initialized = true;
        }

        final canvasBg = p.isDark ? p.pageBg : const Color(0xFFF4F5F7);
        final headerBg = p.isDark ? p.cardSurface : const Color(0xFFFFFFFF);
        final dividerColor =
            p.isDark ? p.dividerLine : const Color(0xFFEEEEEE);

        return Scaffold(
          backgroundColor: canvasBg,
          appBar: AppBar(
            backgroundColor: headerBg,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            centerTitle: true,
            title: Text(
              s.isEs ? 'Ajustes de pulso' : 'Inching Settings',
              style: TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            actions: <Widget>[
              TextButton(
                key: const Key('inching_save_btn'),
                onPressed: _saving
                    ? null
                    : () => _saveAndClose(device, platformDev),
                child: Text(
                  s.isEs ? 'Guardar' : 'Save',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w500,
                    color: p.isDark ? p.textPrimary : const Color(0xFF1A1D21),
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ],
          ),
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SizedBox(height: 10),
                _CleanGroupedBlock(
                  dividerColor: dividerColor,
                  children: <Widget>[
                    _CleanSettingsToggleRow(
                      switchKey: const Key('inching_enable_switch'),
                      title: s.isEs ? 'Ajustes de pulso' : 'Inching Settings',
                      value: _enabled,
                      onChanged: (val) => setState(() => _enabled = val),
                    ),
                    _CleanSettingsRow(
                      rowKey: const Key('inching_duration_row'),
                      title: s.isEs ? 'Pulso' : 'Inching',
                      trailingText: _formatPulseSeconds(
                        _widthMs,
                        isEs: s.isEs,
                      ),
                      onTap: () => _openDurationPickerSheet(
                        context,
                        isEs: s.isEs,
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.info_rounded,
                          size: 16,
                          color: Color(0xFF9EA3AA),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.isEs
                              ? 'Cuando el modo de pulso está activado, el dispositivo se apagará automáticamente después del tiempo configurado tras cada encendido.'
                              : 'When inching mode is enabled,the device will automatically turn off after being on for a while after each start.',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.38,
                            color: p.isDark
                                ? p.textSecondary
                                : const Color(0xFF8C9198),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
                  child: Center(
                    child: TextButton(
                      key: const Key('inching_scenarios_link'),
                      onPressed: () =>
                          _showInchingScenariosSheet(context, isEs: s.isEs),
                      child: Text(
                        s.isEs
                            ? '¿En qué escenarios se utiliza el modo de pulso?'
                            : 'Which scenarios is the inching mode used for?',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                          color: Color(0xFF3598FF),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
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
            ? 'El dispositivo está sin conexión. Debe estar en línea en tu misma red Wi-Fi para recibir sus credenciales.'
            : 'The device is offline. It must be online on your same Wi-Fi network to adopt its credentials.',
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
          ? 'Misma red Wi-Fi local verificada • Envío cifrado'
          : 'Same local Wi-Fi verified • Encrypted dispatch',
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
                      ? 'Credenciales enviadas. El dispositivo adoptará "$targetSsid".'
                      : 'Credentials sent. The device will adopt "$targetSsid".',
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
                          ? 'Cambiar red Wi-Fi'
                          : 'Update Wi-Fi',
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

/// Dedicated full-screen Assign Location view (`Assign Location` / `Asignar ubicación`)
/// with a top home selector card (`My Home >`) and grouped room list (`Livingroom`,
/// `Bedroom`, `Other`, plus account rooms) separated by hairline dividers.
class AssignLocationScreen extends StatefulWidget {
  const AssignLocationScreen({
    super.key,
    required this.initialRoom,
    required this.availableRooms,
    required this.onSave,
  });

  final String initialRoom;
  final List<String> availableRooms;
  final Future<void> Function(String room) onSave;

  @override
  State<AssignLocationScreen> createState() => _AssignLocationScreenState();
}

class _AssignLocationScreenState extends State<AssignLocationScreen> {
  late String _selectedHome;
  late String _selectedRoom;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selectedHome = '';
    _selectedRoom = widget.initialRoom.trim();
  }

  List<String> _buildRoomList(bool isEs) {
    final canonical = isEs
        ? <String>['Sala', 'Dormitorio', 'Otro']
        : <String>['Livingroom', 'Bedroom', 'Other'];
    final merged = <String>[...canonical];
    for (final raw in widget.availableRooms) {
      final r = raw.trim();
      if (r.isEmpty) continue;
      final lower = r.toLowerCase();
      if (lower == 'todos' ||
          lower == 'all' ||
          lower == 'mi hogar' ||
          lower == 'my home') {
        continue;
      }
      final alreadyPresent =
          merged.any((existing) => existing.toLowerCase() == lower);
      if (!alreadyPresent) {
        merged.add(r);
      }
    }
    if (_selectedRoom.isNotEmpty &&
        _selectedRoom.toLowerCase() != 'mi hogar' &&
        _selectedRoom.toLowerCase() != 'my home' &&
        !merged.any(
          (existing) => existing.toLowerCase() == _selectedRoom.toLowerCase(),
        )) {
      merged.add(_selectedRoom);
    }
    return merged;
  }

  Future<void> _pickHomeOrCustomLocation(BuildContext context, bool isEs) async {
    final p = context.palette;
    final homes = isEs
        ? <String>['Mi hogar', 'Oficina', 'Casa de campo']
        : <String>['My Home', 'Office', 'Vacation Home'];
    final currentHome = _selectedHome.isNotEmpty
        ? _selectedHome
        : (isEs ? 'Mi hogar' : 'My Home');
    final customCtrl = TextEditingController(
      text: _selectedRoom.isNotEmpty ? _selectedRoom : currentHome,
    );

    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.isDark ? p.cardSurface : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 16,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                isEs ? 'Seleccionar hogar o ubicación' : 'Select Home or Location',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              ...homes.map(
                (h) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    h,
                    style: TextStyle(fontSize: 15, color: p.textPrimary),
                  ),
                  trailing: currentHome == h
                      ? const Icon(
                          Icons.check_rounded,
                          color: Color(0xFF3598FF),
                        )
                      : null,
                  onTap: () {
                    setState(() => _selectedHome = h);
                    Navigator.of(ctx).pop();
                  },
                ),
              ),
              const Divider(height: 16),
              TextField(
                key: const Key('device_settings_location_input'),
                controller: customCtrl,
                decoration: InputDecoration(
                  labelText: isEs
                      ? 'Nueva habitación personalizada'
                      : 'Custom room name',
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(customCtrl.text.trim()),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF3598FF),
                ),
                child: Text(isEs ? 'Usar ubicación' : 'Use Location'),
              ),
            ],
          ),
        ),
      ),
    );

    if (picked != null && picked.trim().isNotEmpty && mounted) {
      setState(() {
        _selectedRoom = picked.trim();
      });
    }
  }

  Future<void> _handleSave(bool isEs) async {
    if (_saving) return;
    setState(() => _saving = true);
    final defaultHome = isEs ? 'Mi hogar' : 'My Home';
    final effectiveHome =
        _selectedHome.isNotEmpty ? _selectedHome : defaultHome;
    final roomToSave =
        _selectedRoom.trim().isNotEmpty ? _selectedRoom.trim() : effectiveHome;
    try {
      await widget.onSave(roomToSave);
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
    final isDark = p.isDark;
    final canvasBg = isDark ? p.pageBg : const Color(0xFFF4F5F7);
    final cardBg = isDark ? p.cardSurface : const Color(0xFFFFFFFF);
    final dividerColor = isDark ? p.dividerLine : const Color(0xFFF1F3F5);
    final homeLabel = _selectedHome.isNotEmpty
        ? _selectedHome
        : (s.isEs ? 'Mi hogar' : 'My Home');
    final rooms = _buildRoomList(s.isEs);

    return Scaffold(
      backgroundColor: canvasBg,
      appBar: AppBar(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_rounded,
            color: isDark ? p.textPrimary : const Color(0xFF111827),
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          s.isEs ? 'Asignar ubicación' : 'Assign Location',
          style: TextStyle(
            fontSize: 17.5,
            fontWeight: FontWeight.w600,
            color: isDark ? p.textPrimary : const Color(0xFF111827),
          ),
        ),
        actions: <Widget>[
          TextButton(
            key: const Key('device_settings_save_location_btn'),
            onPressed: _saving ? null : () => _handleSave(s.isEs),
            child: Text(
              s.isEs ? 'Guardar' : 'Save',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: isDark ? p.textPrimary : const Color(0xFF111827),
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 12, bottom: 32),
        children: <Widget>[
          // Top Home Selector Card ("My Home >")
          Material(
            color: cardBg,
            child: InkWell(
              key: const Key('assign_location_home_row'),
              onTap: () => _pickHomeOrCustomLocation(context, s.isEs),
              child: Container(
                height: 58,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        homeLabel,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w400,
                          color: isDark
                              ? p.textPrimary
                              : const Color(0xFF1F2937),
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: isDark ? p.textSecondary : const Color(0xFFC0C4CC),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          // Grouped Room Rows ("Livingroom", "Bedroom", "Other", ...)
          Material(
            color: cardBg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (int i = 0; i < rooms.length; i++) ...<Widget>[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 0.7,
                      indent: 18,
                      color: dividerColor,
                    ),
                  InkWell(
                    key: Key('assign_location_room_${rooms[i]}'),
                    onTap: () => setState(() => _selectedRoom = rooms[i]),
                    child: Container(
                      height: 58,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              rooms[i],
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w400,
                                color: isDark
                                    ? p.textPrimary
                                    : const Color(0xFF1F2937),
                              ),
                            ),
                          ),
                          if (_selectedRoom.toLowerCase() ==
                              rooms[i].toLowerCase())
                            const Icon(
                              Icons.check_rounded,
                              size: 20,
                              color: Color(0xFF3598FF),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-screen `Add` (`Añadir`) scene builder matching `media_1794144608862_881481ad.png`:
/// White AppBar (`<-`, `Add` / `Añadir`, `Save` / `Guardar`), `If` (`this triggers`)
/// section with soft periwinkle-blue `+ Add` button card, and `Then` (`that actions`)
/// section with soft periwinkle-blue `+ Add` button card.
class SmartSceneAddScreen extends StatefulWidget {
  const SmartSceneAddScreen({
    super.key,
    required this.deviceName,
    required this.isEs,
  });

  final String deviceName;
  final bool isEs;

  @override
  State<SmartSceneAddScreen> createState() => _SmartSceneAddScreenState();
}

class _SmartSceneAddScreenState extends State<SmartSceneAddScreen> {
  String? _selectedTrigger;
  bool? _selectedTurnOn;

  Future<void> _openSetTrigger() async {
    final picked = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => SmartSceneSetTriggerScreen(isEs: widget.isEs),
      ),
    );
    if (picked != null && mounted) {
      setState(() => _selectedTrigger = picked);
    }
  }

  Future<void> _openSetAction() async {
    final picked = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => SwitchActionPickerScreen(
          initialTurnOn: _selectedTurnOn ?? true,
          isEs: widget.isEs,
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() => _selectedTurnOn = picked);
    }
  }

  void _handleSave() {
    final trigger = _selectedTrigger ??
        (widget.isEs ? 'Tocar para ejecutar' : 'Tap to perform');
    final turnOn = _selectedTurnOn ?? true;
    final sceneName =
        '${widget.deviceName} ${turnOn ? "ON" : "OFF"} ($trigger)';
    Navigator.of(context).pop((
      name: sceneName,
      trigger: trigger,
      turnOn: turnOn,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isDark = p.isDark;
    final canvasBg = isDark ? p.pageBg : const Color(0xFFF6F7FB);
    final cardBg = isDark ? p.cardSurface : const Color(0xFFFFFFFF);
    final addCardBg =
        isDark ? const Color(0xFF1E293B) : const Color(0xFFDCEAFE);
    const addAccent = Color(0xFF4285F4);

    return Scaffold(
      backgroundColor: canvasBg,
      appBar: AppBar(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_rounded,
            color: isDark ? p.textPrimary : const Color(0xFF1A1D21),
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          widget.isEs ? 'Añadir' : 'Add',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: isDark ? p.textPrimary : const Color(0xFF1A1D21),
          ),
        ),
        actions: <Widget>[
          TextButton(
            key: const Key('smart_scene_save_btn'),
            onPressed: _handleSave,
            child: Text(
              widget.isEs ? 'Guardar' : 'Save',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: isDark ? p.textPrimary : const Color(0xFF1A1D21),
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 22, 16, 32),
        children: <Widget>[
          // Section 1: If / this triggers
          Text(
            widget.isEs ? 'Si' : 'If',
            style: TextStyle(
              fontSize: 18.5,
              fontWeight: FontWeight.w500,
              color: isDark ? p.textPrimary : const Color(0xFF1F2937),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            widget.isEs ? 'esto activa' : 'this triggers',
            style: TextStyle(
              fontSize: 13.5,
              color: isDark ? p.textSecondary : const Color(0xFF8C9198),
            ),
          ),
          const SizedBox(height: 14),
          if (_selectedTrigger != null) ...<Widget>[
            Material(
              color: cardBg,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _openSetTrigger,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: <Widget>[
                      const Icon(
                        Icons.bolt_rounded,
                        color: addAccent,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _selectedTrigger!,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: isDark
                                ? p.textPrimary
                                : const Color(0xFF1F2937),
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: isDark
                            ? p.textSecondary
                            : const Color(0xFFC0C4CC),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Material(
            color: addCardBg,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const Key('smart_scene_add_trigger_btn'),
              borderRadius: BorderRadius.circular(12),
              onTap: _openSetTrigger,
              child: SizedBox(
                height: 76,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Container(
                      width: 28,
                      height: 28,
                      decoration: const BoxDecoration(
                        color: addAccent,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.add_rounded,
                        size: 20,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      widget.isEs ? 'Añadir' : 'Add',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: addAccent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 28),
          // Section 2: Then / that actions
          Text(
            widget.isEs ? 'Entonces' : 'Then',
            style: TextStyle(
              fontSize: 18.5,
              fontWeight: FontWeight.w500,
              color: isDark ? p.textPrimary : const Color(0xFF1F2937),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            widget.isEs ? 'esas acciones' : 'that actions',
            style: TextStyle(
              fontSize: 13.5,
              color: isDark ? p.textSecondary : const Color(0xFF8C9198),
            ),
          ),
          const SizedBox(height: 14),
          if (_selectedTurnOn != null) ...<Widget>[
            Material(
              color: cardBg,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _openSetAction,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: <Widget>[
                      const Icon(
                        Icons.power_settings_new_rounded,
                        color: addAccent,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${widget.deviceName}: ${_selectedTurnOn! ? "ON" : "OFF"}',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: isDark
                                ? p.textPrimary
                                : const Color(0xFF1F2937),
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: isDark
                            ? p.textSecondary
                            : const Color(0xFFC0C4CC),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Material(
            color: addCardBg,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const Key('smart_scene_add_action_btn'),
              borderRadius: BorderRadius.circular(12),
              onTap: _openSetAction,
              child: SizedBox(
                height: 76,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Container(
                      width: 28,
                      height: 28,
                      decoration: const BoxDecoration(
                        color: addAccent,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.add_rounded,
                        size: 20,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      widget.isEs ? 'Añadir' : 'Add',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: addAccent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-screen `Set Trigger` (`Configurar disparador`) view matching `media_1794144639816_4e7f1263.png`:
/// 4 rounded white cards: `Tap to perform`, `Time of Day`, `Sunrise/Sunset`, `Smart Device`.
class SmartSceneSetTriggerScreen extends StatelessWidget {
  const SmartSceneSetTriggerScreen({super.key, required this.isEs});

  final bool isEs;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isDark = p.isDark;
    final canvasBg = isDark ? p.pageBg : const Color(0xFFF6F7FB);
    final cardBg = isDark ? p.cardSurface : const Color(0xFFFFFFFF);

    final options = <({
      String keyId,
      String title,
      String subtitle,
      IconData icon,
      Color iconColor,
      Color badgeBg,
    })>[
      (
        keyId: 'tap_to_perform',
        title: isEs ? 'Tocar para ejecutar' : 'Tap to perform',
        subtitle: isEs
            ? 'ej., al encender el aire acondicionado'
            : 'e.g., when the AC is turned on',
        icon: Icons.touch_app_rounded,
        iconColor: const Color(0xFF8B5CF6),
        badgeBg: const Color(0xFFEDE9FE),
      ),
      (
        keyId: 'time_of_day',
        title: isEs ? 'Hora del día' : 'Time of Day',
        subtitle: isEs
            ? 'ej., 9:00 a.m. todos los días'
            : 'e.g., 9:00 am every day',
        icon: Icons.alarm_rounded,
        iconColor: const Color(0xFF2563EB),
        badgeBg: const Color(0xFFDBEAFE),
      ),
      (
        keyId: 'sunrise_sunset',
        title: isEs ? 'Amanecer/Atardecer' : 'Sunrise/Sunset',
        subtitle: isEs
            ? 'Próximamente (no disponible en el servidor actual)'
            : 'Coming soon (not supported by current server)',
        icon: Icons.wb_twilight_rounded,
        iconColor: const Color(0xFFF59E0B),
        badgeBg: const Color(0xFFFEF3C7),
      ),
      (
        keyId: 'smart_device',
        title: isEs ? 'Dispositivo inteligente' : 'Smart Device',
        subtitle: isEs
            ? 'Próximamente (no disponible en el servidor actual)'
            : 'Coming soon (not supported by current server)',
        icon: Icons.dns_rounded,
        iconColor: const Color(0xFF10B981),
        badgeBg: const Color(0xFFD1FAE5),
      ),
    ];

    return Scaffold(
      backgroundColor: canvasBg,
      appBar: AppBar(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_rounded,
            color: isDark ? p.textPrimary : const Color(0xFF1A1D21),
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          isEs ? 'Configurar disparador' : 'Set Trigger',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: isDark ? p.textPrimary : const Color(0xFF1A1D21),
          ),
        ),
      ),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
        itemCount: options.length,
        separatorBuilder: (_, __) => const SizedBox(height: 14),
        itemBuilder: (ctx, idx) {
          final opt = options[idx];
          final unsupported =
              opt.keyId == 'sunrise_sunset' || opt.keyId == 'smart_device';
          return Opacity(
            opacity: unsupported ? 0.58 : 1.0,
            child: Material(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                key: Key('smart_scene_trigger_${opt.keyId}'),
                borderRadius: BorderRadius.circular(14),
                onTap: unsupported
                    ? null
                    : () => Navigator.of(context).pop(opt.title),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 18,
                ),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: opt.badgeBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        opt.icon,
                        size: 24,
                        color: opt.iconColor,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            opt.title,
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? p.textPrimary
                                  : const Color(0xFF1F2937),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            opt.subtitle,
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark
                                  ? p.textSecondary
                                  : const Color(0xFF8C9198),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: isDark
                          ? p.textSecondary
                          : const Color(0xFFC0C4CC),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
      ),
    );
  }
}
