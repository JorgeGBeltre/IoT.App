import 'package:flutter/material.dart';

import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/switch_device.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';

/// Schedule, countdown, and loop timer management screen.
class ScheduleTimerScreen extends StatefulWidget {
  const ScheduleTimerScreen({
    super.key,
    required this.deviceId,
    required this.fleetController,
    this.initialType = TimerRepeatType.repeat,
  });

  final String deviceId;
  final SwitchFleetController fleetController;
  final TimerRepeatType initialType;

  @override
  State<ScheduleTimerScreen> createState() => _ScheduleTimerScreenState();
}

class _ScheduleTimerScreenState extends State<ScheduleTimerScreen> {
  late TimerRepeatType _activeType;
  late final TextEditingController _expressionCtrl;
  bool _targetTurnOn = true;

  @override
  void initState() {
    super.initState();
    _activeType = widget.initialType;
    _expressionCtrl = TextEditingController(
      text: _defaultExpressionFor(_activeType),
    );
  }

  @override
  void dispose() {
    _expressionCtrl.dispose();
    super.dispose();
  }

  String _defaultExpressionFor(TimerRepeatType type) {
    return switch (type) {
      TimerRepeatType.repeat => '30 7 * * 1,2,3,4,5',
      TimerRepeatType.once =>
        DateTime.now().toUtc().add(const Duration(minutes: 30)).toIso8601String(),
      TimerRepeatType.duration => '30 15',
    };
  }

  void _selectType(TimerRepeatType next) {
    setState(() {
      _activeType = next;
      _expressionCtrl.text = _defaultExpressionFor(next);
    });
  }

