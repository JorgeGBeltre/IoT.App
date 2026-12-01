import 'package:flutter/material.dart';

import '../../application/controllers/provisioning_session_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../core/validators/provisioning_validators.dart';
import '../../domain/entities/provisioning_mode.dart';
import '../../domain/entities/provisioning_state_step.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import '../widgets/led_blink_guide_card.dart';
import 'fast_pair_error_screen.dart';
import 'rename_success_screen.dart';

/// Temporary Wi-Fi hotspot onboarding screen.
class CompatibleApPairScreen extends StatefulWidget {
  const CompatibleApPairScreen({
    super.key,
    required this.sessionController,
    required this.fleetController,
    required this.onProvisioned,
    this.initialSoftApSsid,
    this.initialDeviceKey,
    this.initialWifiSsid,
    this.initialWifiPassword,
  });

  final ProvisioningSessionController sessionController;
  final SwitchFleetController fleetController;
  final VoidCallback onProvisioned;
  final String? initialSoftApSsid;
  final String? initialDeviceKey;
  final String? initialWifiSsid;
  final String? initialWifiPassword;

  @override
  State<CompatibleApPairScreen> createState() => _CompatibleApPairScreenState();
}

class _CompatibleApPairScreenState extends State<CompatibleApPairScreen> {
  late final TextEditingController _softApSsidCtrl;
  late final TextEditingController _softApPwdCtrl;
  late final TextEditingController _gatewayIpCtrl;
  late final TextEditingController _homeSsidCtrl;
  late final TextEditingController _homePwdCtrl;
  late final TextEditingController _deviceKeyCtrl;
  late final TextEditingController _apnCtrl;
  late final TextEditingController _mqttHostCtrl;

  bool _obscureHomePwd = true;
  bool _showAdvanced = false;

  @override
  void initState() {
    super.initState();
    _softApSsidCtrl = TextEditingController(
      text: widget.initialSoftApSsid ?? '',
    );
    _softApPwdCtrl = TextEditingController(text: '12345678');
    _gatewayIpCtrl = TextEditingController(text: '192.168.4.1');
    _homeSsidCtrl = TextEditingController(text: widget.initialWifiSsid ?? '');
    _homePwdCtrl =
        TextEditingController(text: widget.initialWifiPassword ?? '');
    _deviceKeyCtrl = TextEditingController(text: widget.initialDeviceKey ?? '');
    _apnCtrl = TextEditingController();
    _mqttHostCtrl = TextEditingController();

    widget.sessionController.resetSession();
    _prefillHomeWifi();
  }

  Future<void> _prefillHomeWifi() async {
    await widget.sessionController.detectActiveWifi();
    if (!mounted) return;
    final detected = widget.sessionController.detectedWifiSsid;
    if (_homeSsidCtrl.text.isEmpty &&
        detected != null &&
        detected.isNotEmpty &&
        !RegExp(
          r'^(IOT-|VESIS-|DEVICE-|SWITCH-|GPS-|GLP-)',
          caseSensitive: false,
        ).hasMatch(detected)) {
      setState(() => _homeSsidCtrl.text = detected);
    }
  }

  @override
  void dispose() {
    if (widget.sessionController.progress.stage !=
        ProvisioningStage.completed) {
      widget.sessionController.releaseTemporaryHotspot();
    }
    _softApSsidCtrl.dispose();
    _softApPwdCtrl.dispose();
    _gatewayIpCtrl.dispose();
    _homeSsidCtrl.dispose();
    _homePwdCtrl.dispose();
    _deviceKeyCtrl.dispose();
    _apnCtrl.dispose();
    _mqttHostCtrl.dispose();
    super.dispose();
  }

