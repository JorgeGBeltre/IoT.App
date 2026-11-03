import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../application/controllers/platform_fleet_controller.dart';
import '../../domain/entities/discovered_candidate.dart';
import '../../domain/ports/provisioning_strategy.dart';
import '../../infrastructure/provisioning/provisioning_manager.dart';
import '../l10n/app_strings.dart';
import '../l10n/presentation_labels.dart';
import '../theme/app_tokens.dart';

/// Unified 11-state commercial device onboarding wizard for `IoT.App`.
class UnifiedOnboardingScreen extends StatefulWidget {
  const UnifiedOnboardingScreen({
    super.key,
    required this.provisioningManager,
    required this.platformFleetController,
    this.initialMethod = ProvisioningMethodId.bleQuickPair,
  });

  final ProvisioningManager provisioningManager;
  final PlatformFleetController platformFleetController;
  final ProvisioningMethodId initialMethod;

  @override
  State<UnifiedOnboardingScreen> createState() =>
      _UnifiedOnboardingScreenState();
}

class _UnifiedOnboardingScreenState extends State<UnifiedOnboardingScreen> {
  late ProvisioningMethodId _selectedMethod;
  final TextEditingController _wifiSsidCtrl = TextEditingController();
  final TextEditingController _wifiPassCtrl = TextEditingController();
  final TextEditingController _hotspotSsidCtrl = TextEditingController();
  final TextEditingController _manualIdCtrl = TextEditingController();
  final TextEditingController _claimSecretCtrl = TextEditingController();
  final TextEditingController _deviceNameCtrl = TextEditingController();

  String _selectedRoom = 'Sala';
  DiscoveredCandidate? _pickedCandidate;
  bool _runningFlow = false;

  @override
  void initState() {
    super.initState();
    _selectedMethod = widget.initialMethod;
    widget.provisioningManager.reset();
  }

  @override
  void dispose() {
    _wifiSsidCtrl.dispose();
    _wifiPassCtrl.dispose();
    _hotspotSsidCtrl.dispose();
    _manualIdCtrl.dispose();
    _claimSecretCtrl.dispose();
    _deviceNameCtrl.dispose();
    super.dispose();
  }

  bool get _looksLike5Ghz {
    final ssid = _wifiSsidCtrl.text.trim().toLowerCase();
    return ssid.contains('5g') || ssid.endsWith('_5') || ssid.endsWith('-5');
  }

