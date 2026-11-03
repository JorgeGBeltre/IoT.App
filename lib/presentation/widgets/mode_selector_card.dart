import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'app_assets.dart';

/// `IoT.App` Quick Pairing top hero banner (`fast_pair_bg.png` +
/// `#498FFF -> #2DADFE` gradient + `fast_pair_icon.png` + `fast_pair_arrow.png`).
class QuickPairHeroCard extends StatelessWidget {
  const QuickPairHeroCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        gradient: p.brandGradient,
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: p.brandPrimary.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: Opacity(
                  opacity: 0.35,
                  child: Image.asset(
                    AppAssets.fastPairBg,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.spaceXl,
                  vertical: 22,
                ),
                child: Row(
                  children: <Widget>[
                    Image.asset(
                      AppAssets.fastPairIcon,
                      width: 60,
                      height: 60,
                    ),
                    const SizedBox(width: AppTokens.spaceLg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            subtitle,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.35,
                              color: Colors.white.withValues(alpha: 0.92),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceSm),
                    Image.asset(
                      AppAssets.fastPairArrow,
                      width: 22,
                      height: 22,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `IoT.App` rounded pairing mode tile (`#FFFFFF` on `#F6F7FB`
/// in Light mode, `#1A1A1A` on `#0D0D0D` in Dark mode).
class ModeSelectorCard extends StatelessWidget {
  const ModeSelectorCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.assetIconPath,
    required this.onTap,
    this.trailingArrowAsset,
    this.compactGrid = false,
  });

  final String title;
  final String subtitle;
  final String assetIconPath;
  final VoidCallback onTap;
  final String? trailingArrowAsset;
  final bool compactGrid;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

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
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.all(
              compactGrid ? AppTokens.spaceLg : AppTokens.spaceLg + 2,
            ),
            child: compactGrid
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      Container(
                        width: 44,
                        height: 44,
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: p.brandTintFill.withValues(
                            alpha: p.isDark ? 0.85 : 0.65,
                          ),
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusMd),
                        ),
                        child: Image.asset(
                          assetIconPath,
                          fit: BoxFit.contain,
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.3,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: <Widget>[
                      Container(
                        width: 46,
                        height: 46,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: p.brandTintFill.withValues(
                            alpha: p.isDark ? 0.85 : 0.65,
                          ),
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusMd),
                        ),
                        child: Image.asset(
                          assetIconPath,
                          fit: BoxFit.contain,
                        ),
                      ),
                      const SizedBox(width: AppTokens.spaceLg),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              title,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              subtitle,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppTokens.spaceSm),
                      if (trailingArrowAsset != null)
                        Image.asset(
                          trailingArrowAsset!,
                          width: 18,
                          height: 18,
                        )
                      else
                        Icon(
                          Icons.chevron_right_rounded,
                          color: p.textHint,
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
