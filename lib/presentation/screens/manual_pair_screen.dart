import 'package:flutter/material.dart';

import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/switch_device.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import 'rename_success_screen.dart';

/// Manual device code & local network binding screen.
class ManualPairScreen extends StatefulWidget {
  const ManualPairScreen({
    super.key,
    required this.fleetController,
    required this.onProvisioned,
  });

  final SwitchFleetController fleetController;
  final VoidCallback onProvisioned;

  @override
  State<ManualPairScreen> createState() => _ManualPairScreenState();
}

class _ManualPairScreenState extends State<ManualPairScreen> {
  final TextEditingController _deviceIdCtrl =
      TextEditingController(text: '1000ae6123');
  final TextEditingController _nameCtrl =
      TextEditingController(text: 'Interruptor Inteligente');
  final TextEditingController _ipCtrl = TextEditingController();
  final TextEditingController _portCtrl = TextEditingController(text: '8081');
  final TextEditingController _deviceKeyCtrl = TextEditingController();
  final TextEditingController _modelCtrl =
      TextEditingController(text: 'Smart Switch');
  bool _submitting = false;

  @override
  void dispose() {
    _deviceIdCtrl.dispose();
    _nameCtrl.dispose();
    _ipCtrl.dispose();
    _portCtrl.dispose();
    _deviceKeyCtrl.dispose();
    _modelCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitManualBind() async {
    final id = _deviceIdCtrl.text.trim();
    if (id.isEmpty) return;

    setState(() => _submitting = true);
    final dev = SwitchDevice(
      deviceId: id,
      name: _nameCtrl.text.trim().isEmpty ? 'Switch $id' : _nameCtrl.text.trim(),
      hostIp: _ipCtrl.text.trim(),
      port: int.tryParse(_portCtrl.text.trim()) ?? 8081,
      model: _modelCtrl.text.trim().isEmpty
          ? 'Smart Switch'
          : _modelCtrl.text.trim(),
      deviceKey: _deviceKeyCtrl.text.trim(),
      encryptedLan: _deviceKeyCtrl.text.trim().isNotEmpty,
    );

    await widget.fleetController.registerManualLanSwitch(dev);
    if (!mounted) return;
    final latest = widget.fleetController.findById(id) ?? dev;

    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (ctx) => RenameSuccessScreen(
          device: latest,
          fleetController: widget.fleetController,
          onFinish: () {
            widget.onProvisioned();
            Navigator.of(ctx).pop();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return Scaffold(
      appBar: AppBar(title: Text(s.manualPairTitle)),
      body: ListView(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        children: <Widget>[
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
              children: <Widget>[
                SizedBox(
                  height: 150,
                  child: Image.asset(
                    AppAssets.manualPairGuidance,
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Text(
                  s.isEs
                      ? 'Registra un dispositivo en tu red local ingresando su código de equipo y clave de acceso.'
                      : 'Register a device on your local network using its device code and access key.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: p.textSecondary),
                ),
              ],
            ),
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
              children: <Widget>[
                TextField(
                  controller: _deviceIdCtrl,
                  decoration: InputDecoration(
                    labelText: s.isEs ? 'Código del dispositivo' : 'Device Code',
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                TextField(
                  controller: _nameCtrl,
                  decoration: InputDecoration(
                    labelText: s.isEs ? 'Nombre descriptivo' : 'Display Name',
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                TextField(
                  controller: _ipCtrl,
                  decoration: InputDecoration(
                    labelText: s.isEs
                        ? 'Dirección en red local (opcional)'
                        : 'Local network address (optional)',
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                TextField(
                  controller: _modelCtrl,
                  decoration: InputDecoration(
                    labelText: s.isEs ? 'Tipo de dispositivo' : 'Device Type',
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                TextField(
                  controller: _deviceKeyCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: s.isEs
                        ? 'Clave de vinculación (opcional)'
                        : 'Pairing key (optional)',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceXl),
          FilledButton(
            onPressed: _submitting ? null : _submitManualBind,
            child: Text(s.connectLan),
          ),
        ],
      ),
    );
  }
}

