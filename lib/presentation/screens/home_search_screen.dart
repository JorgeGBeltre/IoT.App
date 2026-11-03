import 'package:flutter/material.dart';

import '../../application/controllers/switch_fleet_controller.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import '../widgets/switch_device_card.dart';
import 'switch_detail_screen.dart';

/// Home fleet search screen for `IoT.App`.
class HomeSearchScreen extends StatefulWidget {
  const HomeSearchScreen({
    super.key,
    required this.fleetController,
  });

  final SwitchFleetController fleetController;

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
    final s = UiPreferencesScope.of(context).strings;

    return ListenableBuilder(
      listenable: widget.fleetController,
      builder: (context, _) {
        final q = _query.trim().toLowerCase();
        final matches = widget.fleetController.switches.where((sw) {
          if (q.isEmpty) return true;
          return sw.name.toLowerCase().contains(q) ||
              sw.deviceId.toLowerCase().contains(q) ||
              sw.model.toLowerCase().contains(q) ||
              sw.room.toLowerCase().contains(q) ||
              sw.hostIp.toLowerCase().contains(q);
        }).toList();

        return Scaffold(
          appBar: AppBar(title: Text(s.searchDevicesTitle)),
          body: Column(
            children: <Widget>[
              Padding(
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
                        ? 'Nombre, habitación, ID (1000ae6123) o IP LAN...'
                        : 'Name, room, ID (1000ae6123), or LAN IP...',
                  ),
                ),
              ),
              Expanded(
                child: matches.isEmpty
                    ? Center(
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
                      )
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
}

