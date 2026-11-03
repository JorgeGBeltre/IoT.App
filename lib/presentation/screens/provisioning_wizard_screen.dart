import 'package:flutter/material.dart';

import '../../application/controllers/provisioning_session_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../core/result/result.dart';
import '../../core/validators/provisioning_validators.dart';
import '../../domain/entities/discovered_candidate.dart';
import '../../domain/entities/provisioning_mode.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import 'compatible_ap_pair_screen.dart';
import 'fuse_pairing_screen.dart';
import 'soundwave_pair_screen.dart';

/// 2.4 GHz Wi-Fi selection screen before launching active device pairing.
class ProvisioningWizardScreen extends StatefulWidget {
  const ProvisioningWizardScreen({
    super.key,
    required this.mode,
    required this.sessionController,
    required this.fleetController,
    required this.onProvisioned,
    this.preferredBleCandidate,
    this.initialSoftApSsid,
    this.initialDeviceKey,
    this.initialWifiSsid,
    this.initialWifiPassword,
  });

  final ProvisioningMode mode;
  final ProvisioningSessionController sessionController;
  final SwitchFleetController fleetController;
  final VoidCallback onProvisioned;
  final DiscoveredCandidate? preferredBleCandidate;
  final String? initialSoftApSsid;
  final String? initialDeviceKey;
  final String? initialWifiSsid;
  final String? initialWifiPassword;

  @override
  State<ProvisioningWizardScreen> createState() =>
      _ProvisioningWizardScreenState();
}

class _ProvisioningWizardScreenState extends State<ProvisioningWizardScreen> {
  late final TextEditingController _ssidController;
  late final TextEditingController _passwordController;
  late final TextEditingController _deviceKeyController;
  late final TextEditingController _apnController;
  late final TextEditingController _mqttHostController;

  bool _obscureWifiPwd = true;
  bool _showAdvanced = false;

  @override
  void initState() {
    super.initState();
    _ssidController = TextEditingController(text: widget.initialWifiSsid ?? '');
    _passwordController =
        TextEditingController(text: widget.initialWifiPassword ?? '');
    _deviceKeyController =
        TextEditingController(text: widget.initialDeviceKey ?? '');
    _apnController = TextEditingController();
    _mqttHostController = TextEditingController();

    widget.sessionController.resetSession();
    _prefillSsid();
  }

  Future<void> _prefillSsid() async {
    await widget.sessionController.detectActiveWifi();
    if (!mounted) return;
    final detected = widget.sessionController.detectedWifiSsid;
    if (_ssidController.text.isEmpty &&
        detected != null &&
        detected.isNotEmpty &&
        !RegExp(
          r'^(IOT-|VESIS-|DEVICE-|SWITCH-|GPS-|GLP-)',
          caseSensitive: false,
        ).hasMatch(detected)) {
      setState(() {
        _ssidController.text = detected;
      });
    }
  }

  @override
  void dispose() {
    _ssidController.dispose();
    _passwordController.dispose();
    _deviceKeyController.dispose();
    _apnController.dispose();
    _mqttHostController.dispose();
    super.dispose();
  }

