import 'package:flutter/material.dart';

import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/local_scene.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';

/// Scene creation and editing screen for local LAN
/// Tap-to-Run and NFC tag multi-switch automations.
class SceneEditorScreen extends StatefulWidget {
  const SceneEditorScreen({
    super.key,
    required this.fleetController,
    this.existingScene,
  });

  final SwitchFleetController fleetController;
  final LocalScene? existingScene;

  @override
  State<SceneEditorScreen> createState() => _SceneEditorScreenState();
}

class _SceneEditorScreenState extends State<SceneEditorScreen> {
  late final TextEditingController _nameCtrl;
  late SceneTriggerType _trigger;
  final Map<String, bool> _selectedSwitchStates = <String, bool>{};

  @override
  void initState() {
    super.initState();
    final existing = widget.existingScene;
    _nameCtrl = TextEditingController(text: existing?.name ?? '');
    _trigger = existing?.trigger ?? SceneTriggerType.tapToRun;
    if (existing != null) {
      for (final a in existing.actions) {
        _selectedSwitchStates[a.deviceId] = a.turnOn;
      }
    } else {
      for (final sw in widget.fleetController.switches) {
        _selectedSwitchStates[sw.deviceId] = true;
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveScene() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a scene name.')),
      );
      return;
    }

    final actions = <SceneSwitchAction>[];
    for (final entry in _selectedSwitchStates.entries) {
      final sw = widget.fleetController.findById(entry.key);
      if (sw != null) {
        actions.add(
          SceneSwitchAction(
            deviceId: sw.deviceId,
            deviceName: sw.name,
            turnOn: entry.value,
          ),
        );
      }
    }

    final scene = LocalScene(
      id: widget.existingScene?.id ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      name: name,
      trigger: _trigger,
      actions: actions,
    );

    await widget.fleetController.upsertScene(scene);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final switches = widget.fleetController.switches;

    return Scaffold(
      appBar: AppBar(title: Text(s.createSceneTitle)),
      body: ListView(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            decoration: BoxDecoration(
              color: p.cardSurface,
              borderRadius: BorderRadius.circular(AppTokens.radiusLg),
              border: Border.all(color: p.dividerLine),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                TextField(
                  controller: _nameCtrl,
                  decoration: InputDecoration(
                    labelText: s.isEs
                        ? 'Nombre de la escena (Ej. Salir de casa)'
                        : 'Scene Name (e.g. Leave Home)',
                  ),
                ),
                const SizedBox(height: AppTokens.spaceLg),
                Text(
                  s.isEs ? 'Disparador (Si...)' : 'Trigger (If...)',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                SegmentedButton<SceneTriggerType>(
                  segments: <ButtonSegment<SceneTriggerType>>[
                    ButtonSegment<SceneTriggerType>(
                      value: SceneTriggerType.tapToRun,
                      icon: const Icon(Icons.touch_app_rounded, size: 18),
                      label: Text(
                        s.isEs ? 'Tocar para ejecutar' : 'Tap-to-Run',
                      ),
                    ),
                    ButtonSegment<SceneTriggerType>(
                      value: SceneTriggerType.nfcTag,
                      icon: Image.asset(
                        p.isDark ? AppAssets.nfcLogoDark : AppAssets.nfcLogo,
                        width: 18,
                        height: 18,
                      ),
                      label: Text(s.isEs ? 'Etiqueta NFC' : 'NFC Tag'),
                    ),
                  ],
                  selected: <SceneTriggerType>{_trigger},
                  onSelectionChanged: (sel) =>
                      setState(() => _trigger = sel.first),
                ),
                if (_trigger == SceneTriggerType.nfcTag) ...<Widget>[
                  const SizedBox(height: AppTokens.spaceSm),
                  Text(
                    s.isEs
                        ? 'Modo lectura en primer plano: acerca la etiqueta NFC con la aplicación abierta para ejecutar la escena en red local.'
                        : 'Foreground scan mode: tap the NFC tag while the app is open to run this scene on your local network.',
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceLg),
          Text(
            s.isEs
                ? 'Acciones a ejecutar (Entonces...)'
                : 'Actions to run (Then...)',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          if (switches.isEmpty)
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceXl),
              decoration: BoxDecoration(
                color: p.cardSurface,
                borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                border: Border.all(color: p.dividerLine),
              ),
              child: Text(
                s.isEs
                    ? 'Vincula al menos un interruptor primero para añadir acciones a la escena.'
                    : 'Pair at least one switch first to attach scene actions.',
                textAlign: TextAlign.center,
                style: TextStyle(color: p.textSecondary),
              ),
            )
          else
            for (final sw in switches) ...<Widget>[
              Container(
                margin: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  border: Border.all(color: p.dividerLine),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  clipBehavior: Clip.antiAlias,
                  child: CheckboxListTile(
                    value: _selectedSwitchStates.containsKey(sw.deviceId),
                    onChanged: (checked) {
                      setState(() {
                        if (checked ?? false) {
                          _selectedSwitchStates[sw.deviceId] = true;
                        } else {
                          _selectedSwitchStates.remove(sw.deviceId);
                        }
                      });
                    },
                    title: Text(
                      sw.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: _selectedSwitchStates.containsKey(sw.deviceId)
                        ? Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: () {
                                setState(() {
                                  _selectedSwitchStates[sw.deviceId] =
                                      !(_selectedSwitchStates[sw.deviceId] ??
                                          true);
                                });
                              },
                              icon: Icon(
                                (_selectedSwitchStates[sw.deviceId] ?? true)
                                    ? Icons.power_rounded
                                    : Icons.power_off_rounded,
                                size: 16,
                              ),
                              label: Text(
                                (_selectedSwitchStates[sw.deviceId] ?? true)
                                    ? s.relayOnLabel
                                    : s.relayOffLabel,
                              ),
                            ),
                          )
                        : Text('ID ${sw.deviceId}'),
                  ),
                ),
              ),
            ],
          const SizedBox(height: AppTokens.spaceXl),
          FilledButton(
            onPressed: _saveScene,
            child: Text(s.isEs ? 'Guardar escena' : 'Save Scene'),
          ),
        ],
      ),
    );
  }
}

