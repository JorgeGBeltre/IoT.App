import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../application/controllers/platform_fleet_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/platform_device.dart';
import '../l10n/app_strings.dart';
import '../l10n/presentation_labels.dart';
import '../theme/app_tokens.dart';
import '../widgets/liquid_crystal_surface.dart';
import 'platform_device_detail_screen.dart';

enum MapCategoryFilter { all, trackers, sensors, switches }

enum MapConnectionFilter { all, online, offline }

/// Interactive real-time device & fleet map (`plan.md` §4, §7.2, §13.10).
/// Configured via `--dart-define=MAPBOX_ACCESS_TOKEN=...` with spatial marker
/// clustering, live SignalR updates, category/status filters, auto-centering,
/// and zero map-provider technical branding exposed in the UI.
class FleetMapScreen extends StatefulWidget {
  const FleetMapScreen({
    super.key,
    required this.platformFleetController,
    this.localFleetController,
    this.initialSelectedDeviceId,
    this.offlineTiles = false,
  });

  final PlatformFleetController platformFleetController;
  final SwitchFleetController? localFleetController;
  final String? initialSelectedDeviceId;
  final bool offlineTiles;

  @override
  State<FleetMapScreen> createState() => _FleetMapScreenState();
}

class _FleetMapScreenState extends State<FleetMapScreen> {
  static const String _publicTileToken =
      String.fromEnvironment('MAPBOX_ACCESS_TOKEN');

  final MapController _mapController = MapController();

  MapCategoryFilter _categoryFilter = MapCategoryFilter.all;
  MapConnectionFilter _connectionFilter = MapConnectionFilter.all;
  String? _selectedDeviceId;
  bool _followSelected = true;
  double _currentZoom = 12.5;
  bool _mapReady = false;

  @override
  void initState() {
    super.initState();
    _selectedDeviceId = widget.initialSelectedDeviceId;
    widget.platformFleetController.addListener(_onFleetChanged);
  }

  @override
  void dispose() {
    widget.platformFleetController.removeListener(_onFleetChanged);
    _mapController.dispose();
    super.dispose();
  }

  void _onFleetChanged() {
    if (!_mapReady || !_followSelected || _selectedDeviceId == null) return;
    final target = widget.platformFleetController.findById(_selectedDeviceId!);
    if (target != null && target.hasCoordinates) {
      final pos = target.latestPosition!;
      _mapController.move(
        LatLng(pos.latitude, pos.longitude),
        math.max(_currentZoom, 14.5),
      );
    }
  }

  List<PlatformDevice> _filteredLocatedDevices(List<PlatformDevice> all) {
    return all.where((d) {
      if (!d.hasCoordinates) return false;
      if (_connectionFilter == MapConnectionFilter.online && !d.isOnline) {
        return false;
      }
      if (_connectionFilter == MapConnectionFilter.offline && d.isOnline) {
        return false;
      }
      return switch (_categoryFilter) {
        MapCategoryFilter.all => true,
        MapCategoryFilter.trackers => d.isGps,
        MapCategoryFilter.sensors => d.isSensor,
        MapCategoryFilter.switches => d.isSwitch,
      };
    }).toList();
  }

  /// Spatial clustering when zoom < 14 so dense device fleets remain readable.
  List<_MapCluster> _computeClusters(List<PlatformDevice> devices) {
    if (devices.isEmpty) return const <_MapCluster>[];
    if (_currentZoom >= 14.0 || devices.length == 1) {
      return devices
          .map(
            (d) => _MapCluster(
              center: LatLng(
                d.latestPosition!.latitude,
                d.latestPosition!.longitude,
              ),
              members: <PlatformDevice>[d],
            ),
          )
          .toList();
    }

    // Angular radius scales inversely with zoom level
    final thresholdDeg = 180.0 / math.pow(2.0, _currentZoom - 2.0);
    final used = List<bool>.filled(devices.length, false);
    final clusters = <_MapCluster>[];

    for (var i = 0; i < devices.length; i++) {
      if (used[i]) continue;
      used[i] = true;
      final seed = devices[i];
      final group = <PlatformDevice>[seed];
      var sumLat = seed.latestPosition!.latitude;
      var sumLon = seed.latestPosition!.longitude;

      for (var j = i + 1; j < devices.length; j++) {
        if (used[j]) continue;
        final other = devices[j];
        final dLat =
            (other.latestPosition!.latitude - seed.latestPosition!.latitude)
                .abs();
        final dLon =
            (other.latestPosition!.longitude - seed.latestPosition!.longitude)
                .abs();
        if (dLat <= thresholdDeg && dLon <= thresholdDeg) {
          used[j] = true;
          group.add(other);
          sumLat += other.latestPosition!.latitude;
          sumLon += other.latestPosition!.longitude;
        }
      }

      clusters.add(
        _MapCluster(
          center: LatLng(sumLat / group.length, sumLon / group.length),
          members: group,
        ),
      );
    }

    return clusters;
  }

