import 'package:flutter/material.dart';

import '../../application/controllers/platform_fleet_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/platform_device.dart';
import '../l10n/app_strings.dart';
import '../l10n/presentation_labels.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';

/// User-facing Software Update screen.
///
/// Never exposes firmware package URLs, file paths, or cryptographic hashes.
/// Cryptographic SHA-256 verification and compatibility validation execute
/// transparently between the backend and the device firmware.
class FirmwareOtaScreen extends StatefulWidget {
  const FirmwareOtaScreen({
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
  State<FirmwareOtaScreen> createState() => _FirmwareOtaScreenState();
}

class _FirmwareOtaScreenState extends State<FirmwareOtaScreen> {
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pfc = widget.platformFleetController;
      final pDev = pfc?.findById(widget.platformDeviceId ?? widget.deviceId);
      if (pfc != null && pDev != null) {
        pfc.checkDeviceFirmwareAvailability(pDev);
        pfc.syncDeviceOtaStatus(pDev);
      }
    });
  }

  Future<void> _startUpdate(PlatformDevice platformDev) async {
    final pfc = widget.platformFleetController;
    if (pfc == null || _submitting) return;

    final lang = UiPreferencesScope.of(context).language;
    setState(() => _submitting = true);
    final res = await pfc.startDeviceFirmwareUpdate(platformDev);
    if (!mounted) return;
    setState(() => _submitting = false);

    res.fold(
      onOk: (_) {},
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

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final uiPrefs = UiPreferencesScope.of(context);
    final s = uiPrefs.strings;
    final lang = uiPrefs.language;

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
        final localDev = widget.fleetController?.findById(
          platformDev?.chipId.isNotEmpty == true
              ? platformDev!.chipId
              : widget.deviceId,
        );
        final device = platformDev?.toSwitchDevice() ?? localDev;
        if (device == null && platformDev == null) {
          return Scaffold(
            backgroundColor: p.pageBg,
            appBar: AppBar(title: Text(s.localOtaTitle)),
            body: Center(
              child: Text(
                s.isEs
                    ? 'Dispositivo no disponible.'
                    : 'Device not available.',
                style: TextStyle(color: p.textSecondary),
              ),
            ),
          );
        }

        final availability = platformDev != null
            ? widget.platformFleetController?.firmwareAvailabilityFor(
                platformDev.id,
              )
            : null;
        final otaProgress = platformDev != null
            ? widget.platformFleetController?.otaProgressFor(platformDev.id)
            : null;

        final stage = otaProgress?.stage ?? DeviceOtaStage.idle;
        final isCompleted = stage == DeviceOtaStage.completed;
        final isActive = stage.isActive || _submitting;
        final hasUpdate = availability?.updateAvailable == true;
        final targetVersion =
            otaProgress?.version ?? availability?.availableVersion;
        final currentVersion = availability?.currentVersion.isNotEmpty == true
            ? availability!.currentVersion
            : (platformDev?.firmwareVersion.isNotEmpty == true
                ? platformDev!.firmwareVersion
                : (device?.firmwareVersion ?? ''));

        final headline = isCompleted
            ? stage.label(isEs: s.isEs)
            : isActive
                ? stage.label(isEs: s.isEs)
                : hasUpdate
                    ? (s.isEs
                        ? 'Actualización disponible'
                        : 'Update available')
                    : (s.isEs
                        ? 'Software actualizado'
                        : 'Software up to date');

        final releaseNotes = (availability?.releaseNotes != null &&
                availability!.releaseNotes!.isNotEmpty)
            ? availability.releaseNotes!
            : (s.isEs
                ? 'Mejoras y correcciones disponibles.'
                : 'Improvements and fixes available.');

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(title: Text(s.localOtaTitle)),
          body: SafeArea(
            top: false,
            child: ListView(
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
                        isCompleted
                            ? AppAssets.otaSuccess
                            : AppAssets.otaUpgradable,
                        width: 108,
                        height: 108,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      Text(
                        headline,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceSm),
                      if (targetVersion != null && targetVersion.isNotEmpty)
                        Container(
                          key: const Key('firmware_ota_new_version_pill'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: p.brandTintFill,
                            borderRadius:
                                BorderRadius.circular(AppTokens.radiusPill),
                          ),
                          child: Text(
                            s.isEs
                                ? 'Nueva versión: $targetVersion'
                                : 'New version: $targetVersion',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: p.brandPrimary,
                            ),
                          ),
                        )
                      else if (currentVersion.isNotEmpty)
                        Text(
                          s.isEs
                              ? 'Versión instalada: $currentVersion'
                              : 'Installed version: $currentVersion',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p.textSecondary,
                          ),
                        ),
                      const SizedBox(height: AppTokens.spaceMd),
                      Text(
                        hasUpdate || isActive || isCompleted
                            ? releaseNotes
                            : (s.isEs
                                ? 'El dispositivo cuenta con la versión compatible más reciente.'
                                : 'Your device is running the latest compatible version.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (stage != DeviceOtaStage.idle) ...<Widget>[
                  const SizedBox(height: AppTokens.spaceLg),
                  Container(
                    key: const Key('firmware_ota_progress_card'),
                    padding: const EdgeInsets.all(AppTokens.spaceLg),
                    decoration: BoxDecoration(
                      color: p.cardSurface,
                      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                      border: Border.all(
                        color: stage == DeviceOtaStage.error
                            ? p.statusDanger.withValues(alpha: 0.45)
                            : p.dividerLine,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                stage.label(isEs: s.isEs),
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: stage == DeviceOtaStage.error
                                      ? p.statusDanger
                                      : isCompleted
                                          ? p.statusOnline
                                          : p.textPrimary,
                                ),
                              ),
                            ),
                            if (stage.isActive)
                              Text(
                                '${otaProgress?.percentage ?? 0}%',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  fontFamily: AppTokens.fontNumbers,
                                  color: p.brandPrimary,
                                ),
                              ),
                          ],
                        ),
                        if (stage.isActive) ...<Widget>[
                          const SizedBox(height: AppTokens.spaceSm),
                          ClipRRect(
                            borderRadius:
                                BorderRadius.circular(AppTokens.radiusPill),
                            child: LinearProgressIndicator(
                              value: (otaProgress?.percentage ?? 0) > 0
                                  ? (otaProgress!.percentage / 100.0)
                                      .clamp(0.0, 1.0)
                                  : null,
                              minHeight: 7,
                              backgroundColor: p.elevatedInput,
                              color: p.brandPrimary,
                            ),
                          ),
                        ],
                        if (stage == DeviceOtaStage.error &&
                            otaProgress?.errorMessage != null) ...<Widget>[
                          const SizedBox(height: AppTokens.spaceSm),
                          Text(
                            PresentationLabels.sanitizeUserFacingError(
                              otaProgress!.errorMessage!,
                              language: lang,
                            ),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                if (platformDev != null &&
                    (hasUpdate || stage == DeviceOtaStage.error) &&
                    !isCompleted) ...<Widget>[
                  const SizedBox(height: AppTokens.spaceXl),
                  FilledButton.icon(
                    key: const Key('firmware_ota_apply_btn'),
                    onPressed:
                        isActive ? null : () => _startUpdate(platformDev),
                    icon: const Icon(Icons.system_update_alt_rounded),
                    label: Text(
                      s.isEs ? 'Actualizar ahora' : 'Update now',
                      style: const TextStyle(fontWeight: FontWeight.w700),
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
