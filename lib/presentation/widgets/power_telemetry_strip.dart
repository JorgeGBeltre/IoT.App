import 'package:flutter/material.dart';

import '../../domain/entities/switch_device.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import 'app_assets.dart';

/// Displays live electrical telemetry (`V`, `A`, `W`, `kWh`) for smart switches
/// using `power_stats.png` & `RobotoMediumNumbers`.
class PowerTelemetryStrip extends StatelessWidget {
  const PowerTelemetryStrip({
    super.key,
    required this.telemetry,
    this.compact = false,
  });

  final PowerTelemetry telemetry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? AppTokens.spaceMd : AppTokens.spaceLg,
        vertical: compact ? AppTokens.spaceSm + 2 : AppTokens.spaceMd,
      ),
      decoration: BoxDecoration(
        color: p.crystalSubtleFill,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: p.crystalRimBorderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (!compact) ...<Widget>[
            Row(
              children: <Widget>[
                Image.asset(
                  AppAssets.uiid32PowerStats,
                  width: 20,
                  height: 20,
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Text(
                  s.isEs
                      ? 'Monitoreo eléctrico en vivo'
                      : 'Live Power Monitoring',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.brandPrimary,
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: p.textSecondary,
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceMd),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              _MetricCell(
                label: s.powerLabel,
                numberText: telemetry.activePowerW.toStringAsFixed(1),
                unit: 'W',
                compact: compact,
              ),
              _MetricCell(
                label: s.voltageLabel,
                numberText: telemetry.voltageV.toStringAsFixed(1),
                unit: 'V',
                compact: compact,
              ),
              _MetricCell(
                label: s.currentLabel,
                numberText: telemetry.currentA.toStringAsFixed(2),
                unit: 'A',
                compact: compact,
              ),
              _MetricCell(
                label: s.todayEnergyLabel,
                numberText: telemetry.dayKwh.toStringAsFixed(2),
                unit: 'kWh',
                compact: compact,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  const _MetricCell({
    required this.label,
    required this.numberText,
    required this.unit,
    required this.compact,
  });

  final String label;
  final String numberText;
  final String unit;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            fontSize: compact ? 10.5 : 11.5,
            fontWeight: FontWeight.w500,
            color: p.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        RichText(
          text: TextSpan(
            children: <InlineSpan>[
              TextSpan(
                text: numberText,
                style: TextStyle(
                  fontFamily: AppTokens.fontNumbers,
                  fontSize: compact ? 14.5 : 17.0,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              TextSpan(
                text: ' $unit',
                style: TextStyle(
                  fontSize: compact ? 11.0 : 12.0,
                  fontWeight: FontWeight.w500,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
