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
    var selectedMinute = initialLocal?.minuteLocal ?? 0;
    var weekdaysMask = initialLocal?.weekdaysLocal ?? 0x7F;
    var turnOn = existing?.targetSwitchOn ?? false;
    var targetChannel = existing?.channel ?? (isMulti ? 0 : 1);

    final hourWheelCtrl =
        FixedExtentScrollController(initialItem: selectedHour);
    final minWheelCtrl =
        FixedExtentScrollController(initialItem: selectedMinute);

    final outcome = await showModalBottomSheet<({ScheduledTimer? saved, bool deleted})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final p = sheetCtx.palette;
        final s = UiPreferencesScope.of(sheetCtx).strings;
        final canvasBg = p.isDark ? p.pageBg : const Color(0xFFF4F5F7);
        final cardBg = p.isDark ? p.cardSurface : const Color(0xFFFFFFFF);

        Future<void> openRepeatSheet(StateSetter setModalState) async {
          const dayNamesEs = <String>[
            'Domingo',
            'Lunes',
            'Martes',
            'Miércoles',
            'Jueves',
            'Viernes',
            'Sábado',
          ];
          const dayNamesEn = <String>[
            'Sunday',
            'Monday',
            'Tuesday',
            'Wednesday',
            'Thursday',
            'Friday',
            'Saturday',
          ];
          final names = s.isEs ? dayNamesEs : dayNamesEn;
          var tempMask = weekdaysMask;

          final pickedMask = await showModalBottomSheet<int>(
            context: sheetCtx,
            backgroundColor: cardBg,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
            ),
            builder: (ctx) {
              return StatefulBuilder(
                builder: (ctx, setRepState) {
                  return SafeArea(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text(
                            s.isEs ? 'Repetir' : 'Repeat',
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: <Widget>[
                              ChoiceChip(
                                label: Text(
                                  s.isEs ? 'Una sola vez' : 'Once',
                                ),
                                selected: tempMask == 0,
                                onSelected: (_) =>
                                    setRepState(() => tempMask = 0),
                              ),
                              ChoiceChip(
                                label: Text(
                                  s.isEs ? 'Todos los días' : 'Everyday',
                                ),
                                selected: tempMask == 0x7F,
                                onSelected: (_) =>
                                    setRepState(() => tempMask = 0x7F),
                              ),
                              ChoiceChip(
                                label: Text(
                                  s.isEs ? 'Lun a Vie' : 'Weekdays',
                                ),
                                selected: tempMask == 0x3E,
                                onSelected: (_) =>
                                    setRepState(() => tempMask = 0x3E),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          for (var bit = 0; bit < 7; bit++)
                            CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(names[bit]),
                              value: (tempMask & (1 << bit)) != 0,
                              activeColor: const Color(0xFF3598FF),
                              onChanged: (_) => setRepState(() {
                                tempMask ^= (1 << bit);
                              }),
                            ),
                          const SizedBox(height: 10),
                          FilledButton(
                            onPressed: () => Navigator.of(ctx).pop(tempMask),
                            child: Text(s.isEs ? 'Aceptar' : 'OK'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          );
          if (pickedMask != null) {
            setModalState(() => weekdaysMask = pickedMask);
          }
        }

        return StatefulBuilder(
          builder: (sheetCtx, setModalState) {
            return Container(
              height: MediaQuery.of(sheetCtx).size.height * 0.92,
              decoration: BoxDecoration(
                color: canvasBg,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // Clean white top header bar: `<-`, `Schedule`, `Save`
                  Container(
                    color: cardBg,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      children: <Widget>[
                        IconButton(
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                          icon: Icon(
                            Icons.arrow_back_rounded,
                            color: p.textPrimary,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            s.isEs ? 'Programación' : 'Schedule',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        TextButton(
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
                            Navigator.of(sheetCtx).pop((
                              saved: built,
                              deleted: false,
                            ));
                          },
                          child: Text(
                            s.isEs ? 'Guardar' : 'Save',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w500,
                              color: p.isDark
                                  ? p.textPrimary
                                  : const Color(0xFF1A1D21),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          const SizedBox(height: 12),
                          // 2-column vertical drum wheel picker (`07 h` | `00 min`)
                          Container(
                            color: cardBg,
                            height: 220,
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: _TimerDrumWheelColumn(
                                    controller: hourWheelCtrl,
                                    itemCount: 24,
                                    selectedIndex: selectedHour,
                                    labelBuilder: (idx) =>
                                        '${idx.toString().padLeft(2, '0')} h',
                                    onChanged: (idx) => setModalState(
                                      () => selectedHour = idx,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: _TimerDrumWheelColumn(
                                    controller: minWheelCtrl,
                                    itemCount: 60,
                                    selectedIndex: selectedMinute,
                                    labelBuilder: (idx) =>
                                        '${idx.toString().padLeft(2, '0')} min',
                                    onChanged: (idx) => setModalState(
                                      () => selectedMinute = idx,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          // `Repeat` row card
                          _TimerCleanRowCard(
                            rowKey: const Key('schedule_repeat_row'),
                            title: s.isEs ? 'Repetir' : 'Repeat',
                            valueText: weekdaysMask == 0x7F
                                ? (s.isEs ? 'Todos los días' : 'Everyday')
                                : ScheduledTimer.formatWeekdaysMask(
                                    weekdaysMask,
                                    isEs: s.isEs,
                                  ),
                            onTap: () => openRepeatSheet(setModalState),
                          ),
                          const SizedBox(height: 12),
                          // `Add action` row card
                          _TimerCleanRowCard(
                            rowKey: const Key('schedule_action_row'),
                            title: s.isEs ? 'Acción' : 'Add action',
                            valueText: turnOn ? 'ON' : 'OFF',
                            onTap: () async {
                              final picked = await _showOnOffActionSheet(
                                sheetCtx,
                                currentTurnOn: turnOn,
                                isEs: s.isEs,
                              );
                              if (picked != null) {
                                setModalState(() => turnOn = picked);
                              }
                            },
                          ),
                          if (isMulti) ...<Widget>[
                            const SizedBox(height: 12),
                            Container(
                              color: cardBg,
                              padding: const EdgeInsets.all(16),
                              child: _ChannelTargetSelector(
                                isEs: s.isEs,
                                channelCount: channelCount,
                                selectedChannel: targetChannel,
                                onChanged: (ch) =>
                                    setModalState(() => targetChannel = ch),
                              ),
                            ),
                          ],
                          const SizedBox(height: 180),
                          // Bottom full-width white `Delete` card
                          Material(
                            color: cardBg,
                            child: InkWell(
                              key: const Key('schedule_delete_btn'),
                              onTap: () => Navigator.of(sheetCtx).pop((
                                saved: null,
                                deleted: true,
                              )),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  s.isEs ? 'Eliminar' : 'Delete',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w400,
                                    color: p.statusDanger,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    hourWheelCtrl.dispose();
    minWheelCtrl.dispose();

    if (outcome == null || !mounted) return;
    if (outcome.deleted) {
      if (existing != null) {
        final nextList = device.timers
            .where((t) => t.id != existing.id)
            .toList();
        await _saveTimers(device, platformDev, nextList);
      }
      return;
    }
    final saved = outcome.saved;
    if (saved == null) return;
    final nextList = existing != null
        ? device.timers.map((t) => t.id == existing.id ? saved : t).toList()
        : <ScheduledTimer>[...device.timers, saved];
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
        : 30 * 60;

    var hours = (initialRem ~/ 3600).clamp(0, 23);
    var minutes = ((initialRem % 3600) ~/ 60).clamp(0, 59);
    if (hours == 0 && minutes == 0) {
      minutes = 30;
    }
    var turnOn = existing?.targetSwitchOn ?? true;
    var targetChannel = existing?.channel ?? (isMulti ? 0 : 1);

    final hourWheelCtrl = FixedExtentScrollController(initialItem: hours);
    final minWheelCtrl = FixedExtentScrollController(initialItem: minutes);

    final result = await showModalBottomSheet<ScheduledTimer>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final p = sheetCtx.palette;
        final s = UiPreferencesScope.of(sheetCtx).strings;
        final canvasBg = p.isDark ? p.pageBg : const Color(0xFFF4F5F7);
        final cardBg = p.isDark ? p.cardSurface : const Color(0xFFFFFFFF);

        return StatefulBuilder(
          builder: (sheetCtx, setModalState) {
            final totalSec = hours * 3600 + minutes * 60;
            return Container(
              height: MediaQuery.of(sheetCtx).size.height * 0.92,
              decoration: BoxDecoration(
                color: canvasBg,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // Clean white top header bar: `<-`, `Timer`, `Save`
                  Container(
                    color: cardBg,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      children: <Widget>[
                        IconButton(
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                          icon: Icon(
                            Icons.arrow_back_rounded,
                            color: p.textPrimary,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            s.isEs ? 'Temporizador' : 'Timer',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        TextButton(
                          key: const Key('countdown_save_btn'),
                          onPressed: totalSec < 60
                              ? null
                              : () {
                                  final id = existing?.id ??
                                      'cd_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
                                  final targetAt =
                                      (DateTime.now()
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
                          child: Text(
                            s.isEs ? 'Guardar' : 'Save',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w500,
                              color: totalSec < 60
                                  ? p.textHint
                                  : (p.isDark
                                        ? p.textPrimary
                                        : const Color(0xFF1A1D21)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          const SizedBox(height: 12),
                          // 2-column vertical drum wheel picker (`00 h` | `30 Minute`)
                          Container(
                            color: cardBg,
                            height: 220,
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: _TimerDrumWheelColumn(
                                    controller: hourWheelCtrl,
                                    itemCount: 24,
                                    selectedIndex: hours,
                                    labelBuilder: (idx) =>
                                        '${idx.toString().padLeft(2, '0')} h',
                                    onChanged: (idx) =>
                                        setModalState(() => hours = idx),
                                  ),
                                ),
                                Expanded(
                                  child: _TimerDrumWheelColumn(
                                    controller: minWheelCtrl,
                                    itemCount: 60,
                                    selectedIndex: minutes,
                                    labelBuilder: (idx) => s.isEs
                                        ? '${idx.toString().padLeft(2, '0')} min'
                                        : '${idx.toString().padLeft(2, '0')} Minute',
                                    onChanged: (idx) =>
                                        setModalState(() => minutes = idx),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          // `Add action` row card
                          _TimerCleanRowCard(
                            rowKey: const Key('countdown_action_row'),
                            title: s.isEs ? 'Acción' : 'Add action',
                            valueText: turnOn ? 'ON' : 'OFF',
                            onTap: () async {
                              final picked = await _showOnOffActionSheet(
                                sheetCtx,
                                currentTurnOn: turnOn,
                                isEs: s.isEs,
                              );
                              if (picked != null) {
                                setModalState(() => turnOn = picked);
                              }
                            },
                          ),
                          if (isMulti) ...<Widget>[
                            const SizedBox(height: 12),
                            Container(
                              color: cardBg,
                              padding: const EdgeInsets.all(16),
                              child: _ChannelTargetSelector(
                                isEs: s.isEs,
                                channelCount: channelCount,
                                selectedChannel: targetChannel,
                                onChanged: (ch) =>
                                    setModalState(() => targetChannel = ch),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    hourWheelCtrl.dispose();
    minWheelCtrl.dispose();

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
    final initialOff = existing?.cycleOffDurationSec ?? 30 * 60;

    var repeatHours = (initialOn ~/ 3600).clamp(0, 23);
    var repeatMinutes = ((initialOn % 3600) ~/ 60).clamp(0, 59);
    if (repeatHours == 0 && repeatMinutes == 0) {
      repeatMinutes = 30;
    }
    var offDurationSec = initialOff >= 60 ? initialOff : 30 * 60;
    var startOn = existing?.startSwitchOn ?? true;
    var enabledFlag = existing?.enabled ?? true;
    var loopMethod = 'Repeat';
    var startDateTime = existing != null && existing.cycleStartEpochSec > 1000000000
        ? DateTime.fromMillisecondsSinceEpoch(
            existing.cycleStartEpochSec * 1000,
            isUtc: true,
          ).toLocal()
        : DateTime.now();
    var targetChannel = existing?.channel ?? (isMulti ? 0 : 1);

    String formatStartDateTime(DateTime dt) {
      final y = dt.year.toString().padLeft(4, '0');
      final m = dt.month.toString().padLeft(2, '0');
      final d = dt.day.toString().padLeft(2, '0');
      final hh = dt.hour.toString().padLeft(2, '0');
      final mm = dt.minute.toString().padLeft(2, '0');
      return '$y-$m-$d $hh:$mm';
    }

    String formatRepeatInterval(int h, int m, {required bool isEs}) {
      return isEs ? '${h}h ${m}min' : '${h}h${m}Minute';
    }

    final result = await showModalBottomSheet<ScheduledTimer>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final p = sheetCtx.palette;
        final s = UiPreferencesScope.of(sheetCtx).strings;
        final canvasBg = p.isDark ? p.pageBg : const Color(0xFFF4F5F7);
        final cardBg = p.isDark ? p.cardSurface : const Color(0xFFFFFFFF);

        Future<void> pickRepeatDuration(StateSetter setModalState) async {
          var tempH = repeatHours;
          var tempM = repeatMinutes;
          final hCtrl = FixedExtentScrollController(initialItem: tempH);
          final mCtrl = FixedExtentScrollController(initialItem: tempM);
          final picked = await showModalBottomSheet<({int h, int m})>(
            context: sheetCtx,
            backgroundColor: cardBg,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
            ),
            builder: (ctx) {
              return StatefulBuilder(
                builder: (ctx, setSheetState) {
                  return SafeArea(
                    child: SizedBox(
                      height: 290,
                      child: Column(
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: <Widget>[
                                TextButton(
                                  onPressed: () => Navigator.of(ctx).pop(),
                                  child: Text(s.cancel),
                                ),
                                Text(
                                  s.isEs ? 'Repetir cada' : 'Repeat Interval',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.of(ctx).pop((
                                    h: tempH,
                                    m: (tempH == 0 && tempM == 0) ? 1 : tempM,
                                  )),
                                  child: Text(
                                    s.isEs ? 'Aceptar' : 'OK',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF3598FF),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 1),
                          Expanded(
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: _TimerDrumWheelColumn(
                                    controller: hCtrl,
                                    itemCount: 24,
                                    selectedIndex: tempH,
                                    labelBuilder: (idx) =>
                                        '${idx.toString().padLeft(2, '0')} h',
                                    onChanged: (idx) =>
                                        setSheetState(() => tempH = idx),
                                  ),
                                ),
                                Expanded(
                                  child: _TimerDrumWheelColumn(
                                    controller: mCtrl,
                                    itemCount: 60,
                                    selectedIndex: tempM,
                                    labelBuilder: (idx) => s.isEs
                                        ? '${idx.toString().padLeft(2, '0')} min'
                                        : '${idx.toString().padLeft(2, '0')} Minute',
                                    onChanged: (idx) =>
                                        setSheetState(() => tempM = idx),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          );
          hCtrl.dispose();
          mCtrl.dispose();
          if (picked != null) {
            setModalState(() {
              repeatHours = picked.h;
              repeatMinutes = picked.m;
              offDurationSec =
                  (repeatHours * 3600 + repeatMinutes * 60).clamp(60, 86400);
            });
          }
        }

        return StatefulBuilder(
          builder: (sheetCtx, setModalState) {
            final totalOn =
                (repeatHours * 3600 + repeatMinutes * 60).clamp(60, 86400);
            final totalOff = offDurationSec.clamp(60, 86400);

            return Container(
              height: MediaQuery.of(sheetCtx).size.height * 0.92,
              decoration: BoxDecoration(
                color: canvasBg,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // Clean white top header bar: `<-`, `Loop Timer`, `Save`
                  Container(
                    color: cardBg,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      children: <Widget>[
                        IconButton(
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                          icon: Icon(
                            Icons.arrow_back_rounded,
                            color: p.textPrimary,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            s.isEs ? 'Ciclo' : 'Loop Timer',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        TextButton(
                          key: const Key('loop_save_btn'),
                          onPressed: () {
                            final id = existing?.id ??
                                'loop_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
                            Navigator.of(sheetCtx).pop(
                              ScheduledTimer.loop(
                                id: id,
                                enabled: enabledFlag,
                                channel: isMulti ? targetChannel : 1,
                                onDurationSec: totalOn,
                                offDurationSec: totalOff,
                                startEpochSec: startDateTime
                                        .toUtc()
                                        .millisecondsSinceEpoch ~/
                                    1000,
                                startOn: startOn,
                              ),
                            );
                          },
                          child: Text(
                            s.isEs ? 'Guardar' : 'Save',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w500,
                              color: p.isDark
                                  ? p.textPrimary
                                  : const Color(0xFF1A1D21),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          const SizedBox(height: 12),
                          // Row 1: `Loop method` -> `Repeat >`
                          _TimerCleanRowCard(
                            rowKey: const Key('loop_method_row'),
                            title: s.isEs ? 'Método de ciclo' : 'Loop method',
                            valueText: loopMethod == 'Repeat'
                                ? (s.isEs ? 'Repetir' : 'Repeat')
                                : (s.isEs ? 'Alternar' : 'Alternate'),
                            onTap: () => setModalState(() {
                              loopMethod = loopMethod == 'Repeat'
                                  ? 'Alternate'
                                  : 'Repeat';
                            }),
                          ),
                          const SizedBox(height: 12),
                          // Row 2: `Start Time` -> `2026-11-07 04:14 >`
                          _TimerCleanRowCard(
                            rowKey: const Key('loop_start_time_row'),
                            title: s.isEs ? 'Hora de inicio' : 'Start Time',
                            valueText: formatStartDateTime(startDateTime),
                            onTap: () async {
                              final pickedTime = await showTimePicker(
                                context: sheetCtx,
                                initialTime: TimeOfDay.fromDateTime(
                                  startDateTime,
                                ),
                              );
                              if (pickedTime != null) {
                                setModalState(() {
                                  startDateTime = DateTime(
                                    startDateTime.year,
                                    startDateTime.month,
                                    startDateTime.day,
                                    pickedTime.hour,
                                    pickedTime.minute,
                                  );
                                });
                              }
                            },
                          ),
                          const SizedBox(height: 12),
                          // Row 3: `Repeat` -> `0h30Minute >`
                          _TimerCleanRowCard(
                            rowKey: const Key('loop_repeat_duration_row'),
                            title: s.isEs ? 'Repetir' : 'Repeat',
                            valueText: formatRepeatInterval(
                              repeatHours,
                              repeatMinutes,
                              isEs: s.isEs,
                            ),
                            onTap: () => pickRepeatDuration(setModalState),
                          ),
                          const SizedBox(height: 12),
                          // Row 4: `Add action` -> `ON >`
                          _TimerCleanRowCard(
                            rowKey: const Key('loop_action_row'),
                            title: s.isEs ? 'Acción' : 'Add action',
                            valueText: startOn ? 'ON' : 'OFF',
                            onTap: () async {
                              final picked = await _showOnOffActionSheet(
                                sheetCtx,
                                currentTurnOn: startOn,
                                isEs: s.isEs,
                              );
                              if (picked != null) {
                                setModalState(() => startOn = picked);
                              }
                            },
                          ),
                          const SizedBox(height: 12),
                          // Row 5: `Enable` -> toggle switch
                          Container(
                            color: cardBg,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 9,
                            ),
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    s.isEs ? 'Habilitar' : 'Enable',
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w400,
                                      color: p.isDark
                                          ? p.textPrimary
                                          : const Color(0xFF1A1D21),
                                    ),
                                  ),
                                ),
                                Switch(
                                  key: const Key('loop_enable_switch'),
                                  value: enabledFlag,
                                  onChanged: (val) =>
                                      setModalState(() => enabledFlag = val),
                                  activeThumbColor: const Color(0xFF1E90FF),
                                  activeTrackColor: const Color(0xFFB6DCFF),
                                  inactiveThumbColor: Colors.white,
                                  inactiveTrackColor: p.isDark
                                      ? const Color(0xFF3E4552)
                                      : const Color(0xFFE2E5EA),
                                  trackOutlineColor: WidgetStateProperty.all(
                                    Colors.transparent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (isMulti) ...<Widget>[
                            const SizedBox(height: 12),
                            Container(
                              color: cardBg,
                              padding: const EdgeInsets.all(16),
                              child: _ChannelTargetSelector(
                                isEs: s.isEs,
                                channelCount: channelCount,
                                selectedChannel: targetChannel,
                                onChanged: (ch) =>
                                    setModalState(() => targetChannel = ch),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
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

Future<bool?> _showOnOffActionSheet(
  BuildContext context, {
  required bool currentTurnOn,
  required bool isEs,
}) {
  final p = context.palette;
  return showModalBottomSheet<bool>(
    context: context,
    backgroundColor: p.isDark ? p.cardSurface : const Color(0xFFFFFFFF),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 10),
                child: Text(
                  isEs ? 'Acción' : 'Add action',
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
              ),
              ListTile(
                key: const Key('timer_action_on_chip'),
                title: Text(isEs ? 'ON (Encender)' : 'ON'),
                trailing: currentTurnOn
                    ? const Icon(
                        Icons.check_rounded,
                        color: Color(0xFF3598FF),
                      )
                    : null,
                onTap: () => Navigator.of(ctx).pop(true),
              ),
              ListTile(
                key: const Key('timer_action_off_chip'),
                title: Text(isEs ? 'OFF (Apagar)' : 'OFF'),
                trailing: !currentTurnOn
                    ? const Icon(
                        Icons.check_rounded,
                        color: Color(0xFF3598FF),
                      )
                    : null,
                onTap: () => Navigator.of(ctx).pop(false),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _TimerDrumWheelColumn extends StatelessWidget {
  const _TimerDrumWheelColumn({
    required this.controller,
    required this.itemCount,
    required this.selectedIndex,
    required this.labelBuilder,
    required this.onChanged,
  });

  final FixedExtentScrollController controller;
  final int itemCount;
  final int selectedIndex;
  final String Function(int index) labelBuilder;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ListWheelScrollView.useDelegate(
      controller: controller,
      itemExtent: 40,
      perspective: 0.003,
      diameterRatio: 1.5,
      physics: const FixedExtentScrollPhysics(),
      onSelectedItemChanged: onChanged,
      childDelegate: ListWheelChildBuilderDelegate(
        childCount: itemCount,
        builder: (ctx, idx) {
          final isSelected = idx == selectedIndex;
          return Center(
            child: Text(
              labelBuilder(idx),
              style: TextStyle(
                fontSize: isSelected ? 17.5 : 15.5,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                color: isSelected
                    ? (p.isDark ? p.textPrimary : const Color(0xFF1A1D21))
                    : (p.isDark ? p.textHint : const Color(0xFFA0A6AE)),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TimerCleanRowCard extends StatelessWidget {
  const _TimerCleanRowCard({
    required this.title,
    required this.valueText,
    required this.onTap,
    this.rowKey,
  });

  final Key? rowKey;
  final String title;
  final String valueText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final cardBg = p.isDark ? p.cardSurface : const Color(0xFFFFFFFF);
    return Material(
      color: cardBg,
      child: InkWell(
        key: rowKey,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w400,
                    color: p.isDark ? p.textPrimary : const Color(0xFF1A1D21),
                  ),
                ),
              ),
              Text(
                valueText,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w400,
                  color: p.isDark ? p.textSecondary : const Color(0xFF8C9198),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: p.isDark ? p.textHint : const Color(0xFFC4C8CE),
              ),
            ],
          ),
        ),
      ),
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