  Future<void> _startSoftApProvisioning() async {
    final res = await widget.sessionController.startCompatibleSoftAp(
      softApSsid: _softApSsidCtrl.text,
      softApPassword: _softApPwdCtrl.text,
      gatewayIp: _gatewayIpCtrl.text.trim(),
      targetHomeSsid: _homeSsidCtrl.text,
      targetHomePassword: _homePwdCtrl.text,
      customDeviceKey: _deviceKeyCtrl.text,
      apn: _apnCtrl.text,
      mqttHost: _mqttHostCtrl.text,
    );

    if (!mounted) return;
    res.fold(
      onOk: (device) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (ctx) => RenameSuccessScreen(
              device: device,
              fleetController: widget.fleetController,
              onFinish: () {
                widget.onProvisioned();
                Navigator.of(ctx).pop();
              },
            ),
          ),
        );
      },
      onErr: (failure) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (errCtx) => FastPairErrorScreen(
              failureMessage: failure.toString(),
              attemptedMode: ProvisioningMode.compatibleSoftAp,
              onRetry: () {
                Navigator.of(errCtx).pushReplacement(
                  MaterialPageRoute<void>(
                    builder: (_) => CompatibleApPairScreen(
                      sessionController: widget.sessionController,
                      fleetController: widget.fleetController,
                      initialSoftApSsid: _softApSsidCtrl.text,
                      initialDeviceKey: _deviceKeyCtrl.text,
                      initialWifiSsid: _homeSsidCtrl.text,
                      initialWifiPassword: _homePwdCtrl.text,
                      onProvisioned: widget.onProvisioned,
                    ),
                  ),
                );
              },
              onSwitchToCompatibleAp: () {},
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

    return ListenableBuilder(
      listenable: widget.sessionController,
      builder: (context, _) {
        final progress = widget.sessionController.progress;
        final is5Ghz =
            ProvisioningValidators.looksLikeFiveGhzSsid(_homeSsidCtrl.text);

        return Scaffold(
          appBar: AppBar(title: Text(s.compatibleApTitle)),
          body: ListView(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            children: <Widget>[
              // 1. Temporary Device Hotspot Connection Guide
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
                      height: 165,
                      child: Image.asset(
                        AppAssets.apConnectHotspotGif,
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                    Text(
                      s.isEs
                          ? 'Conecta tu teléfono a la red Wi-Fi temporal del dispositivo para enviar los datos de tu red doméstica.'
                          : 'Connect your phone to the temporary Wi-Fi network broadcast by the device to send your home Wi-Fi credentials.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              const LedBlinkGuideCard(mode: ProvisioningMode.compatibleSoftAp),
              const SizedBox(height: AppTokens.spaceLg),

              // 2. Temporary Hotspot Parameters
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
                    Row(
                      children: <Widget>[
                        Image.asset(AppAssets.apPairIcon, width: 24, height: 24),
                        const SizedBox(width: AppTokens.spaceSm),
                        Expanded(
                          child: Text(
                            s.softApSectionTitle,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    TextField(
                      controller: _softApSsidCtrl,
                      decoration: InputDecoration(
                        labelText: s.isEs
                            ? 'Red temporal del dispositivo'
                            : 'Device temporary Wi-Fi network',
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    TextField(
                      controller: _softApPwdCtrl,
                      decoration: InputDecoration(
                        labelText: s.isEs
                            ? 'Contraseña de la red temporal'
                            : 'Temporary network password',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.spaceLg),

              // 3. Target Home 2.4 GHz Wi-Fi Credentials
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
                      s.selectWifiTitle,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    TextField(
                      controller: _homeSsidCtrl,
                      onChanged: (_) => setState(() {}),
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
                        suffixIcon: IconButton(
                          onPressed: _prefillHomeWifi,
                          icon: Image.asset(
                            AppAssets.switchWifiIcon,
                            width: 20,
                            height: 20,
                          ),
                        ),
                      ),
                    ),
                    if (is5Ghz) ...<Widget>[
                      const SizedBox(height: AppTokens.spaceSm),
                      Text(
                        s.fiveGhzWarning,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.statusWarning,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppTokens.spaceMd),
                    TextField(
                      controller: _homePwdCtrl,
                      obscureText: _obscureHomePwd,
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
                          onPressed: () => setState(
                            () => _obscureHomePwd = !_obscureHomePwd,
                          ),
                          icon: Image.asset(
                            _obscureHomePwd
                                ? AppAssets.pwdInvisibleIcon
                                : AppAssets.pwdVisibleIcon,
                            width: 22,
                            height: 18,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                    TextButton.icon(
                      onPressed: () =>
                          setState(() => _showAdvanced = !_showAdvanced),
                      icon: Icon(
                        _showAdvanced
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                      ),
                      label: Text(s.advancedOptions),
                    ),
                    if (_showAdvanced) ...<Widget>[
                      TextField(
                        controller: _apnCtrl,
                        decoration: InputDecoration(
                          labelText: s.isEs
                              ? 'APN de red móvil (opcional)'
                              : 'Cellular APN (optional)',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (progress.isRunning) ...<Widget>[
                const SizedBox(height: AppTokens.spaceLg),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  child: LinearProgressIndicator(
                    value: progress.progressFraction,
                    minHeight: 7,
                    color: p.brandPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  progress.message,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: p.textSecondary),
                ),
              ],
              const SizedBox(height: AppTokens.spaceXl),
              FilledButton(
                onPressed: progress.isRunning ? null : _startSoftApProvisioning,
                child: Text(
                  s.isEs
                      ? 'Conectar y configurar dispositivo'
                      : 'Connect & Configure Device',
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

