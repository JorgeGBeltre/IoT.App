import 'package:flutter/material.dart';

import '../../application/controllers/switch_fleet_controller.dart';
import '../../core/result/result.dart';
import '../../core/validators/provisioning_validators.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';

/// Firmware update screen with integrity verification.
class FirmwareOtaScreen extends StatefulWidget {
  const FirmwareOtaScreen({
    super.key,
    required this.deviceId,
    required this.fleetController,
  });

  final String deviceId;
  final SwitchFleetController fleetController;

  @override
  State<FirmwareOtaScreen> createState() => _FirmwareOtaScreenState();
}

class _FirmwareOtaScreenState extends State<FirmwareOtaScreen> {
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _sha256Ctrl = TextEditingController();
  bool _flashing = false;
  bool _flashTriggeredOk = false;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _sha256Ctrl.dispose();
    super.dispose();
  }

  Future<void> _triggerOta() async {
    final device = widget.fleetController.findById(widget.deviceId);
    if (device == null) return;

    final otaCheck = ProvisioningValidators.validateLocalOtaRequest(
      url: _urlCtrl.text,
      sha256Hex: _sha256Ctrl.text,
    );
    if (otaCheck case Err(:final failure)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.toString())),
      );
      return;
    }

    setState(() => _flashing = true);
    final res = await widget.fleetController.flashLocalOta(
      device,
      firmwareUrl: _urlCtrl.text.trim(),
      sha256Hex: _sha256Ctrl.text.trim(),
    );
    if (!mounted) return;
    setState(() => _flashing = false);

    res.fold(
      onOk: (_) => setState(() => _flashTriggeredOk = true),
      onErr: (f) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(f.toString())),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return ListenableBuilder(
      listenable: widget.fleetController,
      builder: (context, _) {
        final device = widget.fleetController.findById(widget.deviceId);
        if (device == null) {
          return Scaffold(
            appBar: AppBar(title: Text(s.localOtaTitle)),
            body: const Center(child: Text('Switch not found.')),
          );
        }

        return Scaffold(
          appBar: AppBar(title: Text(s.localOtaTitle)),
          body: ListView(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            children: <Widget>[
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
                    Image.asset(
                      _flashTriggeredOk
                          ? AppAssets.otaSuccess
                          : AppAssets.otaUpgradable,
                      width: 112,
                      height: 112,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    Text(
                      '${device.model} • v${device.firmwareVersion}',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _flashTriggeredOk
                          ? (s.isEs
                              ? 'Actualización enviada al dispositivo. El equipo verificará el paquete y se reiniciará automáticamente.'
                              : 'Update accepted. The device will verify the package and restart automatically.')
                          : (s.isEs
                              ? 'Instala una actualización de software verificada en el dispositivo.'
                              : 'Install a verified software update on your device.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: p.textSecondary,
                      ),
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
                      controller: _urlCtrl,
                      decoration: InputDecoration(
                        labelText: s.isEs
                            ? 'Dirección del paquete de actualización'
                            : 'Update package address',
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    TextField(
                      controller: _sha256Ctrl,
                      decoration: InputDecoration(
                        labelText: s.isEs
                            ? 'Código de verificación de integridad'
                            : 'Integrity verification code',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.spaceXl),
              FilledButton.icon(
                onPressed: _flashing ? null : _triggerOta,
                icon: const Icon(Icons.system_update_alt_rounded),
                label: Text(
                  s.isEs
                      ? 'Iniciar actualización'
                      : 'Start Update',
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

