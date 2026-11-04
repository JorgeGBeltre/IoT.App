import 'package:flutter/material.dart';

import '../../application/controllers/platform_fleet_controller.dart';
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
    this.fleetController,
    this.platformFleetController,
    this.platformDeviceId,
    this.initialType = TimerRepeatType.repeat,
  });

  final String deviceId;
  final SwitchFleetController? fleetController;
  final PlatformFleetController? platformFleetController;
  final String? platformDeviceId;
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

  SwitchDevice? _resolveDevice() {
    final pDev = widget.platformFleetController?.findById(
      widget.platformDeviceId ?? widget.deviceId,
    );
    return widget.fleetController?.findById(widget.deviceId) ??
        pDev?.toSwitchDevice();
  }

  Future<void> _persistTimers(
    SwitchDevice device,
    List<ScheduledTimer> updated, {
    bool showSuccessToast = false,
  }) async {
    final s = UiPreferencesScope.of(context).strings;
    final fc = widget.fleetController;
    if (fc == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.isEs
                ? 'Conéctate a la misma red Wi-Fi del interruptor para sincronizar horarios locales.'
                : 'Connect to the same Wi-Fi network as the switch to sync local schedules.',
          ),
        ),
      );
      return;
    }

    var target = device;
    if (target.hostIp.isEmpty) {
      await fc.discoverAndRefresh();
      target = fc.findById(device.deviceId) ?? device;
    }

    if (target.hostIp.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.isEs
                ? 'El interruptor debe estar accesible en tu red Wi-Fi local para guardar temporizadores autónomos.'
                : 'The switch must be reachable on your local Wi-Fi network to save autonomous timers.',
          ),
        ),
      );
      return;
    }

    final res = await fc.setTimers(target, updated);
    if (!mounted) return;
    res.fold(
      onOk: (_) {
        if (showSuccessToast) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                s.isEs
                    ? 'Programación guardada correctamente.'
                    : 'Schedule saved successfully.',
              ),
            ),
          );
        }
      },
      onErr: (f) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(f.toString())),
      ),
    );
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
    await _persistTimers(device, updated, showSuccessToast: true);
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
    await _persistTimers(device, updated);
  }

  Future<void> _deleteTimer(SwitchDevice device, String timerId) async {
    final updated = device.timers.where((t) => t.id != timerId).toList();
    await _persistTimers(device, updated);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final listenables = <Listenable>[
      if (widget.fleetController != null) widget.fleetController!,
      if (widget.platformFleetController != null)
        widget.platformFleetController!,
    ];

    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) {
        final device = _resolveDevice();
        if (device == null) {
          return Scaffold(
            appBar: AppBar(title: Text(s.scheduleAction)),
            body: Center(
              child: Text(
                s.isEs ? 'Interruptor no disponible.' : 'Switch not found.',
              ),
            ),
          );
        }

        final expressionLabel = switch (_activeType) {
          TimerRepeatType.repeat => s.isEs
              ? 'Expresión Cron UTC (min hora * * días, ej. 30 7 * * 1,2,3,4,5)'
              : '5-Field UTC Cron (min hour * * days, e.g. 30 7 * * 1,2,3,4,5)',
          TimerRepeatType.once => s.isEs
              ? 'Fecha y hora UTC ISO-8601 (AAAA-MM-DDTHH:MM:SSZ)'
              : 'Single-Shot UTC ISO-8601 Timestamp (YYYY-MM-DDTHH:MM:SSZ)',
          TimerRepeatType.duration => s.isEs
              ? 'Intervalo de ciclo en minutos (encendido apagado, ej. 30 15)'
              : 'Loop Interval Minutes (onMin offMin, e.g. 30 15)',
        };

        final activeTypeTitle = switch (_activeType) {
          TimerRepeatType.repeat =>
            s.isEs ? 'Horario recurrente' : 'Recurring Schedule',
          TimerRepeatType.once =>
            s.isEs ? 'Cuenta regresiva / Una sola vez' : 'Single Countdown',
          TimerRepeatType.duration =>
            s.isEs ? 'Ciclo continuo encendido / apagado' : 'Loop / Cycle Timer',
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
                            activeTypeTitle,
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

