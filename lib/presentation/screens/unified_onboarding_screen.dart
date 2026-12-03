import 'package:flutter/material.dart';

import '../../application/controllers/platform_fleet_controller.dart';
import '../../core/errors/app_failure.dart';
import '../../domain/entities/device_configuration_state.dart';
import '../../domain/entities/discovered_candidate.dart';
import '../../domain/entities/provisioning_machine_state.dart';
import '../../domain/entities/wifi_network_entities.dart';
import '../../domain/ports/provisioning_strategy.dart';
import '../../infrastructure/provisioning/provisioning_manager.dart';
import '../l10n/app_strings.dart';
import '../l10n/presentation_labels.dart';
import '../theme/app_tokens.dart';
import '../widgets/liquid_crystal_surface.dart';

/// Unified intelligent device onboarding screen for `IoT.App`:
/// - Automatically discovers nearby devices and inspects their verifiable configuration state.
/// - Starts Quick Proximity Pairing automatically when the device is unconfigured (`Case A`).
/// - Diagnoses disconnected devices (`Case C`) and offers guided recovery without factory reset.
/// - Scans available Wi-Fi networks natively on Android (honestly presenting active + saved
///   networks + manual entry on iOS without simulating scan lists).
/// - Persists and auto-fills encrypted Wi-Fi credentials per authenticated account.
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

