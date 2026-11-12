import 'package:flutter/material.dart';

import '../../application/controllers/auth_controller.dart';
import '../../application/controllers/platform_fleet_controller.dart';
import '../../application/controllers/provisioning_session_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/platform_device.dart';
import '../../domain/entities/switch_device.dart';
import '../../infrastructure/provisioning/provisioning_manager.dart';
import '../l10n/app_strings.dart';
import '../l10n/presentation_labels.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import '../widgets/display_as_catalog.dart';
import '../widgets/switch_device_card.dart';
import 'fleet_map_screen.dart';
import 'home_search_screen.dart';
import 'message_center_screen.dart';
import 'platform_device_detail_screen.dart';
import 'profile_center_screen.dart';
import 'provisioning_hub_screen.dart';
import 'room_manager_screen.dart';
import 'scene_home_screen.dart';
import 'smart_center_screen.dart';
import 'switch_detail_screen.dart';
import 'unified_onboarding_screen.dart';

enum _FleetFilter { all, onlineOnly }

/// Unified 5-Tab App Shell (`Inicio`, `Escena`, `Mapa`/`Energía`, `Actividad`, `Perfil`)
/// supporting both authenticated Cloud+SignalR+LAN platform mode and standalone
/// local-network mode.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.fleetController,
    required this.sessionController,
    this.authController,
    this.platformFleetController,
    this.provisioningManager,
    this.offlineMapTiles = false,
  });

  final SwitchFleetController fleetController;
  final ProvisioningSessionController sessionController;
  final AuthController? authController;
  final PlatformFleetController? platformFleetController;
  final ProvisioningManager? provisioningManager;
  final bool offlineMapTiles;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _activeTab = 0;
  _FleetFilter _filter = _FleetFilter.all;
  PlatformDeviceCategory? _selectedCategory;
  String? _selectedRoomFilter;
  String? _mapSelectedDeviceId;

  bool get _isPlatformMode => widget.platformFleetController != null;

  @override
  void initState() {
    super.initState();
    widget.fleetController.discoverAndRefresh();
  }

  void _onAnyDeviceProvisioned() {
    final newlyAdded = widget.sessionController.lastProvisionedSwitch;
    if (newlyAdded != null) {
      widget.fleetController.upsertProvisionedSwitch(newlyAdded);
    }
    widget.fleetController.discoverAndRefresh();
    widget.platformFleetController?.refreshDevices();
  }

  void _openAddDevice() {
    if (_isPlatformMode && widget.provisioningManager != null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => UnifiedOnboardingScreen(
            provisioningManager: widget.provisioningManager!,
            platformFleetController: widget.platformFleetController!,
          ),
        ),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProvisioningHubScreen(
          sessionController: widget.sessionController,
          fleetController: widget.fleetController,
          onProvisioned: _onAnyDeviceProvisioned,
        ),
      ),
    );
  }

  Future<void> _refreshAll() async {
    if (_isPlatformMode) {
      await widget.platformFleetController!.refreshDevices();
    } else {
      await widget.fleetController.discoverAndRefresh();
    }
  }

  List<SwitchDevice> _filteredSwitches(List<SwitchDevice> all) {
    return all.where((sw) {
      if (_filter == _FleetFilter.onlineOnly && !sw.onlineLan) return false;
      if (_selectedRoomFilter != null && sw.room != _selectedRoomFilter) {
        return false;
      }
      return true;
    }).toList();
  }

  List<PlatformDevice> _filteredPlatformDevices(List<PlatformDevice> all) {
    return all.where((d) {
      if (_filter == _FleetFilter.onlineOnly && !d.isOnline) return false;
      if (_selectedCategory != null && d.category != _selectedCategory) {
        return false;
      }
      if (_selectedRoomFilter != null && d.room != _selectedRoomFilter) {
        return false;
      }
      return true;
    }).toList();
  }

  String _activeTabTitle(AppStrings s) => switch (_activeTab) {
        1 => s.scenesTitle,
        2 => _isPlatformMode ? s.navMap : s.navInsight,
        3 => s.messagesTitle,
        4 => s.navProfile,
        _ => s.homeTitle,
      };

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final uiPrefs = UiPreferencesScope.of(context);
    final s = uiPrefs.strings;
    final mergedListenable = Listenable.merge(<Listenable>[
      widget.fleetController,
      if (widget.platformFleetController != null)
        widget.platformFleetController!,
    ]);

    return ListenableBuilder(
      listenable: mergedListenable,
      builder: (context, _) {
        final isScanning = widget.fleetController.isScanning ||
            (widget.platformFleetController?.isLoading ?? false);
        final realtimeLive =
            widget.platformFleetController?.realtimeConnected ?? false;
        final totalEvents = widget.fleetController.activityLogs.length +
            (widget.platformFleetController?.recentAlerts.length ?? 0);

        return Scaffold(
          appBar: AppBar(
            centerTitle: false,
            titleSpacing: AppTokens.spaceLg,
            title: Row(
              children: <Widget>[
                Flexible(
                  child: Text(
                    _activeTabTitle(s),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: realtimeLive
                        ? p.statusOnline.withValues(alpha: 0.14)
                        : p.brandTintFill,
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        realtimeLive
                            ? Icons.bolt_rounded
                            : Icons.wifi_tethering_rounded,
                        size: 12,
                        color: realtimeLive ? p.statusOnline : p.brandPrimary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _isPlatformMode
                            ? (realtimeLive
                                ? (s.isEs ? 'En vivo' : 'Live')
                                : (s.isEs ? 'Sincronizado' : 'Synced'))
                            : (s.isEs ? 'Local' : 'Local'),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: realtimeLive ? p.statusOnline : p.brandPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: <Widget>[
              IconButton(
                tooltip: s.searchDevicesTitle,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => HomeSearchScreen(
                      fleetController: widget.fleetController,
                      platformFleetController: widget.platformFleetController,
                      provisioningManager: widget.provisioningManager,
                    ),
                  ),
                ),
                icon: const Icon(Icons.search_rounded, size: 21),
              ),
              IconButton(
                tooltip: s.roomManagerTitle,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => RoomManagerScreen(
                      fleetController: widget.fleetController,
                    ),
                  ),
                ),
                icon: const Icon(Icons.meeting_room_outlined, size: 20),
              ),
              TextButton(
                onPressed: uiPrefs.toggleLanguage,
                style: TextButton.styleFrom(
                  minimumSize: const Size(36, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                child: Text(
                  uiPrefs.language.code,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: p.brandPrimary,
                  ),
                ),
              ),
              IconButton(
                tooltip: p.isDark ? s.lightThemeLabel : s.darkThemeLabel,
                onPressed: uiPrefs.toggleTheme,
                icon: Icon(
                  p.isDark
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                  size: 20,
                ),
              ),
              IconButton(
                tooltip:
                    s.isEs ? 'Actualizar dispositivos' : 'Refresh devices',
                onPressed: isScanning ? null : _refreshAll,
                icon: isScanning
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: p.brandPrimary,
                        ),
                      )
                    : const Icon(Icons.refresh_rounded, size: 20),
              ),
              Padding(
                padding: const EdgeInsets.only(
                  right: AppTokens.spaceMd,
                  left: 2,
                ),
                child: InkWell(
                  key: const Key('dashboard_add_device_button'),
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  onTap: _openAddDevice,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: p.brandGradient,
                    ),
                    child: const Icon(
                      Icons.add_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ],
          ),
          body: IndexedStack(
            index: _activeTab,
            children: <Widget>[
              _isPlatformMode
                  ? _buildPlatformHomeTab(
                      context,
                      widget.platformFleetController!.devices,
                    )
                  : _buildStandaloneHomeTab(
                      context,
                      widget.fleetController.switches,
                    ),
              SceneHomeScreen(fleetController: widget.fleetController),
              _isPlatformMode
                  ? FleetMapScreen(
                      platformFleetController: widget.platformFleetController!,
                      localFleetController: widget.fleetController,
                      initialSelectedDeviceId: _mapSelectedDeviceId,
                      offlineTiles: widget.offlineMapTiles,
                    )
                  : SmartCenterScreen(fleetController: widget.fleetController),
              _buildActivityTab(context),
              ProfileCenterScreen(
                fleetController: widget.fleetController,
                sessionController: widget.sessionController,
                onProvisioned: _onAnyDeviceProvisioned,
                authController: widget.authController,
                platformFleetController: widget.platformFleetController,
                provisioningManager: widget.provisioningManager,
              ),
            ],
          ),
          bottomNavigationBar: _UnifiedFiveTabBar(
            activeTab: _activeTab,
            showMapTab: _isPlatformMode,
            eventCount: totalEvents,
            onSelectTab: (idx) => setState(() => _activeTab = idx),
          ),
        );
      },
    );
  }

  Widget _buildActivityTab(BuildContext context) {
    final pf = widget.platformFleetController;
    if (pf == null || pf.recentAlerts.isEmpty) {
      return MessageCenterScreen(fleetController: widget.fleetController);
    }

    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return Column(
      children: <Widget>[
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(
            AppTokens.spaceLg,
            AppTokens.spaceSm,
            AppTokens.spaceLg,
            0,
          ),
          padding: const EdgeInsets.all(AppTokens.spaceMd),
          decoration: BoxDecoration(
            color: p.statusWarningTint,
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            border: Border.all(color: p.statusWarning.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: <Widget>[
              Icon(Icons.notifications_active_rounded, color: p.statusWarning),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Text(
                  '${s.isEs ? "Alerta reciente" : "Recent alert"}: ${pf.recentAlerts.first.message}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: MessageCenterScreen(fleetController: widget.fleetController),
        ),
      ],
    );
  }

  Widget _buildPlatformHomeTab(
    BuildContext context,
    List<PlatformDevice> allDevices,
  ) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final pf = widget.platformFleetController!;
    final filtered = _filteredPlatformDevices(allDevices);
    final onlineCount = allDevices.where((d) => d.isOnline).length;
    final mappedCount = allDevices.where((d) => d.hasCoordinates).length;
    final roomsWithDevices = <String>{
      for (final d in allDevices)
        if (d.room.trim().isNotEmpty) d.room.trim(),
    }.toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // Commercial Home Status Summary Strip
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.spaceLg,
            AppTokens.spaceSm,
            AppTokens.spaceLg,
            4,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.spaceLg,
              vertical: AppTokens.spaceMd,
            ),
            decoration: BoxDecoration(
              gradient: p.brandGradient,
              borderRadius: BorderRadius.circular(AppTokens.radiusLg),
              boxShadow: p.cardShadows,
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        () {
                          final linked = allDevices
                              .where((d) => d.linkedToPlatform)
                              .length;
                          final local = allDevices.length - linked;
                          if (s.isEs) {
                            return local > 0
                                ? '$linked vinculados · $local local${local == 1 ? '' : 'es'}'
                                : '$linked equipos vinculados';
                          }
                          return local > 0
                              ? '$linked linked · $local local'
                              : '$linked paired devices';
                        }(),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        s.isEs
                            ? '$onlineCount en línea • $mappedCount ubicados en el mapa'
                            : '$onlineCount online • $mappedCount located on map',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.92),
                        ),
                      ),
                    ],
                  ),
                ),
                if (mappedCount > 0)
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.2),
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    onPressed: () => setState(() => _activeTab = 2),
                    icon: const Icon(Icons.map_outlined, size: 16),
                    label: Text(s.navMap),
                  ),
              ],
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.spaceLg,
            vertical: AppTokens.spaceSm,
          ),
          child: Row(
            children: <Widget>[
              _FilterChipPill(
                label: '${s.filterAll} (${allDevices.length})',
                selected: _filter == _FleetFilter.all &&
                    _selectedCategory == null &&
                    _selectedRoomFilter == null,
                onTap: () => setState(() {
                  _filter = _FleetFilter.all;
                  _selectedCategory = null;
                  _selectedRoomFilter = null;
                }),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              _FilterChipPill(
                label: s.isEs ? 'En línea' : 'Online',
                selected: _filter == _FleetFilter.onlineOnly,
                onTap: () => setState(() {
                  _filter = _filter == _FleetFilter.onlineOnly
                      ? _FleetFilter.all
                      : _FleetFilter.onlineOnly;
                }),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              _FilterChipPill(
                label: s.isEs ? 'Interruptores' : 'Switches',
                selected:
                    _selectedCategory == PlatformDeviceCategory.smartSwitch,
                onTap: () => setState(() {
                  _selectedCategory =
                      _selectedCategory == PlatformDeviceCategory.smartSwitch
                          ? null
                          : PlatformDeviceCategory.smartSwitch;
                }),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              _FilterChipPill(
                label: s.isEs ? 'Rastreadores' : 'Trackers',
                selected:
                    _selectedCategory == PlatformDeviceCategory.gpsTracker,
                onTap: () => setState(() {
                  _selectedCategory =
                      _selectedCategory == PlatformDeviceCategory.gpsTracker
                          ? null
                          : PlatformDeviceCategory.gpsTracker;
                }),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              _FilterChipPill(
                label: s.isEs ? 'Sensores' : 'Sensors',
                selected:
                    _selectedCategory == PlatformDeviceCategory.telemetrySensor,
                onTap: () => setState(() {
                  _selectedCategory = _selectedCategory ==
                          PlatformDeviceCategory.telemetrySensor
                      ? null
                      : PlatformDeviceCategory.telemetrySensor;
                }),
              ),
              for (final room in roomsWithDevices) ...<Widget>[
                const SizedBox(width: AppTokens.spaceSm),
                _FilterChipPill(
                  label: room,
                  selected: _selectedRoomFilter == room,
                  onTap: () => setState(() {
                    _selectedRoomFilter =
                        _selectedRoomFilter == room ? null : room;
                  }),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: p.brandPrimary,
            onRefresh: pf.refreshDevices,
            child: filtered.isEmpty
                ? ListView(
                    padding: const EdgeInsets.all(AppTokens.space2xl),
                    children: <Widget>[
                      const SizedBox(height: 28),
                      Center(
                        child: Container(
                          width: 92,
                          height: 92,
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.brandTintFill.withValues(
                              alpha: p.isDark ? 0.75 : 0.7,
                            ),
                          ),
                          child: Image.asset(
                            AppAssets.switchCategory,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceXl),
                      Text(
                        s.emptyFleetTitle,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 18.5,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceSm),
                      Text(
                        s.emptyFleetSubtitle,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceXl),
                      Center(
                        child: FilledButton.icon(
                          onPressed: _openAddDevice,
                          icon: const Icon(Icons.add_rounded, size: 20),
                          label: Text(s.addDevice),
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      AppTokens.spaceLg,
                      AppTokens.spaceSm,
                      AppTokens.spaceLg,
                      32,
                    ),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: AppTokens.spaceMd),
                    itemBuilder: (context, index) {
                      final device = filtered[index];
                      return _PlatformDeviceHomeCard(
                        device: device,
                        busy: pf.isBusy(device.id),
                        onToggleSwitch: device.isSwitch
                            ? () => device.channelCount > 1
                                ? pf.setAllSwitchChannels(
                                    device,
                                    turnOn: !device.anyChannelOn,
                                  )
                                : pf.toggleSwitchChannel(device)
                            : null,
                        onOpenMap: device.hasCoordinates
                            ? () => setState(() {
                                  _mapSelectedDeviceId = device.id;
                                  _activeTab = 2;
                                })
                            : null,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => PlatformDeviceDetailScreen(
                                deviceId: device.id,
                                platformFleetController: pf,
                                localFleetController: widget.fleetController,
                                provisioningManager: widget.provisioningManager,
                                offlineMapTiles: widget.offlineMapTiles,
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildStandaloneHomeTab(
    BuildContext context,
    List<SwitchDevice> allSwitches,
  ) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final filtered = _filteredSwitches(allSwitches);
    final error = widget.fleetController.lastError;
    final roomsWithDevices = <String>{
      for (final sw in allSwitches)
        if (sw.room.trim().isNotEmpty) sw.room.trim(),
    }.toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.spaceLg,
            vertical: AppTokens.spaceSm,
          ),
          child: Row(
            children: <Widget>[
              _FilterChipPill(
                label: '${s.filterAll} (${allSwitches.length})',
                selected: _filter == _FleetFilter.all &&
                    _selectedRoomFilter == null,
                onTap: () => setState(() {
                  _filter = _FleetFilter.all;
                  _selectedRoomFilter = null;
                }),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              _FilterChipPill(
                label: s.filterLanOnline,
                selected: _filter == _FleetFilter.onlineOnly,
                onTap: () => setState(() {
                  _filter = _filter == _FleetFilter.onlineOnly
                      ? _FleetFilter.all
                      : _FleetFilter.onlineOnly;
                }),
              ),
              for (final room in roomsWithDevices) ...<Widget>[
                const SizedBox(width: AppTokens.spaceSm),
                _FilterChipPill(
                  label: room,
                  selected: _selectedRoomFilter == room,
                  onTap: () => setState(() {
                    _selectedRoomFilter =
                        _selectedRoomFilter == room ? null : room;
                  }),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: p.brandPrimary,
            onRefresh: widget.fleetController.discoverAndRefresh,
            child: filtered.isEmpty
                ? ListView(
                    padding: const EdgeInsets.all(AppTokens.space2xl),
                    children: <Widget>[
                      const SizedBox(height: 36),
                      Center(
                        child: Container(
                          width: 92,
                          height: 92,
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.brandTintFill.withValues(
                              alpha: p.isDark ? 0.75 : 0.7,
                            ),
                          ),
                          child: Image.asset(
                            AppAssets.switchCategory,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceXl),
                      Text(
                        s.emptyFleetTitle,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 18.5,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceSm),
                      Text(
                        s.emptyFleetSubtitle,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceXl),
                      Center(
                        child: FilledButton.icon(
                          onPressed: _openAddDevice,
                          icon: const Icon(Icons.add_rounded, size: 20),
                          label: Text(s.addDevice),
                        ),
                      ),
                      if (error != null) ...<Widget>[
                        const SizedBox(height: AppTokens.spaceLg),
                        Text(
                          PresentationLabels.sanitizeUserFacingError(
                            error.toString(),
                            language: s.isEs ? AppLanguage.es : AppLanguage.en,
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: p.statusWarning,
                          ),
                        ),
                      ],
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      AppTokens.spaceLg,
                      AppTokens.spaceSm,
                      AppTokens.spaceLg,
                      32,
                    ),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: AppTokens.spaceMd),
                    itemBuilder: (context, index) {
                      final sw = filtered[index];
                      return SwitchDeviceCard(
                        device: sw,
                        busy: widget.fleetController.isBusy(sw.deviceId),
                        onToggleRelay: () => sw.channelCount > 1
                            ? widget.fleetController.setAllChannels(
                                sw,
                                turnOn: !sw.anyChannelOn,
                              )
                            : widget.fleetController.toggleRelay(sw),
                        onOpenDetails: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => SwitchDetailScreen(
                                deviceId: sw.deviceId,
                                fleetController: widget.fleetController,
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

class _PlatformDeviceHomeCard extends StatelessWidget {
  const _PlatformDeviceHomeCard({
    required this.device,
    required this.busy,
    required this.onTap,
    this.onToggleSwitch,
    this.onOpenMap,
  });

  final PlatformDevice device;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback? onToggleSwitch;
  final VoidCallback? onOpenMap;

  IconData _iconForCategory(PlatformDeviceCategory cat) => switch (cat) {
        PlatformDeviceCategory.smartSwitch => Icons.power_settings_new_rounded,
        PlatformDeviceCategory.gpsTracker => Icons.directions_car_rounded,
        PlatformDeviceCategory.telemetrySensor => Icons.propane_tank_outlined,
        PlatformDeviceCategory.multiPurpose => Icons.devices_other_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final es = UiPreferencesScope.of(context).strings.isEs;
    final lang = es ? AppLanguage.es : AppLanguage.en;
    final statusColor = device.isOnline ? p.statusOnline : p.textHint;

    final isPureSwitch =
        device.primaryCategory == PlatformDeviceCategory.smartSwitch;
    final isAnyOn = device.anyChannelOn;
    final activeChannels = device.channelCount > 1
        ? List<int>.generate(device.channelCount, (i) => i + 1)
            .where((ch) => device.isChannelOn(ch))
            .length
        : (device.isChannelOn(1) ? 1 : 0);

    String subtitleMetric = PresentationLabels.formatCategoryLabel(
      device.category,
      language: lang,
    );
    if (device.isSwitch && device.activePowerW != null) {
      subtitleMetric = device.channelCount > 1
          ? '${device.activePowerW!.toStringAsFixed(1)} W • $activeChannels/${device.channelCount} CH'
          : '${device.activePowerW!.toStringAsFixed(1)} W';
    } else if (device.isSwitch && device.channelCount > 1) {
      subtitleMetric = es
          ? '$activeChannels/${device.channelCount} canales activos'
          : '$activeChannels/${device.channelCount} channels ON';
    } else if (device.isSwitch) {
      subtitleMetric = isAnyOn
          ? (es ? 'Encendido' : 'ON')
          : (es ? 'Apagado' : 'OFF');
    } else if (device.isGps && device.position?.speedKph != null) {
      subtitleMetric = '${device.position!.speedKph!.toStringAsFixed(0)} km/h';
    } else if (device.isSensor && device.tankLevelPercent != null) {
      subtitleMetric =
          '${es ? "Nivel" : "Level"} ${device.tankLevelPercent!.toStringAsFixed(0)}%';
    }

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
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            child: Row(
              children: <Widget>[
                if (isPureSwitch &&
                    device.displayAs.trim().isNotEmpty &&
                    normalizeDisplayAsKey(device.displayAs) != 'switch')
                  DisplayAsIconBadge(
                    displayAs: device.displayAs,
                    size: 50,
                    iconSize: 25,
                    dimmed: !device.isOnline,
                  )
                else
                  Container(
                    width: 50,
                    height: 50,
                    padding: EdgeInsets.all(isPureSwitch ? 7 : 0),
                    decoration: BoxDecoration(
                      color: device.isOnline
                          ? p.brandTintFill.withValues(
                              alpha: p.isDark ? 0.85 : 0.72,
                            )
                          : p.elevatedInput,
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    ),
                    child: isPureSwitch
                        ? Image.asset(
                            device.isOnline
                                ? AppAssets.uiid32ListOnline
                                : AppAssets.uiid32ListOffline,
                            fit: BoxFit.contain,
                          )
                        : Icon(
                            _iconForCategory(device.category),
                            color: device.isOnline
                                ? p.brandPrimary
                                : p.textSecondary,
                            size: 25,
                          ),
                  ),
                const SizedBox(width: AppTokens.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              device.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          if (!device.linkedToPlatform) ...<Widget>[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: p.elevatedInput,
                                borderRadius: BorderRadius.circular(
                                  AppTokens.radiusPill,
                                ),
                                border: Border.all(
                                  color: p.textSecondary.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Text(
                                AppStrings(lang).localDeviceBadge,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ],
                          if (device.room.isNotEmpty) ...<Widget>[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: p.elevatedInput,
                                borderRadius: BorderRadius.circular(
                                  AppTokens.radiusPill,
                                ),
                              ),
                              child: Text(
                                device.room,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: <Widget>[
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: statusColor,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '${PresentationLabels.formatOperationalStatus(device.operationalStatus, onlineLanFallback: device.localSwitch?.onlineLan ?? false, language: lang)} • $subtitleMetric',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (onOpenMap != null)
                  IconButton(
                    tooltip: es ? 'Ver en mapa' : 'Show on map',
                    onPressed: onOpenMap,
                    icon: Icon(
                      Icons.location_on_outlined,
                      color: p.brandPrimary,
                    ),
                  ),
                if (onToggleSwitch != null)
                  busy
                      ? SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: p.brandPrimary,
                          ),
                        )
                      : Semantics(
                          button: true,
                          toggled: isAnyOn,
                          label: device.name,
                          child: InkWell(
                            key: Key('home_toggle_${device.id}'),
                            borderRadius:
                                BorderRadius.circular(AppTokens.radiusPill),
                            onTap: onToggleSwitch,
                            child: SizedBox(
                              width: 58,
                              height: 34,
                              child: Image.asset(
                                isAnyOn
                                    ? AppAssets.switchBtnOn
                                    : AppAssets.switchBtnOff,
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                        )
                else
                  Icon(Icons.chevron_right_rounded, color: p.textHint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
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

    return InkWell(
      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? p.brandPrimary : p.cardSurface,
          borderRadius: BorderRadius.circular(AppTokens.radiusPill),
          border: Border.all(
            color: selected ? p.brandPrimary : p.dividerLine,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : p.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _UnifiedFiveTabBar extends StatelessWidget {
  const _UnifiedFiveTabBar({
    required this.activeTab,
    required this.showMapTab,
    required this.eventCount,
    required this.onSelectTab,
  });

  final int activeTab;
  final bool showMapTab;
  final int eventCount;
  final ValueChanged<int> onSelectTab;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return Container(
      decoration: BoxDecoration(
        color: p.cardSurface,
        border: Border(top: BorderSide(color: p.dividerLine)),
        boxShadow: p.cardShadows,
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(
            children: <Widget>[
              _NavCell(
                icon: Icons.home_rounded,
                label: s.navHome,
                selected: activeTab == 0,
                onTap: () => onSelectTab(0),
              ),
              _NavCell(
                icon: Icons.auto_awesome_mosaic_outlined,
                label: s.navScenes,
                selected: activeTab == 1,
                onTap: () => onSelectTab(1),
              ),
              _NavCell(
                icon: showMapTab ? Icons.map_outlined : Icons.bolt_rounded,
                label: showMapTab ? s.navMap : s.navInsight,
                selected: activeTab == 2,
                onTap: () => onSelectTab(2),
              ),
              _NavCell(
                icon: Icons.notifications_none_rounded,
                label: s.navMessages,
                badgeCount: eventCount,
                selected: activeTab == 3,
                onTap: () => onSelectTab(3),
              ),
              _NavCell(
                icon: Icons.person_outline_rounded,
                label: s.navProfile,
                selected: activeTab == 4,
                onTap: () => onSelectTab(4),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavCell extends StatelessWidget {
  const _NavCell({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = selected ? p.brandPrimary : p.textSecondary;

    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Icon(icon, size: 22, color: color),
                if (badgeCount > 0)
                  Positioned(
                    right: -6,
                    top: -2,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: p.brandPrimary,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
