import 'package:flutter/material.dart';

import '../../application/controllers/platform_fleet_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../infrastructure/provisioning/provisioning_manager.dart';
import '../l10n/app_strings.dart';
import '../l10n/presentation_labels.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import '../widgets/switch_device_card.dart';
import 'platform_device_detail_screen.dart';
import 'switch_detail_screen.dart';

/// Home fleet search screen for `IoT.App`.
class HomeSearchScreen extends StatefulWidget {
  const HomeSearchScreen({
    super.key,
    required this.fleetController,
    this.platformFleetController,
    this.provisioningManager,
  });

  final SwitchFleetController fleetController;
  final PlatformFleetController? platformFleetController;
  final ProvisioningManager? provisioningManager;

  @override
  State<HomeSearchScreen> createState() => _HomeSearchScreenState();
}

class _HomeSearchScreenState extends State<HomeSearchScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final uiPrefs = UiPreferencesScope.of(context);
    final s = uiPrefs.strings;
    final lang = uiPrefs.language;
    final pf = widget.platformFleetController;
    final listenables = <Listenable>[
      widget.fleetController,
      if (pf != null) pf,
    ];

    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) {
        final q = _query.trim().toLowerCase();

        if (pf != null) {
          final matches = pf.devices.where((d) {
            if (q.isEmpty) return true;
            return d.name.toLowerCase().contains(q) ||
                d.chipId.toLowerCase().contains(q) ||
                d.model.toLowerCase().contains(q) ||
                d.room.toLowerCase().contains(q);
          }).toList();

          return Scaffold(
            backgroundColor: p.pageBg,
            appBar: AppBar(title: Text(s.searchDevicesTitle)),
            body: Column(
              children: <Widget>[
                _buildSearchInput(s),
                Expanded(
                  child: matches.isEmpty
                      ? _buildEmpty(p, s)
                      : ListView.separated(
                          padding: const EdgeInsets.all(AppTokens.spaceLg),
                          itemCount: matches.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: AppTokens.spaceMd),
                          itemBuilder: (context, idx) {
                            final d = matches[idx];
                            final categoryLabel =
                                PresentationLabels.formatCategoryLabel(
                              d.category,
                              language: lang,
                            );
                            final statusLabel =
                                PresentationLabels.formatOperationalStatus(
                              d.operationalStatus,
                              onlineLanFallback:
                                  d.localSwitch?.onlineLan ?? false,
                              language: lang,
                            );

                            return Container(
                              decoration: BoxDecoration(
                                color: p.cardSurface,
                                borderRadius:
                                    BorderRadius.circular(AppTokens.radiusLg),
                                border: Border.all(color: p.dividerLine),
                                boxShadow: p.cardShadows,
                              ),
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: AppTokens.spaceLg,
                                  vertical: 6,
                                ),
                                leading: Container(
                                  width: 44,
                                  height: 44,
                                  padding: EdgeInsets.all(d.isSwitch ? 6 : 0),
                                  decoration: BoxDecoration(
                                    color: d.isOnline
                                        ? p.brandTintFill
                                        : p.elevatedInput,
                                    borderRadius: BorderRadius.circular(
                                      AppTokens.radiusMd,
                                    ),
                                  ),
                                  child: d.isSwitch
                                      ? Image.asset(
                                          d.isOnline
                                              ? AppAssets.uiid32ListOnline
                                              : AppAssets.uiid32ListOffline,
                                          fit: BoxFit.contain,
                                        )
                                      : Icon(
                                          Icons.sensors_rounded,
                                          color: d.isOnline
                                              ? p.brandPrimary
                                              : p.textSecondary,
                                        ),
                                ),
                                title: Text(
                                  d.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  '${d.room.isNotEmpty ? "${d.room} • " : ""}$statusLabel • $categoryLabel',
                                ),
                                trailing:
                                    const Icon(Icons.chevron_right_rounded),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => PlatformDeviceDetailScreen(
                                      deviceId: d.id,
                                      platformFleetController: pf,
                                      localFleetController:
                                          widget.fleetController,
                                      provisioningManager:
                                          widget.provisioningManager,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        }

        final matches = widget.fleetController.switches.where((sw) {
          if (q.isEmpty) return true;
          return sw.name.toLowerCase().contains(q) ||
              sw.deviceId.toLowerCase().contains(q) ||
              sw.model.toLowerCase().contains(q) ||
              sw.room.toLowerCase().contains(q) ||
              sw.hostIp.toLowerCase().contains(q);
        }).toList();

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(title: Text(s.searchDevicesTitle)),
          body: Column(
            children: <Widget>[
              _buildSearchInput(s),
              Expanded(
                child: matches.isEmpty
                    ? _buildEmpty(p, s)
                    : ListView.separated(
                        padding: const EdgeInsets.all(AppTokens.spaceLg),
                        itemCount: matches.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(height: AppTokens.spaceMd),
                        itemBuilder: (context, idx) {
                          final sw = matches[idx];
                          return SwitchDeviceCard(
                            device: sw,
                            busy: widget.fleetController.isBusy(sw.deviceId),
                            onToggleRelay: () =>
                                widget.fleetController.toggleRelay(sw),
                            onOpenDetails: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => SwitchDetailScreen(
                                  deviceId: sw.deviceId,
                                  fleetController: widget.fleetController,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSearchInput(AppStrings s) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.spaceLg,
        AppTokens.spaceSm,
        AppTokens.spaceLg,
        AppTokens.spaceMd,
      ),
      child: TextField(
        controller: _searchCtrl,
        autofocus: true,
        onChanged: (v) => setState(() => _query = v),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: _query.isNotEmpty
              ? IconButton(
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _query = '');
                  },
                  icon: const Icon(Icons.clear_rounded),
                )
              : null,
          hintText: s.isEs
              ? 'Nombre, espacio o identificador...'
              : 'Name, room, or device ID...',
        ),
      ),
    );
  }

  Widget _buildEmpty(IotAppPalette p, AppStrings s) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.space2xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Image.asset(
              AppAssets.searchEmpty,
              width: 148,
              height: 148,
              fit: BoxFit.contain,
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Text(
              s.isEs
                  ? 'Sin resultados para "$_query"'
                  : 'No devices matching "$_query"',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: p.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
