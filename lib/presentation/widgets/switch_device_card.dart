import 'package:flutter/material.dart';

import '../../domain/entities/switch_device.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import 'app_assets.dart';
import 'display_as_catalog.dart';
import 'power_telemetry_strip.dart';

/// `IoT.App` device card (`#FFFFFF` on `#F6F7FB` in Light mode)
/// rendering `uiid32/list_online.png`, `list_offline.png`, and
/// `uiid32/switch_btn_on.png` / `switch_btn_off.png`.
class SwitchDeviceCard extends StatelessWidget {
  const SwitchDeviceCard({
    super.key,
    required this.device,
    required this.busy,
    required this.onToggleRelay,
    required this.onOpenDetails,
  });

  final SwitchDevice device;
  final bool busy;
  final VoidCallback onToggleRelay;
  final VoidCallback onOpenDetails;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final canControl = device.hostIp.isNotEmpty && !busy;

    return Container(
      decoration: BoxDecoration(
        color: p.cardSurface,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(
          color: p.isDark ? p.dividerLine : p.dividerLine.withValues(alpha: 0.55),
        ),
        boxShadow: p.cardShadows,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
          onTap: onOpenDetails,
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    if (device.displayAs.trim().isNotEmpty &&
                        normalizeDisplayAsKey(device.displayAs) != 'switch')
                      DisplayAsIconBadge(
                        displayAs: device.displayAs,
                        size: 50,
                        iconSize: 25,
                        dimmed: !device.onlineLan,
                      )
                    else
                      Container(
                        width: 50,
                        height: 50,
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: device.onlineLan
                              ? p.brandTintFill.withValues(
                                  alpha: p.isDark ? 0.85 : 0.65,
                                )
                              : p.elevatedInput,
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusMd),
                        ),
                        child: Image.asset(
                          device.onlineLan
                              ? AppAssets.uiid32ListOnline
                              : AppAssets.uiid32ListOffline,
                          fit: BoxFit.contain,
                        ),
                      ),
                    const SizedBox(width: AppTokens.spaceMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Flexible(
                                child: Text(
                                  device.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppTokens.spaceSm),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: p.brandTintFill,
                                  borderRadius: BorderRadius.circular(
                                    AppTokens.radiusPill,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Icon(
                                      device.encryptedLan || device.hasDeviceKey
                                          ? Icons.lock_rounded
                                          : Icons.lan_rounded,
                                      size: 11,
                                      color: p.brandPrimary,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      s.lanControlBadge,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.brandPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: <Widget>[
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: device.onlineLan
                                      ? p.statusOnline
                                      : p.textHint,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  device.hostIp.isNotEmpty
                                      ? '${device.model} • ${device.hostIp}:${device.port}'
                                      : '${device.model} • ID ${device.deviceId}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceSm),
                    Semantics(
                      button: true,
                      toggled: device.anyChannelOn,
                      label: device.name,
                      child: InkWell(
                        borderRadius:
                            BorderRadius.circular(AppTokens.radiusPill),
                        onTap: canControl ? onToggleRelay : null,
                        child: SizedBox(
                          width: 64,
                          height: 36,
                          child: busy
                              ? Center(
                                  child: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: p.brandPrimary,
                                    ),
                                  ),
                                )
                              : Opacity(
                                  opacity: device.hostIp.isNotEmpty ? 1.0 : 0.45,
                                  child: Image.asset(
                                    device.anyChannelOn
                                        ? AppAssets.switchBtnOn
                                        : AppAssets.switchBtnOff,
                                    fit: BoxFit.contain,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (device.telemetry != null) ...<Widget>[
                  const SizedBox(height: AppTokens.spaceMd),
                  PowerTelemetryStrip(
                    telemetry: device.telemetry!,
                    compact: true,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
