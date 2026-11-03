import 'package:flutter/material.dart';

/// Centralized design tokens for `IoT.App` (light & dark themes + tabular font).
final class AppTokens {
  const AppTokens._();

  // Tabular numeric font family (`roboto_medium_numbers`)
  static const String fontNumbers = 'RobotoMediumNumbers';

  // Spacing scale (4/8px grid)
  static const double spaceXs = 4.0;
  static const double spaceSm = 8.0;
  static const double spaceMd = 12.0;
  static const double spaceLg = 16.0;
  static const double spaceXl = 24.0;
  static const double space2xl = 32.0;

  // Rounded card & control geometry
  static const double radiusSm = 10.0;
  static const double radiusMd = 14.0;
  static const double radiusLg = 18.0;
  static const double radiusPill = 999.0;

  // Brand & Semantic Accents (shared constants)
  static const Color brandBlue = Color(0xFF498FFF);
  static const Color brandCyan = Color(0xFF2DADFE);
  static const Color statusOnline = Color(0xFF61B334);
  static const Color statusWarning = Color(0xFFEF961D);
  static const Color statusDanger = Color(0xFFF1524B);
}

@immutable
final class IotAppPalette extends ThemeExtension<IotAppPalette> {
  const IotAppPalette({
    required this.isDark,
    required this.pageBg,
    required this.cardSurface,
    required this.elevatedInput,
    required this.dividerLine,
    required this.brandPrimary,
    required this.brandGradientEnd,
    required this.brandTintFill,
    required this.textPrimary,
    required this.textSecondary,
    required this.textHint,
    required this.statusOnline,
    required this.statusWarning,
    required this.statusWarningTint,
    required this.statusDanger,
    required this.statusDangerTint,
    required this.cardShadowColor,
  });

  /// `IoT.App` Light Palette (`#F6F7FB` / `#FFFFFF` / `#498FFF` / `#2DADFE`).
  static const IotAppPalette light = IotAppPalette(
    isDark: false,
    pageBg: Color(0xFFF6F7FB),
    cardSurface: Color(0xFFFFFFFF),
    elevatedInput: Color(0xFFF3F5F9),
    dividerLine: Color(0xFFE1E1E1),
    brandPrimary: Color(0xFF498FFF),
    brandGradientEnd: Color(0xFF2DADFE),
    brandTintFill: Color(0xFFDBEEFC),
    textPrimary: Color(0xFF2C2C2C),
    textSecondary: Color(0xFF8F8F8F),
    textHint: Color(0xFFBCBEBF),
    statusOnline: Color(0xFF61B334),
    statusWarning: Color(0xFFEF961D),
    statusWarningTint: Color(0xFFFCEECF),
    statusDanger: Color(0xFFF1524B),
    statusDangerTint: Color(0x26F1524B),
    cardShadowColor: Color(0x0D000000), // rgba(0, 0, 0, 0.05)
  );

  /// `IoT.App` Dark Palette (`#0D0D0D` / `#1A1A1A` / `#498FFF`).
  static const IotAppPalette dark = IotAppPalette(
    isDark: true,
    pageBg: Color(0xFF0D0D0D),
    cardSurface: Color(0xFF1A1A1A),
    elevatedInput: Color(0xFF26282B),
    dividerLine: Color(0xFF2C2C2C),
    brandPrimary: Color(0xFF498FFF),
    brandGradientEnd: Color(0xFF2DADFE),
    brandTintFill: Color(0xFF172B4D),
    textPrimary: Color(0xFFF5F7FA),
    textSecondary: Color(0xFF9E9E9E),
    textHint: Color(0xFF6B7280),
    statusOnline: Color(0xFF61B334),
    statusWarning: Color(0xFFEF961D),
    statusWarningTint: Color(0x29EF961D),
    statusDanger: Color(0xFFF1524B),
    statusDangerTint: Color(0x33F1524B),
    cardShadowColor: Color(0x33000000),
  );

