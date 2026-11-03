import 'package:flutter/material.dart';

import '../../application/controllers/provisioning_session_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/discovered_candidate.dart';
import '../../domain/entities/provisioning_mode.dart';
import '../../domain/entities/provisioning_state_step.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import 'compatible_ap_pair_screen.dart';
import 'fast_pair_error_screen.dart';
import 'rename_success_screen.dart';

/// Fused Quick Pairing screen executing live BLE, SmartConfig, and mDNS discovery
/// with a 3-step onboarding checklist.
class FusePairingScreen extends StatefulWidget {
  const FusePairingScreen({
    super.key,
    required this.mode,
    required this.ssid,
    required this.password,
    required this.sessionController,
    required this.fleetController,
    required this.onProvisioned,
    this.customDeviceKey,
    this.apn,
    this.mqttHost,
    this.preferredBleCandidate,
  });

  final ProvisioningMode mode;
  final String ssid;
  final String password;
  final ProvisioningSessionController sessionController;
  final SwitchFleetController fleetController;
  final VoidCallback onProvisioned;
  final String? customDeviceKey;
  final String? apn;
  final String? mqttHost;
  final DiscoveredCandidate? preferredBleCandidate;

  @override
  State<FusePairingScreen> createState() => _FusePairingScreenState();
}

class _FusePairingScreenState extends State<FusePairingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _radarSpinController;
  bool _cancelledManually = false;

  @override
  void initState() {
    super.initState();
    _radarSpinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _executePairing();
    });
  }

  @override
  void dispose() {
    _radarSpinController.dispose();
    super.dispose();
  }

  Future<void> _executePairing() async {
    _cancelledManually = false;
    final res = await widget.sessionController.startQuickOrSubMode(
      mode: widget.mode,
      ssid: widget.ssid,
      password: widget.password,
      customDeviceKey: widget.customDeviceKey,
      apn: widget.apn,
      mqttHost: widget.mqttHost,
      preferredBleCandidate: widget.preferredBleCandidate,
    );

    if (!mounted || _cancelledManually) return;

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
              attemptedMode: widget.mode,
              onRetry: () {
                Navigator.of(errCtx).pushReplacement(
                  MaterialPageRoute<void>(
                    builder: (_) => FusePairingScreen(
                      mode: widget.mode,
                      ssid: widget.ssid,
                      password: widget.password,
                      customDeviceKey: widget.customDeviceKey,
                      apn: widget.apn,
                      mqttHost: widget.mqttHost,
                      preferredBleCandidate: widget.preferredBleCandidate,
                      sessionController: widget.sessionController,
                      fleetController: widget.fleetController,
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
                      initialWifiSsid: widget.ssid,
                      initialWifiPassword: widget.password,
                      initialDeviceKey: widget.customDeviceKey,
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

  Future<void> _cancelAndExit() async {
    _cancelledManually = true;
    await widget.sessionController.cancelActiveProvisioning();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return ListenableBuilder(
      listenable: widget.sessionController,
      builder: (context, _) {
        final progress = widget.sessionController.progress;
        final isFailed = progress.stage == ProvisioningStage.failed ||
            progress.stage == ProvisioningStage.failedRecommendCompatibleAp;
        final isDone = progress.stage == ProvisioningStage.completed;

        final radarAsset = isFailed
            ? AppAssets.fastPairError
            : isDone
                ? AppAssets.pairSuccess
                : progress.deviceId != null
                    ? AppAssets.fuseScanned
                    : progress.isRunning
                        ? AppAssets.fuseScanning
                        : AppAssets.fuseScanInit;

        final step1Done = progress.progressFraction >= 0.35 || isDone;
        final step2Done = progress.progressFraction >= 0.72 || isDone;
        final step3Done = isDone;

        return Scaffold(
          appBar: AppBar(title: Text(s.modeTitle(widget.mode))),
          body: ListView(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            children: <Widget>[
              // 1. Central Animated FusePair Radar Stage
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.spaceXl,
                  vertical: AppTokens.space2xl,
                ),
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
                      width: 148,
                      height: 148,
                      child: progress.isRunning
                          ? RotationTransition(
                              turns: _radarSpinController,
                              child: Image.asset(
                                radarAsset,
                                fit: BoxFit.contain,
                              ),
                            )
                          : Image.asset(radarAsset, fit: BoxFit.contain),
                    ),
                    const SizedBox(height: AppTokens.spaceLg),
                    Text(
                      '${(progress.progressFraction * 100).round()}%',
                      style: TextStyle(
                        fontFamily: AppTokens.fontNumbers,
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        color: p.brandPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      progress.message,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: isFailed ? p.statusDanger : p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    ClipRRect(
                      borderRadius:
                          BorderRadius.circular(AppTokens.radiusPill),
                      child: LinearProgressIndicator(
                        value: progress.progressFraction,
                        minHeight: 7,
                        backgroundColor: p.elevatedInput,
                        color: isFailed ? p.statusDanger : p.brandPrimary,
                      ),
                    ),
                    if (progress.deviceId != null) ...<Widget>[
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
                          'ID ${progress.deviceId}${progress.assignedIp != null ? " • ${progress.assignedIp}" : ""}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: p.brandPrimary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.spaceLg),

              // 2. 3-Step Transport Checklist (`fuse_pair/ble_device`, `esp_device`, `mdns_device`)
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
                      'WiFi 2.4GHz: ${widget.ssid}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: p.brandPrimary,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    _ChecklistRow(
                      label: '1. ${s.lookingForDevice}',
                      done: step1Done,
                      failed: isFailed && !step1Done,
                      transportAsset: AppAssets.fuseBleDevice,
                    ),
                    const SizedBox(height: 12),
                    _ChecklistRow(
                      label: '2. ${s.sendingWifiCredentials}',
                      done: step2Done,
                      failed: isFailed && step1Done && !step2Done,
                      transportAsset: AppAssets.fuseEspDevice,
                    ),
                    const SizedBox(height: 12),
                    _ChecklistRow(
                      label: '3. ${s.confirmingLanMdns}',
                      done: step3Done,
                      failed: isFailed && step2Done && !step3Done,
                      transportAsset: AppAssets.fuseMdnsDevice,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.spaceXl),
              OutlinedButton.icon(
                onPressed: _cancelAndExit,
                icon: const Icon(Icons.stop_circle_outlined),
                label: Text(s.cancelPairingCta),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ChecklistRow extends StatelessWidget {
  const _ChecklistRow({
    required this.label,
    required this.done,
    required this.failed,
    required this.transportAsset,
  });

  final String label;
  final bool done;
  final bool failed;
  final String transportAsset;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Row(
      children: <Widget>[
        Image.asset(transportAsset, width: 24, height: 24),
        const SizedBox(width: AppTokens.spaceSm),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: done ? FontWeight.w700 : FontWeight.w500,
              color: done
                  ? p.textPrimary
                  : failed
                      ? p.statusDanger
                      : p.textSecondary,
            ),
          ),
        ),
        if (done)
          Image.asset(AppAssets.guideSuccess, width: 18, height: 18)
        else if (failed)
          Image.asset(AppAssets.guideFailed, width: 18, height: 18)
        else
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: p.brandPrimary,
            ),
          ),
      ],
    );
  }
}

