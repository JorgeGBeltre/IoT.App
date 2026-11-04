import 'dart:async';

import 'package:flutter/material.dart';

import '../../application/controllers/platform_fleet_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../core/result/result.dart';
import '../../domain/entities/platform_device.dart';
import '../../domain/entities/switch_device.dart';
import '../l10n/app_strings.dart';
import '../l10n/presentation_labels.dart';
import '../theme/app_tokens.dart';

/// Stateless delegator routing each timer family to its own dedicated screen
/// so Schedule (`Programación`), Countdown (`Temporizador`), and Loop (`Ciclo`)
/// are never mixed in the same menu.
class ScheduleTimerScreen extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return switch (initialType) {
      TimerRepeatType.repeat => SwitchScheduleScreen(
          deviceId: deviceId,
          fleetController: fleetController,
          platformFleetController: platformFleetController,
          platformDeviceId: platformDeviceId,
        ),
      TimerRepeatType.once => SwitchCountdownScreen(
          deviceId: deviceId,
          fleetController: fleetController,
          platformFleetController: platformFleetController,
          platformDeviceId: platformDeviceId,
        ),
      TimerRepeatType.duration => SwitchLoopTimerScreen(
          deviceId: deviceId,
          fleetController: fleetController,
          platformFleetController: platformFleetController,
          platformDeviceId: platformDeviceId,
        ),
    };
  }
}

/// Dedicated Schedule (`Programación`) screen — exclusively manages recurring
/// and single-occurrence time-of-day schedules (`TimerRepeatType.repeat`).
class SwitchScheduleScreen extends StatefulWidget {
  const SwitchScheduleScreen({
    super.key,
    required this.deviceId,
    this.fleetController,
    this.platformFleetController,
    this.platformDeviceId,
  });

  final String deviceId;
  final SwitchFleetController? fleetController;
  final PlatformFleetController? platformFleetController;
  final String? platformDeviceId;

  @override
  State<SwitchScheduleScreen> createState() => _SwitchScheduleScreenState();
}

