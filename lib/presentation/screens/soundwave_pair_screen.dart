import 'package:flutter/material.dart';

import '../../application/controllers/provisioning_session_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../core/validators/provisioning_validators.dart';
import '../../domain/entities/provisioning_mode.dart';
import '../../domain/entities/provisioning_state_step.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import 'compatible_ap_pair_screen.dart';
import 'fast_pair_error_screen.dart';
import 'rename_success_screen.dart';

/// Near-ultrasonic FSK acoustic onboarding screen (`SoundWave` 17.6–19.8 kHz).
class SoundWavePairScreen extends StatefulWidget {
  const SoundWavePairScreen({
    super.key,
    required this.sessionController,
    required this.fleetController,
    required this.onProvisioned,
    this.initialWifiSsid,
    this.initialWifiPassword,
  });

  final ProvisioningSessionController sessionController;
  final SwitchFleetController fleetController;
  final VoidCallback onProvisioned;
  final String? initialWifiSsid;
  final String? initialWifiPassword;

  @override
  State<SoundWavePairScreen> createState() => _SoundWavePairScreenState();
}

class _SoundWavePairScreenState extends State<SoundWavePairScreen>
    with SingleTickerProviderStateMixin {
  late final TextEditingController _ssidCtrl;
  late final TextEditingController _pwdCtrl;
  late final AnimationController _waveCtrl;
  bool _obscurePwd = true;

  @override
  void initState() {
    super.initState();
    _ssidCtrl = TextEditingController(text: widget.initialWifiSsid ?? '');
    _pwdCtrl = TextEditingController(text: widget.initialWifiPassword ?? '');
    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);

    widget.sessionController.resetSession();
    _prefillWifi();
  }

  Future<void> _prefillWifi() async {
    await widget.sessionController.detectActiveWifi();
    if (!mounted) return;
    final detected = widget.sessionController.detectedWifiSsid;
    if (_ssidCtrl.text.isEmpty && detected != null && detected.isNotEmpty) {
      setState(() => _ssidCtrl.text = detected);
    }
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    _ssidCtrl.dispose();
    _pwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _emitSoundWave() async {
    final res = await widget.sessionController.startSoundWave(
      ssid: _ssidCtrl.text,
      password: _pwdCtrl.text,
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
              attemptedMode: ProvisioningMode.soundWaveAcoustic,
              onRetry: () {
                Navigator.of(errCtx).pushReplacement(
                  MaterialPageRoute<void>(
                    builder: (_) => SoundWavePairScreen(
                      sessionController: widget.sessionController,
                      fleetController: widget.fleetController,
                      initialWifiSsid: _ssidCtrl.text,
                      initialWifiPassword: _pwdCtrl.text,
                      onProvisioned: widget.onProvisioned,
                    ),
                  ),
                );
              },
              onSwitchToCompatibleAp: () {
                Navigator.of(errCtx).pushReplacement(
                  MaterialPageRoute<void>(
                    builder: (_) => CompatibleApPairScreen(
                      sessionController: widget.sessionController,
                      fleetController: widget.fleetController,
                      initialWifiSsid: _ssidCtrl.text,
                      initialWifiPassword: _pwdCtrl.text,
                      onProvisioned: widget.onProvisioned,
                    ),
                  ),
                );
              },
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
        final isEmitting =
            progress.stage == ProvisioningStage.playingSoundWave ||
                progress.isRunning;
        final is5Ghz =
            ProvisioningValidators.looksLikeFiveGhzSsid(_ssidCtrl.text);

        return Scaffold(
          appBar: AppBar(title: Text(s.voicePairingTitle)),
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
                        AppAssets.voiceGuidance,
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: p.brandTintFill,
                        borderRadius:
                            BorderRadius.circular(AppTokens.radiusPill),
                      ),
                      child: Text(
                        s.isEs
                            ? 'Sube el volumen al >80% • Altavoz a <30 cm'
                            : 'Turn volume >80% • Hold speaker <30 cm away',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: p.brandPrimary,
                        ),
                      ),
                    ),
                    if (isEmitting) ...<Widget>[
                      const SizedBox(height: AppTokens.spaceLg),
                      AnimatedBuilder(
                        animation: _waveCtrl,
                        builder: (context, _) {
                          final v = _waveCtrl.value;
                          return Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List<Widget>.generate(7, (idx) {
                              final factor =
                                  0.35 + ((idx.isEven ? v : 1 - v) * 0.65);
                              return Container(
                                width: 6,
                                height: 38 * factor,
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                decoration: BoxDecoration(
                                  color: p.brandPrimary,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                              );
                            }),
                          );
                        },
                      ),
                      const SizedBox(height: AppTokens.spaceSm),
                      Text(
                        progress.message,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.brandPrimary,
                        ),
                      ),
                    ],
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
                      controller: _ssidCtrl,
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
                      ),
                    ),
                    if (is5Ghz) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        s.fiveGhzWarning,
                        style: TextStyle(
                          fontSize: 12,
                          color: p.statusWarning,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppTokens.spaceMd),
                    TextField(
                      controller: _pwdCtrl,
                      obscureText: _obscurePwd,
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
                              setState(() => _obscurePwd = !_obscurePwd),
                          icon: Image.asset(
                            _obscurePwd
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
              if (isEmitting)
                OutlinedButton.icon(
                  onPressed: widget.sessionController.cancelActiveProvisioning,
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: Text(s.cancelPairingCta),
                )
              else
                FilledButton.icon(
                  onPressed: _emitSoundWave,
                  icon: Image.asset(
                    AppAssets.voicePairIcon,
                    width: 22,
                    height: 22,
                  ),
                  label: Text(
                    s.isEs
                        ? 'Emitir onda FSK (17.6–19.8 kHz)'
                        : 'Emit FSK SoundWave (17.6–19.8 kHz)',
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

