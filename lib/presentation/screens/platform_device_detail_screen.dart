import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../application/controllers/platform_fleet_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/platform_device.dart';
import '../../infrastructure/provisioning/provisioning_manager.dart';
import '../l10n/app_strings.dart';
import '../l10n/presentation_labels.dart';
import '../theme/app_tokens.dart';
import 'switch_detail_screen.dart';

/// Capability-driven device detail & settings view (`plan.md` §5, §7.2):
/// - Pure Smart Switches delegate directly to the unified `SwitchDetailScreen`
///   (zero intermediate wrapper screen).
/// - Vehicle / GPS Tracker (embedded map + speed/heading/coordinates)
/// - Monitoring / GLP Sensor (tank level, pressure, temperature, battery)
/// - Device Configuration (Rename, Room assignment, Unbind)
class PlatformDeviceDetailScreen extends StatelessWidget {
  const PlatformDeviceDetailScreen({
    super.key,
    required this.deviceId,
    required this.platformFleetController,
    this.localFleetController,
    this.provisioningManager,
    this.offlineMapTiles = false,
  });

  final String deviceId;
  final PlatformFleetController platformFleetController;
  final SwitchFleetController? localFleetController;
  final ProvisioningManager? provisioningManager;
  final bool offlineMapTiles;

  Future<void> _showEditDialog(
    BuildContext context,
    PlatformDevice device,
  ) async {
    final es = UiPreferencesScope.of(context).strings.isEs;
    final rooms = platformFleetController.availableRooms;

    final result = await showDialog<({String name, String room})>(
      context: context,
      builder: (_) => _EditDeviceDialog(
        initialName: device.name,
        initialRoom: device.room,
        rooms: rooms,
        es: es,
      ),
    );

    if (result != null && result.name.isNotEmpty) {
      await platformFleetController.renameAndMoveRoom(
        device,
        name: result.name,
        room: result.room,
      );
    }
  }