  void _proceedToActivePairing() {
    final ssidCheck = ProvisioningValidators.validateSsid(_ssidController.text);
    if (ssidCheck case Err(:final failure)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.toString())),
      );
      return;
    }

    final pwdCheck =
        ProvisioningValidators.validateWifiPassword(_passwordController.text);
    if (pwdCheck case Err(:final failure)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.toString())),
      );
      return;
    }

    if (widget.mode == ProvisioningMode.compatibleSoftAp) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => CompatibleApPairScreen(
            sessionController: widget.sessionController,
            fleetController: widget.fleetController,
            initialSoftApSsid: widget.initialSoftApSsid,
            initialDeviceKey: _deviceKeyController.text,
            initialWifiSsid: _ssidController.text,
            initialWifiPassword: _passwordController.text,
            onProvisioned: widget.onProvisioned,
          ),
        ),
      );
      return;
    }

    if (widget.mode == ProvisioningMode.soundWaveAcoustic) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => SoundWavePairScreen(
            sessionController: widget.sessionController,
            fleetController: widget.fleetController,
            initialWifiSsid: _ssidController.text,
            initialWifiPassword: _passwordController.text,
            onProvisioned: widget.onProvisioned,
          ),
        ),
      );
      return;
    }

    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => FusePairingScreen(
          mode: widget.mode,
          ssid: _ssidController.text,
          password: _passwordController.text,
          customDeviceKey: _deviceKeyController.text,
          apn: _apnController.text,
          mqttHost: _mqttHostController.text,
          preferredBleCandidate: widget.preferredBleCandidate,
          sessionController: widget.sessionController,
          fleetController: widget.fleetController,
          onProvisioned: widget.onProvisioned,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final is5GhzWarning =
        ProvisioningValidators.looksLikeFiveGhzSsid(_ssidController.text);

    return Scaffold(
      appBar: AppBar(title: Text(s.selectWifiTitle)),
      body: ListView(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        children: <Widget>[
          // 1. 2.4 GHz Wi-Fi Selection Banner (`wifi_banner_light.png` / `wifi_banner_dark.png`)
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
                  height: 126,
                  child: Image.asset(
                    p.isDark
                        ? AppAssets.wifiBannerDark
                        : AppAssets.wifiBannerLight,
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: p.brandTintFill,
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  ),
                  child: Text(
                    s.only24GhzWifi,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: p.brandPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Text(
                  s.chooseWifiEnterPwd,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: p.textSecondary,
                  ),
                ),
                if (widget.preferredBleCandidate != null) ...<Widget>[
                  const SizedBox(height: AppTokens.spaceMd),
                  Chip(
                    avatar: Image.asset(
                      AppAssets.fuseBleDevice,
                      width: 18,
                      height: 18,
                    ),
                    label: Text(
                      widget.preferredBleCandidate!.displayName,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceLg),

          // 2. Target 2.4 GHz Wi-Fi Credentials Card (`wifi_input_icon.png` + `pwd_input_icon.png`)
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  s.modeTitle(widget.mode),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                TextField(
                  controller: _ssidController,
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
                      tooltip: s.selectWifiTitle,
                      onPressed: _prefillSsid,
                      icon: Image.asset(
                        AppAssets.switchWifiIcon,
                        width: 20,
                        height: 20,
                      ),
                    ),
                  ),
                ),
                if (is5GhzWarning) ...<Widget>[
                  const SizedBox(height: AppTokens.spaceSm),
                  Container(
                    padding: const EdgeInsets.all(AppTokens.spaceMd),
                    decoration: BoxDecoration(
                      color: p.statusWarningTint,
                      borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                      border: Border.all(
                        color: p.statusWarning.withValues(alpha: 0.55),
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Image.asset(
                          AppAssets.warnBadge,
                          width: 18,
                          height: 18,
                        ),
                        const SizedBox(width: AppTokens.spaceSm),
                        Expanded(
                          child: Text(
                            s.fiveGhzWarning,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.statusWarning,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: AppTokens.spaceMd),
                TextField(
                  controller: _passwordController,
                  obscureText: _obscureWifiPwd,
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
                        () => _obscureWifiPwd = !_obscureWifiPwd,
                      ),
                      icon: Image.asset(
                        _obscureWifiPwd
                            ? AppAssets.pwdInvisibleIcon
                            : AppAssets.pwdVisibleIcon,
                        width: 22,
                        height: 18,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                InkWell(
                  borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  onTap: () => setState(() => _showAdvanced = !_showAdvanced),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppTokens.spaceSm,
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          _showAdvanced
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 20,
                          color: p.textSecondary,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            s.advancedOptions,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_showAdvanced) ...<Widget>[
                  const SizedBox(height: AppTokens.spaceSm),
                  TextField(
                    controller: _apnController,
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
          const SizedBox(height: AppTokens.spaceXl),
          FilledButton(
            onPressed: _proceedToActivePairing,
            child: Text(s.startPairingCta),
          ),
        ],
      ),
    );
  }
}