  void _fitAllDevices(List<PlatformDevice> located) {
    if (!_mapReady || located.isEmpty) return;
    if (located.length == 1) {
      final p = located.first.latestPosition!;
      setState(() => _currentZoom = 15.0);
      _mapController.move(LatLng(p.latitude, p.longitude), 15.0);
      return;
    }

    var minLat = 90.0;
    var maxLat = -90.0;
    var minLon = 180.0;
    var maxLon = -180.0;
    for (final d in located) {
      final pos = d.latestPosition!;
      if (pos.latitude < minLat) minLat = pos.latitude;
      if (pos.latitude > maxLat) maxLat = pos.latitude;
      if (pos.longitude < minLon) minLon = pos.longitude;
      if (pos.longitude > maxLon) maxLon = pos.longitude;
    }

    final center = LatLng((minLat + maxLat) / 2.0, (minLon + maxLon) / 2.0);
    final span = math.max((maxLat - minLat).abs(), (maxLon - minLon).abs());
    final nextZoom = span < 0.01
        ? 15.0
        : span < 0.05
            ? 13.0
            : span < 0.25
                ? 11.0
                : span < 1.5
                    ? 8.5
                    : 5.5;
    setState(() {
      _followSelected = false;
      _currentZoom = nextZoom;
    });
    _mapController.move(center, nextZoom);
  }