  Future<void> _confirmUnbind(
    BuildContext context,
    PlatformDevice device,
  ) async {
    final es = UiPreferencesScope.of(context).strings.isEs;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(es ? 'Desvincular equipo' : 'Unlink Device'),
        content: Text(
          es
              ? '¿Deseas desvincular "${device.name}" de tu cuenta? El equipo borrará sus credenciales guardadas y volverá al modo de emparejamiento rápido.'
              : 'Do you want to unlink "${device.name}" from your account? The device will clear its credentials and return to Quick Pairing mode.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(es ? 'Cancelar' : 'Cancel'),
          ),
          FilledButton(
            key: const Key('device_detail_confirm_unbind_btn'),
            style: FilledButton.styleFrom(
              backgroundColor: context.palette.statusDanger,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(es ? 'Desvincular' : 'Unlink'),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      final res = await platformFleetController.unbindDevice(device);
      if (res.isOk && context.mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final lang = UiPreferencesScope.of(context).language;
    final es = lang == AppLanguage.es;

    return ListenableBuilder(
      listenable: platformFleetController,
      builder: (context, _) {
        final device = platformFleetController.findById(deviceId);
        if (device == null) {
          return Scaffold(
            backgroundColor: p.pageBg,
            appBar: AppBar(),
            body: Center(
              child: Text(
                es ? 'Equipo no disponible.' : 'Device unavailable.',
                style: TextStyle(color: p.textSecondary),
              ),
            ),
          );
        }

        // Pure Smart Switches open the official full-featured SwitchDetailScreen directly.
        if (device.primaryCategory == PlatformDeviceCategory.smartSwitch) {
          return SwitchDetailScreen(
            deviceId: device.chipId.isNotEmpty ? device.chipId : device.id,
            platformDeviceId: device.id,
            fleetController: localFleetController,
            platformFleetController: platformFleetController,
            provisioningManager: provisioningManager,
          );
        }

        final busy = platformFleetController.isBusy(device.id);
        final statusLabel = PresentationLabels.formatOperationalStatus(
          device.operationalStatus,
          onlineLanFallback: device.localSwitch?.onlineLan ?? false,
          language: lang,
        );
        final categoryLabel = PresentationLabels.formatCategoryLabel(
          device.primaryCategory,
          language: lang,
        );
        final updatedLabel = PresentationLabels.formatRelativeUpdate(
          device.lastCommunication,
          language: lang,
        );

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(
            titleSpacing: 4,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  device.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: device.isOnline ? p.statusOnline : p.textHint,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        statusLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: device.isOnline
                              ? p.statusOnline
                              : p.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            actions: <Widget>[
              IconButton(
                key: const Key('device_detail_edit_btn'),
                tooltip: es ? 'Editar nombre y espacio' : 'Edit name and room',
                onPressed: busy ? null : () => _showEditDialog(context, device),
                icon: Icon(
                  Icons.edit_outlined,
                  size: 20,
                  color: p.textSecondary,
                ),
              ),
              IconButton(
                key: const Key('device_detail_unbind_btn'),
                tooltip: es ? 'Desvincular equipo' : 'Unlink device',
                onPressed: busy ? null : () => _confirmUnbind(context, device),
                icon: Icon(
                  Icons.link_off_rounded,
                  size: 20,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            children: <Widget>[
              // 1. Header Summary Card
              Container(
                padding: const EdgeInsets.all(AppTokens.spaceLg),
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  border: Border.all(color: p.dividerLine),
                  boxShadow: p.cardShadows,
                ),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: p.brandGradient,
                      ),
                      child: Icon(
                        switch (device.primaryCategory) {
                          PlatformDeviceCategory.gpsTracker =>
                            Icons.directions_car_filled_rounded,
                          PlatformDeviceCategory.telemetrySensor =>
                            Icons.propane_tank_outlined,
                          PlatformDeviceCategory.smartSwitch =>
                            Icons.power_settings_new_rounded,
                          PlatformDeviceCategory.multiPurpose =>
                            Icons.sensors_rounded,
                        },
                        color: Colors.white,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            categoryLabel,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${device.room.isNotEmpty ? "${device.room} • " : ""}$statusLabel • $updatedLabel',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              if (device.isSwitch) ...<Widget>[
                const SizedBox(height: AppTokens.spaceLg),
                _SwitchCapabilitySection(
                  device: device,
                  busy: busy,
                  onToggleChannel: (ch) => platformFleetController
                      .toggleSwitchChannel(device, channel: ch),
                ),
              ],

              if (device.isSensor) ...<Widget>[
                const SizedBox(height: AppTokens.spaceLg),
                _SensorCapabilitySection(device: device),
              ],

              if (device.isGps && device.hasCoordinates) ...<Widget>[
                const SizedBox(height: AppTokens.spaceLg),
                _GpsCapabilitySection(
                  device: device,
                  offlineMapTiles: offlineMapTiles,
                ),
              ],

              if (device.isSwitch) ...<Widget>[
                const SizedBox(height: AppTokens.spaceLg),
                Container(
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                    border: Border.all(color: p.dividerLine),
                    boxShadow: p.cardShadows,
                  ),
                  child: ListTile(
                    leading: Icon(Icons.schedule_rounded, color: p.brandPrimary),
                    title: Text(
                      es
                          ? 'Horarios, temporizadores y ajustes del relé'
                          : 'Schedules, timers & relay settings',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SwitchDetailScreen(
                          deviceId: device.chipId.isNotEmpty
                              ? device.chipId
                              : device.id,
                          platformDeviceId: device.id,
                          fleetController: localFleetController,
                          platformFleetController: platformFleetController,
                          provisioningManager: provisioningManager,
                        ),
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

class _SwitchCapabilitySection extends StatelessWidget {
  const _SwitchCapabilitySection({
    required this.device,
    required this.busy,
    required this.onToggleChannel,
  });

  final PlatformDevice device;
  final bool busy;
  final ValueChanged<int> onToggleChannel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final es = UiPreferencesScope.of(context).strings.isEs;
    final channels = device.channelCount;

    final powerW = device.metricDouble(
      const <String>['power_w', 'activePowerW', 'power'],
    );
    final voltageV = device.metricDouble(
      const <String>['voltage_v', 'voltageV', 'voltage'],
    );
    final currentA = device.metricDouble(
      const <String>['current_a', 'currentA', 'current'],
    );

    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceXl),
      decoration: BoxDecoration(
        color: p.cardSurface,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: p.dividerLine),
        boxShadow: p.cardShadows,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            es ? 'Control de encendido' : 'Power Control',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceLg),
          if (channels == 1)
            Center(
              child: InkWell(
                key: const Key('switch_detail_channel_1_btn'),
                borderRadius: BorderRadius.circular(999),
                onTap: busy ? null : () => onToggleChannel(1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 128,
                  height: 128,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: device.isChannelOn(1) ? p.brandGradient : null,
                    color: device.isChannelOn(1) ? null : p.elevatedInput,
                    boxShadow: p.cardShadows,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Icon(
                        Icons.power_settings_new_rounded,
                        size: 46,
                        color: device.isChannelOn(1)
                            ? Colors.white
                            : p.textSecondary,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        device.isChannelOn(1)
                            ? (es ? 'ENCENDIDO' : 'ON')
                            : (es ? 'APAGADO' : 'OFF'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: device.isChannelOn(1)
                              ? Colors.white
                              : p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            Wrap(
              spacing: AppTokens.spaceMd,
              runSpacing: AppTokens.spaceMd,
              children: List<Widget>.generate(channels, (idx) {
                final ch = idx + 1;
                final on = device.isChannelOn(ch);
                return SizedBox(
                  width: 145,
                  child: OutlinedButton.icon(
                    key: Key('switch_detail_channel_${ch}_btn'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      backgroundColor: on ? p.brandTintFill : p.elevatedInput,
                      side: BorderSide(
                        color: on ? p.brandPrimary : p.dividerLine,
                      ),
                    ),
                    onPressed: busy ? null : () => onToggleChannel(ch),
                    icon: Icon(
                      Icons.power_settings_new_rounded,
                      color: on ? p.brandPrimary : p.textSecondary,
                    ),
                    label: Text(
                      es ? 'Canal $ch' : 'Channel $ch',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: on ? p.brandPrimary : p.textPrimary,
                      ),
                    ),
                  ),
                );
              }),
            ),
          if (powerW != null || voltageV != null || currentA != null) ...<Widget>[
            const SizedBox(height: AppTokens.spaceXl),
            Divider(color: p.dividerLine),
            const SizedBox(height: AppTokens.spaceMd),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: <Widget>[
                if (powerW != null)
                  _MetricCell(
                    label: es ? 'Potencia' : 'Power',
                    value: '${powerW.toStringAsFixed(1)} W',
                  ),
                if (voltageV != null)
                  _MetricCell(
                    label: es ? 'Voltaje' : 'Voltage',
                    value: '${voltageV.toStringAsFixed(1)} V',
                  ),
                if (currentA != null)
                  _MetricCell(
                    label: es ? 'Corriente' : 'Current',
                    value: '${currentA.toStringAsFixed(2)} A',
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SensorCapabilitySection extends StatelessWidget {
  const _SensorCapabilitySection({required this.device});

  final PlatformDevice device;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final es = UiPreferencesScope.of(context).strings.isEs;

    final levelPct = device.metricDouble(
      const <String>['tank_level_pct', 'level_pct', 'glp_level', 'level'],
    );
    final pressureBar = device.metricDouble(
      const <String>['pressure_bar', 'pressure'],
    );
    final tempC = device.metricDouble(
      const <String>['temperature_c', 'temp_c', 'temperature'],
    );
    final batteryPct = device.metricDouble(
      const <String>['battery_pct', 'battery'],
    );

    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceXl),
      decoration: BoxDecoration(
        color: p.cardSurface,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: p.dividerLine),
        boxShadow: p.cardShadows,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            es ? 'Lecturas del sensor' : 'Sensor Readings',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceLg),
          if (levelPct != null) ...<Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  es ? 'Nivel disponible' : 'Available level',
                  style: TextStyle(color: p.textSecondary),
                ),
                Text(
                  '${levelPct.toStringAsFixed(1)} %',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: p.brandPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppTokens.radiusPill),
              child: LinearProgressIndicator(
                value: (levelPct / 100.0).clamp(0.0, 1.0),
                minHeight: 10,
                backgroundColor: p.elevatedInput,
                color: levelPct < 20 ? p.statusDanger : p.brandPrimary,
              ),
            ),
            const SizedBox(height: AppTokens.spaceLg),
          ],
          Wrap(
            spacing: AppTokens.spaceXl,
            runSpacing: AppTokens.spaceMd,
            children: <Widget>[
              if (pressureBar != null)
                _MetricCell(
                  label: es ? 'Presión' : 'Pressure',
                  value: '${pressureBar.toStringAsFixed(2)} bar',
                ),
              if (tempC != null)
                _MetricCell(
                  label: es ? 'Temperatura' : 'Temperature',
                  value: '${tempC.toStringAsFixed(1)} °C',
                ),
              if (batteryPct != null)
                _MetricCell(
                  label: es ? 'Batería' : 'Battery',
                  value: '${batteryPct.round()} %',
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GpsCapabilitySection extends StatelessWidget {
  const _GpsCapabilitySection({
    required this.device,
    required this.offlineMapTiles,
  });

  final PlatformDevice device;
  final bool offlineMapTiles;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final es = UiPreferencesScope.of(context).strings.isEs;
    final pos = device.latestPosition!;
    const publicToken = String.fromEnvironment('MAPBOX_ACCESS_TOKEN');
    final tileUrl = (publicToken.isNotEmpty && !publicToken.startsWith('sk.'))
        ? 'https://api.mapbox.com/styles/v1/mapbox/${p.isDark ? "dark-v11" : "streets-v12"}/tiles/512/{z}/{x}/{y}@2x?access_token=$publicToken'
        : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: p.cardSurface,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: p.dividerLine),
        boxShadow: p.cardShadows,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                es ? 'Ubicación actual' : 'Current Location',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: p.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                device.isLivePosition
                    ? (es ? 'En tiempo real' : 'Live')
                    : (es ? 'Última conocida' : 'Last known'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: p.brandPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceMd),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            child: SizedBox(
              height: 190,
              child: FlutterMap(
                options: MapOptions(
                  initialCenter: LatLng(pos.latitude, pos.longitude),
                  initialZoom: 14.5,
                ),
                children: <Widget>[
                  if (!offlineMapTiles)
                    TileLayer(
                      urlTemplate: tileUrl,
                      userAgentPackageName: 'com.iotplatform.mobile',
                    ),
                  MarkerLayer(
                    markers: <Marker>[
                      Marker(
                        point: LatLng(pos.latitude, pos.longitude),
                        width: 40,
                        height: 40,
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.statusOnline,
                            border: Border.all(color: Colors.white, width: 2.5),
                          ),
                          child: const Icon(
                            Icons.navigation_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: <Widget>[
              _MetricCell(
                label: es ? 'Velocidad' : 'Speed',
                value: '${(pos.speedKph ?? 0).toStringAsFixed(1)} km/h',
              ),
              _MetricCell(
                label: es ? 'Rumbo' : 'Heading',
                value: '${(pos.heading ?? 0).round()}°',
              ),
              _MetricCell(
                label: es ? 'Coordenadas' : 'Coordinates',
                value:
                    '${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)}',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  const _MetricCell({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(fontSize: 12, color: p.textSecondary),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            fontFamily: AppTokens.fontNumbers,
            color: p.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _EditDeviceDialog extends StatefulWidget {
  const _EditDeviceDialog({
    required this.initialName,
    required this.initialRoom,
    required this.rooms,
    required this.es,
  });

  final String initialName;
  final String initialRoom;
  final List<String> rooms;
  final bool es;

  @override
  State<_EditDeviceDialog> createState() => _EditDeviceDialogState();
}

class _EditDeviceDialogState extends State<_EditDeviceDialog> {
  late final TextEditingController _nameCtrl;
  late String _selectedRoom;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialName);
    _selectedRoom = widget.initialRoom;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final es = widget.es;
    return AlertDialog(
      title: Text(es ? 'Editar equipo' : 'Edit Device'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            key: const Key('device_detail_rename_input'),
            controller: _nameCtrl,
            decoration: InputDecoration(
              labelText: es ? 'Nombre del equipo' : 'Device name',
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          DropdownButtonFormField<String>(
            initialValue:
                widget.rooms.contains(_selectedRoom) ? _selectedRoom : null,
            decoration: InputDecoration(
              labelText: es ? 'Espacio o habitación' : 'Room or area',
            ),
            items: <DropdownMenuItem<String>>[
              for (final r in widget.rooms)
                DropdownMenuItem<String>(value: r, child: Text(r)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _selectedRoom = v);
            },
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(es ? 'Cancelar' : 'Cancel'),
        ),
        FilledButton(
          key: const Key('device_detail_save_rename_btn'),
          onPressed: () => Navigator.of(context).pop((
            name: _nameCtrl.text.trim(),
            room: _selectedRoom,
          )),
          child: Text(es ? 'Guardar' : 'Save'),
        ),
      ],
    );
  }
}