  Future<void> _startProvisioning() async {
    setState(() => _runningFlow = true);

    final req = ProvisioningRequestContext(
      method: _selectedMethod,
      wifiSsid: _wifiSsidCtrl.text.trim(),
      wifiPassword: _wifiPassCtrl.text,
      customDeviceName: _deviceNameCtrl.text.trim().isEmpty
          ? null
          : _deviceNameCtrl.text.trim(),
      roomName: _selectedRoom,
      targetCandidate: _pickedCandidate,
      hotspotSsid: _hotspotSsidCtrl.text.trim().isEmpty
          ? null
          : _hotspotSsidCtrl.text.trim(),
      manualDeviceId: _manualIdCtrl.text.trim().isEmpty
          ? null
          : _manualIdCtrl.text.trim(),
      claimCode: _claimSecretCtrl.text.trim().isEmpty
          ? null
          : _claimSecretCtrl.text.trim(),
    );

    final res = await widget.provisioningManager.executeProvisioning(req);
    // Clear Wi-Fi password from controller memory immediately after attempt (`plan.md` §12).
    _wifiPassCtrl.clear();

    if (res.isOk) {
      widget.platformFleetController.upsertDevice(res.valueOrNull!.device);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final uiPrefs = UiPreferencesScope.of(context);
    final lang = uiPrefs.language;
    final es = lang == AppLanguage.es;
    final rooms = widget.platformFleetController.availableRooms;

    return ListenableBuilder(
      listenable: widget.provisioningManager,
      builder: (context, _) {
        final stage = widget.provisioningManager.stage;

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(
            title: Text(es ? 'Agregar dispositivo' : 'Add Device'),
            actions: <Widget>[
              if (_runningFlow && widget.provisioningManager.isBusy)
                TextButton(
                  onPressed: () async {
                    await widget.provisioningManager.cancelActive();
                    if (mounted) setState(() => _runningFlow = false);
                  },
                  child: Text(es ? 'Cancelar' : 'Cancel'),
                ),
            ],
          ),
          body: SafeArea(
            child: _runningFlow
                ? _buildLiveStageView(context, stage, lang)
                : ListView(
                    padding: const EdgeInsets.all(AppTokens.spaceLg),
                    children: <Widget>[
                      Text(
                        es
                            ? '1. Elige cómo deseas vincular tu equipo'
                            : '1. Choose how to link your device',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      for (final m in ProvisioningMethodId.values)
                        _MethodSelectorCard(
                          method: m,
                          language: lang,
                          selected: _selectedMethod == m,
                          onTap: () => setState(() {
                            _selectedMethod = m;
                            _pickedCandidate = null;
                          }),
                        ),
                      const SizedBox(height: AppTokens.spaceLg),
                      Container(
                        padding: const EdgeInsets.all(AppTokens.spaceLg),
                        decoration: BoxDecoration(
                          color: p.cardSurface,
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusLg),
                          border: Border.all(color: p.dividerLine),
                          boxShadow: p.cardShadows,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Text(
                              es
                                  ? '2. Datos de conexión y ubicación'
                                  : '2. Connection and room details',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: AppTokens.spaceMd),
                            if (_selectedMethod !=
                                ProvisioningMethodId.manualClaimCode) ...<Widget>[
                              TextField(
                                key: const Key('onboarding_wifi_ssid_field'),
                                controller: _wifiSsidCtrl,
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  labelText: es
                                      ? 'Red Wi-Fi de 2.4 GHz'
                                      : '2.4 GHz Wi-Fi network',
                                  prefixIcon: const Icon(Icons.wifi_rounded),
                                ),
                              ),
                              if (_looksLike5Ghz) ...<Widget>[
                                const SizedBox(height: 6),
                                Text(
                                  es
                                      ? 'Esta red parece ser de 5 GHz. Selecciona una red de 2.4 GHz para asegurar la conexión del equipo.'
                                      : 'This network looks like 5 GHz. Please select a 2.4 GHz network.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.statusWarning,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                              const SizedBox(height: AppTokens.spaceMd),
                              TextField(
                                key: const Key('onboarding_wifi_pass_field'),
                                controller: _wifiPassCtrl,
                                obscureText: true,
                                decoration: InputDecoration(
                                  labelText: es
                                      ? 'Contraseña de tu Wi-Fi'
                                      : 'Your Wi-Fi password',
                                  prefixIcon:
                                      const Icon(Icons.lock_outline_rounded),
                                ),
                              ),
                            ],
                            if (_selectedMethod ==
                                ProvisioningMethodId.wifiHotspot) ...<Widget>[
                              const SizedBox(height: AppTokens.spaceMd),
                              TextField(
                                controller: _hotspotSsidCtrl,
                                decoration: InputDecoration(
                                  labelText: es
                                      ? 'Nombre de la red temporal del equipo (opcional)'
                                      : 'Device temporary hotspot name (optional)',
                                  prefixIcon: const Icon(
                                    Icons.wifi_tethering_rounded,
                                  ),
                                ),
                              ),
                            ],
                            if (_selectedMethod ==
                                ProvisioningMethodId.manualClaimCode) ...<Widget>[
                              TextField(
                                key: const Key('onboarding_manual_id_field'),
                                controller: _manualIdCtrl,
                                decoration: InputDecoration(
                                  labelText: es
                                      ? 'Identificador del equipo'
                                      : 'Device identifier',
                                  prefixIcon:
                                      const Icon(Icons.qr_code_2_rounded),
                                ),
                              ),
                              const SizedBox(height: AppTokens.spaceMd),
                              TextField(
                                key: const Key('onboarding_claim_code_field'),
                                controller: _claimSecretCtrl,
                                decoration: InputDecoration(
                                  labelText: es
                                      ? 'Código de vinculación (opcional)'
                                      : 'Security link code (optional)',
                                  prefixIcon: const Icon(Icons.key_rounded),
                                ),
                              ),
                            ],
                            const SizedBox(height: AppTokens.spaceMd),
                            TextField(
                              key: const Key('onboarding_device_name_field'),
                              controller: _deviceNameCtrl,
                              decoration: InputDecoration(
                                labelText: es
                                    ? 'Nombre para identificarlo (ej. Luz Sala)'
                                    : 'Friendly name (e.g. Living Room Light)',
                                prefixIcon: const Icon(Icons.edit_outlined),
                              ),
                            ),
                            const SizedBox(height: AppTokens.spaceMd),
                            DropdownButtonFormField<String>(
                              initialValue: rooms.contains(_selectedRoom)
                                  ? _selectedRoom
                                  : (rooms.isNotEmpty ? rooms.first : null),
                              decoration: InputDecoration(
                                labelText: es
                                    ? 'Asignar a un espacio'
                                    : 'Assign to a room',
                                prefixIcon:
                                    const Icon(Icons.meeting_room_outlined),
                              ),
                              items: <DropdownMenuItem<String>>[
                                for (final r in rooms)
                                  DropdownMenuItem<String>(
                                    value: r,
                                    child: Text(r),
                                  ),
                              ],
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _selectedRoom = v);
                                }
                              },
                            ),
                            const SizedBox(height: AppTokens.spaceXl),
                            SizedBox(
                              height: 48,
                              child: FilledButton.icon(
                                key: const Key('onboarding_start_btn'),
                                onPressed: _startProvisioning,
                                icon: const Icon(Icons.radar_rounded),
                                label: Text(
                                  es
                                      ? 'Iniciar vinculación'
                                      : 'Start Pairing',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }

  Widget _buildLiveStageView(
    BuildContext context,
    OnboardingVisualStage stage,
    AppLanguage lang,
  ) {
    final p = context.palette;
    final es = lang == AppLanguage.es;
    final stageTitle =
        PresentationLabels.onboardingStageTitle(stage, language: lang);
    final stageSubtitle =
        PresentationLabels.onboardingStageSubtitle(stage, language: lang);
    final failure = widget.provisioningManager.lastFailure;
    final added = widget.provisioningManager.lastAddedDevice;

    final isSuccess = stage == OnboardingVisualStage.deviceAdded;
    final isTerminalFailure = stage == OnboardingVisualStage.pairingError ||
        stage == OnboardingVisualStage.timeout ||
        stage == OnboardingVisualStage.alreadyBound;

    final orderedProgressStages = <OnboardingVisualStage>[
      OnboardingVisualStage.searching,
      OnboardingVisualStage.deviceFound,
      OnboardingVisualStage.connecting,
      OnboardingVisualStage.configuringWifi,
      OnboardingVisualStage.sendingCredentials,
      OnboardingVisualStage.awaitingConnection,
      OnboardingVisualStage.registeringDevice,
      OnboardingVisualStage.deviceAdded,
    ];
    final activeIdx = orderedProgressStages.indexOf(stage);

    return Padding(
      padding: const EdgeInsets.all(AppTokens.spaceXl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(
            child: Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSuccess
                    ? p.statusOnline
                    : (isTerminalFailure ? p.statusDanger : p.brandPrimary),
                boxShadow: p.cardShadows,
              ),
              alignment: Alignment.center,
              child: isSuccess
                  ? const Icon(
                      Icons.check_rounded,
                      color: Colors.white,
                      size: 48,
                    )
                  : isTerminalFailure
                      ? const Icon(
                          Icons.error_outline_rounded,
                          color: Colors.white,
                          size: 46,
                        )
                      : const SizedBox(
                          width: 40,
                          height: 40,
                          child: CircularProgressIndicator(
                            strokeWidth: 3.2,
                            color: Colors.white,
                          ),
                        ),
            ),
          ),
          const SizedBox(height: AppTokens.spaceXl),
          Text(
            stageTitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Text(
            failure != null && isTerminalFailure
                ? PresentationLabels.sanitizeUserFacingError(
                    failure,
                    language: lang,
                  )
                : stageSubtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceXl),
          if (!isTerminalFailure)
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceLg),
              decoration: BoxDecoration(
                color: p.cardSurface,
                borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                border: Border.all(color: p.dividerLine),
              ),
              child: Column(
                children: <Widget>[
                  LinearProgressIndicator(
                    value: isSuccess
                        ? 1.0
                        : ((activeIdx + 1) / orderedProgressStages.length)
                            .clamp(0.12, 0.95),
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                    backgroundColor: p.elevatedInput,
                    color: isSuccess ? p.statusOnline : p.brandPrimary,
                  ),
                  if (added != null) ...<Widget>[
                    const SizedBox(height: AppTokens.spaceMd),
                    Text(
                      '${added.name}${added.room.isNotEmpty ? " • ${added.room}" : ""}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          const SizedBox(height: AppTokens.spaceXl),
          if (isSuccess)
            SizedBox(
              height: 48,
              child: FilledButton(
                key: const Key('onboarding_finish_btn'),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(es ? 'Ir a mis dispositivos' : 'Go to my devices'),
              ),
            ),
          if (isTerminalFailure) ...<Widget>[
            SizedBox(
              height: 48,
              child: FilledButton(
                key: const Key('onboarding_retry_btn'),
                onPressed: () {
                  widget.provisioningManager.reset();
                  setState(() => _runningFlow = false);
                },
                child: Text(es ? 'Intentar nuevamente' : 'Try again'),
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            OutlinedButton.icon(
              onPressed: openAppSettings,
              icon: const Icon(Icons.settings_bluetooth_rounded, size: 18),
              label: Text(
                es
                    ? 'Revisar permisos de Bluetooth y ubicación'
                    : 'Review Bluetooth & Location permissions',
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MethodSelectorCard extends StatelessWidget {
  const _MethodSelectorCard({
    required this.method,
    required this.language,
    required this.selected,
    required this.onTap,
  });

  final ProvisioningMethodId method;
  final AppLanguage language;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final icon = switch (method) {
      ProvisioningMethodId.bleQuickPair => Icons.bluetooth_searching_rounded,
      ProvisioningMethodId.wifiHotspot => Icons.wifi_tethering_rounded,
      ProvisioningMethodId.smartConfigBroadcast => Icons.podcasts_rounded,
      ProvisioningMethodId.localNetworkSync => Icons.router_outlined,
      ProvisioningMethodId.manualClaimCode => Icons.pin_outlined,
    };

    return Container(
      margin: const EdgeInsets.only(bottom: AppTokens.spaceSm),
      decoration: BoxDecoration(
        color: selected ? p.brandTintFill : p.cardSurface,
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
          key: Key('onboarding_method_${method.name}'),
          onTap: onTap,
          leading: Icon(icon, color: p.brandPrimary),
          title: Text(
            PresentationLabels.provisioningMethodTitle(
              method,
              language: language,
            ),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          subtitle: Text(
            PresentationLabels.provisioningMethodSubtitle(
              method,
              language: language,
            ),
            style: TextStyle(fontSize: 12.5, color: p.textSecondary),
          ),
          trailing: Icon(
            selected
                ? Icons.radio_button_checked_rounded
                : Icons.radio_button_off_rounded,
            color: selected ? p.brandPrimary : p.textHint,
          ),
        ),
      ),
    );
  }
}
