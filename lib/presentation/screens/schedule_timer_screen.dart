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

/// Dedicated Schedule (`Programación` / `Schedule`) screen matching the
/// 2-column vertical drum wheel (`07 h` | `00 min`), `Repeat` (`Everyday >`),
/// `Add action` (`OFF >`), top-right `Save`, and bottom red `Delete` card.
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
  bool _isEditingForm = false;
  String? _editingId;
  int _selectedHour = 7;
  int _selectedMinute = 0;
  int _weekdaysMask = 0x7F; // Everyday by default
  bool _turnOn = false; // OFF by default (matches Screenshot 3)
  int _targetChannel = 1;
  bool _initializedFromExisting = false;

  late FixedExtentScrollController _hourWheelCtrl;
  late FixedExtentScrollController _minWheelCtrl;

  @override
  void initState() {
    super.initState();
    _hourWheelCtrl = FixedExtentScrollController(initialItem: _selectedHour);
    _minWheelCtrl = FixedExtentScrollController(initialItem: _selectedMinute);
    _syncInitialTimers();
  }

  @override
  void dispose() {
    _hourWheelCtrl.dispose();
    _minWheelCtrl.dispose();
    super.dispose();
  }

  void _syncInitialTimers() {
    final pfc = widget.platformFleetController;
    final pDev = pfc?.findById(widget.platformDeviceId ?? widget.deviceId);
    if (pfc != null && pDev != null) {
      unawaited(pfc.loadDeviceTimers(pDev));
    }
  }

  void _loadScheduleIntoWheel(ScheduledTimer item, {required bool isMulti}) {
    final local = item.toLocalSchedule();
    setState(() {
      _isEditingForm = true;
      _editingId = item.id;
      _selectedHour = local.hourLocal.clamp(0, 23);
      _selectedMinute = local.minuteLocal.clamp(0, 59);
      _weekdaysMask = local.weekdaysLocal;
      _turnOn = item.targetSwitchOn;
      _targetChannel = isMulti ? item.channel : 1;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_hourWheelCtrl.hasClients) {
        _hourWheelCtrl.jumpToItem(_selectedHour);
      }
      if (_minWheelCtrl.hasClients) {
        _minWheelCtrl.jumpToItem(_selectedMinute);
      }
    });
  }

  void _resetForNewSchedule({required bool isMulti, bool openEditor = true}) {
    setState(() {
      _isEditingForm = openEditor;
      _editingId = null;
      _selectedHour = 7;
      _selectedMinute = 0;
      _weekdaysMask = 0x7F;
      _turnOn = false;
      _targetChannel = isMulti ? 0 : 1;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_hourWheelCtrl.hasClients) {
        _hourWheelCtrl.jumpToItem(_selectedHour);
      }
      if (_minWheelCtrl.hasClients) {
        _minWheelCtrl.jumpToItem(_selectedMinute);
      }
    });
  }

  Future<void> _openRepeatSheet(BuildContext context, {required bool isEs}) async {
    final pickedMask = await Navigator.of(context).push<int>(
      MaterialPageRoute<int>(
        builder: (_) => ScheduleRepeatPickerScreen(
          initialMask: _weekdaysMask,
          isEs: isEs,
        ),
      ),
    );
    if (pickedMask != null && mounted) {
      setState(() => _weekdaysMask = pickedMask);
    }
  }

  Future<void> _handleSaveSchedule(
    SwitchDevice device,
    PlatformDevice? platformDev, {
    required bool isMulti,
  }) async {
    if (_saving) return;
    final id = _editingId ??
        'sch_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    final built = ScheduledTimer.fromLocalSchedule(
      id: id,
      enabled: true,
      channel: isMulti ? _targetChannel : 1,
      localHour: _selectedHour,
      localMinute: _selectedMinute,
      localWeekdaysMask: _weekdaysMask,
      turnOn: _turnOn,
    );
    final exists = device.timers.any((t) => t.id == id);
    final nextList = exists
        ? device.timers.map((t) => t.id == id ? built : t).toList()
        : <ScheduledTimer>[...device.timers, built];
    await _saveTimers(device, platformDev, nextList, notifySaved: true);
    if (mounted) {
      setState(() {
        _editingId = built.id;
        _isEditingForm = false;
      });
    }
  }

  Future<void> _handleDeleteCurrentSchedule(
    SwitchDevice device,
    PlatformDevice? platformDev, {
    required bool isMulti,
  }) async {
    if (_saving) return;
    final targetId = _editingId;
    if (targetId != null && device.timers.any((t) => t.id == targetId)) {
      final nextList =
          device.timers.where((t) => t.id != targetId).toList();
      await _saveTimers(device, platformDev, nextList);
    }
    if (mounted) {
      _resetForNewSchedule(isMulti: isMulti, openEditor: false);
    }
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
    final canvasBg = p.isDark ? p.pageBg : const Color(0xFFF4F5F7);
    final cardBg = p.isDark ? p.cardSurface : const Color(0xFFFFFFFF);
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
            backgroundColor: canvasBg,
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
        final isMulti = channelCount > 1;

        if (!_initializedFromExisting && schedules.isNotEmpty) {
          _initializedFromExisting = true;
          final first = schedules.first;
          final local = first.toLocalSchedule();
          _editingId = first.id;
          _selectedHour = local.hourLocal.clamp(0, 23);
          _selectedMinute = local.minuteLocal.clamp(0, 59);
          _weekdaysMask = local.weekdaysLocal;
          _turnOn = first.targetSwitchOn;
          _targetChannel = isMulti ? first.channel : 1;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_hourWheelCtrl.hasClients) {
              _hourWheelCtrl.jumpToItem(_selectedHour);
            }
            if (_minWheelCtrl.hasClients) {
              _minWheelCtrl.jumpToItem(_selectedMinute);
            }
          });
        }

        final canAddOrSave = !_saving && (_editingId != null || totalSlots < 8);
        final showListView = schedules.isNotEmpty && !_isEditingForm;

        if (showListView) {
          return Scaffold(
            backgroundColor: canvasBg,
            appBar: AppBar(
              backgroundColor: cardBg,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              scrolledUnderElevation: 0,
              centerTitle: true,
              leading: IconButton(
                icon: Icon(
                  Icons.arrow_back_rounded,
                  color: p.isDark ? p.textPrimary : const Color(0xFF1A1D21),
                ),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              title: Text(
                s.isEs ? 'Programación' : 'Schedule',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: p.isDark ? p.textPrimary : const Color(0xFF1A1D21),
                ),
              ),
              actions: <Widget>[
                IconButton(
                  key: const Key('schedule_add_btn'),
                  tooltip: s.isEs ? 'Nuevo horario' : 'New schedule',
                  onPressed: (_saving || totalSlots >= 8)
                      ? null
                      : () => _resetForNewSchedule(
                            isMulti: isMulti,
                            openEditor: true,
                          ),
                  icon: Icon(
                    Icons.add_rounded,
                    size: 26,
                    color: p.isDark ? p.textPrimary : const Color(0xFF1A1D21),
                  ),
                ),
                const SizedBox(width: 4),
              ],
            ),
            body: ListView.separated(
              padding: const EdgeInsets.only(top: 12, bottom: 28),
              itemCount: schedules.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (ctx, idx) {
                final item = schedules[idx];
                final local = item.toLocalSchedule();
                final timeLabel =
                    '${local.hourLocal.toString().padLeft(2, '0')}:${local.minuteLocal.toString().padLeft(2, '0')}';
                final actionLabel = item.targetSwitchOn ? 'ON' : 'OFF';
                final repeatLabel = local.weekdaysLocal == 0x7F
                    ? (s.isEs ? 'Todos los días' : 'Everyday')
                    : ScheduledTimer.formatWeekdaysMask(
                        local.weekdaysLocal,
                        isEs: s.isEs,
                      );
                final channelSuffix = (isMulti && item.channel > 0)
                    ? '  •  CH${item.channel}'
                    : '';

                return Material(
                  color: cardBg,
                  child: InkWell(
                    key: Key('schedule_item_${item.id}'),
                    onTap: () =>
                        _loadScheduleIntoWheel(item, isMulti: isMulti),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 16,
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  timeLabel,
                                  style: TextStyle(
                                    fontSize: 32,
                                    fontWeight: FontWeight.w400,
                                    letterSpacing: -0.5,
                                    color: p.isDark
                                        ? p.textPrimary
                                        : const Color(0xFF333333),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '$actionLabel  $repeatLabel$channelSuffix',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w400,
                                    color: p.isDark
                                        ? p.textSecondary
                                        : const Color(0xFF8C9198),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: item.enabled,
                            onChanged: _saving
                                ? null
                                : (next) {
                                    final updated = device.timers
                                        .map((t) => t.id == item.id
                                            ? t.copyWith(enabled: next)
                                            : t)
                                        .toList();
                                    _saveTimers(device, platformDev, updated);
                                  },
                            activeThumbColor: const Color(0xFF1E9AF8),
                            activeTrackColor: const Color(0xFFBCE1FF),
                            inactiveThumbColor: Colors.white,
                            inactiveTrackColor: p.isDark
                                ? const Color(0xFF3E4552)
                                : const Color(0xFFE2E5EA),
                            trackOutlineColor:
                                WidgetStateProperty.all(Colors.transparent),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        }

        return Scaffold(
          backgroundColor: canvasBg,
          appBar: AppBar(
            backgroundColor: cardBg,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            centerTitle: true,
            leading: IconButton(
              icon: Icon(
                Icons.arrow_back_rounded,
                color: p.isDark ? p.textPrimary : const Color(0xFF1A1D21),
              ),
              onPressed: () {
                if (schedules.isNotEmpty && _isEditingForm) {
                  setState(() => _isEditingForm = false);
                } else {
                  Navigator.of(context).maybePop();
                }
              },
            ),
            title: Text(
              s.isEs ? 'Programación' : 'Schedule',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: p.isDark ? p.textPrimary : const Color(0xFF1A1D21),
              ),
            ),
            actions: <Widget>[
              if (schedules.isEmpty)
                IconButton(
                  key: const Key('schedule_add_btn'),
                  tooltip: s.isEs ? 'Nuevo horario' : 'New schedule',
                  onPressed: (_saving || totalSlots >= 8)
                      ? null
                      : () => _resetForNewSchedule(
                            isMulti: isMulti,
                            openEditor: true,
                          ),
                  icon: Icon(
                    Icons.add_rounded,
                    size: 22,
                    color: p.isDark ? p.textSecondary : const Color(0xFF5A6068),
                  ),
                ),
              TextButton(
                key: const Key('schedule_save_btn'),
                onPressed: canAddOrSave
                    ? () => _handleSaveSchedule(
                          device,
                          platformDev,
                          isMulti: isMulti,
                        )
                    : null,
                child: Text(
                  s.isEs ? 'Guardar' : 'Save',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w500,
                    color: canAddOrSave
                        ? (p.isDark ? p.textPrimary : const Color(0xFF1A1D21))
                        : p.textHint,
                  ),
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SizedBox(height: 10),
                // 2-column vertical drum wheel picker (`07 h` | `00 min`)
                Container(
                  color: cardBg,
                  height: 225,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: _TimerDrumWheelColumn(
                          controller: _hourWheelCtrl,
                          itemCount: 24,
                          selectedIndex: _selectedHour,
                          labelBuilder: (idx) =>
                              '${idx.toString().padLeft(2, '0')} h',
                          onChanged: (idx) =>
                              setState(() => _selectedHour = idx),
                        ),
                      ),
                      Expanded(
                        child: _TimerDrumWheelColumn(
                          controller: _minWheelCtrl,
                          itemCount: 60,
                          selectedIndex: _selectedMinute,
                          labelBuilder: (idx) =>
                              '${idx.toString().padLeft(2, '0')} min',
                          onChanged: (idx) =>
                              setState(() => _selectedMinute = idx),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                // `Repeat` row card (`Everyday >`)
                _TimerCleanRowCard(
                  rowKey: const Key('schedule_repeat_row'),
                  title: s.isEs ? 'Repetir' : 'Repeat',
                  valueText: _weekdaysMask == 0x7F
                      ? (s.isEs ? 'Todos los días' : 'Everyday')
                      : ScheduledTimer.formatWeekdaysMask(
                          _weekdaysMask,
                          isEs: s.isEs,
                        ),
                  onTap: () => _openRepeatSheet(context, isEs: s.isEs),
                ),
                const SizedBox(height: 10),
                // `Add action` row card (`OFF >` / `ON >`)
                _TimerCleanRowCard(
                  rowKey: const Key('schedule_action_row'),
                  title: s.isEs ? 'Añadir acción' : 'Add action',
                  valueText: _turnOn ? 'ON' : 'OFF',
                  onTap: () async {
                    final picked = await _showOnOffActionSheet(
                      context,
                      currentTurnOn: _turnOn,
                      isEs: s.isEs,
                    );
                    if (picked != null && mounted) {
                      setState(() => _turnOn = picked);
                    }
                  },
                ),
                if (isMulti) ...<Widget>[
                  const SizedBox(height: 10),
                  Container(
                    color: cardBg,
                    padding: const EdgeInsets.all(16),
                    child: _ChannelTargetSelector(
                      isEs: s.isEs,
                      channelCount: channelCount,
                      selectedChannel: _targetChannel,
                      onChanged: (ch) => setState(() => _targetChannel = ch),
                    ),
                  ),
                ],
                if (schedules.isNotEmpty) ...<Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
                    child: Text(
                      s.isEs
                          ? 'Horarios guardados (${schedules.length}/8)'
                          : 'Saved schedules (${schedules.length}/8)',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: p.isDark
                            ? p.textSecondary
                            : const Color(0xFF8C9198),
                      ),
                    ),
                  ),
                  for (final item in schedules)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 1),
                      child: _CompactTimerRowTile(
                        key: Key('schedule_item_${item.id}'),
                        selected: _editingId == item.id,
                        title: item.humanTitle(isEs: s.isEs),
                        subtitle: item.humanSubtitle(
                          isEs: s.isEs,
                          channelCount: channelCount,
                        ),
                        actionText: item.targetSwitchOn ? 'ON' : 'OFF',
                        enabled: item.enabled,
                        busy: _saving,
                        onTap: () =>
                            _loadScheduleIntoWheel(item, isMulti: isMulti),
                        onToggle: (next) {
                          final updated = device.timers
                              .map((t) => t.id == item.id
                                  ? t.copyWith(enabled: next)
                                  : t)
                              .toList();
                          _saveTimers(device, platformDev, updated);
                        },
                      ),
                    ),
                ],
                const SizedBox(height: 140),
                // Bottom full-width white `Delete` card (Screenshot 3)
                Material(
                  color: cardBg,
                  child: InkWell(
                    key: const Key('schedule_delete_btn'),
                    onTap: _saving
                        ? null
                        : () => _handleDeleteCurrentSchedule(
                              device,
                              platformDev,
                              isMulti: isMulti,
                            ),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      alignment: Alignment.center,
                      child: Text(
                        s.isEs ? 'Eliminar' : 'Delete',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w400,
                          color: Color(0xFFE53935),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 28),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Dedicated Countdown (`Temporizador` / `Timer`) screen matching Screenshot 2:
/// 2-column vertical drum wheel (`00 h` | `30 Minute`), separated white card
/// `Add action` (`ON >`), and top-right `Save` action.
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
  String? _editingId;
  int _hours = 0;
  int _minutes = 30; // Default 00 h | 30 Minute (Screenshot 2)
  bool _turnOn = true; // Default ON (Screenshot 2)
  int _targetChannel = 1;
  bool _initializedFromExisting = false;

  late FixedExtentScrollController _hourWheelCtrl;
  late FixedExtentScrollController _minWheelCtrl;

  @override
  void initState() {
    super.initState();
    _hourWheelCtrl = FixedExtentScrollController(initialItem: _hours);
    _minWheelCtrl = FixedExtentScrollController(initialItem: _minutes);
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
    _hourWheelCtrl.dispose();
    _minWheelCtrl.dispose();
    super.dispose();
  }

  void _resetForNewCountdown({required bool isMulti}) {
    setState(() {
      _editingId = null;
      _hours = 0;
      _minutes = 30;
      _turnOn = true;
      _targetChannel = isMulti ? 0 : 1;
    });
    if (_hourWheelCtrl.hasClients) {
      _hourWheelCtrl.jumpToItem(_hours);
    }
    if (_minWheelCtrl.hasClients) {
      _minWheelCtrl.jumpToItem(_minutes);
    }
  }

  Future<void> _handleSaveCountdown(
    SwitchDevice device,
    PlatformDevice? platformDev, {
    required bool isMulti,
  }) async {
    final totalSec = _hours * 3600 + _minutes * 60;
    if (_saving || totalSec < 60) return;

    final id = _editingId ??
        'cd_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    final targetAt =
        (DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000) + totalSec;
    final built = ScheduledTimer.countdown(
      id: id,
      enabled: true,
      channel: isMulti ? _targetChannel : 1,
      targetEpochSec: targetAt,
      turnOn: _turnOn,
    );
    final exists = device.timers.any((t) => t.id == id);
    final nextList = exists
        ? device.timers.map((t) => t.id == id ? built : t).toList()
        : <ScheduledTimer>[...device.timers, built];
    await _saveTimers(device, platformDev, nextList, notifySaved: true);
    if (mounted) {
      setState(() => _editingId = built.id);
    }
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
    final canvasBg = p.isDark ? p.pageBg : const Color(0xFFF4F5F7);
    final cardBg = p.isDark ? p.cardSurface : const Color(0xFFFFFFFF);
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
            backgroundColor: canvasBg,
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
        final isMulti = channelCount > 1;

        if (!_initializedFromExisting && countdowns.isNotEmpty) {
          _initializedFromExisting = true;
          final first = countdowns.first;
          final nowEpoch =
              DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
          final rem = first.targetEpochSec > nowEpoch
              ? first.targetEpochSec - nowEpoch
              : 30 * 60;
          _editingId = first.id;
          _hours = (rem ~/ 3600).clamp(0, 23);
          _minutes = ((rem % 3600) ~/ 60).clamp(0, 59);
          if (_hours == 0 && _minutes == 0) _minutes = 30;
          _turnOn = first.targetSwitchOn;
          _targetChannel = isMulti ? first.channel : 1;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_hourWheelCtrl.hasClients) {
              _hourWheelCtrl.jumpToItem(_hours);
            }
            if (_minWheelCtrl.hasClients) {
              _minWheelCtrl.jumpToItem(_minutes);
            }
          });
        }

        final totalSec = _hours * 3600 + _minutes * 60;
        final canSave =
            !_saving && totalSec >= 60 && (_editingId != null || totalSlots < 8);

        return Scaffold(
          backgroundColor: canvasBg,
          appBar: AppBar(
            backgroundColor: cardBg,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            centerTitle: true,
            leading: IconButton(
              icon: Icon(
                Icons.arrow_back_rounded,
                color: p.isDark ? p.textPrimary : const Color(0xFF1A1D21),
              ),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            title: Text(
              s.isEs ? 'Temporizador' : 'Timer',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: p.isDark ? p.textPrimary : const Color(0xFF1A1D21),
              ),
            ),
            actions: <Widget>[
              IconButton(
                key: const Key('countdown_add_btn'),
                tooltip: s.isEs ? 'Nuevo temporizador' : 'New timer',
                onPressed: (_saving || totalSlots >= 8)
                    ? null
                    : () => _resetForNewCountdown(isMulti: isMulti),
                icon: Icon(
                  Icons.add_rounded,
                  size: 22,
                  color: p.isDark ? p.textSecondary : const Color(0xFF5A6068),
                ),
              ),
              TextButton(
                key: const Key('countdown_save_btn'),
                onPressed: canSave
                    ? () => _handleSaveCountdown(
                          device,
                          platformDev,
                          isMulti: isMulti,
                        )
                    : null,
                child: Text(
                  s.isEs ? 'Guardar' : 'Save',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w500,
                    color: canSave
                        ? (p.isDark ? p.textPrimary : const Color(0xFF1A1D21))
                        : p.textHint,
                  ),
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SizedBox(height: 10),
                // 2-column vertical drum wheel picker (`00 h` | `30 Minute`)
                Container(
                  color: cardBg,
                  height: 225,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: _TimerDrumWheelColumn(
                          controller: _hourWheelCtrl,
                          itemCount: 24,
                          selectedIndex: _hours,
                          labelBuilder: (idx) =>
                              '${idx.toString().padLeft(2, '0')} h',
                          onChanged: (idx) => setState(() => _hours = idx),
                        ),
                      ),
                      Expanded(
                        child: _TimerDrumWheelColumn(
                          controller: _minWheelCtrl,
                          itemCount: 60,
                          selectedIndex: _minutes,
                          labelBuilder: (idx) =>
                              '${idx.toString().padLeft(2, '0')} Minute',
                          onChanged: (idx) => setState(() => _minutes = idx),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                // `Add action` row card (`ON >`)
                _TimerCleanRowCard(
                  rowKey: const Key('countdown_action_row'),
                  title: s.isEs ? 'Añadir acción' : 'Add action',
                  valueText: _turnOn ? 'ON' : 'OFF',
                  onTap: () async {
                    final picked = await _showOnOffActionSheet(
                      context,
                      currentTurnOn: _turnOn,
                      isEs: s.isEs,
                    );
                    if (picked != null && mounted) {
                      setState(() => _turnOn = picked);
                    }
                  },
                ),
                if (isMulti) ...<Widget>[
                  const SizedBox(height: 10),
                  Container(
                    color: cardBg,
                    padding: const EdgeInsets.all(16),
                    child: _ChannelTargetSelector(
                      isEs: s.isEs,
                      channelCount: channelCount,
                      selectedChannel: _targetChannel,
                      onChanged: (ch) => setState(() => _targetChannel = ch),
                    ),
                  ),
                ],
                if (countdowns.isNotEmpty) ...<Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
                    child: Text(
                      s.isEs
                          ? 'Temporizadores activos (${countdowns.length})'
                          : 'Active timers (${countdowns.length})',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: p.isDark
                            ? p.textSecondary
                            : const Color(0xFF8C9198),
                      ),
                    ),
                  ),
                  for (final item in countdowns)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 1),
                      child: _CompactTimerRowTile(
                        key: Key('countdown_item_${item.id}'),
                        selected: _editingId == item.id,
                        title: item.humanTitle(isEs: s.isEs),
                        subtitle: item.humanSubtitle(
                          isEs: s.isEs,
                          channelCount: channelCount,
                        ),
                        actionText: item.targetSwitchOn ? 'ON' : 'OFF',
                        enabled: item.enabled,
                        busy: _saving,
                        onTap: () {
                          final nowEpoch = DateTime.now()
                                  .toUtc()
                                  .millisecondsSinceEpoch ~/
                              1000;
                          final rem = item.targetEpochSec > nowEpoch
                              ? item.targetEpochSec - nowEpoch
                              : 30 * 60;
                          setState(() {
                            _editingId = item.id;
                            _hours = (rem ~/ 3600).clamp(0, 23);
                            _minutes = ((rem % 3600) ~/ 60).clamp(0, 59);
                            _turnOn = item.targetSwitchOn;
                            _targetChannel = isMulti ? item.channel : 1;
                          });
                          if (_hourWheelCtrl.hasClients) {
                            _hourWheelCtrl.jumpToItem(_hours);
                          }
                          if (_minWheelCtrl.hasClients) {
                            _minWheelCtrl.jumpToItem(_minutes);
                          }
                        },
                        onToggle: (next) {
                          final nowSec = DateTime.now()
                                  .toUtc()
                                  .millisecondsSinceEpoch ~/
                              1000;
                          final nextAt = (next && item.targetEpochSec <= nowSec)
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
                      ),
                    ),
                  const SizedBox(height: 24),
                  Material(
                    color: cardBg,
                    child: InkWell(
                      key: const Key('countdown_delete_btn'),
                      onTap: _saving
                          ? null
                          : () async {
                              final idToRemove =
                                  _editingId ?? countdowns.first.id;
                              final updated = device.timers
                                  .where((t) => t.id != idToRemove)
                                  .toList();
                              await _saveTimers(device, platformDev, updated);
                              if (mounted) {
                                _resetForNewCountdown(isMulti: isMulti);
                              }
                            },
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        alignment: Alignment.center,
                        child: Text(
                          s.isEs ? 'Eliminar' : 'Delete',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w400,
                            color: Color(0xFFE53935),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 28),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Dedicated Loop (`Ciclo` / `Loop Timer`) screen matching Screenshot 1:
/// 5 separated white row cards (`Loop method` `Repeat >`, `Start Time`
/// `YYYY-MM-DD HH:mm >`, `Repeat` `0h30Minute >`, `Add action` `ON >`,
/// `Enable` toggle) and top-right `Save`.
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
  String? _editingId;
  String _loopMethod = 'Repeat';
  late DateTime _startDateTime;
  int _repeatHours = 0;
  int _repeatMinutes = 30;
  int _offDurationSec = 30 * 60;
  bool _startOn = true;
  bool _enabledFlag = false;
  int _targetChannel = 1;
  bool _initializedFromExisting = false;

  @override
  void initState() {
    super.initState();
    _startDateTime = DateTime.now();
    final pfc = widget.platformFleetController;
    final pDev = pfc?.findById(widget.platformDeviceId ?? widget.deviceId);
    if (pfc != null && pDev != null) {
      unawaited(pfc.loadDeviceTimers(pDev));
    }
  }

  String _formatStartDateTime(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  String _formatRepeatInterval(int h, int m) => '${h}h${m}Minute';

  Future<void> _pickRepeatDuration(BuildContext context, {required bool isEs}) async {
    final p = context.palette;
    final cardBg = p.isDark ? p.cardSurface : const Color(0xFFFFFFFF);
    var tempH = _repeatHours;
    var tempM = _repeatMinutes;
    final hCtrl = FixedExtentScrollController(initialItem: tempH);
    final mCtrl = FixedExtentScrollController(initialItem: tempM);

    final picked = await showModalBottomSheet<({int h, int m})>(
      context: context,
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
                            child: Text(isEs ? 'Cancelar' : 'Cancel'),
                          ),
                          Text(
                            isEs ? 'Repetir' : 'Repeat',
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
                              isEs ? 'Guardar' : 'Save',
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
                              labelBuilder: (idx) =>
                                  '${idx.toString().padLeft(2, '0')} Minute',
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
    if (picked != null && mounted) {
      setState(() {
        _repeatHours = picked.h;
        _repeatMinutes = picked.m;
        _offDurationSec =
            (_repeatHours * 3600 + _repeatMinutes * 60).clamp(60, 86400);
      });
    }
  }

  Future<void> _handleSaveLoopTimer(
    SwitchDevice device,
    PlatformDevice? platformDev, {
    required bool isMulti,
  }) async {
    if (_saving) return;
    final totalOn =
        (_repeatHours * 3600 + _repeatMinutes * 60).clamp(60, 86400);
    final totalOff = _offDurationSec.clamp(60, 86400);
    final id = _editingId ??
        'loop_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    final built = ScheduledTimer.loop(
      id: id,
      enabled: _enabledFlag,
      channel: isMulti ? _targetChannel : 1,
      onDurationSec: totalOn,
      offDurationSec: totalOff,
      startEpochSec:
          _startDateTime.toUtc().millisecondsSinceEpoch ~/ 1000,
      startOn: _startOn,
    );
    final exists = device.timers.any((t) => t.id == id);
    final nextList = exists
        ? device.timers.map((t) => t.id == id ? built : t).toList()
        : <ScheduledTimer>[...device.timers, built];
    await _saveTimers(device, platformDev, nextList, notifySaved: true);
    if (mounted) {
      setState(() => _editingId = built.id);
    }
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
    final canvasBg = p.isDark ? p.pageBg : const Color(0xFFF4F5F7);
    final cardBg = p.isDark ? p.cardSurface : const Color(0xFFFFFFFF);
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
            backgroundColor: canvasBg,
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
        final isMulti = channelCount > 1;

        if (!_initializedFromExisting && loops.isNotEmpty) {
          _initializedFromExisting = true;
          final first = loops.first;
          _editingId = first.id;
          _repeatHours = (first.cycleOnDurationSec ~/ 3600).clamp(0, 23);
          _repeatMinutes =
              ((first.cycleOnDurationSec % 3600) ~/ 60).clamp(0, 59);
          if (_repeatHours == 0 && _repeatMinutes == 0) _repeatMinutes = 30;
          _offDurationSec = first.cycleOffDurationSec >= 60
              ? first.cycleOffDurationSec
              : 30 * 60;
          _startOn = first.startSwitchOn;
          _enabledFlag = first.enabled;
          if (first.cycleStartEpochSec > 1000000000) {
            _startDateTime = DateTime.fromMillisecondsSinceEpoch(
              first.cycleStartEpochSec * 1000,
              isUtc: true,
            ).toLocal();
          }
          _targetChannel = isMulti ? first.channel : 1;
        }

        final canSave = !_saving && (_editingId != null || totalSlots < 8);

        return Scaffold(
          backgroundColor: canvasBg,
          appBar: AppBar(
            backgroundColor: cardBg,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            centerTitle: true,
            leading: IconButton(
              icon: Icon(
                Icons.arrow_back_rounded,
                color: p.isDark ? p.textPrimary : const Color(0xFF1A1D21),
              ),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            title: Text(
              s.isEs ? 'Temporizador cíclico' : 'Loop Timer',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: p.isDark ? p.textPrimary : const Color(0xFF1A1D21),
              ),
            ),
            actions: <Widget>[
              IconButton(
                key: const Key('loop_add_btn'),
                tooltip: s.isEs ? 'Nuevo ciclo' : 'New loop timer',
                onPressed: (_saving || totalSlots >= 8)
                    ? null
                    : () => setState(() {
                          _editingId = null;
                          _repeatHours = 0;
                          _repeatMinutes = 30;
                          _offDurationSec = 30 * 60;
                          _startOn = true;
                          _enabledFlag = true;
                          _startDateTime = DateTime.now();
                        }),
                icon: Icon(
                  Icons.add_rounded,
                  size: 22,
                  color: p.isDark ? p.textSecondary : const Color(0xFF5A6068),
                ),
              ),
              TextButton(
                key: const Key('loop_save_btn'),
                onPressed: canSave
                    ? () => _handleSaveLoopTimer(
                          device,
                          platformDev,
                          isMulti: isMulti,
                        )
                    : null,
                child: Text(
                  s.isEs ? 'Guardar' : 'Save',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w500,
                    color: canSave
                        ? (p.isDark ? p.textPrimary : const Color(0xFF1A1D21))
                        : p.textHint,
                  ),
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SizedBox(height: 10),
                // Row 1: `Loop method` -> `Repeat >`
                _TimerCleanRowCard(
                  rowKey: const Key('loop_method_row'),
                  title: s.isEs ? 'Método de ciclo' : 'Loop method',
                  valueText: _loopMethod == 'Repeat'
                      ? (s.isEs ? 'Repetir' : 'Repeat')
                      : (s.isEs ? 'Alternar' : 'Alternate'),
                  onTap: () => setState(() {
                    _loopMethod =
                        _loopMethod == 'Repeat' ? 'Alternate' : 'Repeat';
                  }),
                ),
                const SizedBox(height: 10),
                // Row 2: `Start Time` -> `2026-11-07 04:14 >`
                _TimerCleanRowCard(
                  rowKey: const Key('loop_start_time_row'),
                  title: s.isEs ? 'Hora de inicio' : 'Start Time',
                  valueText: _formatStartDateTime(_startDateTime),
                  onTap: () async {
                    final pickedTime = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay.fromDateTime(_startDateTime),
                    );
                    if (pickedTime != null && mounted) {
                      setState(() {
                        _startDateTime = DateTime(
                          _startDateTime.year,
                          _startDateTime.month,
                          _startDateTime.day,
                          pickedTime.hour,
                          pickedTime.minute,
                        );
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                // Row 3: `Repeat` -> `0h30Minute >`
                _TimerCleanRowCard(
                  rowKey: const Key('loop_repeat_duration_row'),
                  title: s.isEs ? 'Repetir' : 'Repeat',
                  valueText: _formatRepeatInterval(
                    _repeatHours,
                    _repeatMinutes,
                  ),
                  onTap: () => _pickRepeatDuration(context, isEs: s.isEs),
                ),
                const SizedBox(height: 10),
                // Row 4: `Add action` -> `ON >`
                _TimerCleanRowCard(
                  rowKey: const Key('loop_action_row'),
                  title: s.isEs ? 'Añadir acción' : 'Add action',
                  valueText: _startOn ? 'ON' : 'OFF',
                  onTap: () async {
                    final picked = await _showOnOffActionSheet(
                      context,
                      currentTurnOn: _startOn,
                      isEs: s.isEs,
                    );
                    if (picked != null && mounted) {
                      setState(() => _startOn = picked);
                    }
                  },
                ),
                const SizedBox(height: 10),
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
                        value: _enabledFlag,
                        onChanged: (val) =>
                            setState(() => _enabledFlag = val),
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
                  const SizedBox(height: 10),
                  Container(
                    color: cardBg,
                    padding: const EdgeInsets.all(16),
                    child: _ChannelTargetSelector(
                      isEs: s.isEs,
                      channelCount: channelCount,
                      selectedChannel: _targetChannel,
                      onChanged: (ch) => setState(() => _targetChannel = ch),
                    ),
                  ),
                ],
                if (loops.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 36),
                  Material(
                    color: cardBg,
                    child: InkWell(
                      key: const Key('loop_delete_btn'),
                      onTap: _saving
                          ? null
                          : () async {
                              final idToRemove = _editingId ?? loops.first.id;
                              final updated = device.timers
                                  .where((t) => t.id != idToRemove)
                                  .toList();
                              await _saveTimers(device, platformDev, updated);
                              if (mounted) {
                                setState(() {
                                  _editingId = null;
                                  _enabledFlag = false;
                                });
                              }
                            },
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        alignment: Alignment.center,
                        child: Text(
                          s.isEs ? 'Eliminar' : 'Delete',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w400,
                            color: Color(0xFFE53935),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 28),
              ],
            ),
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

class _CompactTimerRowTile extends StatelessWidget {
  const _CompactTimerRowTile({
    super.key,
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.actionText,
    required this.enabled,
    required this.busy,
    required this.onTap,
    required this.onToggle,
  });

  final bool selected;
  final String title;
  final String subtitle;
  final String actionText;
  final bool enabled;
  final bool busy;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final cardBg = p.isDark ? p.cardSurface : const Color(0xFFFFFFFF);
    return Material(
      color: cardBg,
      child: InkWell(
        onTap: busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          child: Row(
            children: <Widget>[
              Container(
                width: 4,
                height: 30,
                decoration: BoxDecoration(
                  color: selected
                      ? const Color(0xFF3598FF)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            fontFamily: AppTokens.fontNumbers,
                            color: p.isDark
                                ? p.textPrimary
                                : const Color(0xFF1A1D21),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          actionText,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF3598FF),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: p.isDark
                            ? p.textSecondary
                            : const Color(0xFF8C9198),
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: enabled,
                onChanged: busy ? null : onToggle,
                activeThumbColor: const Color(0xFF1E90FF),
                activeTrackColor: const Color(0xFFB6DCFF),
                inactiveThumbColor: Colors.white,
                inactiveTrackColor: p.isDark
                    ? const Color(0xFF3E4552)
                    : const Color(0xFFE2E5EA),
                trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
              ),
            ],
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
  return Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      builder: (_) => SwitchActionPickerScreen(
        initialTurnOn: currentTurnOn,
        isEs: isEs,
      ),
    ),
  );
}

/// Dedicated full-screen `Action` (`Acción`) view matching `media_1794144549721_fc89a314.png`:
/// White AppBar (`<-`, `Action` / `Acción`, `Save` / `Guardar`), and a full-width
/// `#FFFFFF` card titled `Switch` (`Interruptor`) containing two side-by-side
/// rounded tiles (`ON` and `OFF`) with a sky-blue checkmark circle on the active tile.
class SwitchActionPickerScreen extends StatefulWidget {
  const SwitchActionPickerScreen({
    super.key,
    required this.initialTurnOn,
    required this.isEs,
  });

  final bool initialTurnOn;
  final bool isEs;

  @override
  State<SwitchActionPickerScreen> createState() =>
      _SwitchActionPickerScreenState();
}

class _SwitchActionPickerScreenState extends State<SwitchActionPickerScreen> {
  late bool _turnOn;

  @override
  void initState() {
    super.initState();
    _turnOn = widget.initialTurnOn;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isDark = p.isDark;
    final canvasBg = isDark ? p.pageBg : const Color(0xFFF4F5F7);
    final cardBg = isDark ? p.cardSurface : const Color(0xFFFFFFFF);
    final tileBg = isDark ? p.elevatedInput : const Color(0xFFF8F9FB);

    return Scaffold(
      backgroundColor: canvasBg,
      appBar: AppBar(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_rounded,
            color: isDark ? p.textPrimary : const Color(0xFF1A1D21),
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          widget.isEs ? 'Acción' : 'Action',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: isDark ? p.textPrimary : const Color(0xFF1A1D21),
          ),
        ),
        actions: <Widget>[
          TextButton(
            key: const Key('action_picker_save_btn'),
            onPressed: () => Navigator.of(context).pop(_turnOn),
            child: Text(
              widget.isEs ? 'Guardar' : 'Save',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: isDark ? p.textPrimary : const Color(0xFF1A1D21),
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SizedBox(height: 12),
          Container(
            color: cardBg,
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  widget.isEs ? 'Interruptor' : 'Switch',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w400,
                    color: isDark ? p.textPrimary : const Color(0xFF333333),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: InkWell(
                        key: const Key('timer_action_on_chip'),
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(() => _turnOn = true),
                        child: Container(
                          height: 74,
                          decoration: BoxDecoration(
                            color: tileBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (_turnOn) ...<Widget>[
                                Container(
                                  width: 21,
                                  height: 21,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF3598FF),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.check_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              Text(
                                'ON',
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: _turnOn
                                      ? FontWeight.w500
                                      : FontWeight.w400,
                                  color: _turnOn
                                      ? const Color(0xFF3598FF)
                                      : (isDark
                                          ? p.textPrimary
                                          : const Color(0xFF333333)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: InkWell(
                        key: const Key('timer_action_off_chip'),
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(() => _turnOn = false),
                        child: Container(
                          height: 74,
                          decoration: BoxDecoration(
                            color: tileBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (!_turnOn) ...<Widget>[
                                Container(
                                  width: 21,
                                  height: 21,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF3598FF),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.check_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              Text(
                                'OFF',
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: !_turnOn
                                      ? FontWeight.w500
                                      : FontWeight.w400,
                                  color: !_turnOn
                                      ? const Color(0xFF3598FF)
                                      : (isDark
                                          ? p.textPrimary
                                          : const Color(0xFF333333)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Dedicated full-screen `Repeat` (`Repetir`) view matching `media_1794144572668_5442da17.png`:
/// White AppBar (`<-`, `Repeat` / `Repetir`, `Save` / `Guardar`), and a full-width
/// `#FFFFFF` 7-row weekday checklist (`Sun`..`Sat` / `Dom`..`Sáb`) with hairline
/// dividers and right sky-blue checkmarks (`#3598FF`).
class ScheduleRepeatPickerScreen extends StatefulWidget {
  const ScheduleRepeatPickerScreen({
    super.key,
    required this.initialMask,
    required this.isEs,
  });

  final int initialMask;
  final bool isEs;

  @override
  State<ScheduleRepeatPickerScreen> createState() =>
      _ScheduleRepeatPickerScreenState();
}

class _ScheduleRepeatPickerScreenState
    extends State<ScheduleRepeatPickerScreen> {
  late int _mask;

  static const List<({int bit, String es, String en})> _days =
      <({int bit, String es, String en})>[
    (bit: 0, es: 'Dom', en: 'Sun'),
    (bit: 1, es: 'Lun', en: 'Mon'),
    (bit: 2, es: 'Mar', en: 'Tue'),
    (bit: 3, es: 'Mié', en: 'Wed'),
    (bit: 4, es: 'Jue', en: 'Thu'),
    (bit: 5, es: 'Vie', en: 'Fri'),
    (bit: 6, es: 'Sáb', en: 'Sat'),
  ];

  @override
  void initState() {
    super.initState();
    _mask = widget.initialMask & 0x7F;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isDark = p.isDark;
    final canvasBg = isDark ? p.pageBg : const Color(0xFFF4F5F7);
    final cardBg = isDark ? p.cardSurface : const Color(0xFFFFFFFF);
    final dividerColor = isDark ? p.dividerLine : const Color(0xFFF1F3F5);

    return Scaffold(
      backgroundColor: canvasBg,
      appBar: AppBar(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_rounded,
            color: isDark ? p.textPrimary : const Color(0xFF1A1D21),
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          widget.isEs ? 'Repetir' : 'Repeat',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: isDark ? p.textPrimary : const Color(0xFF1A1D21),
          ),
        ),
        actions: <Widget>[
          TextButton(
            key: const Key('repeat_picker_save_btn'),
            onPressed: () => Navigator.of(context).pop(_mask),
            child: Text(
              widget.isEs ? 'Guardar' : 'Save',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: isDark ? p.textPrimary : const Color(0xFF1A1D21),
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 12, bottom: 28),
        children: <Widget>[
          Material(
            color: cardBg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (int i = 0; i < _days.length; i++) ...<Widget>[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 0.7,
                      indent: 18,
                      color: dividerColor,
                    ),
                  InkWell(
                    key: Key('repeat_day_${_days[i].en.toLowerCase()}'),
                    onTap: () => setState(() {
                      _mask ^= (1 << _days[i].bit);
                    }),
                    child: Container(
                      height: 55,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              widget.isEs ? _days[i].es : _days[i].en,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w400,
                                color: isDark
                                    ? p.textPrimary
                                    : const Color(0xFF1F2937),
                              ),
                            ),
                          ),
                          if ((_mask & (1 << _days[i].bit)) != 0)
                            const Icon(
                              Icons.check_rounded,
                              size: 20,
                              color: Color(0xFF3598FF),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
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
