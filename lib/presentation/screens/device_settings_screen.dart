import 'package:flutter/material.dart';

import '../../application/controllers/platform_fleet_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../core/result/result.dart';
import '../../core/validators/provisioning_validators.dart';
import '../../domain/entities/platform_device.dart';
import '../../domain/entities/switch_device.dart';
import '../../infrastructure/provisioning/provisioning_manager.dart';
import '../l10n/app_strings.dart';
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
class DeviceSettingsScreen extends StatelessWidget {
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

  List<String> _availableRooms() {
    if (platformFleetController != null) {
      return platformFleetController!.availableRooms;
    }
    if (fleetController != null) {
      return fleetController!.availableRooms;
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
                if (platformDev != null && platformFleetController != null) {
                  await platformFleetController!.renameAndMoveRoom(
                    platformDev,
                    name: cleanName,
                    room: selectedRoom,
                  );
                } else if (fleetController != null) {
                  await fleetController!.renameAndAssignRoom(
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

    await fleetController?.removeSwitch(device.deviceId);
    if (!context.mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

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
          return Scaffold(
            appBar: AppBar(title: Text(s.deviceSettingsTitle)),
            body: Center(
              child: Text(
                s.isEs ? 'Interruptor no disponible.' : 'Switch removed.',
              ),
            ),
          );
        }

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
                          platformFleetController != null) {
                        await platformFleetController!.setSwitchStatusLed(
                          platformDev,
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
                          fleetController: fleetController,
                          platformFleetController: platformFleetController,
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
                          fleetController: fleetController,
                          platformFleetController: platformFleetController,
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
                      device.ssid?.isNotEmpty == true
                          ? device.ssid!
                          : (s.isEs
                              ? 'Cambiar o recuperar red Wi-Fi 2.4 GHz'
                              : 'Change or recover 2.4 GHz Wi-Fi network'),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      if (provisioningManager != null &&
                          platformFleetController != null &&
                          !device.onlineLan) {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => UnifiedOnboardingScreen(
                              provisioningManager: provisioningManager!,
                              platformFleetController: platformFleetController!,
                            ),
                          ),
                        );
                        return;
                      }
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => DeviceWifiUpdateScreen(
                            deviceId: device.deviceId,
                            fleetController: fleetController,
                            provisioningManager: provisioningManager,
                            platformFleetController: platformFleetController,
                          ),
                        ),
                      );
                    },
                  ),
                  if (fleetController != null) ...<Widget>[
                    Divider(color: p.dividerLine, height: 1),
                    ListTile(
                      leading: _SettingsIconBadge(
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
                      subtitle: Text('v${device.firmwareVersion}'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => FirmwareOtaScreen(
                            deviceId: device.deviceId,
                            fleetController: fleetController!,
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

/// Dedicated `DeviceWifiUpdateScreen`.
class DeviceWifiUpdateScreen extends StatefulWidget {
  const DeviceWifiUpdateScreen({
    super.key,
    required this.deviceId,
    this.fleetController,
    this.provisioningManager,
    this.platformFleetController,
  });

  final String deviceId;
  final SwitchFleetController? fleetController;
  final ProvisioningManager? provisioningManager;
  final PlatformFleetController? platformFleetController;

  @override
  State<DeviceWifiUpdateScreen> createState() => _DeviceWifiUpdateScreenState();
}

class _DeviceWifiUpdateScreenState extends State<DeviceWifiUpdateScreen> {
  final TextEditingController _ssidCtrl = TextEditingController();
  final TextEditingController _pwdCtrl = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _ssidCtrl.dispose();
    _pwdCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final device = widget.fleetController?.findById(widget.deviceId) ??
        widget.platformFleetController
            ?.findById(widget.deviceId)
            ?.toSwitchDevice();

    return Scaffold(
      backgroundColor: p.pageBg,
      appBar: AppBar(title: Text(s.wifiUpdateTitle)),
      body: device == null
          ? Center(
              child: Text(
                s.isEs ? 'Interruptor no encontrado.' : 'Switch not found.',
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(AppTokens.spaceLg),
              children: <Widget>[
                if (widget.provisioningManager != null &&
                    widget.platformFleetController != null) ...<Widget>[
                  Container(
                    padding: const EdgeInsets.all(AppTokens.spaceLg),
                    decoration: BoxDecoration(
                      color: p.brandTintFill,
                      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          s.isEs
                              ? 'Asistente inteligente de red Wi-Fi'
                              : 'Smart Wi-Fi Assistant',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: p.brandPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          s.isEs
                              ? 'Escanea redes cercanas automáticamente y reutiliza tus contraseñas guardadas.'
                              : 'Automatically scans nearby networks and reuses your saved credentials.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceMd),
                        FilledButton.tonalIcon(
                          onPressed: () {
                            Navigator.of(context).pushReplacement(
                              MaterialPageRoute<void>(
                                builder: (_) => UnifiedOnboardingScreen(
                                  provisioningManager:
                                      widget.provisioningManager!,
                                  platformFleetController:
                                      widget.platformFleetController!,
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.wifi_find_rounded, size: 18),
                          label: Text(
                            s.isEs
                                ? 'Elegir red detectada'
                                : 'Choose detected network',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceLg),
                ],
                Container(
                  padding: const EdgeInsets.all(AppTokens.spaceLg),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                    border: Border.all(color: p.dividerLine),
                    boxShadow: p.cardShadows,
                  ),
                  child: Column(
                    children: <Widget>[
                      TextField(
                        controller: _ssidCtrl,
                        decoration: InputDecoration(
                          labelText: s.wifiSsidLabel,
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
                      const SizedBox(height: AppTokens.spaceMd),
                      TextField(
                        controller: _pwdCtrl,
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
                  ),
                ),
                const SizedBox(height: AppTokens.spaceXl),
                FilledButton(
                  onPressed: widget.fleetController == null
                      ? null
                      : () async {
                          final res =
                              await widget.fleetController!.updateDeviceWifi(
                            device,
                            ssid: _ssidCtrl.text,
                            password: _pwdCtrl.text,
                          );
                          if (!context.mounted) return;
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
                            onErr: (f) =>
                                ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(f.toString())),
                            ),
                          );
                        },
                  child: Text(s.selectWifiTitle),
                ),
              ],
            ),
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
