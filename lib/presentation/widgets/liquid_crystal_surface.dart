import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

bool _shouldUseOpticalBlur(BuildContext context, bool enableBlur) {
  if (!enableBlur) return false;
  final mq = MediaQuery.maybeOf(context);
  if (mq == null) return true;
  if (mq.accessibleNavigation || mq.disableAnimations) {
    return false;
  }
  return true;
}

/// Tier 1 — Subtle dual-radial refractive canvas painted over exact `p.pageBg`
/// so floating Liquid Crystal chrome refracts soft brand/cyan depth without
/// altering the canonical `IotAppPalette` canvas color.
class LiquidCrystalAmbientBackground extends StatelessWidget {
  const LiquidCrystalAmbientBackground({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final auras = p.crystalAmbientAuraColors;

    return ColoredBox(
      color: p.pageBg,
      child: Stack(
        fit: StackFit.passthrough,
        children: <Widget>[
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.85, -0.95),
                    radius: 1.15,
                    colors: <Color>[
                      auras.primaryAura,
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0.92, 0.96),
                    radius: 1.10,
                    colors: <Color>[
                      auras.cyanAura,
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Tier 2 — Persistent navigation chrome & floating map HUD surface with real
/// optical `ImageFilter.blur` and a crisp 1px specular rim.
class LiquidCrystalChrome extends StatelessWidget {
  const LiquidCrystalChrome({
    super.key,
    required this.child,
    this.borderRadius,
    this.border,
    this.padding,
    this.blurSigma = 18.0,
    this.enableBlur = true,
    this.showShadow = true,
  });

  final Widget child;
  final BorderRadius? borderRadius;
  final BoxBorder? border;
  final EdgeInsetsGeometry? padding;
  final double blurSigma;
  final bool enableBlur;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final useBlur = _shouldUseOpticalBlur(context, enableBlur);
    final effectiveBorder = border ??
        Border.all(
          color: p.crystalRimBorderColor,
          width: 1.0,
        );

    final Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        color: useBlur ? p.crystalChromeFill : p.cardSurface,
        borderRadius: borderRadius,
        border: effectiveBorder,
        boxShadow: showShadow ? p.crystalShadows : null,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          gradient: useBlur ? p.crystalSheenGradient : null,
        ),
        child: Padding(
          padding: padding ?? EdgeInsets.zero,
          child: child,
        ),
      ),
    );

    if (!useBlur) {
      return borderRadius != null
          ? ClipRRect(borderRadius: borderRadius!, child: surface)
          : surface;
    }

    if (borderRadius != null) {
      return ClipRRect(
        borderRadius: borderRadius!,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: surface,
        ),
      );
    }

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: surface,
      ),
    );
  }
}

/// Tier 2 — Translucent modal bottom sheet, dialog, or central auth card with
/// real optical `ImageFilter.blur` and elevated legibility.
class LiquidCrystalSheet extends StatelessWidget {
  const LiquidCrystalSheet({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(22)),
    this.padding,
    this.blurSigma = 20.0,
    this.enableBlur = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final double blurSigma;
  final bool enableBlur;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final useBlur = _shouldUseOpticalBlur(context, enableBlur);

    final content = DecoratedBox(
      decoration: BoxDecoration(
        color: useBlur ? p.crystalOverlayFill : p.cardSurface,
        borderRadius: borderRadius,
        border: Border.all(color: p.crystalRimBorderColor),
        boxShadow: p.crystalShadows,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          gradient: useBlur ? p.crystalSheenGradient : null,
        ),
        child: Padding(
          padding: padding ?? EdgeInsets.zero,
          child: child,
        ),
      ),
    );

    if (!useBlur) {
      return ClipRRect(borderRadius: borderRadius, child: content);
    }

    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: content,
      ),
    );
  }
}

/// Tier 3 — Scroll-safe (`60/120 fps`) Liquid Crystal card without per-item
/// `BackdropFilter` (`saveLayer`-free), combining translucent `crystalCardFill`,
/// diagonal refractive sheen, top specular highlight, and `1px` crystal rim.
class LiquidCrystalCard extends StatelessWidget {
  const LiquidCrystalCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.borderRadius,
    this.borderColor,
    this.backgroundColor,
    this.onTap,
    this.showShadow = true,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final BorderRadius? borderRadius;
  final Color? borderColor;
  final Color? backgroundColor;
  final VoidCallback? onTap;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final radius = borderRadius ?? BorderRadius.circular(AppTokens.radiusLg);

    Widget body = Padding(
      padding: padding ?? EdgeInsets.zero,
      child: child,
    );

    if (onTap != null) {
      body = Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: body,
        ),
      );
    }

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: backgroundColor ?? p.crystalCardFill,
        borderRadius: radius,
        border: Border.all(color: borderColor ?? p.crystalRimBorderColor),
        boxShadow: showShadow ? p.crystalShadows : null,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: p.crystalSheenGradient,
        ),
        child: body,
      ),
    );
  }
}

/// Sculpted translucent capsule for status indicators, filter chips, and tags.
class LiquidCrystalPill extends StatelessWidget {
  const LiquidCrystalPill({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    this.backgroundColor,
    this.borderColor,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? backgroundColor;
  final Color? borderColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final radius = BorderRadius.circular(AppTokens.radiusPill);

    final pill = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor ?? p.crystalSubtleFill,
        borderRadius: radius,
        border: Border.all(color: borderColor ?? p.crystalRimBorderColor),
      ),
      child: child,
    );

    if (onTap == null) return pill;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: pill,
      ),
    );
  }
}
