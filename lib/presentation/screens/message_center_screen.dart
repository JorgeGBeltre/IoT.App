import 'package:flutter/material.dart';

import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/local_scene.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';

/// Message Center tab (`Tab 3` — LAN and device activity logs).
class MessageCenterScreen extends StatefulWidget {
  const MessageCenterScreen({
    super.key,
    required this.fleetController,
  });

  final SwitchFleetController fleetController;

  @override
  State<MessageCenterScreen> createState() => _MessageCenterScreenState();
}

class _MessageCenterScreenState extends State<MessageCenterScreen> {
  ActivityCategory? _selectedCategory;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return ListenableBuilder(
      listenable: widget.fleetController,
      builder: (context, _) {
        final allLogs = widget.fleetController.activityLogs;
        final filtered = _selectedCategory == null
            ? allLogs
            : allLogs.where((e) => e.category == _selectedCategory).toList();

        return Column(
          children: <Widget>[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(
                AppTokens.spaceLg,
                AppTokens.spaceSm,
                AppTokens.spaceLg,
                AppTokens.spaceSm,
              ),
              child: Row(
                children: <Widget>[
                  ChoiceChip(
                    label: Text(s.filterAll),
                    selected: _selectedCategory == null,
                    onSelected: (_) => setState(() => _selectedCategory = null),
                  ),
                  const SizedBox(width: 8),
                  for (final cat in ActivityCategory.values) ...<Widget>[
                    ChoiceChip(
                      label: Text(cat.name.toUpperCase()),
                      selected: _selectedCategory == cat,
                      onSelected: (_) =>
                          setState(() => _selectedCategory = cat),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (allLogs.isNotEmpty)
                    TextButton.icon(
                      onPressed: widget.fleetController.clearActivityLogs,
                      icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                      label: Text(s.isEs ? 'Limpiar' : 'Clear'),
                    ),
                ],
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(AppTokens.space2xl),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Image.asset(
                              AppAssets.messageEmpty,
                              width: 190,
                              fit: BoxFit.contain,
                            ),
                            const SizedBox(height: AppTokens.spaceMd),
                            Text(
                              s.isEs
                                  ? 'Sin eventos en esta categoría'
                                  : 'No events in this category yet',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(AppTokens.spaceLg),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: AppTokens.spaceSm),
                      itemBuilder: (context, idx) {
                        final entry = filtered[idx];
                        final hhmmss = entry.timestamp
                            .toLocal()
                            .toIso8601String()
                            .substring(11, 19);

                        return Container(
                          decoration: BoxDecoration(
                            color: p.cardSurface,
                            borderRadius:
                                BorderRadius.circular(AppTokens.radiusLg),
                            border: Border.all(
                              color: entry.isError
                                  ? p.statusDanger.withValues(alpha: 0.45)
                                  : p.dividerLine,
                            ),
                          ),
                          child: Material(
                            type: MaterialType.transparency,
                            borderRadius:
                                BorderRadius.circular(AppTokens.radiusLg),
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              leading: Image.asset(
                                entry.isError
                                    ? AppAssets.warnBadge
                                    : AppAssets.guideSuccess,
                                width: 24,
                                height: 24,
                              ),
                              title: Text(
                                entry.title,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: entry.isError
                                      ? p.statusDanger
                                      : p.textPrimary,
                                ),
                              ),
                              subtitle: Text(
                                entry.subtitle,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textSecondary,
                                ),
                              ),
                              trailing: Text(
                                hhmmss,
                                style: TextStyle(
                                  fontFamily: AppTokens.fontNumbers,
                                  fontSize: 11.5,
                                  color: p.textHint,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

