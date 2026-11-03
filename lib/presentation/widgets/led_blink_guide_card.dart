import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/entities/provisioning_mode.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';

/// Displays an animated status indicator rhythm
/// (`2 short blinks + pause` for Quick Pairing vs `rapid continuous` for Wi-Fi Hotspot).
class LedBlinkGuideCard extends StatefulWidget {
  const LedBlinkGuideCard({super.key, required this.mode});

  final ProvisioningMode mode;

  @override
  State<LedBlinkGuideCard> createState() => _LedBlinkGuideCardState();
}

class _LedBlinkGuideCardState extends State<LedBlinkGuideCard> {
  Timer? _timer;
  int _tick = 0;
  bool _ledLit = false;

  @override
  void initState() {
    super.initState();
    _startPattern();
  }

  @override
  void didUpdateWidget(covariant LedBlinkGuideCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode) {
      _tick = 0;
      _startPattern();
    }
  }

  void _startPattern() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 160), (_) {
      if (!mounted) return;
      setState(() {
        _tick = (_tick + 1) % 12;
        if (widget.mode == ProvisioningMode.compatibleSoftAp) {
          _ledLit = _tick.isEven;
        } else {
          _ledLit = _tick == 0 || _tick == 2;
        }
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: p.cardSurface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: p.isDark ? p.dividerLine : p.brandPrimary.withValues(alpha: 0.22),
        ),
        boxShadow: p.cardShadows,
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: p.brandTintFill,
            ),
            alignment: Alignment.center,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _ledLit ? p.brandPrimary : p.textHint.withValues(alpha: 0.35),
                boxShadow: _ledLit
                    ? <BoxShadow>[
                        BoxShadow(
                          color: p.brandPrimary.withValues(alpha: 0.65),
                          blurRadius: 10,
                          spreadRadius: 2,
                        ),
                      ]
                    : const <BoxShadow>[],
              ),
            ),
          ),
          const SizedBox(width: AppTokens.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  s.expectedStatusLed,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  s.modeLedHint(widget.mode),
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: p.textSecondary,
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
