import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../application/controllers/provisioning_session_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/matter_setup_payload.dart';
import '../../domain/entities/provisioning_mode.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import 'compatible_ap_pair_screen.dart';
import 'matter_commissioning_screen.dart';
import 'provisioning_wizard_screen.dart';

class OnboardingScannerScreen extends StatefulWidget {
  const OnboardingScannerScreen({
    super.key,
    required this.sessionController,
    required this.fleetController,
    required this.onProvisioned,
    this.initialFocusMatter = false,
  });

  final ProvisioningSessionController sessionController;
  final SwitchFleetController fleetController;
  final VoidCallback onProvisioned;
  final bool initialFocusMatter;

  @override
  State<OnboardingScannerScreen> createState() =>
      _OnboardingScannerScreenState();
}

class _OnboardingScannerScreenState extends State<OnboardingScannerScreen> {
  final MobileScannerController _cameraController = MobileScannerController();
  final TextEditingController _manualCodeController = TextEditingController();
  bool _handledScan = false;
  bool _torchEnabled = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialFocusMatter) {
      _manualCodeController.text = 'MT:Y.K9042C00KA0648G00';
    }
  }

  @override
  void dispose() {
    _cameraController.dispose();
    _manualCodeController.dispose();
    super.dispose();
  }

  void _handleDecodedText(String raw) {
    final res = widget.sessionController.parseQrCodeString(raw);
    res.fold(
      onOk: _routeOrPresentPayload,
      onErr: (failure) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(failure.toString())),
        );
        _handledScan = false;
      },
    );
  }

  void _routeOrPresentPayload(OnboardingPayload payload) {
    // Matter `MT:...` payloads open the dedicated MatterCommissioningScreen
    if (payload.matterPayload != null) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => MatterCommissioningScreen(
            payload: payload,
            sessionController: widget.sessionController,
            fleetController: widget.fleetController,
            onProvisioned: widget.onProvisioned,
          ),
        ),
      );
      return;
    }

    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.radiusLg),
        ),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(AppTokens.spaceXl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Image.asset(AppAssets.pairSuccess, width: 34, height: 34),
                  const SizedBox(width: AppTokens.spaceMd),
                  Expanded(
                    child: Text(
                      payload.kind.name,
                      style: TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceMd),
              if (payload.deviceId != null)
                Text('${s.isEs ? "Código" : "Code"}: ${payload.deviceId}'),
              if (payload.softApSsid != null)
                Text('${s.isEs ? "Red temporal" : "Temporary network"}: ${payload.softApSsid}'),
              if (payload.model != null)
                Text('${s.isEs ? "Equipo" : "Device"}: ${payload.model}'),
              if (payload.nfcTagId != null)
                Text('${s.isEs ? "Etiqueta NFC" : "NFC Tag"}: ${payload.nfcTagId}'),
              const SizedBox(height: AppTokens.spaceLg),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    if (payload.softApSsid != null) {
                      Navigator.of(context).pushReplacement(
                        MaterialPageRoute<void>(
                          builder: (_) => CompatibleApPairScreen(
                            sessionController: widget.sessionController,
                            fleetController: widget.fleetController,
                            initialSoftApSsid: payload.softApSsid,
                            initialDeviceKey: payload.deviceKey,
                            initialWifiSsid: payload.wifiSsid,
                            initialWifiPassword: payload.wifiPassword,
                            onProvisioned: widget.onProvisioned,
                          ),
                        ),
                      );
                    } else {
                      Navigator.of(context).pushReplacement(
                        MaterialPageRoute<void>(
                          builder: (_) => ProvisioningWizardScreen(
                            mode: ProvisioningMode.quickPairingFused,
                            sessionController: widget.sessionController,
                            fleetController: widget.fleetController,
                            initialDeviceKey: payload.deviceKey,
                            initialWifiSsid: payload.wifiSsid,
                            initialWifiPassword: payload.wifiPassword,
                            onProvisioned: widget.onProvisioned,
                          ),
                        ),
                      );
                    }
                  },
                  child: Text(s.startPairingCta),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return Scaffold(
      appBar: AppBar(title: Text(s.scanQrTitle)),
      body: ListView(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        children: <Widget>[
          // 1. QR Viewfinder + Torch Control (`flash_on.png` / `flash_off.png`)
          ClipRRect(
            borderRadius: BorderRadius.circular(AppTokens.radiusLg),
            child: SizedBox(
              height: 270,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  MobileScanner(
                    controller: _cameraController,
                    onDetect: (capture) {
                      if (_handledScan) return;
                      for (final barcode in capture.barcodes) {
                        final raw = barcode.rawValue;
                        if (raw != null && raw.isNotEmpty) {
                          _handledScan = true;
                          _handleDecodedText(raw);
                          break;
                        }
                      }
                    },
                  ),
                  Center(
                    child: Container(
                      width: 190,
                      height: 190,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                        border: Border.all(
                          color: p.brandPrimary,
                          width: 2.5,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 14,
                    right: 14,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                      onTap: () async {
                        await _cameraController.toggleTorch();
                        if (mounted) {
                          setState(() => _torchEnabled = !_torchEnabled);
                        }
                      },
                      child: Image.asset(
                        _torchEnabled ? AppAssets.flashOn : AppAssets.flashOff,
                        width: 42,
                        height: 42,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppTokens.spaceLg),

          // 2. NFC Tag Scan Button
          OutlinedButton.icon(
            onPressed: () async {
              final res = await widget.sessionController.scanSingleNfcTag();
              if (!mounted) return;
              res.fold(
                onOk: _routeOrPresentPayload,
                onErr: (f) => ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(f.toString())),
                ),
              );
            },
            icon: Image.asset(
              p.isDark ? AppAssets.nfcLogoDark : AppAssets.nfcLogo,
              width: 20,
              height: 20,
            ),
            label: Text(s.nfcTitle),
          ),
          const SizedBox(height: AppTokens.spaceLg),

          // 3. Matter & Manual Payload Entry Card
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
                Row(
                  children: <Widget>[
                    Image.asset(
                      AppAssets.addMatterDevice,
                      width: 58,
                      height: 40,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(width: AppTokens.spaceMd),
                    Expanded(
                      child: Text(
                        s.isEs
                            ? 'Ingresar código de vinculación manualmente'
                            : 'Enter pairing code manually',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.spaceMd),
                TextField(
                  controller: _manualCodeController,
                  decoration: InputDecoration(
                    hintText: s.isEs
                        ? 'Código de la etiqueta del dispositivo'
                        : 'Code printed on the device label',
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () =>
                        _handleDecodedText(_manualCodeController.text),
                    child: Text(
                      s.isEs ? 'Decodificar código' : 'Decode Payload',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
