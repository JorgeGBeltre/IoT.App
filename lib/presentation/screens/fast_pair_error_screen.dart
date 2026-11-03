import 'package:flutter/material.dart';

import '../../domain/entities/provisioning_mode.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';

/// Onboarding error recovery and troubleshooting screen.
class FastPairErrorScreen extends StatelessWidget {
  const FastPairErrorScreen({
    super.key,
    required this.failureMessage,
    required this.attemptedMode,
    required this.onRetry,
    required this.onSwitchToCompatibleAp,
  });

  final String failureMessage;
  final ProvisioningMode attemptedMode;
  final VoidCallback onRetry;
  final VoidCallback onSwitchToCompatibleAp;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    final tips = s.isEs
        ? <String>[
            '1. Verifica que el dispositivo esté encendido y su indicador luminoso parpadee en modo emparejamiento (2 parpadeos cortos + pausa).',
            '2. Confirma que tu red Wi-Fi sea de 2.4 GHz y que la contraseña ingresada sea correcta.',
            '3. Acerca el teléfono, el router y el dispositivo a menos de 2 metros durante el proceso.',
            '4. Si aún no se conecta, mantén presionado el botón otros 5 segundos para activar el parpadeo rápido y usa el Modo punto de acceso Wi-Fi.',
          ]
        : <String>[
            '1. Verify the device is powered on and its indicator light blinks twice followed by a pause.',
            '2. Confirm your Wi-Fi network operates on 2.4 GHz and the password is accurate.',
            '3. Keep your phone, router, and device within 2 meters during setup.',
            '4. If it still fails, hold the button for 5 more seconds until it blinks rapidly and try Wi-Fi Hotspot Mode.',
          ];

    return Scaffold(
      appBar: AppBar(title: Text(s.pairFailedTitle)),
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
                  AppAssets.fuseScanFailed,
                  width: 132,
                  height: 132,
                  fit: BoxFit.contain,
                ),
                const SizedBox(height: AppTokens.spaceMd),
                Text(
                  s.pairFailedTitle,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: p.statusDanger,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Text(
                  failureMessage,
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
                  s.isEs
                      ? 'Lista de comprobación diagnóstica'
                      : 'Diagnostic Checklist',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                for (final tip in tips) ...<Widget>[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      tip,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceXl),
          FilledButton(
            onPressed: onRetry,
            child: Text(s.isEs ? 'Reintentar' : 'Retry'),
          ),
          if (attemptedMode != ProvisioningMode.compatibleSoftAp) ...<Widget>[
            const SizedBox(height: AppTokens.spaceMd),
            OutlinedButton.icon(
              onPressed: onSwitchToCompatibleAp,
              icon: Image.asset(AppAssets.apPairIcon, width: 20, height: 20),
              label: Text(s.fallbackCompatibleCta),
            ),
          ],
        ],
      ),
    );
  }
}