  Future<void> _addTimer(SwitchDevice device) async {
    final expr = _expressionCtrl.text.trim();
    if (expr.isEmpty || device.timers.length >= 8) return;

    final nextTimer = ScheduledTimer(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      enabled: true,
      type: _activeType,
      atExpression: expr,
      targetSwitchOn: _targetTurnOn,
    );

    final updated = <ScheduledTimer>[...device.timers, nextTimer];
    final res = await widget.fleetController.setTimers(device, updated);
    if (!mounted) return;
    res.fold(
      onOk: (_) => ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Horario guardado correctamente.')),
      ),
      onErr: (f) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(f.toString())),
      ),
    );
  }

  Future<void> _toggleTimerEnabled(
    SwitchDevice device,
    ScheduledTimer item,
  ) async {
    final updated = device.timers.map((t) {
      if (t.id != item.id) return t;
      return ScheduledTimer(
        id: t.id,
        enabled: !t.enabled,
        type: t.type,
        atExpression: t.atExpression,
        targetSwitchOn: t.targetSwitchOn,
      );
    }).toList();
    await widget.fleetController.setTimers(device, updated);
  }

  Future<void> _deleteTimer(SwitchDevice device, String timerId) async {
    final updated = device.timers.where((t) => t.id != timerId).toList();
    await widget.fleetController.setTimers(device, updated);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return ListenableBuilder(
      listenable: widget.fleetController,
      builder: (context, _) {
        final device = widget.fleetController.findById(widget.deviceId);
        if (device == null) {
          return Scaffold(
            appBar: AppBar(title: Text(s.scheduleAction)),
            body: const Center(child: Text('Switch not found.')),
          );
        }

        final expressionLabel = switch (_activeType) {
          TimerRepeatType.repeat =>
            '5-Field UTC Cron (min hour * * days, e.g. 30 7 * * 1,2,3,4,5)',
          TimerRepeatType.once =>
            'Single-Shot UTC ISO-8601 Timestamp (YYYY-MM-DDTHH:MM:SSZ)',
          TimerRepeatType.duration =>
            'Loop Interval Minutes (onMin offMin, e.g. 30 15)',
        };

        return Scaffold(
          appBar: AppBar(
            title: Text(
              '${s.scheduleAction} (${device.timers.length}/8)',
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            children: <Widget>[
              // 1. 3-Mode Selector (`Programación`, `Temporizador`, `Temporizador de bucle`)
              SegmentedButton<TimerRepeatType>(
                segments: <ButtonSegment<TimerRepeatType>>[
                  ButtonSegment<TimerRepeatType>(
                    value: TimerRepeatType.repeat,
                    label: Text(s.scheduleAction),
                  ),
                  ButtonSegment<TimerRepeatType>(
                    value: TimerRepeatType.once,
                    label: Text(s.timerAction),
                  ),
                  ButtonSegment<TimerRepeatType>(
                    value: TimerRepeatType.duration,
                    label: Text(s.loopTimerAction),
                  ),
                ],
                selected: <TimerRepeatType>{_activeType},
                onSelectionChanged: (sel) => _selectType(sel.first),
              ),
              const SizedBox(height: AppTokens.spaceLg),

              // 2. Add New Autonomous UTC Timer Card
              Container(
                padding: const EdgeInsets.all(AppTokens.spaceLg),
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  border: Border.all(
                    color: p.isDark
                        ? p.dividerLine
                        : p.dividerLine.withValues(alpha: 0.55),
                  ),
                  boxShadow: p.cardShadows,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Image.asset(AppAssets.uiid32Cycle, width: 24, height: 24),
                        const SizedBox(width: AppTokens.spaceSm),
                        Expanded(
                          child: Text(
                            _activeType.label,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    TextField(
                      controller: _expressionCtrl,
                      decoration: InputDecoration(labelText: expressionLabel),
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                    Material(
                      type: MaterialType.transparency,
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          _targetTurnOn ? s.relayOnLabel : s.relayOffLabel,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: _targetTurnOn
                                ? p.brandPrimary
                                : p.textSecondary,
                          ),
                        ),
                        subtitle: Text(
                          s.isEs
                              ? 'Acción ejecutada autónomamente en el relé'
                              : 'Autonomous action executed on switch relay',
                        ),
                        value: _targetTurnOn,
                        onChanged: (v) => setState(() => _targetTurnOn = v),
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                    FilledButton.icon(
                      onPressed: device.timers.length >= 8
                          ? null
                          : () => _addTimer(device),
                      icon: const Icon(Icons.add_alarm_rounded),
                      label: Text(
                        device.timers.length >= 8
                            ? (s.isEs ? 'Límite de 8 alcanzado' : '8/8 Slots Full')
                            : (s.isEs
                                ? 'Guardar programación'
                                : 'Save Schedule'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.spaceLg),

              // 3. Existing Synced Timers List
              Text(
                s.isEs
                    ? 'Temporizadores configurados (${device.timers.length}/8)'
                    : 'Configured Timers (${device.timers.length}/8)',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: AppTokens.spaceSm),
              if (device.timers.isEmpty)
                Container(
                  padding: const EdgeInsets.all(AppTokens.spaceXl),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                    border: Border.all(color: p.dividerLine),
                  ),
                  child: Text(
                    s.isEs
                        ? 'Este interruptor no tiene temporizadores UTC activos.'
                        : 'No autonomous UTC timers configured on this switch.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: p.textSecondary),
                  ),
                )
              else
                for (final t in device.timers) ...<Widget>[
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
                      child: ListTile(
                        leading: Image.asset(
                          AppAssets.uiid32Cycle,
                          width: 28,
                          height: 28,
                        ),
                        title: Text(
                          t.atExpression,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          '${t.type.wireValue.toUpperCase()} -> ${t.targetSwitchOn ? "ON" : "OFF"}',
                          style:
                              TextStyle(fontSize: 12, color: p.textSecondary),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Switch(
                              value: t.enabled,
                              onChanged: (_) => _toggleTimerEnabled(device, t),
                            ),
                            IconButton(
                              onPressed: () => _deleteTimer(device, t.id),
                              icon: Icon(
                                Icons.delete_outline_rounded,
                                color: p.statusDanger,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
            ],
          ),
        );
      },
    );
  }
}

