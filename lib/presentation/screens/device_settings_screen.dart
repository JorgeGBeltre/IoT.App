import 'package:flutter/material.dart';

import '../../application/controllers/switch_fleet_controller.dart';
import '../../core/result/result.dart';
import '../../core/validators/provisioning_validators.dart';
import '../../domain/entities/switch_device.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import 'firmware_ota_screen.dart';

/// Device settings screen (`...` menu on Switch Detail) plus dedicated
/// power-on state, pulse/inching, and Wi-Fi update sub-views.
class DeviceSettingsScreen extends StatelessWidget {
  const DeviceSettingsScreen({
    super.key,
    required this.deviceId,
    required this.fleetController,
  });

  final String deviceId;
  final SwitchFleetController fleetController;

  void _showRenameDialog(BuildContext context, SwitchDevice device) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final nameCtrl = TextEditingController(text: device.name);
    var selectedRoom = device.room;
    final rooms = fleetController.availableRooms;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: p.cardSurface,
          title: Text(s.isEs ? 'Nombre y habitación' : 'Name & Room'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    labelText: s.isEs ? 'Nombre' : 'Device Name',
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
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
              onPressed: () async {
                Navigator.of(ctx).pop();
                await fleetController.renameAndAssignRoom(
                  device,
                  name: nameCtrl.text,
                  room: selectedRoom,
                );
              },
              child: const Text('OK'),
            ),
          ],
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
            appBar: AppBar(title: Text(s.deviceSettingsTitle)),
            body: const Center(child: Text('Switch removed.')),
          );
        }

        return Scaffold(
          appBar: AppBar(title: Text(s.deviceSettingsTitle)),
          body: ListView(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            children: <Widget>[
              // 1. Identity & Room Group
              _SettingsGroupCard(
                children: <Widget>[
                  ListTile(
                    leading: Image.asset(
                      AppAssets.icRename,
                      width: 24,
                      height: 24,
                    ),
                    title: Text(
                      s.isEs ? 'Nombre y habitación' : 'Name & Room',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${device.name}${device.room.isNotEmpty ? " • ${device.room}" : ""}',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _showRenameDialog(context, device),
                  ),
                  Divider(color: p.dividerLine, height: 1),
                  ListTile(
                    leading: Image.asset(
                      AppAssets.deviceSettingLan,
                      width: 26,
                      height: 26,
                    ),
                    title: Text(
                      s.lanControlBadge,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      device.onlineLan
                          ? (s.isEs
                              ? 'Disponible en red local • Conexión protegida'
                              : 'Available on local network • Protected connection')
                          : (s.isEs ? 'Sin conexión local' : 'Offline on local network'),
                    ),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: device.onlineLan
                            ? p.statusOnline.withValues(alpha: 0.16)
                            : p.elevatedInput,
                        borderRadius:
                            BorderRadius.circular(AppTokens.radiusPill),
                      ),
                      child: Text(
                        device.onlineLan ? 'ONLINE' : 'OFFLINE',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: device.onlineLan
                              ? p.statusOnline
                              : p.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceLg),

              // 2. Hardware Behavior Sub-Screens (`Network LED`, `Power-On State`, `Inching`)
              _SettingsGroupCard(
                children: <Widget>[
                  SwitchListTile(
                    title: Text(
                      s.networkIndicatorTitle,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      s.isEs
                          ? 'Indicador luminoso de conexión'
                          : 'Connection status light',
                    ),
                    value: device.sledOnline,
                    onChanged: (val) =>
                        fleetController.setStatusLed(device, enabled: val),
                  ),
                  Divider(color: p.dividerLine, height: 1),
                  ListTile(
                    leading: Image.asset(
                      device.startupMode == StartupMode.on
                          ? AppAssets.startupSwitchOn
                          : AppAssets.startupSwitchOff,
                      width: 26,
                      height: 26,
                    ),
                    title: Text(
                      s.powerOnStateTitle,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(device.startupMode.wireValue.toUpperCase()),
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
                    leading: Icon(Icons.bolt_rounded, color: p.brandPrimary),
                    title: Text(
                      s.inchingTitle,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      device.pulse.enabled
                          ? 'ON (${device.pulse.widthMs} ms)'
                          : 'OFF',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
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
              const SizedBox(height: AppTokens.spaceLg),

              // 3. Network & Firmware Maintenance (`WiFi Update`, `Firmware OTA`, `Device Specs`)
              _SettingsGroupCard(
                children: <Widget>[
                  ListTile(
                    leading: Image.asset(
                      AppAssets.wifiInputIcon,
                      width: 22,
                      height: 22,
                    ),
                    title: Text(
                      s.wifiUpdateTitle,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(device.ssid ?? '2.4GHz WiFi'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => DeviceWifiUpdateScreen(
                          deviceId: device.deviceId,
                          fleetController: fleetController,
                        ),
                      ),
                    ),
                  ),
                  Divider(color: p.dividerLine, height: 1),
                  ListTile(
                    leading: Image.asset(
                      AppAssets.otaUpgradable,
                      width: 24,
                      height: 24,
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
                          fleetController: fleetController,
                        ),
                      ),
                    ),
                  ),
                  Divider(color: p.dividerLine, height: 1),
                  Padding(
                    padding: const EdgeInsets.all(AppTokens.spaceLg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '${s.isEs ? "Código" : "Code"}: ${device.deviceId} • ${device.model}',
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                        if (device.rssiDbm != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'WiFi RSSI: ${device.rssiDbm} dBm • Seq: ${device.sequence}',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceXl),

              // 4. Delete Switch Action (`#F1524B`)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.statusDanger,
                  side: BorderSide(color: p.statusDanger),
                ),
                onPressed: () async {
                  await fleetController.removeSwitch(device.deviceId);
                  if (!context.mounted) return;
                  Navigator.of(context).popUntil((route) => route.isFirst);
                },
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text(
                  s.isEs ? 'Eliminar interruptor' : 'Delete Device',
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Dedicated `DIYPowerOnOffScreen` (`startup_switch_on.png`, `startup_switch_off.png`, `is_select.png`).
class PowerOnStateScreen extends StatelessWidget {
  const PowerOnStateScreen({
    super.key,
    required this.deviceId,
    required this.fleetController,
  });

  final String deviceId;
  final SwitchFleetController fleetController;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return ListenableBuilder(
      listenable: fleetController,
      builder: (context, _) {
        final device = fleetController.findById(deviceId);
        if (device == null) {
          return Scaffold(appBar: AppBar(title: Text(s.powerOnStateTitle)));
        }

        final options = <({StartupMode mode, String title, String asset})>[
          (
            mode: StartupMode.on,
            title: s.isEs ? 'Encendido al energizar (ON)' : 'Power-on: ON',
            asset: AppAssets.startupSwitchOn,
          ),
          (
            mode: StartupMode.off,
            title: s.isEs ? 'Apagado al energizar (OFF)' : 'Power-on: OFF',
            asset: AppAssets.startupSwitchOff,
          ),
          (
            mode: StartupMode.stay,
            title: s.isEs
                ? 'Último estado antes del corte (STAY)'
                : 'Last State Before Power Loss (STAY)',
            asset: AppAssets.uiid32Cycle,
          ),
        ];

        return Scaffold(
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
                ),
                child: Material(
                  type: MaterialType.transparency,
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppTokens.spaceLg,
                      vertical: 8,
                    ),
                    leading: Image.asset(opt.asset, width: 36, height: 36),
                    title: Text(
                      opt.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    subtitle: Text(opt.mode.label),
                    trailing: selected
                        ? Image.asset(
                            AppAssets.isSelectCheck,
                            width: 24,
                            height: 24,
                          )
                        : null,
                    onTap: () =>
                        fleetController.setStartupMode(device, opt.mode),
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

/// Dedicated `SingleInchingScreen` (`500 ms` intervals).
class InchingSettingsScreen extends StatefulWidget {
  const InchingSettingsScreen({
    super.key,
    required this.deviceId,
    required this.fleetController,
  });

  final String deviceId;
  final SwitchFleetController fleetController;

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

  Future<void> _applyPulse(SwitchDevice device, bool enabled, int ms) async {
    final check = ProvisioningValidators.validatePulseWidthMs(ms);
    if (check case Err(:final failure)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.toString())),
      );
      return;
    }
    _msCtrl.text = ms.toString();
    final res = await widget.fleetController.setPulseConfig(
      device,
      PulseConfig(enabled: enabled, widthMs: ms),
    );
    if (!mounted) return;
    res.fold(
      onOk: (_) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            enabled ? 'Inching ON ($ms ms).' : 'Inching disabled.',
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

    return ListenableBuilder(
      listenable: widget.fleetController,
      builder: (context, _) {
        final device = widget.fleetController.findById(widget.deviceId);
        if (device == null) {
          return Scaffold(appBar: AppBar(title: Text(s.inchingTitle)));
        }

        if (!_initialized) {
          _msCtrl.text = device.pulse.widthMs.toString();
          _initialized = true;
        }

        return Scaffold(
          appBar: AppBar(title: Text(s.inchingTitle)),
          body: ListView(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            children: <Widget>[
              _SettingsGroupCard(
                children: <Widget>[
                  SwitchListTile(
                    title: Text(
                      s.inchingAction,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(s.inchingRangeHint),
                    value: device.pulse.enabled,
                    onChanged: (enabled) {
                      final ms =
                          int.tryParse(_msCtrl.text.trim()) ?? device.pulse.widthMs;
                      _applyPulse(device, enabled, ms);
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
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      s.isEs ? 'Duración del pulso (ms)' : 'Pulse Width (ms)',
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
                            ? '${preset}ms'
                            : '${preset ~/ 1000}s';
                        return ActionChip(
                          label: Text(label),
                          onPressed: () =>
                              _applyPulse(device, true, preset),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    TextField(
                      controller: _msCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Custom ms (multiple of 500)',
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    FilledButton(
                      onPressed: () {
                        final ms = int.tryParse(_msCtrl.text.trim()) ?? 1000;
                        _applyPulse(device, true, ms);
                      },
                      child: Text(
                        s.isEs
                            ? 'Guardar duración del pulso'
                            : 'Save Pulse Width',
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
    required this.fleetController,
  });

  final String deviceId;
  final SwitchFleetController fleetController;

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
    final device = widget.fleetController.findById(widget.deviceId);

    return Scaffold(
      appBar: AppBar(title: Text(s.wifiUpdateTitle)),
      body: device == null
          ? const Center(child: Text('Switch not found.'))
          : ListView(
              padding: const EdgeInsets.all(AppTokens.spaceLg),
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(AppTokens.spaceLg),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                    border: Border.all(color: p.dividerLine),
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
                  onPressed: () async {
                    final res = await widget.fleetController.updateDeviceWifi(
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
                      onErr: (f) => ScaffoldMessenger.of(context).showSnackBar(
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

