import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

/// Canonical `Display As` (`Mostrar como`) appliance presentation profile
/// synchronized across `IoT.Api`, `IoT.Front`, and `IoT.App`.
final class DisplayAsOption {
  const DisplayAsOption({
    required this.key,
    required this.labelEs,
    required this.labelEn,
    required this.badgeBg,
    required this.iconColor,
    required this.icon,
  });

  final String key;
  final String labelEs;
  final String labelEn;
  final Color badgeBg;
  final Color iconColor;
  final IconData icon;

  String label({required bool isEs}) => isEs ? labelEs : labelEn;
}

const List<DisplayAsOption> kDisplayAsOptions = <DisplayAsOption>[
  DisplayAsOption(
    key: 'default',
    labelEs: 'Predeterminado',
    labelEn: 'Default',
    badgeBg: Color(0xFFEDE9FE),
    iconColor: Color(0xFF7C3AED),
    icon: Icons.auto_awesome_mosaic_rounded,
  ),
  DisplayAsOption(
    key: 'switch',
    labelEs: 'Interruptor',
    labelEn: 'Switch',
    badgeBg: Color(0xFFE0F2FE),
    iconColor: Color(0xFF0EA5E9),
    icon: Icons.power_settings_new_rounded,
  ),
  DisplayAsOption(
    key: 'outlet',
    labelEs: 'Tomacorriente',
    labelEn: 'Outlet',
    badgeBg: Color(0xFFDBEAFE),
    iconColor: Color(0xFF2563EB),
    icon: Icons.electrical_services_rounded,
  ),
  DisplayAsOption(
    key: 'light',
    labelEs: 'Luz',
    labelEn: 'Light',
    badgeBg: Color(0xFFE0F2FE),
    iconColor: Color(0xFF0284C7),
    icon: Icons.lightbulb_rounded,
  ),
  DisplayAsOption(
    key: 'fan',
    labelEs: 'Ventilador',
    labelEn: 'Fan',
    badgeBg: Color(0xFFFEF3C7),
    iconColor: Color(0xFFD97706),
    icon: Icons.mode_fan_off_rounded,
  ),
  DisplayAsOption(
    key: 'refrigerator',
    labelEs: 'Refrigerador',
    labelEn: 'Refrigerator',
    badgeBg: Color(0xFFD1FAE5),
    iconColor: Color(0xFF10B981),
    icon: Icons.kitchen_rounded,
  ),
  DisplayAsOption(
    key: 'curtain',
    labelEs: 'Cortina',
    labelEn: 'Curtain',
    badgeBg: Color(0xFFDBEAFE),
    iconColor: Color(0xFF3B82F6),
    icon: Icons.curtains_rounded,
  ),
  DisplayAsOption(
    key: 'rice_cooker',
    labelEs: 'Olla eléctrica',
    labelEn: 'Rice cooker',
    badgeBg: Color(0xFFD1FAE5),
    iconColor: Color(0xFF059669),
    icon: Icons.soup_kitchen_rounded,
  ),
  DisplayAsOption(
    key: 'computer',
    labelEs: 'Computadora',
    labelEn: 'Computer',
    badgeBg: Color(0xFFD1FAE5),
    iconColor: Color(0xFF10B981),
    icon: Icons.computer_rounded,
  ),
  DisplayAsOption(
    key: 'heater',
    labelEs: 'Calentador eléctrico',
    labelEn: 'Electric heater',
    badgeBg: Color(0xFFFAE8FF),
    iconColor: Color(0xFFC026D3),
    icon: Icons.local_fire_department_rounded,
  ),
  DisplayAsOption(
    key: 'television',
    labelEs: 'Televisor',
    labelEn: 'Television',
    badgeBg: Color(0xFFD1FAE5),
    iconColor: Color(0xFF059669),
    icon: Icons.tv_rounded,
  ),
  DisplayAsOption(
    key: 'air_conditioner',
    labelEs: 'Aire acondicionado',
    labelEn: 'Air conditioner',
    badgeBg: Color(0xFFE0F2FE),
    iconColor: Color(0xFF0284C7),
    icon: Icons.ac_unit_rounded,
  ),
];

String normalizeDisplayAsKey(String? raw) {
  final clean = (raw ?? '')
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[\s\-]+'), '_');
  if (clean.isEmpty) return 'switch';
  if (clean == 'electric_heater') return 'heater';
  if (clean == 'tv') return 'television';
  if (clean == 'ac' || clean == 'air_conditioning') return 'air_conditioner';
  if (clean == 'plug' || clean == 'socket') return 'outlet';
  if (clean == 'lamp' || clean == 'bulb') return 'light';
  final exists = kDisplayAsOptions.any((opt) => opt.key == clean);
  return exists ? clean : 'switch';
}

DisplayAsOption resolveDisplayAsOption(String? raw) {
  final key = normalizeDisplayAsKey(raw);
  return kDisplayAsOptions.firstWhere(
    (opt) => opt.key == key,
    orElse: () => kDisplayAsOptions[1],
  );
}

class DisplayAsIconBadge extends StatelessWidget {
  const DisplayAsIconBadge({
    super.key,
    required this.displayAs,
    this.size = 40,
    this.iconSize = 21,
    this.dimmed = false,
  });

  final String? displayAs;
  final double size;
  final double iconSize;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final opt = resolveDisplayAsOption(displayAs);
    final bgColor = dimmed
        ? p.elevatedInput
        : (p.isDark ? opt.iconColor.withValues(alpha: 0.18) : opt.badgeBg);
    final fgColor = dimmed ? p.textSecondary : opt.iconColor;

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Icon(
        opt.icon,
        size: iconSize,
        color: fgColor,
      ),
    );
  }
}