class _SwitchScheduleScreenState extends State<SwitchScheduleScreen> {
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _syncInitialTimers();
  }

  void _syncInitialTimers() {
    final pfc = widget.platformFleetController;
    final pDev = pfc?.findById(widget.platformDeviceId ?? widget.deviceId);
    if (pfc != null && pDev != null) {
      unawaited(pfc.loadDeviceTimers(pDev));
    }
  }

  Future<void> _openEditorSheet(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev, {
    ScheduledTimer? existing,
  }) async {
    final channelCount =
        (platformDev?.channelCount ?? device.channelCount).clamp(1, 16);
    final isMulti = channelCount > 1;
    final initialLocal = existing?.toLocalSchedule();

    var selectedHour = initialLocal?.hourLocal ?? 7;
    var selectedMinute = initialLocal?.minuteLocal ?? 30;
    var weekdaysMask = initialLocal?.weekdaysLocal ?? 0x3E;
    var turnOn = existing?.targetSwitchOn ?? true;
    var targetChannel = existing?.channel ?? (isMulti ? 0 : 1);

    final result = await showModalBottomSheet<ScheduledTimer>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final p = sheetCtx.palette;
        final s = UiPreferencesScope.of(sheetCtx).strings;
        const dayLettersEs = <String>['D', 'L', 'M', 'X', 'J', 'V', 'S'];
        const dayLettersEn = <String>['S', 'M', 'T', 'W', 'T', 'F', 'S'];
        final dayLetters = s.isEs ? dayLettersEs : dayLettersEn;

        return StatefulBuilder(
          builder: (sheetCtx, setModalState) {
            final hh = selectedHour.toString().padLeft(2, '0');
            final mm = selectedMinute.toString().padLeft(2, '0');

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(sheetCtx).viewInsets.bottom,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(
                  AppTokens.spaceLg,
                  AppTokens.spaceMd,
                  AppTokens.spaceLg,
                  AppTokens.spaceXl,
                ),
                child: SafeArea(
                  top: false,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: p.dividerLine,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceMd),
                        Text(
                          existing != null
                              ? (s.isEs ? 'Editar horario' : 'Edit Schedule')
                              : (s.isEs ? 'Nuevo horario' : 'New Schedule'),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceMd),

                        // Selector de hora local (Toque para reloj del sistema o ajuste rápido)
                        Container(
                          padding: const EdgeInsets.all(AppTokens.spaceMd),
                          decoration: BoxDecoration(
                            color: p.elevatedInput,
                            borderRadius:
                                BorderRadius.circular(AppTokens.radiusLg),
                          ),
                          child: Column(
                            children: <Widget>[
                              InkWell(
                                key: const Key('schedule_open_time_picker_btn'),
                                borderRadius:
                                    BorderRadius.circular(AppTokens.radiusMd),
                                onTap: () async {
                                  final picked = await showTimePicker(
                                    context: sheetCtx,
                                    initialTime: TimeOfDay(
                                      hour: selectedHour,
                                      minute: selectedMinute,
                                    ),
                                  );
                                  if (picked != null) {
                                    setModalState(() {
                                      selectedHour = picked.hour;
                                      selectedMinute = picked.minute;
                                    });
                                  }
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                    horizontal: 12,
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: <Widget>[
                                      Icon(
                                        Icons.schedule_rounded,
                                        color: p.brandPrimary,
                                        size: 24,
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        '$hh:$mm',
                                        style: TextStyle(
                                          fontSize: 36,
                                          fontWeight: FontWeight.w800,
                                          fontFamily: AppTokens.fontNumbers,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: <Widget>[
                                  _CompactNumberStepper(
                                    label: s.isEs ? 'Hora' : 'Hour',
                                    value: selectedHour,
                                    min: 0,
                                    max: 23,
                                    wrapAround: true,
                                    decrementKey:
                                        const Key('schedule_hour_dec_btn'),
                                    incrementKey:
                                        const Key('schedule_hour_inc_btn'),
                                    onChanged: (v) =>
                                        setModalState(() => selectedHour = v),
                                  ),
                                  _CompactNumberStepper(
                                    label: s.isEs ? 'Minuto' : 'Minute',
                                    value: selectedMinute,
                                    min: 0,
                                    max: 59,
                                    step: 5,
                                    wrapAround: true,
                                    decrementKey:
                                        const Key('schedule_min_dec_btn'),
                                    incrementKey:
                                        const Key('schedule_min_inc_btn'),
                                    onChanged: (v) =>
                                        setModalState(() => selectedMinute = v),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceLg),

                        // Repetición por días de la semana
                        Text(
                          s.isEs ? 'Repetir' : 'Repeat',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: <Widget>[
                            ChoiceChip(
                              label: Text(s.isEs ? 'Una sola vez' : 'Once'),
                              selected: weekdaysMask == 0,
                              onSelected: (_) =>
                                  setModalState(() => weekdaysMask = 0),
                            ),
                            ChoiceChip(
                              label:
                                  Text(s.isEs ? 'Todos los días' : 'Every day'),
                              selected: weekdaysMask == 0x7F,
                              onSelected: (_) =>
                                  setModalState(() => weekdaysMask = 0x7F),
                            ),
                            ChoiceChip(
                              label: Text(s.isEs ? 'Lun a Vie' : 'Weekdays'),
                              selected: weekdaysMask == 0x3E,
                              onSelected: (_) =>
                                  setModalState(() => weekdaysMask = 0x3E),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: List<Widget>.generate(7, (bit) {
                            final active = (weekdaysMask & (1 << bit)) != 0;
                            return InkWell(
                              key: Key('schedule_weekday_$bit'),
                              borderRadius: BorderRadius.circular(20),
                              onTap: () => setModalState(() {
                                weekdaysMask ^= (1 << bit);
                              }),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                width: 38,
                                height: 38,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: active
                                      ? p.brandPrimary
                                      : p.elevatedInput,
                                ),
                                child: Text(
                                  dayLetters[bit],
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: active
                                        ? Colors.white
                                        : p.textSecondary,
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                        const SizedBox(height: AppTokens.spaceLg),

                        // Acción Encender / Apagar
                        _SwitchActionSelector(
                          isEs: s.isEs,
                          turnOn: turnOn,
                          onChanged: (v) => setModalState(() => turnOn = v),
                        ),

                        if (isMulti) ...<Widget>[
                          const SizedBox(height: AppTokens.spaceLg),
                          _ChannelTargetSelector(
                            isEs: s.isEs,
                            channelCount: channelCount,
                            selectedChannel: targetChannel,
                            onChanged: (ch) =>
                                setModalState(() => targetChannel = ch),
                          ),
                        ],
                        const SizedBox(height: AppTokens.spaceXl),

                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const Key('schedule_save_btn'),
                            onPressed: () {
                              final id = existing?.id ??
                                  'sch_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
                              final built = ScheduledTimer.fromLocalSchedule(
                                id: id,
                                enabled: true,
                                channel: isMulti ? targetChannel : 1,
                                localHour: selectedHour,
                                localMinute: selectedMinute,
                                localWeekdaysMask: weekdaysMask,
                                turnOn: turnOn,
                              );
                              Navigator.of(sheetCtx).pop(built);
                            },
                            icon: const Icon(Icons.check_rounded),
                            label: Text(
                              s.isEs ? 'Guardar horario' : 'Save Schedule',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    if (result == null || !mounted) return;
    final nextList = existing != null
        ? device.timers.map((t) => t.id == existing.id ? result : t).toList()
        : <ScheduledTimer>[...device.timers, result];
    await _saveTimers(device, platformDev, nextList, notifySaved: true);
  }

  Future<void> _saveTimers(
    SwitchDevice device,
    PlatformDevice? platformDev,
    List<ScheduledTimer> nextTimers, {
    bool notifySaved = false,
  }) async {
    setState(() => _saving = true);
    final uiPrefs = UiPreferencesScope.of(context);
    final s = uiPrefs.strings;
    final lang = uiPrefs.language;
    try {
      Result<Object?> res;
      if (platformDev != null && widget.platformFleetController != null) {
        res = await widget.platformFleetController!
            .saveDeviceTimers(platformDev, nextTimers);
      } else if (widget.fleetController != null) {
        res = await widget.fleetController!.setTimers(device, nextTimers);
      } else {
        return;
      }

      if (!mounted) return;
      res.fold(
        onOk: (_) {
          if (notifySaved) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  s.isEs
                      ? 'Horario guardado y sincronizado con el interruptor.'
                      : 'Schedule saved and synced with the switch.',
                ),
              ),
            );
          }
        },
        onErr: (f) => ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              PresentationLabels.sanitizeUserFacingError(
                f.toString(),
                language: lang,
              ),
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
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
        final resolved = _resolveSwitchContext(
          deviceId: widget.deviceId,
          platformDeviceId: widget.platformDeviceId,
          fleetController: widget.fleetController,
          platformFleetController: widget.platformFleetController,
        );
        final device = resolved.device;
        final platformDev = resolved.platformDev;

        if (device == null) {
          return Scaffold(
            backgroundColor: p.pageBg,
            appBar: AppBar(title: Text(s.scheduleAction)),
            body: Center(
              child: Text(
                s.isEs ? 'Interruptor no disponible.' : 'Switch not found.',
              ),
            ),
          );
        }

        final schedules = device.timers
            .where((t) => t.type == TimerRepeatType.repeat)
            .toList();
        final totalSlots = device.timers.length;
        final channelCount =
            (platformDev?.channelCount ?? device.channelCount).clamp(1, 16);

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(
            title: Text(s.scheduleAction),
            actions: <Widget>[
              Padding(
                padding: const EdgeInsets.only(right: AppTokens.spaceMd),
                child: Center(
                  child: _SlotCounterPill(used: totalSlots),
                ),
              ),
            ],
          ),
          bottomNavigationBar: SafeArea(
            minimum: const EdgeInsets.fromLTRB(
              AppTokens.spaceLg,
              AppTokens.spaceSm,
              AppTokens.spaceLg,
              AppTokens.spaceLg,
            ),
            child: FilledButton.icon(
              key: const Key('schedule_add_btn'),
              onPressed: (_saving || totalSlots >= 8)
                  ? null
                  : () => _openEditorSheet(context, device, platformDev),
              icon: const Icon(Icons.add_alarm_rounded),
              label: Text(
                totalSlots >= 8
                    ? (s.isEs
                        ? 'Límite de 8 temporizadores alcanzado'
                        : '8/8 timer limit reached')
                    : (s.isEs ? 'Agregar horario' : 'Add Schedule'),
              ),
            ),
          ),
          body: schedules.isEmpty
              ? _ModeEmptyState(
                  icon: Icons.calendar_month_rounded,
                  title: s.isEs
                      ? 'Sin horarios programados'
                      : 'No schedules configured',
                  description: s.isEs
                      ? 'Programa horas exactas y días de la semana para encender o apagar este interruptor automáticamente.'
                      : 'Set exact times and weekdays to turn this switch ON or OFF automatically.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(AppTokens.spaceLg),
                  itemCount: schedules.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: AppTokens.spaceSm),
                  itemBuilder: (context, idx) {
                    final item = schedules[idx];
                    return _TimerEntryCard(
                      key: Key('schedule_item_${item.id}'),
                      icon: Icons.calendar_month_rounded,
                      title: item.humanTitle(isEs: s.isEs),
                      subtitle: item.humanSubtitle(
                        isEs: s.isEs,
                        channelCount: channelCount,
                      ),
                      actionLabel: item.targetSwitchOn
                          ? (s.isEs ? 'ENCENDER' : 'ON')
                          : (s.isEs ? 'APAGAR' : 'OFF'),
                      actionPositive: item.targetSwitchOn,
                      enabled: item.enabled,
                      busy: _saving,
                      onTap: () => _openEditorSheet(
                        context,
                        device,
                        platformDev,
                        existing: item,
                      ),
                      onToggle: (next) {
                        final updated = device.timers
                            .map((t) => t.id == item.id
                                ? t.copyWith(enabled: next)
                                : t)
                            .toList();
                        _saveTimers(device, platformDev, updated);
                      },
                      onDelete: () {
                        final updated = device.timers
                            .where((t) => t.id != item.id)
                            .toList();
                        _saveTimers(device, platformDev, updated);
                      },
                    );
                  },
                ),
        );
      },
    );
  }
}

/// Dedicated Countdown (`Temporizador`) screen — exclusively manages one-shot
/// countdown timers (`TimerRepeatType.once`).
class SwitchCountdownScreen extends StatefulWidget {
  const SwitchCountdownScreen({
    super.key,
    required this.deviceId,
    this.fleetController,
    this.platformFleetController,
    this.platformDeviceId,
  });

  final String deviceId;
  final SwitchFleetController? fleetController;
  final PlatformFleetController? platformFleetController;
  final String? platformDeviceId;

  @override
  State<SwitchCountdownScreen> createState() => _SwitchCountdownScreenState();
}

class _SwitchCountdownScreenState extends State<SwitchCountdownScreen> {
  Timer? _liveTicker;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final pfc = widget.platformFleetController;
    final pDev = pfc?.findById(widget.platformDeviceId ?? widget.deviceId);
    if (pfc != null && pDev != null) {
      unawaited(pfc.loadDeviceTimers(pDev));
    }
    _liveTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _liveTicker?.cancel();
    super.dispose();
  }

  Future<void> _openEditorSheet(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev, {
    ScheduledTimer? existing,
  }) async {
    final channelCount =
        (platformDev?.channelCount ?? device.channelCount).clamp(1, 16);
    final isMulti = channelCount > 1;
    final nowEpoch = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final initialRem = existing != null && existing.targetEpochSec > nowEpoch
        ? existing.targetEpochSec - nowEpoch
        : 15 * 60;

    var hours = initialRem ~/ 3600;
    var minutes = (initialRem % 3600) ~/ 60;
    var seconds = initialRem % 60;
    var turnOn = existing?.targetSwitchOn ?? false;
    var targetChannel = existing?.channel ?? (isMulti ? 0 : 1);

    const presetsSec = <({String es, String en, int sec})>[
      (es: '1 min', en: '1 min', sec: 60),
      (es: '5 min', en: '5 min', sec: 5 * 60),
      (es: '15 min', en: '15 min', sec: 15 * 60),
      (es: '30 min', en: '30 min', sec: 30 * 60),
      (es: '1 h', en: '1 h', sec: 3600),
      (es: '2 h', en: '2 h', sec: 2 * 3600),
    ];

    final result = await showModalBottomSheet<ScheduledTimer>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final p = sheetCtx.palette;
        final s = UiPreferencesScope.of(sheetCtx).strings;

        return StatefulBuilder(
          builder: (sheetCtx, setModalState) {
            final totalSec = hours * 3600 + minutes * 60 + seconds;
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(sheetCtx).viewInsets.bottom,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(
                  AppTokens.spaceLg,
                  AppTokens.spaceMd,
                  AppTokens.spaceLg,
                  AppTokens.spaceXl,
                ),
                child: SafeArea(
                  top: false,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: p.dividerLine,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceMd),
                        Text(
                          existing != null
                              ? (s.isEs
                                  ? 'Editar temporizador'
                                  : 'Edit Countdown')
                              : (s.isEs
                                  ? 'Nuevo temporizador'
                                  : 'New Countdown'),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceMd),

                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: presetsSec.map((pr) {
                            final selected = totalSec == pr.sec;
                            return ChoiceChip(
                              key: Key('countdown_preset_${pr.sec}'),
                              label: Text(s.isEs ? pr.es : pr.en),
                              selected: selected,
                              onSelected: (_) => setModalState(() {
                                hours = pr.sec ~/ 3600;
                                minutes = (pr.sec % 3600) ~/ 60;
                                seconds = 0;
                              }),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: AppTokens.spaceMd),

                        Container(
                          padding: const EdgeInsets.all(AppTokens.spaceMd),
                          decoration: BoxDecoration(
                            color: p.elevatedInput,
                            borderRadius:
                                BorderRadius.circular(AppTokens.radiusLg),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: <Widget>[
                              _CompactNumberStepper(
                                label: s.isEs ? 'Horas' : 'Hours',
                                value: hours,
                                min: 0,
                                max: 48,
                                onChanged: (v) =>
                                    setModalState(() => hours = v),
                              ),
                              _CompactNumberStepper(
                                label: s.isEs ? 'Minutos' : 'Minutes',
                                value: minutes,
                                min: 0,
                                max: 59,
                                wrapAround: true,
                                onChanged: (v) =>
                                    setModalState(() => minutes = v),
                              ),
                              _CompactNumberStepper(
                                label: s.isEs ? 'Segundos' : 'Seconds',
                                value: seconds,
                                min: 0,
                                max: 59,
                                step: 5,
                                wrapAround: true,
                                onChanged: (v) =>
                                    setModalState(() => seconds = v),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceLg),

                        _SwitchActionSelector(
                          isEs: s.isEs,
                          turnOn: turnOn,
                          onChanged: (v) => setModalState(() => turnOn = v),
                        ),

                        if (isMulti) ...<Widget>[
                          const SizedBox(height: AppTokens.spaceLg),
                          _ChannelTargetSelector(
                            isEs: s.isEs,
                            channelCount: channelCount,
                            selectedChannel: targetChannel,
                            onChanged: (ch) =>
                                setModalState(() => targetChannel = ch),
                          ),
                        ],
                        const SizedBox(height: AppTokens.spaceXl),

                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const Key('countdown_save_btn'),
                            onPressed: totalSec < 5
                                ? null
                                : () {
                                    final id = existing?.id ??
                                        'cd_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
                                    final targetAt = (DateTime.now()
                                                .toUtc()
                                                .millisecondsSinceEpoch ~/
                                            1000) +
                                        totalSec;
                                    Navigator.of(sheetCtx).pop(
                                      ScheduledTimer.countdown(
                                        id: id,
                                        enabled: true,
                                        channel: isMulti ? targetChannel : 1,
                                        targetEpochSec: targetAt,
                                        turnOn: turnOn,
                                      ),
                                    );
                                  },
                            icon: const Icon(Icons.timer_outlined),
                            label: Text(
                              s.isEs
                                  ? 'Iniciar temporizador'
                                  : 'Start Countdown',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    if (result == null || !mounted) return;
    final nextList = existing != null
        ? device.timers.map((t) => t.id == existing.id ? result : t).toList()
        : <ScheduledTimer>[...device.timers, result];
    await _saveTimers(device, platformDev, nextList, notifySaved: true);
  }

  Future<void> _saveTimers(
    SwitchDevice device,
    PlatformDevice? platformDev,
    List<ScheduledTimer> nextTimers, {
    bool notifySaved = false,
  }) async {
    setState(() => _saving = true);
    final uiPrefs = UiPreferencesScope.of(context);
    final s = uiPrefs.strings;
    final lang = uiPrefs.language;
    try {
      Result<Object?> res;
      if (platformDev != null && widget.platformFleetController != null) {
        res = await widget.platformFleetController!
            .saveDeviceTimers(platformDev, nextTimers);
      } else if (widget.fleetController != null) {
        res = await widget.fleetController!.setTimers(device, nextTimers);
      } else {
        return;
      }

      if (!mounted) return;
      res.fold(
        onOk: (_) {
          if (notifySaved) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  s.isEs
                      ? 'Temporizador activado correctamente.'
                      : 'Countdown timer started.',
                ),
              ),
            );
          }
        },
        onErr: (f) => ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              PresentationLabels.sanitizeUserFacingError(
                f.toString(),
                language: lang,
              ),
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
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
        final resolved = _resolveSwitchContext(
          deviceId: widget.deviceId,
          platformDeviceId: widget.platformDeviceId,
          fleetController: widget.fleetController,
          platformFleetController: widget.platformFleetController,
        );
        final device = resolved.device;
        final platformDev = resolved.platformDev;

        if (device == null) {
          return Scaffold(
            backgroundColor: p.pageBg,
            appBar: AppBar(title: Text(s.timerAction)),
            body: Center(
              child: Text(
                s.isEs ? 'Interruptor no disponible.' : 'Switch not found.',
              ),
            ),
          );
        }

        final countdowns = device.timers
            .where((t) => t.type == TimerRepeatType.once)
            .toList();
        final totalSlots = device.timers.length;
        final channelCount =
            (platformDev?.channelCount ?? device.channelCount).clamp(1, 16);

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(
            title: Text(s.timerAction),
            actions: <Widget>[
              Padding(
                padding: const EdgeInsets.only(right: AppTokens.spaceMd),
                child: Center(child: _SlotCounterPill(used: totalSlots)),
              ),
            ],
          ),
          bottomNavigationBar: SafeArea(
            minimum: const EdgeInsets.fromLTRB(
              AppTokens.spaceLg,
              AppTokens.spaceSm,
              AppTokens.spaceLg,
              AppTokens.spaceLg,
            ),
            child: FilledButton.icon(
              key: const Key('countdown_add_btn'),
              onPressed: (_saving || totalSlots >= 8)
                  ? null
                  : () => _openEditorSheet(context, device, platformDev),
              icon: const Icon(Icons.timer_outlined),
              label: Text(
                totalSlots >= 8
                    ? (s.isEs
                        ? 'Límite de 8 temporizadores alcanzado'
                        : '8/8 timer limit reached')
                    : (s.isEs ? 'Agregar temporizador' : 'Add Countdown'),
              ),
            ),
          ),
          body: countdowns.isEmpty
              ? _ModeEmptyState(
                  icon: Icons.access_time_rounded,
                  title: s.isEs
                      ? 'Sin cuentas regresivas activas'
                      : 'No active countdowns',
                  description: s.isEs
                      ? 'Configura un tiempo de espera para apagar o encender el interruptor una sola vez.'
                      : 'Set a countdown duration to switch the relay ON or OFF once.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(AppTokens.spaceLg),
                  itemCount: countdowns.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: AppTokens.spaceSm),
                  itemBuilder: (context, idx) {
                    final item = countdowns[idx];
                    return _TimerEntryCard(
                      key: Key('countdown_item_${item.id}'),
                      icon: Icons.access_time_rounded,
                      title: item.humanTitle(isEs: s.isEs),
                      subtitle: item.humanSubtitle(
                        isEs: s.isEs,
                        channelCount: channelCount,
                      ),
                      actionLabel: item.targetSwitchOn
                          ? (s.isEs ? 'ENCENDER' : 'ON')
                          : (s.isEs ? 'APAGAR' : 'OFF'),
                      actionPositive: item.targetSwitchOn,
                      enabled: item.enabled,
                      busy: _saving,
                      onTap: () => _openEditorSheet(
                        context,
                        device,
                        platformDev,
                        existing: item,
                      ),
                      onToggle: (next) {
                        final nowSec =
                            DateTime.now().toUtc().millisecondsSinceEpoch ~/
                                1000;
                        final nextAt =
                            (next && item.targetEpochSec <= nowSec)
                                ? nowSec + 15 * 60
                                : item.targetEpochSec;
                        final updated = device.timers
                            .map((t) => t.id == item.id
                                ? t.copyWith(
                                    enabled: next,
                                    targetEpochSec: nextAt,
                                  )
                                : t)
                            .toList();
                        _saveTimers(device, platformDev, updated);
                      },
                      onDelete: () {
                        final updated = device.timers
                            .where((t) => t.id != item.id)
                            .toList();
                        _saveTimers(device, platformDev, updated);
                      },
                    );
                  },
                ),
        );
      },
    );
  }
}

/// Dedicated Loop (`Ciclo`) screen — exclusively manages repeating ON/OFF
/// interval loops (`TimerRepeatType.duration`).
class SwitchLoopTimerScreen extends StatefulWidget {
  const SwitchLoopTimerScreen({
    super.key,
    required this.deviceId,
    this.fleetController,
    this.platformFleetController,
    this.platformDeviceId,
  });

  final String deviceId;
  final SwitchFleetController? fleetController;
  final PlatformFleetController? platformFleetController;
  final String? platformDeviceId;

  @override
  State<SwitchLoopTimerScreen> createState() => _SwitchLoopTimerScreenState();
}

class _SwitchLoopTimerScreenState extends State<SwitchLoopTimerScreen> {
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final pfc = widget.platformFleetController;
    final pDev = pfc?.findById(widget.platformDeviceId ?? widget.deviceId);
    if (pfc != null && pDev != null) {
      unawaited(pfc.loadDeviceTimers(pDev));
    }
  }

  Future<void> _openEditorSheet(
    BuildContext context,
    SwitchDevice device,
    PlatformDevice? platformDev, {
    ScheduledTimer? existing,
  }) async {
    final channelCount =
        (platformDev?.channelCount ?? device.channelCount).clamp(1, 16);
    final isMulti = channelCount > 1;
    final initialOn = existing?.cycleOnDurationSec ?? 30 * 60;
    final initialOff = existing?.cycleOffDurationSec ?? 15 * 60;

    var onMin = initialOn ~/ 60;
    var onSec = initialOn % 60;
    var offMin = initialOff ~/ 60;
    var offSec = initialOff % 60;
    var startOn = existing?.startSwitchOn ?? true;
    var targetChannel = existing?.channel ?? (isMulti ? 0 : 1);

    final result = await showModalBottomSheet<ScheduledTimer>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final p = sheetCtx.palette;
        final s = UiPreferencesScope.of(sheetCtx).strings;

        return StatefulBuilder(
          builder: (sheetCtx, setModalState) {
            final totalOn = onMin * 60 + onSec;
            final totalOff = offMin * 60 + offSec;

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(sheetCtx).viewInsets.bottom,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(
                  AppTokens.spaceLg,
                  AppTokens.spaceMd,
                  AppTokens.spaceLg,
                  AppTokens.spaceXl,
                ),
                child: SafeArea(
                  top: false,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: p.dividerLine,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceMd),
                        Text(
                          existing != null
                              ? (s.isEs ? 'Editar ciclo' : 'Edit Loop Timer')
                              : (s.isEs
                                  ? 'Configurar ciclo continuo'
                                  : 'New Loop Timer'),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceMd),

                        // Duración encendido
                        _LoopPhaseBox(
                          title: s.isEs
                              ? 'Duración encendido'
                              : 'ON Duration',
                          minutes: onMin,
                          seconds: onSec,
                          isEs: s.isEs,
                          onMinutesChanged: (v) =>
                              setModalState(() => onMin = v),
                          onSecondsChanged: (v) =>
                              setModalState(() => onSec = v),
                        ),
                        const SizedBox(height: AppTokens.spaceMd),

                        // Duración apagado
                        _LoopPhaseBox(
                          title: s.isEs
                              ? 'Duración apagado'
                              : 'OFF Duration',
                          minutes: offMin,
                          seconds: offSec,
                          isEs: s.isEs,
                          onMinutesChanged: (v) =>
                              setModalState(() => offMin = v),
                          onSecondsChanged: (v) =>
                              setModalState(() => offSec = v),
                        ),
                        const SizedBox(height: AppTokens.spaceLg),

                        Text(
                          s.isEs
                              ? 'Estado inicial al activar el ciclo'
                              : 'Initial cycle state',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: ChoiceChip(
                                label: Text(
                                  s.isEs ? 'Iniciar encendido' : 'Start ON',
                                ),
                                selected: startOn,
                                onSelected: (_) =>
                                    setModalState(() => startOn = true),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ChoiceChip(
                                label: Text(
                                  s.isEs ? 'Iniciar apagado' : 'Start OFF',
                                ),
                                selected: !startOn,
                                onSelected: (_) =>
                                    setModalState(() => startOn = false),
                              ),
                            ),
                          ],
                        ),

                        if (isMulti) ...<Widget>[
                          const SizedBox(height: AppTokens.spaceLg),
                          _ChannelTargetSelector(
                            isEs: s.isEs,
                            channelCount: channelCount,
                            selectedChannel: targetChannel,
                            onChanged: (ch) =>
                                setModalState(() => targetChannel = ch),
                          ),
                        ],
                        const SizedBox(height: AppTokens.spaceXl),

                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const Key('loop_save_btn'),
                            onPressed: (totalOn < 1 || totalOff < 1)
                                ? null
                                : () {
                                    final id = existing?.id ??
                                        'loop_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
                                    Navigator.of(sheetCtx).pop(
                                      ScheduledTimer.loop(
                                        id: id,
                                        enabled: true,
                                        channel: isMulti ? targetChannel : 1,
                                        onDurationSec: totalOn,
                                        offDurationSec: totalOff,
                                        startOn: startOn,
                                      ),
                                    );
                                  },
                            icon: const Icon(Icons.sync_rounded),
                            label: Text(
                              s.isEs ? 'Guardar ciclo' : 'Save Loop Timer',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    if (result == null || !mounted) return;
    final nextList = existing != null
        ? device.timers.map((t) => t.id == existing.id ? result : t).toList()
        : <ScheduledTimer>[...device.timers, result];
    await _saveTimers(device, platformDev, nextList, notifySaved: true);
  }

  Future<void> _saveTimers(
    SwitchDevice device,
    PlatformDevice? platformDev,
    List<ScheduledTimer> nextTimers, {
    bool notifySaved = false,
  }) async {
    setState(() => _saving = true);
    final uiPrefs = UiPreferencesScope.of(context);
    final s = uiPrefs.strings;
    final lang = uiPrefs.language;
    try {
      Result<Object?> res;
      if (platformDev != null && widget.platformFleetController != null) {
        res = await widget.platformFleetController!
            .saveDeviceTimers(platformDev, nextTimers);
      } else if (widget.fleetController != null) {
        res = await widget.fleetController!.setTimers(device, nextTimers);
      } else {
        return;
      }

      if (!mounted) return;
      res.fold(
        onOk: (_) {
          if (notifySaved) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  s.isEs
                      ? 'Ciclo continuo guardado y sincronizado.'
                      : 'Loop timer saved and synced.',
                ),
              ),
            );
          }
        },
        onErr: (f) => ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              PresentationLabels.sanitizeUserFacingError(
                f.toString(),
                language: lang,
              ),
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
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
        final resolved = _resolveSwitchContext(
          deviceId: widget.deviceId,
          platformDeviceId: widget.platformDeviceId,
          fleetController: widget.fleetController,
          platformFleetController: widget.platformFleetController,
        );
        final device = resolved.device;
        final platformDev = resolved.platformDev;

        if (device == null) {
          return Scaffold(
            backgroundColor: p.pageBg,
            appBar: AppBar(title: Text(s.loopTimerAction)),
            body: Center(
              child: Text(
                s.isEs ? 'Interruptor no disponible.' : 'Switch not found.',
              ),
            ),
          );
        }

        final loops = device.timers
            .where((t) => t.type == TimerRepeatType.duration)
            .toList();
        final totalSlots = device.timers.length;
        final channelCount =
            (platformDev?.channelCount ?? device.channelCount).clamp(1, 16);

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(
            title: Text(s.loopTimerAction),
            actions: <Widget>[
              Padding(
                padding: const EdgeInsets.only(right: AppTokens.spaceMd),
                child: Center(child: _SlotCounterPill(used: totalSlots)),
              ),
            ],
          ),
          bottomNavigationBar: SafeArea(
            minimum: const EdgeInsets.fromLTRB(
              AppTokens.spaceLg,
              AppTokens.spaceSm,
              AppTokens.spaceLg,
              AppTokens.spaceLg,
            ),
            child: FilledButton.icon(
              key: const Key('loop_add_btn'),
              onPressed: (_saving || totalSlots >= 8)
                  ? null
                  : () => _openEditorSheet(context, device, platformDev),
              icon: const Icon(Icons.sync_rounded),
              label: Text(
                totalSlots >= 8
                    ? (s.isEs
                        ? 'Límite de 8 temporizadores alcanzado'
                        : '8/8 timer limit reached')
                    : (s.isEs ? 'Agregar ciclo' : 'Add Loop Timer'),
              ),
            ),
          ),
          body: loops.isEmpty
              ? _ModeEmptyState(
                  icon: Icons.sync_rounded,
                  title: s.isEs
                      ? 'Sin ciclos configurados'
                      : 'No loop timers configured',
                  description: s.isEs
                      ? 'Alterna el interruptor de forma periódica entre un tiempo encendido y un tiempo apagado.'
                      : 'Continuously alternate the switch between an ON duration and an OFF duration.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(AppTokens.spaceLg),
                  itemCount: loops.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: AppTokens.spaceSm),
                  itemBuilder: (context, idx) {
                    final item = loops[idx];
                    return _TimerEntryCard(
                      key: Key('loop_item_${item.id}'),
                      icon: Icons.sync_rounded,
                      title: item.humanTitle(isEs: s.isEs),
                      subtitle: item.humanSubtitle(
                        isEs: s.isEs,
                        channelCount: channelCount,
                      ),
                      actionLabel: s.isEs ? 'CICLO' : 'LOOP',
                      actionPositive: true,
                      enabled: item.enabled,
                      busy: _saving,
                      onTap: () => _openEditorSheet(
                        context,
                        device,
                        platformDev,
                        existing: item,
                      ),
                      onToggle: (next) {
                        final nowSec =
                            DateTime.now().toUtc().millisecondsSinceEpoch ~/
                                1000;
                        final updated = device.timers
                            .map((t) => t.id == item.id
                                ? t.copyWith(
                                    enabled: next,
                                    cycleStartEpochSec: next
                                        ? nowSec
                                        : t.cycleStartEpochSec,
                                  )
                                : t)
                            .toList();
                        _saveTimers(device, platformDev, updated);
                      },
                      onDelete: () {
                        final updated = device.timers
                            .where((t) => t.id != item.id)
                            .toList();
                        _saveTimers(device, platformDev, updated);
                      },
                    );
                  },
                ),
        );
      },
    );
  }
}

({SwitchDevice? device, PlatformDevice? platformDev}) _resolveSwitchContext({
  required String deviceId,
  required String? platformDeviceId,
  required SwitchFleetController? fleetController,
  required PlatformFleetController? platformFleetController,
}) {
  final rawPlatform =
      platformFleetController?.findById(platformDeviceId ?? deviceId);
  final localDev = fleetController?.findById(
    rawPlatform?.chipId.isNotEmpty == true ? rawPlatform!.chipId : deviceId,
  );
  final enrichedPlatform =
      (rawPlatform != null && localDev != null && rawPlatform.localSwitch == null)
          ? rawPlatform.copyWith(localSwitch: localDev)
          : rawPlatform;
  final sw = enrichedPlatform?.toSwitchDevice() ?? localDev;
  return (device: sw, platformDev: enrichedPlatform);
}

class _SlotCounterPill extends StatelessWidget {
  const _SlotCounterPill({required this.used});

  final int used;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: p.elevatedInput,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      ),
      child: Text(
        '$used/8',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          fontFamily: AppTokens.fontNumbers,
          color: p.textSecondary,
        ),
      ),
    );
  }
}

class _ModeEmptyState extends StatelessWidget {
  const _ModeEmptyState({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.space2xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: p.brandTintFill,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(icon, size: 30, color: p.brandPrimary),
            ),
            const SizedBox(height: AppTokens.spaceLg),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              description,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                color: p.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimerEntryCard extends StatelessWidget {
  const _TimerEntryCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.actionPositive,
    required this.enabled,
    required this.busy,
    required this.onTap,
    required this.onToggle,
    required this.onDelete,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String actionLabel;
  final bool actionPositive;
  final bool enabled;
  final bool busy;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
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
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Row(
              children: <Widget>[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: enabled ? p.brandTintFill : p.elevatedInput,
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  ),
                  child: Icon(
                    icon,
                    size: 20,
                    color: enabled ? p.brandPrimary : p.textSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              title,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                fontFamily: AppTokens.fontNumbers,
                                color: enabled
                                    ? p.textPrimary
                                    : p.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: actionPositive
                                  ? p.brandTintFill
                                  : p.elevatedInput,
                              borderRadius:
                                  BorderRadius.circular(AppTokens.radiusPill),
                            ),
                            child: Text(
                              actionLabel,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: actionPositive
                                    ? p.brandPrimary
                                    : p.textSecondary,
                              ),
                            ),
                          ),
                        ],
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
                Switch.adaptive(
                  value: enabled,
                  onChanged: busy ? null : onToggle,
                ),
                IconButton(
                  onPressed: busy ? null : onDelete,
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
    );
  }
}

class _CompactNumberStepper extends StatelessWidget {
  const _CompactNumberStepper({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 1,
    this.wrapAround = false,
    this.decrementKey,
    this.incrementKey,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final int step;
  final bool wrapAround;
  final Key? decrementKey;
  final Key? incrementKey;
  final ValueChanged<int> onChanged;

  void _change(int delta) {
    final next = value + delta;
    if (wrapAround) {
      final span = (max - min) + 1;
      final wrapped = min + (((next - min) % span) + span) % span;
      onChanged(wrapped);
    } else {
      onChanged(next.clamp(min, max));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: p.textSecondary,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            IconButton.filledTonal(
              key: decrementKey,
              visualDensity: VisualDensity.compact,
              onPressed: () => _change(-step),
              icon: const Icon(Icons.remove_rounded, size: 16),
            ),
            SizedBox(
              width: 36,
              child: Text(
                value.toString().padLeft(2, '0'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  fontFamily: AppTokens.fontNumbers,
                  color: p.textPrimary,
                ),
              ),
            ),
            IconButton.filledTonal(
              key: incrementKey,
              visualDensity: VisualDensity.compact,
              onPressed: () => _change(step),
              icon: const Icon(Icons.add_rounded, size: 16),
            ),
          ],
        ),
      ],
    );
  }
}

class _SwitchActionSelector extends StatelessWidget {
  const _SwitchActionSelector({
    required this.isEs,
    required this.turnOn,
    required this.onChanged,
  });

  final bool isEs;
  final bool turnOn;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          isEs ? 'Acción en el interruptor' : 'Switch Action',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: p.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Expanded(
              child: ChoiceChip(
                key: const Key('timer_action_on_chip'),
                label: Text(isEs ? 'Encender' : 'Turn ON'),
                selected: turnOn,
                onSelected: (_) => onChanged(true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ChoiceChip(
                key: const Key('timer_action_off_chip'),
                label: Text(isEs ? 'Apagar' : 'Turn OFF'),
                selected: !turnOn,
                onSelected: (_) => onChanged(false),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ChannelTargetSelector extends StatelessWidget {
  const _ChannelTargetSelector({
    required this.isEs,
    required this.channelCount,
    required this.selectedChannel,
    required this.onChanged,
  });

  final bool isEs;
  final int channelCount;
  final int selectedChannel;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          isEs ? 'Canal objetivo' : 'Target Channel',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: p.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            ChoiceChip(
              label: Text(isEs ? 'Todos' : 'All'),
              selected: selectedChannel == 0,
              onSelected: (_) => onChanged(0),
            ),
            for (var ch = 1; ch <= channelCount; ch++)
              ChoiceChip(
                label: Text(isEs ? 'Interruptor $ch' : 'Switch $ch'),
                selected: selectedChannel == ch,
                onSelected: (_) => onChanged(ch),
              ),
          ],
        ),
      ],
    );
  }
}

class _LoopPhaseBox extends StatelessWidget {
  const _LoopPhaseBox({
    required this.title,
    required this.minutes,
    required this.seconds,
    required this.isEs,
    required this.onMinutesChanged,
    required this.onSecondsChanged,
  });

  final String title;
  final int minutes;
  final int seconds;
  final bool isEs;
  final ValueChanged<int> onMinutesChanged;
  final ValueChanged<int> onSecondsChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: p.elevatedInput,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: <Widget>[
              _CompactNumberStepper(
                label: isEs ? 'Minutos' : 'Minutes',
                value: minutes,
                min: 0,
                max: 720,
                step: 1,
                onChanged: onMinutesChanged,
              ),
              _CompactNumberStepper(
                label: isEs ? 'Segundos' : 'Seconds',
                value: seconds,
                min: 0,
                max: 59,
                step: 5,
                wrapAround: true,
                onChanged: onSecondsChanged,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