  final bool isDark;
  final Color pageBg;
  final Color cardSurface;
  final Color elevatedInput;
  final Color dividerLine;
  final Color brandPrimary;
  final Color brandGradientEnd;
  final Color brandTintFill;
  final Color textPrimary;
  final Color textSecondary;
  final Color textHint;
  final Color statusOnline;
  final Color statusWarning;
  final Color statusWarningTint;
  final Color statusDanger;
  final Color statusDangerTint;
  final Color cardShadowColor;

  LinearGradient get brandGradient => LinearGradient(
        colors: <Color>[brandPrimary, brandGradientEnd],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );

  List<BoxShadow> get cardShadows => <BoxShadow>[
        BoxShadow(
          color: cardShadowColor,
          blurRadius: 14,
          offset: const Offset(0, 4),
        ),
      ];

  @override
  IotAppPalette copyWith({
    bool? isDark,
    Color? pageBg,
    Color? cardSurface,
    Color? elevatedInput,
    Color? dividerLine,
    Color? brandPrimary,
    Color? brandGradientEnd,
    Color? brandTintFill,
    Color? textPrimary,
    Color? textSecondary,
    Color? textHint,
    Color? statusOnline,
    Color? statusWarning,
    Color? statusWarningTint,
    Color? statusDanger,
    Color? statusDangerTint,
    Color? cardShadowColor,
  }) {
    return IotAppPalette(
      isDark: isDark ?? this.isDark,
      pageBg: pageBg ?? this.pageBg,
      cardSurface: cardSurface ?? this.cardSurface,
      elevatedInput: elevatedInput ?? this.elevatedInput,
      dividerLine: dividerLine ?? this.dividerLine,
      brandPrimary: brandPrimary ?? this.brandPrimary,
      brandGradientEnd: brandGradientEnd ?? this.brandGradientEnd,
      brandTintFill: brandTintFill ?? this.brandTintFill,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textHint: textHint ?? this.textHint,
      statusOnline: statusOnline ?? this.statusOnline,
      statusWarning: statusWarning ?? this.statusWarning,
      statusWarningTint: statusWarningTint ?? this.statusWarningTint,
      statusDanger: statusDanger ?? this.statusDanger,
      statusDangerTint: statusDangerTint ?? this.statusDangerTint,
      cardShadowColor: cardShadowColor ?? this.cardShadowColor,
    );
  }

  @override
  IotAppPalette lerp(ThemeExtension<IotAppPalette>? other, double t) {
    if (other is! IotAppPalette) return this;
    return IotAppPalette(
      isDark: t < 0.5 ? isDark : other.isDark,
      pageBg: Color.lerp(pageBg, other.pageBg, t)!,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t)!,
      elevatedInput: Color.lerp(elevatedInput, other.elevatedInput, t)!,
      dividerLine: Color.lerp(dividerLine, other.dividerLine, t)!,
      brandPrimary: Color.lerp(brandPrimary, other.brandPrimary, t)!,
      brandGradientEnd:
          Color.lerp(brandGradientEnd, other.brandGradientEnd, t)!,
      brandTintFill: Color.lerp(brandTintFill, other.brandTintFill, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textHint: Color.lerp(textHint, other.textHint, t)!,
      statusOnline: Color.lerp(statusOnline, other.statusOnline, t)!,
      statusWarning: Color.lerp(statusWarning, other.statusWarning, t)!,
      statusWarningTint:
          Color.lerp(statusWarningTint, other.statusWarningTint, t)!,
      statusDanger: Color.lerp(statusDanger, other.statusDanger, t)!,
      statusDangerTint:
          Color.lerp(statusDangerTint, other.statusDangerTint, t)!,
      cardShadowColor: Color.lerp(cardShadowColor, other.cardShadowColor, t)!,
    );
  }
}

extension IotAppPaletteContext on BuildContext {
  IotAppPalette get palette =>
      Theme.of(this).extension<IotAppPalette>() ?? IotAppPalette.light;
}