class _UnifiedOnboardingScreenState extends State<UnifiedOnboardingScreen>
    with WidgetsBindingObserver {
  late ProvisioningMethodId _selectedMethod;
  final TextEditingController _wifiSsidCtrl = TextEditingController();
  final TextEditingController _wifiPassCtrl = TextEditingController();
  final TextEditingController _apnCtrl = TextEditingController();
  final TextEditingController _apnUserCtrl = TextEditingController();
  final TextEditingController _apnPassCtrl = TextEditingController();
  final TextEditingController _emergencyPhoneCtrl = TextEditingController();
  final TextEditingController _hotspotSsidCtrl = TextEditingController();
  final TextEditingController _manualIdCtrl = TextEditingController();
  final TextEditingController _claimSecretCtrl = TextEditingController();
  final TextEditingController _deviceNameCtrl = TextEditingController();

  String _selectedRoom = 'Sala';
  DiscoveredCandidate? _pickedCandidate;
  WifiSecurityType _selectedSecurity = WifiSecurityType.wpa2;
  String? _selectedBssid;
  bool _isHiddenWifi = false;
  bool _manualWifiEntryExpanded = false;
  bool _showAllWifiNetworks = false;
  bool _manualMethodOverrideOpen = false;
  bool _manualCredentialOverrideOpen = false;
  bool _forceSoftApAdoptOnly = false;
  bool _apnAuthExpanded = false;
  bool _obscureApnPassword = true;
  bool _includeOptionalWifiFallback = false;
  bool _editingSavedPassword = false;
  bool _obscurePassword = true;
  bool _runningFlow = false;
  ResolvedWifiCredential? _resolvedSavedCredential;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _selectedMethod = widget.initialMethod;
    widget.provisioningManager.reset();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _bootstrapSmartOnboarding();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.provisioningManager.isBusy) {
      widget.provisioningManager.cancelActive();
    }
    _wifiSsidCtrl.dispose();
    _wifiPassCtrl.dispose();
    _apnCtrl.dispose();
    _apnUserCtrl.dispose();
    _apnPassCtrl.dispose();
    _emergencyPhoneCtrl.dispose();
    _hotspotSsidCtrl.dispose();
    _manualIdCtrl.dispose();
    _claimSecretCtrl.dispose();
    _deviceNameCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached &&
        widget.provisioningManager.isBusy) {
      widget.provisioningManager.cancelActive();
    } else if (state == AppLifecycleState.resumed && !_runningFlow) {
      // Refresh Wi-Fi environment if user returned from enabling Bluetooth / Wi-Fi in Settings
      _refreshEnvironmentAfterSettingsReturn();
    }
  }

  Future<void> _refreshEnvironmentAfterSettingsReturn() async {
    await widget.provisioningManager.refreshWifiNetworks(forceRefresh: false);
    if (!mounted) return;
    await _syncAutoSelectedWifiIfEmpty();
  }

  Future<void> _bootstrapSmartOnboarding() async {
    await widget.provisioningManager.initializeSmartOnboardingSession();
    if (!mounted) return;

    final mgr = widget.provisioningManager;
    setState(() {
      _manualCredentialOverrideOpen = false;
      _forceSoftApAdoptOnly = false;
      if (mgr.activeCandidate != null) {
        _pickedCandidate = mgr.activeCandidate;
        _selectedMethod = mgr.recommendedMethod;
        if (_selectedMethod == ProvisioningMethodId.wifiHotspot &&
            _hotspotSsidCtrl.text.trim().isEmpty &&
            mgr.detectedHotspotNetworks.isNotEmpty) {
          _hotspotSsidCtrl.text = mgr.detectedHotspotNetworks.first.ssid;
        }
      }
      final detectedApn = mgr.activeInspection?.configuredApn;
      if (detectedApn != null &&
          detectedApn.isNotEmpty &&
          _apnCtrl.text.trim().isEmpty) {
        _apnCtrl.text = detectedApn;
      }
      final detectedPhone = mgr.activeInspection?.emergencyPhone;
      if (detectedPhone != null &&
          detectedPhone.isNotEmpty &&
          _emergencyPhoneCtrl.text.trim().isEmpty) {
        _emergencyPhoneCtrl.text = detectedPhone;
      }
    });

    await _syncAutoSelectedWifiIfEmpty();
  }

  Future<void> _syncAutoSelectedWifiIfEmpty() async {
    final mgr = widget.provisioningManager;
    if (_wifiSsidCtrl.text.trim().isEmpty) {
      // Prefer connected 2.4 GHz network, otherwise strongest 2.4 GHz network
      ScannedWifiNetwork? preferred;
      for (final net in mgr.availableWifiNetworks) {
        if (net.isConnected && net.is24Ghz) {
          preferred = net;
          break;
        }
      }
      preferred ??= mgr.availableWifiNetworks
          .where((n) => n.isConnected)
          .firstOrNull;
      preferred ??=
          mgr.availableWifiNetworks.where((n) => n.is24Ghz).firstOrNull;

      if (preferred != null) {
        await _selectScannedNetwork(preferred);
        return;
      }

      final envSsid = mgr.wifiEnvironment?.currentSsid;
      if (envSsid != null && envSsid.isNotEmpty) {
        _wifiSsidCtrl.text = envSsid;
        _selectedBssid = mgr.wifiEnvironment?.currentBssid;
        await _lookupSavedCredentialForCurrentInput();
      }
    } else {
      await _lookupSavedCredentialForCurrentInput();
    }
  }

  Future<void> _selectScannedNetwork(ScannedWifiNetwork net) async {
    setState(() {
      _wifiSsidCtrl.text = net.ssid;
      _selectedSecurity = net.securityType;
      _selectedBssid = net.bssid;
      _isHiddenWifi = false;
      _manualWifiEntryExpanded = false;
      _editingSavedPassword = false;
      _wifiPassCtrl.clear();
    });
    await _lookupSavedCredentialForCurrentInput();
  }

  Future<void> _selectSavedProfile(SavedWifiProfile profile) async {
    setState(() {
      _wifiSsidCtrl.text = profile.ssid;
      _selectedSecurity = profile.securityType;
      _selectedBssid =
          profile.knownBssids.isNotEmpty ? profile.knownBssids.first : null;
      _isHiddenWifi = profile.isHidden;
      _manualWifiEntryExpanded = profile.isHidden;
      _editingSavedPassword = false;
      _wifiPassCtrl.clear();
    });
    await _lookupSavedCredentialForCurrentInput();
  }

  Future<void> _lookupSavedCredentialForCurrentInput() async {
    final ssid = _wifiSsidCtrl.text.trim();
    if (ssid.isEmpty) {
      if (mounted && _resolvedSavedCredential != null) {
        setState(() => _resolvedSavedCredential = null);
      }
      return;
    }
    final found = await widget.provisioningManager.resolveSavedCredentialFor(
      ssid: ssid,
      securityType: _selectedSecurity,
      bssid: _selectedBssid,
    );
    if (!mounted) return;
    setState(() {
      _resolvedSavedCredential = found;
      if (found != null) {
        _selectedSecurity = found.profile.securityType;
      }
    });
  }

  bool get _looksLike5Ghz {
    final ssid = _wifiSsidCtrl.text.trim();
    if (ssid.isEmpty) return false;
    for (final net in widget.provisioningManager.availableWifiNetworks) {
      if (net.ssid == ssid) {
        return net.is5Ghz && !net.is24Ghz;
      }
    }
    final lower = ssid.toLowerCase();
    return lower.contains('5g') || lower.endsWith('_5') || lower.endsWith('-5');
  }

  bool get _hasUsableSavedCredential =>
      _resolvedSavedCredential != null &&
      _selectedSecurity.isProtected &&
      !_editingSavedPassword;

  DeviceFamilyId get _effectiveDeviceFamily {
    final mgr = widget.provisioningManager;
    final fromCandidate = _pickedCandidate?.inspection?.deviceFamily ??
        mgr.activeInspection?.deviceFamily;
    if (fromCandidate != null && fromCandidate != DeviceFamilyId.unknown) {
      return fromCandidate;
    }
    final hotspotText = _hotspotSsidCtrl.text.trim();
    if (hotspotText.isNotEmpty) {
      final byHotspot = DeviceFamilyId.resolve(candidateNameOrSsid: hotspotText);
      if (byHotspot != DeviceFamilyId.unknown) {
        return byHotspot;
      }
    }
    final candidate = _pickedCandidate ?? mgr.activeCandidate;
    if (candidate != null) {
      return DeviceFamilyId.resolve(
        model: candidate.model,
        candidateNameOrSsid: candidate.displayName,
      );
    }
    return DeviceFamilyId.unknown;
  }

  DeviceCredentialMode get _effectiveCredentialMode {
    if (_selectedMethod == ProvisioningMethodId.smartConfigBroadcast) {
      return DeviceCredentialMode.wifi;
    }
    if (_selectedMethod == ProvisioningMethodId.localNetworkSync ||
        _selectedMethod == ProvisioningMethodId.manualClaimCode) {
      return DeviceCredentialMode.adoptOnly;
    }
    if (_selectedMethod == ProvisioningMethodId.wifiHotspot &&
        _forceSoftApAdoptOnly) {
      return DeviceCredentialMode.adoptOnly;
    }
    final mgr = widget.provisioningManager;
    final inspected = _pickedCandidate?.inspection?.credentialMode ??
        mgr.activeInspection?.credentialMode;
    final family = _effectiveDeviceFamily;
    if (inspected == DeviceCredentialMode.adoptOnly &&
        _manualCredentialOverrideOpen) {
      return family.isCellularCapable
          ? DeviceCredentialMode.apn
          : DeviceCredentialMode.wifi;
    }
    if (inspected != null) {
      if (_selectedMethod == ProvisioningMethodId.wifiHotspot &&
          family.isCellularCapable &&
          inspected == DeviceCredentialMode.wifi) {
        return DeviceCredentialMode.apn;
      }
      return inspected;
    }
    if (_selectedMethod == ProvisioningMethodId.wifiHotspot &&
        family.isCellularCapable) {
      return DeviceCredentialMode.apn;
    }
    return DeviceCredentialMode.wifi;
  }

  Future<void> _startProvisioning() async {
    final mgr = widget.provisioningManager;
    if (mgr.isBusy) return;

    setState(() => _runningFlow = true);

    final credMode = _effectiveCredentialMode;
    final family = _effectiveDeviceFamily;
    final includeWifi = credMode.requiresWifi ||
        _selectedMethod == ProvisioningMethodId.smartConfigBroadcast ||
        _includeOptionalWifiFallback;

    final effectivePassword = !includeWifi ||
            _selectedSecurity == WifiSecurityType.open
        ? ''
        : (_hasUsableSavedCredential && _wifiPassCtrl.text.isEmpty
            ? _resolvedSavedCredential!.password
            : _wifiPassCtrl.text);

    final effectiveHotspotSsid = _hotspotSsidCtrl.text.trim().isNotEmpty
        ? _hotspotSsidCtrl.text.trim()
        : (_selectedMethod == ProvisioningMethodId.wifiHotspot &&
                mgr.detectedHotspotNetworks.isNotEmpty
            ? mgr.detectedHotspotNetworks.first.ssid
            : null);

    WifiSecurityType? matchedHotspotSecurity;
    if (effectiveHotspotSsid != null && effectiveHotspotSsid.isNotEmpty) {
      for (final net in mgr.detectedHotspotNetworks) {
        if (net.ssid.trim().toLowerCase() ==
            effectiveHotspotSsid.toLowerCase()) {
          matchedHotspotSecurity = net.securityType;
          break;
        }
      }
    }

    final req = ProvisioningRequestContext(
      method: _selectedMethod,
      wifiSsid: includeWifi ? _wifiSsidCtrl.text.trim() : '',
      wifiPassword: effectivePassword,
      wifiSecurityType: includeWifi ? _selectedSecurity : null,
      wifiBssid: includeWifi ? _selectedBssid : null,
      isHiddenWifi: includeWifi && _isHiddenWifi,
      customDeviceName: _deviceNameCtrl.text.trim().isEmpty
          ? null
          : _deviceNameCtrl.text.trim(),
      roomName: _selectedRoom,
      targetCandidate: _pickedCandidate,
      hotspotSsid: effectiveHotspotSsid,
      hotspotSecurityType: matchedHotspotSecurity,
      manualDeviceId: _manualIdCtrl.text.trim().isEmpty
          ? null
          : _manualIdCtrl.text.trim(),
      claimCode: _claimSecretCtrl.text.trim().isEmpty
          ? null
          : _claimSecretCtrl.text.trim(),
      cellularApn:
          _apnCtrl.text.trim().isEmpty ? null : _apnCtrl.text.trim(),
      cellularApnUser:
          _apnUserCtrl.text.trim().isEmpty ? null : _apnUserCtrl.text.trim(),
      cellularApnPassword:
          _apnPassCtrl.text.isEmpty ? null : _apnPassCtrl.text,
      emergencyPhone: _emergencyPhoneCtrl.text.trim().isEmpty
          ? null
          : _emergencyPhoneCtrl.text.trim(),
      credentialMode: credMode,
      deviceFamily: family != DeviceFamilyId.unknown ? family : null,
    );

    final res = await mgr.executeProvisioning(req);
    _wifiPassCtrl.clear();
    _apnPassCtrl.clear();

    if (res.isOk) {
      widget.platformFleetController.upsertDevice(res.valueOrNull!.device);
    } else if (mounted) {
      // If credentials were invalid, open password field immediately on retry!
      if (res.failureOrNull is InvalidCredentialsFailure) {
        _editingSavedPassword = true;
      }
    }
  }

  Future<void> _retryAfterFailure() async {
    final mgr = widget.provisioningManager;
    final failure = mgr.lastFailure;

    // Scenario 16: Retry pending cloud registration without re-flashing hardware
    if (failure is BackendRegistrationFailure &&
        mgr.hasPendingBackendRegistration) {
      final res = await mgr.retryPendingBackendRegistration();
      if (res.isOk) {
        widget.platformFleetController.upsertDevice(res.valueOrNull!.device);
      }
      return;
    }

    // Preserve selected network & detected candidate so user can fix password immediately
    setState(() {
      _runningFlow = false;
      if (failure is InvalidCredentialsFailure) {
        _editingSavedPassword = true;
      }
    });
  }

  Future<void> _openSavedWifiManagerSheet(AppLanguage lang) async {
    final es = lang == AppLanguage.es;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.palette.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.radiusLg),
        ),
      ),
      builder: (sheetCtx) {
        return ListenableBuilder(
          listenable: widget.provisioningManager,
          builder: (ctx, _) {
            final p = ctx.palette;
            final profiles = widget.provisioningManager.savedWifiProfiles;
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  left: AppTokens.spaceLg,
                  right: AppTokens.spaceLg,
                  top: AppTokens.spaceLg,
                  bottom: MediaQuery.viewInsetsOf(ctx).bottom +
                      AppTokens.spaceLg,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            es
                                ? 'Redes Wi-Fi guardadas'
                                : 'Saved Wi-Fi Networks',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    Text(
                      es
                          ? 'Las contraseñas se guardan cifradas únicamente en este teléfono.'
                          : 'Passwords are stored encrypted locally on this phone only.',
                      style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    if (profiles.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppTokens.spaceXl,
                        ),
                        child: Text(
                          es
                              ? 'Aún no hay redes recordadas en tu cuenta.'
                              : 'No saved networks yet for your account.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: p.textSecondary),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: profiles.length,
                          separatorBuilder: (_, __) =>
                              Divider(height: 1, color: p.dividerLine),
                          itemBuilder: (_, idx) {
                            final prof = profiles[idx];
                            return ListTile(
                              key: Key('saved_wifi_tile_${prof.ssid}'),
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                prof.isProtected
                                    ? Icons.wifi_lock_rounded
                                    : Icons.wifi_rounded,
                                color: p.brandPrimary,
                              ),
                              title: Text(
                                prof.ssid,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              subtitle: Text(
                                _describeProfileSubtitle(prof, es),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textSecondary,
                                ),
                              ),
                              onTap: () async {
                                Navigator.of(sheetCtx).pop();
                                await _selectSavedProfile(prof);
                              },
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  if (prof.isProtected)
                                    IconButton(
                                      key: Key(
                                        'saved_wifi_edit_${prof.ssid}',
                                      ),
                                      tooltip: es
                                          ? 'Actualizar contraseña'
                                          : 'Update password',
                                      icon: Icon(
                                        Icons.key_rounded,
                                        size: 20,
                                        color: p.textSecondary,
                                      ),
                                      onPressed: () =>
                                          _promptUpdateSavedPassword(
                                        sheetCtx,
                                        prof,
                                        es,
                                      ),
                                    ),
                                  IconButton(
                                    key: Key(
                                      'saved_wifi_delete_${prof.ssid}',
                                    ),
                                    tooltip:
                                        es ? 'Eliminar red' : 'Delete network',
                                    icon: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 20,
                                      color: p.statusDanger,
                                    ),
                                    onPressed: () async {
                                      await widget.provisioningManager
                                          .deleteSavedWifiProfile(
                                        prof.profileId,
                                      );
                                      if (_wifiSsidCtrl.text.trim() ==
                                          prof.ssid) {
                                        await _lookupSavedCredentialForCurrentInput();
                                      }
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _describeProfileSubtitle(SavedWifiProfile prof, bool es) {
    final parts = <String>[
      prof.isProtected
          ? (es ? 'Protegida' : 'Protected')
          : (es ? 'Red abierta' : 'Open network'),
      if (prof.isHidden) es ? 'Red oculta' : 'Hidden',
    ];
    return parts.join(' • ');
  }

  Future<void> _promptUpdateSavedPassword(
    BuildContext parentContext,
    SavedWifiProfile profile,
    bool es,
  ) async {
    final passCtrl = TextEditingController();
    final updated = await showDialog<String>(
      context: parentContext,
      builder: (dlgCtx) {
        final p = dlgCtx.palette;
        return AlertDialog(
          backgroundColor: p.cardSurface,
          title: Text(
            es
                ? 'Actualizar contraseña de ${profile.ssid}'
                : 'Update password for ${profile.ssid}',
          ),
          content: TextField(
            key: const Key('update_saved_wifi_pass_input'),
            controller: passCtrl,
            obscureText: true,
            autofocus: true,
            decoration: InputDecoration(
              labelText: es ? 'Nueva contraseña Wi-Fi' : 'New Wi-Fi password',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dlgCtx).pop(),
              child: Text(es ? 'Cancelar' : 'Cancel'),
            ),
            FilledButton(
              key: const Key('confirm_update_saved_wifi_btn'),
              onPressed: () => Navigator.of(dlgCtx).pop(passCtrl.text),
              child: Text(es ? 'Guardar' : 'Save'),
            ),
          ],
        );
      },
    );
    passCtrl.dispose();
    if (updated != null && updated.isNotEmpty) {
      await widget.provisioningManager.saveOrUpdateWifiCredential(
        ssid: profile.ssid,
        password: updated,
        securityType: profile.securityType,
        isHidden: profile.isHidden,
      );
      if (_wifiSsidCtrl.text.trim() == profile.ssid) {
        await _lookupSavedCredentialForCurrentInput();
      }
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
        final mgr = widget.provisioningManager;
        final stage = mgr.stage;

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(
            title: Text(es ? 'Agregar dispositivo' : 'Add Device'),
            actions: <Widget>[
              if (!_runningFlow && mgr.savedWifiProfiles.isNotEmpty)
                TextButton.icon(
                  key: const Key('onboarding_saved_networks_btn'),
                  onPressed: () => _openSavedWifiManagerSheet(lang),
                  icon: const Icon(Icons.bookmark_border_rounded, size: 18),
                  label: Text(
                    es
                        ? 'Guardadas (${mgr.savedWifiProfiles.length})'
                        : 'Saved (${mgr.savedWifiProfiles.length})',
                  ),
                ),
              if (_runningFlow && mgr.isBusy)
                TextButton(
                  key: const Key('onboarding_cancel_btn'),
                  onPressed: () async {
                    await mgr.cancelActive();
                    if (mounted) setState(() => _runningFlow = false);
                  },
                  child: Text(es ? 'Cancelar' : 'Cancel'),
                ),
            ],
          ),
          body: LiquidCrystalAmbientBackground(
            child: SafeArea(
              child: _runningFlow
                  ? _buildLiveStageView(context, stage, lang)
                  : _buildSmartConfigurationForm(context, lang, rooms),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSmartConfigurationForm(
    BuildContext context,
    AppLanguage lang,
    List<String> rooms,
  ) {
    final p = context.palette;
    final es = lang == AppLanguage.es;
    final mgr = widget.provisioningManager;
    final onboardingCase = mgr.activeOnboardingCase;
    final isAutoQuickPairingCaseA = onboardingCase ==
            DeviceOnboardingCase.caseAUnconfiguredAutoQuickPair &&
        !_manualMethodOverrideOpen;

    // Methods to display when method selector is open: filter by device compatibility when known
    final visibleMethods = (mgr.activeInspection != null &&
            mgr.activeInspection!.compatibleMethods.isNotEmpty &&
            !_manualMethodOverrideOpen)
        ? mgr.activeInspection!.compatibleMethods
        : ProvisioningMethodId.values;

    final showMethodSelectorList = !isAutoQuickPairingCaseA &&
        (onboardingCase == DeviceOnboardingCase.caseBConfiguredSelectMethod ||
            onboardingCase ==
                DeviceOnboardingCase.caseDUnknownControlledFallback ||
            _manualMethodOverrideOpen ||
            mgr.activeCandidate == null);

    return ListView(
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      children: <Widget>[
        _buildDiscoveryAndStateHeaderCard(context, lang),
        const SizedBox(height: AppTokens.spaceMd),
        if (showMethodSelectorList) ...<Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  es
                      ? 'Método de conexión'
                      : 'Connection method',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
              ),
              if (_manualMethodOverrideOpen &&
                  onboardingCase ==
                      DeviceOnboardingCase.caseAUnconfiguredAutoQuickPair)
                TextButton(
                  onPressed: () => setState(() {
                    _manualMethodOverrideOpen = false;
                    _selectedMethod = ProvisioningMethodId.bleQuickPair;
                  }),
                  child: Text(es ? 'Usar automático' : 'Use automatic'),
                ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          for (final m in visibleMethods)
            _MethodSelectorCard(
              method: m,
              language: lang,
              selected: _selectedMethod == m,
              onTap: () => setState(() {
                _selectedMethod = m;
                if (m == ProvisioningMethodId.wifiHotspot &&
                    _hotspotSsidCtrl.text.trim().isEmpty &&
                    mgr.detectedHotspotNetworks.isNotEmpty) {
                  _hotspotSsidCtrl.text = mgr.detectedHotspotNetworks.first.ssid;
                }
              }),
            ),
          const SizedBox(height: AppTokens.spaceMd),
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
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_selectedMethod ==
                  ProvisioningMethodId.wifiHotspot) ...<Widget>[
                _buildHotspotPickerField(context, es),
                const SizedBox(height: AppTokens.spaceMd),
              ],
              if (_selectedMethod != ProvisioningMethodId.manualClaimCode &&
                  _selectedMethod !=
                      ProvisioningMethodId.localNetworkSync) ...<Widget>[
                if (_effectiveCredentialMode ==
                    DeviceCredentialMode.adoptOnly) ...<Widget>[
                  _buildDirectAdoptionSection(context, lang),
                  const SizedBox(height: AppTokens.spaceMd),
                ] else if (_effectiveCredentialMode.requiresApn) ...<Widget>[
                  _buildCellularApnSection(context, lang),
                  const SizedBox(height: AppTokens.spaceMd),
                ] else ...<Widget>[
                  _buildWifiNetworkSelectionSection(context, lang),
                  const SizedBox(height: AppTokens.spaceMd),
                ],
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
                    prefixIcon: const Icon(Icons.qr_code_2_rounded),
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
                const SizedBox(height: AppTokens.spaceMd),
              ],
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
                  labelText:
                      es ? 'Asignar a un espacio' : 'Assign to a room',
                  prefixIcon: const Icon(Icons.meeting_room_outlined),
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
                  icon: Icon(
                    _effectiveCredentialMode == DeviceCredentialMode.adoptOnly
                        ? Icons.verified_outlined
                        : _effectiveCredentialMode.requiresApn
                            ? Icons.cell_tower_rounded
                            : (_hasUsableSavedCredential
                                ? Icons.check_circle_outline_rounded
                                : Icons.radar_rounded),
                  ),
                  label: Text(
                    _effectiveCredentialMode == DeviceCredentialMode.adoptOnly
                        ? (es ? 'Vincular a mi cuenta' : 'Link to my account')
                        : _effectiveCredentialMode.requiresApn
                            ? (es ? 'Configurar y vincular' : 'Configure & Link')
                            : (_hasUsableSavedCredential
                                ? (es ? 'Continuar' : 'Continue')
                                : (es ? 'Iniciar vinculación' : 'Start Pairing')),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDiscoveryAndStateHeaderCard(
    BuildContext context,
    AppLanguage lang,
  ) {
    final p = context.palette;
    final es = lang == AppLanguage.es;
    final mgr = widget.provisioningManager;
    final mState = mgr.machineState;
    final candidate = _pickedCandidate ?? mgr.activeCandidate;
    final inspection = mgr.activeInspection;

    // Radio / Permission guard banners
    if (mState == ProvisioningMachineState.bluetoothDisabled ||
        mState == ProvisioningMachineState.wifiDisabled ||
        mState == ProvisioningMachineState.permissionRequired) {
      final isBt = mState == ProvisioningMachineState.bluetoothDisabled;
      final isWifi = mState == ProvisioningMachineState.wifiDisabled;
      return Container(
        key: Key('onboarding_system_guard_${mState.name}'),
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        decoration: BoxDecoration(
          color: p.cardSurface,
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
          border: Border.all(color: p.statusWarning),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  isBt
                      ? Icons.bluetooth_disabled_rounded
                      : (isWifi
                          ? Icons.wifi_off_rounded
                          : Icons.location_searching_rounded),
                  color: p.statusWarning,
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Text(
                    PresentationLabels.machineStateTitle(
                      mState,
                      language: lang,
                    ),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              PresentationLabels.sanitizeUserFacingError(
                mgr.lastFailure,
                language: lang,
              ),
              style: TextStyle(fontSize: 13, color: p.textSecondary),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceXs,
              children: <Widget>[
                FilledButton.tonalIcon(
                  key: const Key('onboarding_enable_system_radio_btn'),
                  onPressed: () async {
                    if (mState == ProvisioningMachineState.permissionRequired) {
                      await mgr.wifiScanner.requestWifiScanPermissions();
                      await _bootstrapSmartOnboarding();
                    } else {
                      await mgr.wifiScanner.openSystemSettings(
                        isBt ? 'bluetooth' : 'wifi',
                      );
                    }
                  },
                  icon: const Icon(Icons.settings_rounded, size: 18),
                  label: Text(
                    isBt
                        ? (es ? 'Activar Bluetooth' : 'Enable Bluetooth')
                        : isWifi
                            ? (es ? 'Activar Wi-Fi' : 'Enable Wi-Fi')
                            : (es ? 'Conceder permisos' : 'Grant permissions'),
                  ),
                ),
                TextButton.icon(
                  onPressed: _bootstrapSmartOnboarding,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(es ? 'Reintentar búsqueda' : 'Retry scan'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (mgr.isDiscoveringDevices) {
      return Container(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        decoration: BoxDecoration(
          color: p.cardSurface,
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
          border: Border.all(color: p.dividerLine),
        ),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: p.brandPrimary,
              ),
            ),
            const SizedBox(width: AppTokens.spaceMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    es ? 'Buscando dispositivos' : 'Searching for devices',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: p.textPrimary,
                    ),
                  ),
                  Text(
                    es
                        ? 'Preparando configuración automática cercana...'
                        : 'Preparing nearby automatic setup...',
                    style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (candidate != null) {
      final onboardingCase = inspection?.onboardingCase ??
          DeviceOnboardingCase.caseAUnconfiguredAutoQuickPair;
      final isCaseA = onboardingCase ==
          DeviceOnboardingCase.caseAUnconfiguredAutoQuickPair;
      final isCaseC =
          onboardingCase == DeviceOnboardingCase.caseCDisconnectedRecovery;
      final family = _effectiveDeviceFamily;
      final credMode = _effectiveCredentialMode;
      final familyIcon = switch (family) {
        DeviceFamilyId.gpsEsp32 ||
        DeviceFamilyId.gpsEsp8266 =>
          Icons.gps_fixed_rounded,
        DeviceFamilyId.glpPressure => Icons.propane_tank_outlined,
        DeviceFamilyId.toourIot ||
        DeviceFamilyId.fligoIot =>
          Icons.contactless_rounded,
        _ => Icons.power_settings_new_rounded,
      };

      final badgeColor = isCaseC ? p.statusWarning : p.statusOnline;
      final subtitleText = credMode == DeviceCredentialMode.adoptOnly
          ? (es
              ? 'Conectividad lista${inspection?.configuredApn != null ? " (${inspection!.configuredApn})" : ""} • Listo para adoptar en tu cuenta'
              : 'Connectivity ready${inspection?.configuredApn != null ? " (${inspection!.configuredApn})" : ""} • Ready to adopt into your account')
          : credMode.requiresApn
              ? (es
                  ? 'Equipo con módem celular detectado • Configura el APN del operador móvil'
                  : 'Cellular device detected • Configure your mobile carrier APN')
              : isCaseA
                  ? (es
                      ? 'Nuevo dispositivo sin Wi-Fi • Emparejamiento rápido activado automáticamente'
                      : 'New unconfigured device • Quick Pairing enabled automatically')
                  : isCaseC
                      ? (es
                          ? 'Con red previa (${inspection?.configuredSsid ?? "sin conexión"}) • Recuperación de red lista sin restablecer de fábrica'
                          : 'Previously configured (${inspection?.configuredSsid ?? "offline"}) • Guided recovery without factory reset')
                      : (es
                          ? 'Dispositivo configurado detectado • Elige cómo actualizar su red'
                          : 'Configured device detected • Choose how to update its network');

      return Container(
        key: const Key('onboarding_detected_device_card'),
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        decoration: BoxDecoration(
          color: p.cardSurface,
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
          border: Border.all(
            color: badgeColor.withValues(alpha: 0.55),
            width: 1.3,
          ),
          boxShadow: p.cardShadows,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: p.brandTintFill,
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  ),
                  child: Icon(
                    familyIcon,
                    color: p.brandPrimary,
                  ),
                ),
                const SizedBox(width: AppTokens.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        es ? 'Dispositivo encontrado' : 'Device found',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: badgeColor,
                        ),
                      ),
                      Text(
                        candidate.displayName,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: p.textPrimary,
                        ),
                      ),
                      if (family != DeviceFamilyId.unknown)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            PresentationLabels.deviceFamilyLabel(
                              family,
                              language: lang,
                            ),
                            key: const Key('onboarding_device_family_label'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: p.brandPrimary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: es ? 'Buscar de nuevo' : 'Scan again',
                  onPressed: _bootstrapSmartOnboarding,
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              subtitleText,
              style: TextStyle(fontSize: 12.5, color: p.textSecondary),
            ),
            if (isCaseA && !_manualMethodOverrideOpen) ...<Widget>[
              const SizedBox(height: AppTokens.spaceXs),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const Key('onboarding_other_methods_btn'),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () =>
                      setState(() => _manualMethodOverrideOpen = true),
                  child: Text(
                    es
                        ? 'Cambiar método de conexión'
                        : 'Change connection method',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    // No nearby device detected yet -> sober header with rescan action
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: p.cardSurface,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: p.dividerLine),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.radar_rounded, color: p.brandPrimary),
          const SizedBox(width: AppTokens.spaceMd),
          Expanded(
            child: Text(
              es
                  ? 'Enciende tu dispositivo cerca del teléfono o elige un método de vinculación.'
                  : 'Power on your device near your phone or choose a pairing method.',
              style: TextStyle(fontSize: 13, color: p.textSecondary),
            ),
          ),
          IconButton(
            key: const Key('onboarding_rescan_devices_btn'),
            tooltip: es ? 'Buscar dispositivos' : 'Scan devices',
            onPressed: _bootstrapSmartOnboarding,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
    );
  }

  Widget _buildDirectAdoptionSection(
    BuildContext context,
    AppLanguage lang,
  ) {
    final p = context.palette;
    final es = lang == AppLanguage.es;
    final inspection = _pickedCandidate?.inspection ??
        widget.provisioningManager.activeInspection;
    final detectedApn = inspection?.configuredApn;
    final detectedSsid = inspection?.configuredSsid;
    final isSoftApOverride =
        _selectedMethod == ProvisioningMethodId.wifiHotspot &&
            _forceSoftApAdoptOnly;

    final detailLine = (detectedApn != null && detectedApn.isNotEmpty)
        ? (es
            ? 'APN detectado automáticamente: $detectedApn'
            : 'Auto-detected APN: $detectedApn')
        : (detectedSsid != null && detectedSsid.isNotEmpty)
            ? (es
                ? 'Conectado a la red: $detectedSsid'
                : 'Connected to network: $detectedSsid')
            : (es
                ? 'El equipo ya cuenta con conexión activa y solo necesita asociarse a tu cuenta.'
                : 'The device already has active connectivity and only needs to be linked to your account.');

    return Container(
      key: const Key('onboarding_adopt_only_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: p.statusOnline.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: p.statusOnline.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.verified_rounded, size: 20, color: p.statusOnline),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Text(
                  es
                      ? 'Listo para adoptar en tu cuenta'
                      : 'Ready to adopt into your account',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: p.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            detailLine,
            style: TextStyle(fontSize: 12.5, color: p.textSecondary),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('onboarding_manual_cred_override_btn'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => setState(() {
                if (isSoftApOverride) {
                  _forceSoftApAdoptOnly = false;
                } else {
                  _manualCredentialOverrideOpen = true;
                }
              }),
              child: Text(
                es
                    ? 'Configurar APN o Wi-Fi manualmente'
                    : 'Configure APN or Wi-Fi manually',
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCellularApnSection(
    BuildContext context,
    AppLanguage lang,
  ) {
    final p = context.palette;
    final es = lang == AppLanguage.es;
    final family = _effectiveDeviceFamily;
    final inspection = _pickedCandidate?.inspection ??
        widget.provisioningManager.activeInspection;
    final supportsWifi = inspection?.supportsWifi ?? true;
    final needsBoth =
        _effectiveCredentialMode == DeviceCredentialMode.wifiAndApn;
    final showEmergencyPhone = family == DeviceFamilyId.gpsEsp32 ||
        family == DeviceFamilyId.gpsEsp8266;

    const carrierPresets = <({String keyId, String label, String apn})>[
      (keyId: 'claro', label: 'Claro', apn: 'internet.claro.com.do'),
      (keyId: 'altice', label: 'Altice', apn: 'internet.altice.com.do'),
      (keyId: 'viva', label: 'Viva', apn: 'data.viva.com.do'),
    ];

    return Column(
      key: const Key('onboarding_apn_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.cell_tower_rounded, size: 20, color: p.brandPrimary),
            const SizedBox(width: AppTokens.spaceSm),
            Expanded(
              child: Text(
                es
                    ? 'Configuración de red celular (APN)'
                    : 'Cellular network setup (APN)',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: p.textPrimary,
                ),
              ),
            ),
            if (_manualCredentialOverrideOpen)
              TextButton(
                onPressed: () =>
                    setState(() => _manualCredentialOverrideOpen = false),
                child: Text(es ? 'Usar automático' : 'Use auto'),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          es
              ? 'Selecciona tu operador móvil o escribe el APN de la tarjeta SIM.'
              : 'Choose your mobile carrier or enter the SIM card APN.',
          style: TextStyle(fontSize: 12.5, color: p.textSecondary),
        ),
        const SizedBox(height: AppTokens.spaceSm),
        Wrap(
          spacing: AppTokens.spaceSm,
          runSpacing: AppTokens.spaceXs,
          children: <Widget>[
            for (final preset in carrierPresets)
              ChoiceChip(
                key: Key('onboarding_apn_chip_${preset.keyId}'),
                label: Text(preset.label),
                selected: _apnCtrl.text.trim().toLowerCase() == preset.apn,
                onSelected: (_) => setState(() => _apnCtrl.text = preset.apn),
              ),
            if (_selectedMethod == ProvisioningMethodId.wifiHotspot)
              ActionChip(
                key: const Key('onboarding_softap_adopt_only_chip'),
                avatar: Icon(
                  Icons.verified_outlined,
                  size: 16,
                  color: p.statusOnline,
                ),
                label: Text(
                  es ? 'Ya tiene APN automático' : 'Auto-APN ready',
                ),
                onPressed: () => setState(() => _forceSoftApAdoptOnly = true),
              ),
          ],
        ),
        const SizedBox(height: AppTokens.spaceSm),
        TextField(
          key: const Key('onboarding_apn_field'),
          controller: _apnCtrl,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: es
                ? 'APN del operador (ej. internet.claro.com.do)'
                : 'Carrier APN (e.g. internet.claro.com.do)',
            prefixIcon: const Icon(Icons.sim_card_outlined),
          ),
        ),
        const SizedBox(height: AppTokens.spaceXs),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('onboarding_apn_auth_toggle'),
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () =>
                setState(() => _apnAuthExpanded = !_apnAuthExpanded),
            icon: Icon(
              _apnAuthExpanded
                  ? Icons.expand_less_rounded
                  : Icons.expand_more_rounded,
              size: 18,
            ),
            label: Text(
              es
                  ? 'Usuario y contraseña APN (opcional)'
                  : 'APN username & password (optional)',
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
        ),
        if (_apnAuthExpanded) ...<Widget>[
          const SizedBox(height: AppTokens.spaceXs),
          TextField(
            key: const Key('onboarding_apn_user_field'),
            controller: _apnUserCtrl,
            decoration: InputDecoration(
              labelText: es ? 'Usuario APN (opcional)' : 'APN username',
              prefixIcon: const Icon(Icons.person_outline_rounded),
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          TextField(
            key: const Key('onboarding_apn_pass_field'),
            controller: _apnPassCtrl,
            obscureText: _obscureApnPassword,
            decoration: InputDecoration(
              labelText: es ? 'Contraseña APN (opcional)' : 'APN password',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                onPressed: () => setState(
                  () => _obscureApnPassword = !_obscureApnPassword,
                ),
                icon: Icon(
                  _obscureApnPassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
        ],
        if (showEmergencyPhone) ...<Widget>[
          const SizedBox(height: AppTokens.spaceSm),
          TextField(
            key: const Key('onboarding_emergency_phone_field'),
            controller: _emergencyPhoneCtrl,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: es
                  ? 'Teléfono de alertas / SMS (opcional)'
                  : 'Alert / SMS phone number (optional)',
              prefixIcon: const Icon(Icons.phone_outlined),
            ),
          ),
        ],
        if (needsBoth) ...<Widget>[
          const SizedBox(height: AppTokens.spaceMd),
          _buildWifiNetworkSelectionSection(context, lang),
        ] else if (supportsWifi) ...<Widget>[
          const SizedBox(height: AppTokens.spaceXs),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('onboarding_optional_wifi_toggle'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => setState(
                () => _includeOptionalWifiFallback =
                    !_includeOptionalWifiFallback,
              ),
              icon: Icon(
                _includeOptionalWifiFallback
                    ? Icons.check_box_rounded
                    : Icons.check_box_outline_blank_rounded,
                size: 18,
              ),
              label: Text(
                es
                    ? 'Agregar red Wi-Fi de respaldo (opcional)'
                    : 'Add backup Wi-Fi network (optional)',
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
          ),
          if (_includeOptionalWifiFallback) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm),
            _buildWifiNetworkSelectionSection(context, lang),
          ],
        ],
      ],
    );
  }

  Widget _buildWifiNetworkSelectionSection(
    BuildContext context,
    AppLanguage lang,
  ) {
    final p = context.palette;
    final es = lang == AppLanguage.es;
    final mgr = widget.provisioningManager;
    final networks = mgr.availableWifiNetworks;
    final displayedNetworks = _showAllWifiNetworks
        ? networks
        : networks.take(4).toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                es ? 'Selecciona tu red Wi-Fi' : 'Select your Wi-Fi network',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: p.textPrimary,
                ),
              ),
            ),
            if (mgr.wifiScanSupported)
              IconButton(
                key: const Key('onboarding_refresh_wifi_btn'),
                tooltip: es ? 'Actualizar redes' : 'Refresh networks',
                onPressed: mgr.isScanningWifi
                    ? null
                    : () => mgr.refreshWifiNetworks(
                          forceRefresh: true,
                          requestPermissionsIfNeeded: true,
                        ),
                icon: mgr.isScanningWifi
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: p.brandPrimary,
                        ),
                      )
                    : const Icon(Icons.refresh_rounded, size: 20),
              ),
          ],
        ),
        if (mgr.wifiScanSupported && networks.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppTokens.spaceXs),
          Container(
            decoration: BoxDecoration(
              color: p.pageBg,
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              border: Border.all(color: p.dividerLine),
            ),
            child: Column(
              children: <Widget>[
                for (var i = 0; i < displayedNetworks.length; i++) ...<Widget>[
                  if (i > 0) Divider(height: 1, color: p.dividerLine),
                  _ScannedWifiTile(
                    network: displayedNetworks[i],
                    selected: !_isHiddenWifi &&
                        _wifiSsidCtrl.text.trim() == displayedNetworks[i].ssid,
                    isSaved: mgr.savedWifiProfiles.any(
                      (pr) => pr.ssid == displayedNetworks[i].ssid,
                    ),
                    es: es,
                    onTap: () => _selectScannedNetwork(displayedNetworks[i]),
                  ),
                ],
              ],
            ),
          ),
          if (networks.length > 4)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => setState(
                  () => _showAllWifiNetworks = !_showAllWifiNetworks,
                ),
                child: Text(
                  _showAllWifiNetworks
                      ? (es ? 'Mostrar menos' : 'Show fewer')
                      : (es
                          ? 'Ver todas las redes (${networks.length})'
                          : 'See all networks (${networks.length})'),
                ),
              ),
            ),
          if (mgr.wifiScanThrottled)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                es
                    ? 'Mostrando redes detectadas recientemente.'
                    : 'Showing recently detected networks.',
                style: TextStyle(fontSize: 11.5, color: p.textHint),
              ),
            ),
          const SizedBox(height: AppTokens.spaceSm),
        ],

        // Quick chips for saved networks when OS does not allow full Wi-Fi scan (e.g. iOS)
        if (!mgr.wifiScanSupported &&
            mgr.savedWifiProfiles.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppTokens.spaceXs),
          Wrap(
            spacing: AppTokens.spaceSm,
            runSpacing: AppTokens.spaceXs,
            children: <Widget>[
              for (final prof in mgr.savedWifiProfiles.take(5))
                ActionChip(
                  key: Key('saved_wifi_chip_${prof.ssid}'),
                  avatar: Icon(
                    prof.isProtected
                        ? Icons.wifi_lock_rounded
                        : Icons.wifi_rounded,
                    size: 16,
                    color: p.brandPrimary,
                  ),
                  label: Text(prof.ssid),
                  onPressed: () => _selectSavedProfile(prof),
                ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
        ],

        // Manual / Hidden network toggle when scan list is displayed
        if (mgr.wifiScanSupported && networks.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('onboarding_hidden_wifi_toggle'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => setState(() {
                _manualWifiEntryExpanded = !_manualWifiEntryExpanded;
                _isHiddenWifi = _manualWifiEntryExpanded;
              }),
              icon: Icon(
                _manualWifiEntryExpanded
                    ? Icons.expand_less_rounded
                    : Icons.add_rounded,
                size: 18,
              ),
              label: Text(
                es
                    ? 'Agregar red oculta o escribir nombre manualmente'
                    : 'Add hidden network or type name manually',
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
          ),

        // Keep `onboarding_wifi_ssid_field` accessible when manual entry is open OR when scan list is empty/unsupported
        if (!mgr.wifiScanSupported ||
            networks.isEmpty ||
            _manualWifiEntryExpanded) ...<Widget>[
          const SizedBox(height: AppTokens.spaceXs),
          TextField(
            key: const Key('onboarding_wifi_ssid_field'),
            controller: _wifiSsidCtrl,
            onChanged: (_) async {
              setState(() => _editingSavedPassword = false);
              await _lookupSavedCredentialForCurrentInput();
            },
            decoration: InputDecoration(
              labelText: es
                  ? (_isHiddenWifi
                      ? 'Nombre de la red oculta (2.4 GHz)'
                      : 'Red Wi-Fi de 2.4 GHz')
                  : (_isHiddenWifi
                      ? 'Hidden network SSID (2.4 GHz)'
                      : '2.4 GHz Wi-Fi network'),
              prefixIcon: const Icon(Icons.wifi_rounded),
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Row(
            children: <Widget>[
              ChoiceChip(
                key: const Key('onboarding_security_protected_chip'),
                label: Text(es ? 'Red protegida' : 'Protected'),
                selected: _selectedSecurity.isProtected,
                onSelected: (sel) async {
                  if (!sel) return;
                  setState(() => _selectedSecurity = WifiSecurityType.wpa2);
                  await _lookupSavedCredentialForCurrentInput();
                },
              ),
              const SizedBox(width: AppTokens.spaceSm),
              ChoiceChip(
                key: const Key('onboarding_security_open_chip'),
                label: Text(es ? 'Red abierta' : 'Open network'),
                selected: !_selectedSecurity.isProtected,
                onSelected: (sel) async {
                  if (!sel) return;
                  setState(() {
                    _selectedSecurity = WifiSecurityType.open;
                    _wifiPassCtrl.clear();
                  });
                  await _lookupSavedCredentialForCurrentInput();
                },
              ),
            ],
          ),
        ],

        if (_looksLike5Ghz) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            es
                ? 'Esta red parece operar solo en 5 GHz. Selecciona una red de 2.4 GHz para asegurar la conexión del dispositivo.'
                : 'This network appears to be 5 GHz only. Select a 2.4 GHz network to connect your device.',
            style: TextStyle(
              fontSize: 12,
              color: p.statusWarning,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],

        const SizedBox(height: AppTokens.spaceMd),

        // Password / Saved Credential / Open Network state
        if (!_selectedSecurity.isProtected)
          Container(
            key: const Key('onboarding_open_wifi_banner'),
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            decoration: BoxDecoration(
              color: p.pageBg,
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              border: Border.all(color: p.dividerLine),
            ),
            child: Row(
              children: <Widget>[
                Icon(Icons.lock_open_rounded, size: 18, color: p.statusOnline),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Text(
                    es
                        ? 'Red abierta seleccionada. No requiere contraseña.'
                        : 'Open network selected. No password required.',
                    style: TextStyle(fontSize: 13, color: p.textSecondary),
                  ),
                ),
              ],
            ),
          )
        else if (_hasUsableSavedCredential)
          Container(
            key: const Key('onboarding_saved_credentials_ready_card'),
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.spaceMd,
              vertical: AppTokens.spaceSm,
            ),
            decoration: BoxDecoration(
              color: p.statusOnline.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              border: Border.all(
                color: p.statusOnline.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.verified_user_outlined,
                  size: 20,
                  color: p.statusOnline,
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        es
                            ? 'Credenciales disponibles'
                            : 'Credentials available',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                          fontSize: 13.5,
                        ),
                      ),
                      Text(
                        _wifiSsidCtrl.text.trim(),
                        style: TextStyle(fontSize: 12, color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  key: const Key('onboarding_change_saved_pass_btn'),
                  onPressed: () => setState(() => _editingSavedPassword = true),
                  child: Text(es ? 'Cambiar' : 'Change'),
                ),
              ],
            ),
          )
        else
          TextField(
            key: const Key('onboarding_wifi_pass_field'),
            controller: _wifiPassCtrl,
            obscureText: _obscurePassword,
            decoration: InputDecoration(
              labelText: es
                  ? 'Contraseña de tu Wi-Fi'
                  : 'Your Wi-Fi password',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildHotspotPickerField(BuildContext context, bool es) {
    final p = context.palette;
    final hotspots = widget.provisioningManager.detectedHotspotNetworks;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (hotspots.isNotEmpty) ...<Widget>[
          Text(
            es
                ? 'Redes temporales de dispositivos detectadas'
                : 'Detected temporary device networks',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Wrap(
            spacing: AppTokens.spaceSm,
            children: <Widget>[
              for (final ap in hotspots)
                ChoiceChip(
                  label: Text(ap.ssid),
                  selected: _hotspotSsidCtrl.text.trim() == ap.ssid,
                  onSelected: (_) =>
                      setState(() => _hotspotSsidCtrl.text = ap.ssid),
                ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
        ],
        TextField(
          key: const Key('onboarding_hotspot_ssid_field'),
          controller: _hotspotSsidCtrl,
          decoration: InputDecoration(
            labelText: es
                ? 'Red temporal del dispositivo (ej. VESIS-...)'
                : 'Device temporary hotspot name',
            prefixIcon: const Icon(Icons.wifi_tethering_rounded),
          ),
        ),
      ],
    );
  }

  Widget _buildLiveStageView(
    BuildContext context,
    OnboardingVisualStage stage,
    AppLanguage lang,
  ) {
    final p = context.palette;
    final es = lang == AppLanguage.es;
    final mgr = widget.provisioningManager;
    final stageTitle =
        PresentationLabels.onboardingStageTitle(stage, language: lang);
    final stageSubtitle =
        PresentationLabels.onboardingStageSubtitle(stage, language: lang);
    final failure = mgr.lastFailure;
    final added = mgr.lastAddedDevice;

    final isSuccess = stage == OnboardingVisualStage.deviceAdded;
    final isTerminalFailure = stage == OnboardingVisualStage.pairingError ||
        stage == OnboardingVisualStage.timeout ||
        stage == OnboardingVisualStage.alreadyBound;

    final displayTitle = (isTerminalFailure &&
            (failure is InvalidCredentialsFailure ||
                failure is TimeoutFailure))
        ? (es ? 'No se pudo conectar a la red' : 'Could not connect to network')
        : stageTitle;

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
            displayTitle,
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
                onPressed: _retryAfterFailure,
                child: Text(es ? 'Inténtalo nuevamente' : 'Try again'),
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            if (failure is BluetoothDisabledFailure ||
                failure is WifiDisabledFailure ||
                failure is PermissionFailure)
              OutlinedButton.icon(
                key: const Key('onboarding_open_radio_settings_btn'),
                onPressed: () {
                  if (failure is BluetoothDisabledFailure) {
                    mgr.wifiScanner.openSystemSettings('bluetooth');
                  } else if (failure is WifiDisabledFailure) {
                    mgr.wifiScanner.openSystemSettings('wifi');
                  } else {
                    mgr.wifiScanner.openSystemSettings('location');
                  }
                },
                icon: const Icon(Icons.settings_rounded, size: 18),
                label: Text(
                  failure is BluetoothDisabledFailure
                      ? (es ? 'Abrir ajustes de Bluetooth' : 'Open Bluetooth settings')
                      : failure is WifiDisabledFailure
                          ? (es ? 'Abrir ajustes de Wi-Fi' : 'Open Wi-Fi settings')
                          : (es
                              ? 'Revisar permisos en Ajustes'
                              : 'Review permissions in Settings'),
                ),
              )
            else
              OutlinedButton.icon(
                onPressed: () {
                  setState(() {
                    _runningFlow = false;
                    _manualMethodOverrideOpen = true;
                  });
                },
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: Text(
                  es
                      ? 'Probar otro método de conexión'
                      : 'Try another connection method',
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _ScannedWifiTile extends StatelessWidget {
  const _ScannedWifiTile({
    required this.network,
    required this.selected,
    required this.isSaved,
    required this.es,
    required this.onTap,
  });

  final ScannedWifiNetwork network;
  final bool selected;
  final bool isSaved;
  final bool es;
  final VoidCallback onTap;

  IconData _signalIcon() {
    return switch (network.signalBars) {
      4 => Icons.network_wifi_rounded,
      3 => Icons.network_wifi_3_bar_rounded,
      2 => Icons.network_wifi_2_bar_rounded,
      _ => Icons.network_wifi_1_bar_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bandLabel = network.is24Ghz && network.is5Ghz
        ? '2.4 / 5 GHz'
        : (network.is24Ghz ? '2.4 GHz' : '5 GHz');

    return Material(
      color: selected ? p.brandTintFill : Colors.transparent,
      child: InkWell(
        key: Key('scanned_wifi_tile_${network.ssid}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.spaceMd,
            vertical: 10,
          ),
          child: Row(
            children: <Widget>[
              Icon(
                _signalIcon(),
                size: 20,
                color: selected ? p.brandPrimary : p.textSecondary,
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            network.ssid,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: selected
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        if (network.isProtected) ...<Widget>[
                          const SizedBox(width: 4),
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 13,
                            color: p.textSecondary,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: 6,
                      children: <Widget>[
                        Text(
                          bandLabel,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: (!network.is24Ghz && network.is5Ghz)
                                ? p.statusWarning
                                : p.textSecondary,
                          ),
                        ),
                        if (!network.isProtected)
                          Text(
                            es ? '• Abierta' : '• Open',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.statusOnline,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        if (network.isConnected)
                          Text(
                            es ? '• Conectada' : '• Connected',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.brandPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        if (isSaved)
                          Text(
                            es ? '• Guardada' : '• Saved',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.statusOnline,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: selected ? p.brandPrimary : p.textHint,
              ),
            ],
          ),
        ),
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
