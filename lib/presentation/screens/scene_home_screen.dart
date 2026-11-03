import 'package:flutter/material.dart';

import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/local_scene.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import 'scene_editor_screen.dart';
import 'scene_log_screen.dart';

/// Scene tab (`Tab 1` — `Tap-to-Run` and NFC tag local LAN scenes).
class SceneHomeScreen extends StatefulWidget {
  const SceneHomeScreen({
    super.key,
    required this.fleetController,
  });

  final SwitchFleetController fleetController;

  @override
  State<SceneHomeScreen> createState() => _SceneHomeScreenState();
}

class _SceneHomeScreenState extends State<SceneHomeScreen> {
  SceneTriggerType? _filterTrigger;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return ListenableBuilder(
      listenable: widget.fleetController,
      builder: (context, _) {
        final allScenes = widget.fleetController.scenes;
        final filtered = _filterTrigger == null
            ? allScenes
            : allScenes.where((sc) => sc.trigger == _filterTrigger).toList();

        return Column(
          children: <Widget>[
            Padding(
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
                    selected: _filterTrigger == null,
                    onSelected: (_) => setState(() => _filterTrigger = null),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('Tap-to-Run'),
                    selected: _filterTrigger == SceneTriggerType.tapToRun,
                    onSelected: (_) => setState(
                      () => _filterTrigger = SceneTriggerType.tapToRun,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('NFC'),
                    selected: _filterTrigger == SceneTriggerType.nfcTag,
                    onSelected: (_) => setState(
                      () => _filterTrigger = SceneTriggerType.nfcTag,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: s.sceneLogsTitle,
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SceneLogScreen(
                          fleetController: widget.fleetController,
                        ),
                      ),
                    ),
                    icon: Image.asset(
                      p.isDark
                          ? AppAssets.sceneLogDark
                          : AppAssets.sceneLogLight,
                      width: 24,
                      height: 24,
                    ),
                  ),
                  IconButton(
                    tooltip: s.createSceneTitle,
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SceneEditorScreen(
                          fleetController: widget.fleetController,
                        ),
                      ),
                    ),
                    icon: Icon(
                      Icons.add_circle_rounded,
                      color: p.brandPrimary,
                      size: 26,
                    ),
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
                            Icon(
                              Icons.auto_awesome_mosaic_rounded,
                              size: 52,
                              color: p.brandPrimary,
                            ),
                            const SizedBox(height: AppTokens.spaceMd),
                            Text(
                              s.scenesTitle,
                              style: TextStyle(
                                fontSize: 17.5,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              s.isEs
                                  ? 'Crea escenas rápidas con un toque o mediante etiquetas NFC para accionar varios dispositivos a la vez.'
                                  : 'Create Tap-to-Run or NFC scenes to control multiple devices simultaneously.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: p.textSecondary,
                              ),
                            ),
                            const SizedBox(height: AppTokens.spaceLg),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(180, 46),
                              ),
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => SceneEditorScreen(
                                    fleetController: widget.fleetController,
                                  ),
                                ),
                              ),
                              icon: const Icon(Icons.add_rounded),
                              label: Text(s.createSceneTitle),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(AppTokens.spaceLg),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: AppTokens.spaceMd),
                      itemBuilder: (context, idx) {
                        final sc = filtered[idx];
                        return Container(
                          padding: const EdgeInsets.all(AppTokens.spaceLg),
                          decoration: BoxDecoration(
                            color: p.cardSurface,
                            borderRadius:
                                BorderRadius.circular(AppTokens.radiusLg),
                            border: Border.all(
                              color: p.isDark
                                  ? p.dividerLine
                                  : p.dividerLine.withValues(alpha: 0.55),
                            ),
                            boxShadow: p.cardShadows,
                          ),
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 44,
                                height: 44,
                                padding: const EdgeInsets.all(9),
                                decoration: BoxDecoration(
                                  color: p.brandTintFill,
                                  borderRadius:
                                      BorderRadius.circular(AppTokens.radiusMd),
                                ),
                                child: sc.trigger == SceneTriggerType.nfcTag
                                    ? Image.asset(
                                        p.isDark
                                            ? AppAssets.nfcLogoDark
                                            : AppAssets.nfcLogo,
                                      )
                                    : Icon(
                                        Icons.touch_app_rounded,
                                        color: p.brandPrimary,
                                      ),
                              ),
                              const SizedBox(width: AppTokens.spaceMd),
                              Expanded(
                                child: InkWell(
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => SceneEditorScreen(
                                        fleetController: widget.fleetController,
                                        existingScene: sc,
                                      ),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        sc.name,
                                        style: TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w700,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${sc.trigger.label} • ${sc.actions.length} switch(es)',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: p.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: s.isEs ? 'Eliminar' : 'Delete',
                                onPressed: () =>
                                    widget.fleetController.deleteScene(sc.id),
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  color: p.textSecondary,
                                ),
                              ),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(76, 38),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                ),
                                onPressed: () async {
                                  final log = await widget.fleetController
                                      .executeScene(sc);
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        '${sc.name}: ${log.succeededCount}/${log.totalCount} LAN OK',
                                      ),
                                    ),
                                  );
                                },
                                child: Text(s.isEs ? 'Ejecutar' : 'Run'),
                              ),
                            ],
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