  String _resolveTileUrlTemplate(bool isDark) {
    if (_publicTileToken.isNotEmpty && !_publicTileToken.startsWith('sk.')) {
      final styleId = isDark ? 'dark-v11' : 'streets-v12';
      return 'https://api.mapbox.com/styles/v1/mapbox/$styleId/tiles/512/{z}/{x}/{y}@2x?access_token=$_publicTileToken';
    }
    return 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final uiPrefs = UiPreferencesScope.of(context);
    final es = uiPrefs.strings.isEs;

    return ListenableBuilder(
      listenable: widget.platformFleetController,
      builder: (context, _) {
        final allDevices = widget.platformFleetController.devices;
        final located = _filteredLocatedDevices(allDevices);
        final clusters = _computeClusters(located);

        PlatformDevice? selectedDevice;
        if (_selectedDeviceId != null) {
          for (final d in located) {
            if (d.id == _selectedDeviceId || d.chipId == _selectedDeviceId) {
              selectedDevice = d;
              break;
            }
          }
        }
        selectedDevice ??= located.isNotEmpty ? located.first : null;

        final initialCenter = selectedDevice != null
            ? LatLng(
                selectedDevice.latestPosition!.latitude,
                selectedDevice.latestPosition!.longitude,
              )
            : const LatLng(18.4861, -69.9312);

        return Stack(
          children: <Widget>[
            // 1. Interactive Vector/Raster Map Canvas
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: p.isDark
                      ? const Color(0xFF121822)
                      : const Color(0xFFE9F0F8),
                ),
                child: FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: initialCenter,
                    initialZoom: _currentZoom,
                    onMapReady: () {
                      _mapReady = true;
                    },
                    onPositionChanged: (camera, hasGesture) {
                      if ((camera.zoom - _currentZoom).abs() > 0.15) {
                        setState(() => _currentZoom = camera.zoom);
                      }
                      if (hasGesture && _followSelected) {
                        setState(() => _followSelected = false);
                      }
                    },
                  ),
                  children: <Widget>[
                    if (!widget.offlineTiles)
                      TileLayer(
                        urlTemplate: _resolveTileUrlTemplate(p.isDark),
                        userAgentPackageName: 'com.iotplatform.mobile',
                      ),
                    MarkerLayer(
                      markers: <Marker>[
                        for (final cluster in clusters)
                          if (cluster.isCluster)
                            Marker(
                              point: cluster.center,
                              width: 52,
                              height: 52,
                              child: GestureDetector(
                                key: Key(
                                  'map_cluster_marker_${cluster.members.length}',
                                ),
                                onTap: () {
                                  final nextZoom =
                                      math.min(_currentZoom + 2.5, 16.5);
                                  setState(() => _currentZoom = nextZoom);
                                  if (_mapReady) {
                                    _mapController.move(
                                      cluster.center,
                                      nextZoom,
                                    );
                                  }
                                },
                                child: Container(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: p.brandGradient,
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 2.5,
                                    ),
                                    boxShadow: p.cardShadows,
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    '${cluster.members.length}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                              ),
                            )
                          else
                            _buildSingleDeviceMarker(
                              context,
                              cluster.members.first,
                              isSelected:
                                  selectedDevice?.id == cluster.members.first.id,
                            ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // 2. Top Filter Strip (Categories + Connection Status)
            Positioned(
              top: AppTokens.spaceSm,
              left: AppTokens.spaceMd,
              right: AppTokens.spaceMd,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: <Widget>[
                        _MapFilterPill(
                          label: es
                              ? 'Todos (${located.length})'
                              : 'All (${located.length})',
                          selected: _categoryFilter == MapCategoryFilter.all,
                          onTap: () => setState(
                            () => _categoryFilter = MapCategoryFilter.all,
                          ),
                        ),
                        const SizedBox(width: 6),
                        _MapFilterPill(
                          label: es ? 'Rastreadores' : 'Trackers',
                          selected:
                              _categoryFilter == MapCategoryFilter.trackers,
                          onTap: () => setState(
                            () => _categoryFilter = MapCategoryFilter.trackers,
                          ),
                        ),
                        const SizedBox(width: 6),
                        _MapFilterPill(
                          label: es ? 'Sensores' : 'Sensors',
                          selected:
                              _categoryFilter == MapCategoryFilter.sensors,
                          onTap: () => setState(
                            () => _categoryFilter = MapCategoryFilter.sensors,
                          ),
                        ),
                        const SizedBox(width: 6),
                        _MapFilterPill(
                          label: es ? 'Interruptores' : 'Switches',
                          selected:
                              _categoryFilter == MapCategoryFilter.switches,
                          onTap: () => setState(
                            () => _categoryFilter = MapCategoryFilter.switches,
                          ),
                        ),
                        const SizedBox(width: 6),
                        _MapFilterPill(
                          label: es ? 'En línea' : 'Online',
                          selected:
                              _connectionFilter == MapConnectionFilter.online,
                          onTap: () => setState(() {
                            _connectionFilter =
                                _connectionFilter == MapConnectionFilter.online
                                    ? MapConnectionFilter.all
                                    : MapConnectionFilter.online;
                          }),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // 3. Floating Map Controls (Encuadrar todos / Seguimiento / Actualizar)
            Positioned(
              right: AppTokens.spaceMd,
              top: 58,
              child: Column(
                children: <Widget>[
                  _FloatingMapActionButton(
                    tooltip: es ? 'Encuadrar todos' : 'Fit all',
                    icon: Icons.fullscreen_rounded,
                    onTap: () => _fitAllDevices(located),
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
                  _FloatingMapActionButton(
                    tooltip: es ? 'Seguir seleccionado' : 'Follow selected',
                    icon: _followSelected
                        ? Icons.my_location_rounded
                        : Icons.location_searching_rounded,
                    active: _followSelected,
                    onTap: () {
                      setState(() => _followSelected = !_followSelected);
                      if (_followSelected && selectedDevice != null) {
                        final pos = selectedDevice.latestPosition!;
                        if (_mapReady) {
                          _mapController.move(
                            LatLng(pos.latitude, pos.longitude),
                            math.max(_currentZoom, 15.0),
                          );
                        }
                      }
                    },
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
                  _FloatingMapActionButton(
                    tooltip: es ? 'Actualizar ubicaciones' : 'Refresh locations',
                    icon: Icons.refresh_rounded,
                    onTap: widget.platformFleetController.refreshDevices,
                  ),
                ],
              ),
            ),

            // 4. Empty Located Devices Banner OR Selected Device Bottom Sheet Card
            if (located.isEmpty)
              Positioned(
                left: AppTokens.spaceLg,
                right: AppTokens.spaceLg,
                bottom: AppTokens.spaceLg,
                child: LiquidCrystalSheet(
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  padding: const EdgeInsets.all(AppTokens.spaceLg),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        Icons.location_off_outlined,
                        color: p.brandPrimary,
                        size: 28,
                      ),
                      const SizedBox(width: AppTokens.spaceMd),
                      Expanded(
                        child: Text(
                          es
                              ? 'Aún no hay dispositivos con ubicación reportada para el filtro seleccionado.'
                              : 'No devices with reported location match the selected filter yet.',
                          style: TextStyle(
                            fontSize: 13.5,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else if (selectedDevice != null)
              Positioned(
                left: AppTokens.spaceMd,
                right: AppTokens.spaceMd,
                bottom: AppTokens.spaceMd,
                child: _SelectedDeviceMapSheet(
                  device: selectedDevice,
                  onOpenDetails: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PlatformDeviceDetailScreen(
                          deviceId: selectedDevice!.id,
                          platformFleetController:
                              widget.platformFleetController,
                          localFleetController: widget.localFleetController,
                          offlineMapTiles: widget.offlineTiles,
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

  Marker _buildSingleDeviceMarker(
    BuildContext context,
    PlatformDevice device, {
    required bool isSelected,
  }) {
    final p = context.palette;
    final pos = device.latestPosition!;
    final markerColor = device.hasAlert
        ? p.statusDanger
        : (device.isOnline ? p.statusOnline : p.textSecondary);

    final iconData = switch (device.primaryCategory) {
      PlatformDeviceCategory.gpsTracker => Icons.directions_car_filled_rounded,
      PlatformDeviceCategory.telemetrySensor => Icons.propane_tank_outlined,
      PlatformDeviceCategory.smartSwitch => Icons.power_settings_new_rounded,
      PlatformDeviceCategory.multiPurpose => Icons.sensors_rounded,
    };

    return Marker(
      point: LatLng(pos.latitude, pos.longitude),
      width: isSelected ? 52 : 42,
      height: isSelected ? 52 : 42,
      child: GestureDetector(
        key: Key('map_device_marker_${device.id}'),
        onTap: () {
          setState(() {
            _selectedDeviceId = device.id;
            _followSelected = true;
          });
          if (_mapReady) {
            _mapController.move(
              LatLng(pos.latitude, pos.longitude),
              math.max(_currentZoom, 14.5),
            );
          }
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: markerColor,
            border: Border.all(
              color: Colors.white,
              width: isSelected ? 3.0 : 2.0,
            ),
            boxShadow: p.cardShadows,
          ),
          alignment: Alignment.center,
          child: Icon(
            iconData,
            color: Colors.white,
            size: isSelected ? 24 : 19,
          ),
        ),
      ),
    );
  }
}

final class _MapCluster {
  const _MapCluster({
    required this.center,
    required this.members,
  });

  final LatLng center;
  final List<PlatformDevice> members;

  bool get isCluster => members.length > 1;
}

class _MapFilterPill extends StatelessWidget {
  const _MapFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final radius = BorderRadius.circular(AppTokens.radiusPill);
    if (selected) {
      return Material(
        color: p.brandPrimary,
        borderRadius: radius,
        elevation: 2,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ),
      );
    }

    return LiquidCrystalChrome(
      borderRadius: radius,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FloatingMapActionButton extends StatelessWidget {
  const _FloatingMapActionButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.active = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (active) {
      return Material(
        color: p.brandPrimary,
        shape: const CircleBorder(),
        elevation: 3,
        child: IconButton(
          tooltip: tooltip,
          onPressed: onTap,
          icon: Icon(icon, size: 20, color: Colors.white),
        ),
      );
    }

    return LiquidCrystalChrome(
      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: IconButton(
          tooltip: tooltip,
          onPressed: onTap,
          icon: Icon(icon, size: 20, color: p.textPrimary),
        ),
      ),
    );
  }
}

class _SelectedDeviceMapSheet extends StatelessWidget {
  const _SelectedDeviceMapSheet({
    required this.device,
    required this.onOpenDetails,
  });

  final PlatformDevice device;
  final VoidCallback onOpenDetails;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final lang = UiPreferencesScope.of(context).language;
    final es = lang == AppLanguage.es;
    final pos = device.latestPosition!;
    final statusText = PresentationLabels.formatOperationalStatus(
      device.operationalStatus,
      onlineLanFallback: device.localSwitch?.onlineLan ?? false,
      language: lang,
    );
    final categoryText = PresentationLabels.formatCategoryLabel(
      device.primaryCategory,
      language: lang,
    );
    final updatedText = PresentationLabels.formatRelativeUpdate(
      pos.recordedAt,
      language: lang,
    );
    final positionBadge = device.isLivePosition
        ? (es ? 'Posición en tiempo real' : 'Live position')
        : (es ? 'Última ubicación conocida' : 'Last known location');

    return LiquidCrystalSheet(
      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: device.isOnline ? p.statusOnline : p.textHint,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  device.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: p.brandTintFill,
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                ),
                child: Text(
                  positionBadge,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: p.brandPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '$categoryText • $statusText • $updatedText',
            style: TextStyle(fontSize: 12.5, color: p.textSecondary),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Row(
            children: <Widget>[
              if (pos.speedKph != null) ...<Widget>[
                Icon(Icons.speed_rounded, size: 15, color: p.brandPrimary),
                const SizedBox(width: 4),
                Text(
                  '${pos.speedKph!.toStringAsFixed(1)} km/h',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(width: 14),
              ],
              if (pos.heading != null) ...<Widget>[
                Icon(Icons.explore_outlined, size: 15, color: p.brandPrimary),
                const SizedBox(width: 4),
                Text(
                  '${pos.heading!.round()}°',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(width: 14),
              ],
              const Spacer(),
              FilledButton.tonalIcon(
                key: const Key('map_open_device_detail_btn'),
                onPressed: onOpenDetails,
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: Text(es ? 'Ver equipo' : 'View device'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
