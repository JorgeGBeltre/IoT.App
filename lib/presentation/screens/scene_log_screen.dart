import 'package:flutter/material.dart';

import '../../application/controllers/switch_fleet_controller.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';

/// Scene execution logs screen (`scene_log_light.png` / `scene_log_dark.png`).
class SceneLogScreen extends StatelessWidget {
  const SceneLogScreen({
    super.key,
    required this.fleetController,
  });

  final SwitchFleetController fleetController;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return ListenableBuilder(
      listenable: fleetController,
      builder: (context, _) {
        final logs = fleetController.sceneLogs;

        return Scaffold(
          appBar: AppBar(title: Text(s.sceneLogsTitle)),
          body: logs.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppTokens.space2xl),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Image.asset(
                          p.isDark
                              ? AppAssets.sceneLogDark
                              : AppAssets.sceneLogLight,
                          width: 44,
                          height: 44,
                        ),
                        const SizedBox(height: AppTokens.spaceMd),
                        Text(
                          s.isEs
                              ? 'Aún no hay ejecuciones de escenas registradas'
                              : 'No scene executions logged yet',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14.5,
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
                  itemCount: logs.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: AppTokens.spaceSm),
                  itemBuilder: (context, idx) {
                    final entry = logs[idx];
                    final allOk = entry.succeededCount == entry.totalCount;

                    return Container(
                      decoration: BoxDecoration(
                        color: p.cardSurface,
                        borderRadius:
                            BorderRadius.circular(AppTokens.radiusLg),
                        border: Border.all(color: p.dividerLine),
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        borderRadius:
                            BorderRadius.circular(AppTokens.radiusLg),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          leading: Image.asset(
                            allOk
                                ? AppAssets.guideSuccess
                                : AppAssets.warnBadge,
                            width: 24,
                            height: 24,
                          ),
                          title: Text(
                            entry.sceneName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${entry.succeededCount}/${entry.totalCount} LAN switches • ${entry.executedAt.toLocal().toIso8601String().substring(11, 19)}',
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}

