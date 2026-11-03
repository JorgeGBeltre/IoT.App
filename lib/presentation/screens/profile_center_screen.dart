import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../application/controllers/auth_controller.dart';
import '../../application/controllers/platform_fleet_controller.dart';
import '../../application/controllers/provisioning_session_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../infrastructure/provisioning/provisioning_manager.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';
import 'all_device_catalog_screen.dart';
import 'manual_pair_screen.dart';
import 'onboarding_scanner_screen.dart';
import 'room_manager_screen.dart';
import 'smart_center_screen.dart';
import 'switch_detail_screen.dart';
import 'unified_onboarding_screen.dart';

/// User Profile & Settings Tab (`Tab 4`) plus dedicated `LanMonitorScreen`
/// and `AppSettingsScreen` sub-views.
class ProfileCenterScreen extends StatelessWidget {
  const ProfileCenterScreen({
    super.key,
    required this.fleetController,
    required this.sessionController,
    required this.onProvisioned,
    this.authController,
    this.platformFleetController,
    this.provisioningManager,
  });

  final SwitchFleetController fleetController;
  final ProvisioningSessionController sessionController;
  final VoidCallback onProvisioned;
  final AuthController? authController;
  final PlatformFleetController? platformFleetController;
  final ProvisioningManager? provisioningManager;

  Future<void> _showServerAddressDialog(BuildContext context) async {
    final auth = authController;
    if (auth == null) return;
    final s = UiPreferencesScope.of(context).strings;

    final nextUrl = await showDialog<String>(
      context: context,
      builder: (_) => _ServerAddressDialog(
        initialUrl: auth.apiBaseUrl,
        es: s.isEs,
        cancelLabel: s.cancel,
      ),
    );
    if (nextUrl != null) {
      await auth.updateServerBaseUrl(nextUrl);
    }
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final auth = authController;
    if (auth == null) return;
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.cardSurface,
        title: Text(s.isEs ? 'Cerrar sesión' : 'Sign Out'),
        content: Text(
          s.isEs
              ? '¿Deseas cerrar tu sesión actual en este teléfono?'
              : 'Do you want to sign out on this phone?',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            key: const Key('profile_confirm_logout_button'),
            style: FilledButton.styleFrom(backgroundColor: p.statusDanger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.isEs ? 'Cerrar sesión' : 'Sign Out'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await auth.logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final listenable = Listenable.merge(<Listenable>[
      fleetController,
      if (authController != null) authController!,
      if (platformFleetController != null) platformFleetController!,
    ]);

    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final session = authController?.session;
        final totalDevices = platformFleetController != null
            ? platformFleetController!.devices.length
            : fleetController.switches.length;
        final onlineCount = platformFleetController != null
            ? platformFleetController!.devices.where((d) => d.isOnline).length
            : fleetController.switches.where((d) => d.onlineLan).length;

        return ListView(
          padding: const EdgeInsets.all(AppTokens.spaceLg),
          children: <Widget>[
            // 1. Account & Sync Identity Banner
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceXl),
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
              child: Row(
                children: <Widget>[
                  Container(
                    width: 56,
                    height: 56,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: p.brandGradient,
                    ),
                    child: Icon(
                      session != null
                          ? Icons.person_rounded
                          : Icons.devices_other_rounded,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceLg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          session != null
                              ? session.displayIdentity
                              : (s.isEs
                                  ? 'Mis dispositivos sincronizados'
                                  : 'My Synced Devices'),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: p.textPrimary,
                          ),
                        ),
                        if (session != null &&
                            session.email.trim().isNotEmpty &&
                            session.email != session.displayIdentity) ...<Widget>[
                          const SizedBox(height: 2),
                          Text(
                            session.email,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                        const SizedBox(height: 4),
                        Text(
                          s.isEs
                              ? '$totalDevices equipo(s) • $onlineCount en línea'
                              : '$totalDevices device(s) • $onlineCount online',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: p.brandPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.spaceLg),

            // 2. Management & Device Tools
            Container(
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
                child: Column(
                  children: <Widget>[
                    if (platformFleetController != null &&
                        provisioningManager != null) ...<Widget>[
                      ListTile(
                        leading: Icon(
                          Icons.add_circle_outline_rounded,
                          color: p.brandPrimary,
                        ),
                        title: Text(
                          s.addDevice,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          s.isEs
                              ? 'Vincular un nuevo interruptor, sensor o rastreador'
                              : 'Pair a new switch, sensor, or tracker',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => UnifiedOnboardingScreen(
                              provisioningManager: provisioningManager!,
                              platformFleetController: platformFleetController!,
                            ),
                          ),
                        ),
                      ),
                      Divider(color: p.dividerLine, height: 1),
                      ListTile(
                        leading: Image.asset(
                          AppAssets.uiid32PowerStats,
                          width: 24,
                          height: 24,
                        ),
                        title: Text(
                          s.isEs
                              ? 'Consumo eléctrico'
                              : 'Energy Consumption',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          s.isEs
                              ? 'Potencia activa y estadísticas de tus interruptores'
                              : 'Active power and statistics across switches',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => Scaffold(
                              appBar: AppBar(title: Text(s.navInsight)),
                              body: SmartCenterScreen(
                                fleetController: fleetController,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Divider(color: p.dividerLine, height: 1),
                    ],
                    ListTile(
                      leading: Icon(
                        Icons.meeting_room_outlined,
                        color: p.brandPrimary,
                      ),
                      title: Text(
                        s.roomManagerTitle,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        s.isEs
                            ? '${fleetController.availableRooms.length} espacios configurados'
                            : '${fleetController.availableRooms.length} configured rooms',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => RoomManagerScreen(
                            fleetController: fleetController,
                          ),
                        ),
                      ),
                    ),
                    Divider(color: p.dividerLine, height: 1),
                    ListTile(
                      leading: Image.asset(
                        AppAssets.deviceSettingLan,
                        width: 26,
                        height: 26,
                      ),
                      title: Text(
                        s.lanControlBadge,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        s.isEs
                            ? 'Control directo cuando estás en la misma red Wi-Fi'
                            : 'Direct control when connected to the same Wi-Fi',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => LanMonitorScreen(
                            fleetController: fleetController,
                            onProvisioned: onProvisioned,
                          ),
                        ),
                      ),
                    ),
                    Divider(color: p.dividerLine, height: 1),
                    ListTile(
                      leading: Image.asset(
                        AppAssets.scanQrIcon,
                        width: 26,
                        height: 26,
                      ),
                      title: Text(
                        s.scanQrTitle,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(s.scanQrSubtitle),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => OnboardingScannerScreen(
                            sessionController: sessionController,
                            fleetController: fleetController,
                            onProvisioned: onProvisioned,
                          ),
                        ),
                      ),
                    ),
                    Divider(color: p.dividerLine, height: 1),
                    ListTile(
                      leading: Image.asset(
                        AppAssets.switchCategory,
                        width: 26,
                        height: 26,
                      ),
                      title: Text(
                        s.allCategoriesTitle,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        s.isEs
                            ? 'Interruptores, enchufes, medidores e iluminación'
                            : 'Switches, plugs, meters, and smart lighting',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => AllDeviceCatalogScreen(
                            sessionController: sessionController,
                            fleetController: fleetController,
                            onProvisioned: onProvisioned,
                          ),
                        ),
                      ),
                    ),
                    Divider(color: p.dividerLine, height: 1),
                    ListTile(
                      leading: Image.asset(
                        AppAssets.manualPairIcon,
                        width: 26,
                        height: 26,
                      ),
                      title: Text(
                        s.manualPairTitle,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        s.isEs
                            ? 'Vincular con el código único del dispositivo'
                            : 'Pair using the unique device code',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ManualPairScreen(
                            fleetController: fleetController,
                            onProvisioned: onProvisioned,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppTokens.spaceLg),

            // 3. Phone Permissions, Service Connection & Appearance
            Container(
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
                child: Column(
                  children: <Widget>[
                    ListTile(
                      leading: Icon(
                        Icons.security_rounded,
                        color: p.brandPrimary,
                      ),
                      title: Text(
                        s.isEs ? 'Permisos del teléfono' : 'Phone Permissions',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        s.isEs
                            ? 'Bluetooth, ubicación, cámara y notificaciones'
                            : 'Bluetooth, location, camera, and notifications',
                      ),
                      trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                      onTap: () => openAppSettings(),
                    ),
                    if (authController != null) ...<Widget>[
                      Divider(color: p.dividerLine, height: 1),
                      ListTile(
                        leading: Icon(
                          Icons.cloud_done_outlined,
                          color: p.brandPrimary,
                        ),
                        title: Text(
                          s.isEs ? 'Conexión del servicio' : 'Service Connection',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          s.isEs
                              ? 'Ajustes de conexión con la plataforma'
                              : 'Platform connection preferences',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _showServerAddressDialog(context),
                      ),
                    ],
                    Divider(color: p.dividerLine, height: 1),
                    ListTile(
                      leading: Icon(
                        Icons.settings_outlined,
                        color: p.brandPrimary,
                      ),
                      title: Text(
                        s.appearanceTitle,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${p.isDark ? s.darkThemeLabel : s.lightThemeLabel} • ${s.language.displayName}',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const AppSettingsScreen(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            if (authController != null && session != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceXl),
              OutlinedButton.icon(
                key: const Key('profile_logout_button'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.statusDanger,
                  side: BorderSide(color: p.statusDanger),
                  minimumSize: const Size(double.infinity, 48),
                ),
                onPressed: () => _confirmLogout(context),
                icon: const Icon(Icons.logout_rounded),
                label: Text(s.isEs ? 'Cerrar sesión' : 'Sign Out'),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Dedicated `LanMonitorScreen` for local network devices.
class LanMonitorScreen extends StatelessWidget {
  const LanMonitorScreen({
    super.key,
    required this.fleetController,
    required this.onProvisioned,
  });

  final SwitchFleetController fleetController;
  final VoidCallback onProvisioned;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return ListenableBuilder(
      listenable: fleetController,
      builder: (context, _) {
        final switches = fleetController.switches;
        final scanning = fleetController.isScanning;

        return Scaffold(
          appBar: AppBar(
            title: Text(s.lanControlBadge),
            actions: <Widget>[
              IconButton(
                onPressed: scanning ? null : fleetController.discoverAndRefresh,
                icon: scanning
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: p.brandPrimary,
                        ),
                      )
                    : const Icon(Icons.radar_rounded),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(AppTokens.spaceLg),
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  border: Border.all(color: p.dividerLine),
                ),
                child: Row(
                  children: <Widget>[
                    Image.asset(
                      AppAssets.deviceSettingLan,
                      width: 40,
                      height: 40,
                    ),
                    const SizedBox(width: AppTokens.spaceMd),
                    Expanded(
                      child: Text(
                        s.isEs
                            ? 'Detección automática y control protegido de tus dispositivos cuando compartes la misma red Wi-Fi.'
                            : 'Automatic discovery and protected control when your phone shares the same Wi-Fi network.',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.spaceLg),
              for (final sw in switches) ...<Widget>[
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
                        sw.onlineLan
                            ? AppAssets.uiid32ListOnline
                            : AppAssets.uiid32ListOffline,
                        width: 34,
                        height: 34,
                      ),
                      title: Text(
                        sw.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        sw.onlineLan
                            ? (s.isEs
                                ? 'Disponible en red local • Conexión protegida'
                                : 'Available on local network • Protected')
                            : (s.isEs ? 'Sin conexión local' : 'Offline locally'),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => SwitchDetailScreen(
                            deviceId: sw.deviceId,
                            fleetController: fleetController,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppTokens.spaceLg),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ManualPairScreen(
                      fleetController: fleetController,
                      onProvisioned: onProvisioned,
                    ),
                  ),
                ),
                icon: const Icon(Icons.add_link_rounded),
                label: Text(s.manualLanBindTitle),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Dedicated `AppSettingsScreen` (`Light/Dark` palette & `ES/EN` localization).
class AppSettingsScreen extends StatelessWidget {
  const AppSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final uiPrefs = UiPreferencesScope.of(context);
    final s = uiPrefs.strings;

    return Scaffold(
      appBar: AppBar(title: Text(s.appearanceTitle)),
      body: ListView(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            decoration: BoxDecoration(
              color: p.cardSurface,
              borderRadius: BorderRadius.circular(AppTokens.radiusLg),
              border: Border.all(color: p.dividerLine),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  s.appearanceTitle,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                SegmentedButton<ThemeMode>(
                  segments: <ButtonSegment<ThemeMode>>[
                    ButtonSegment<ThemeMode>(
                      value: ThemeMode.light,
                      icon: const Icon(Icons.light_mode_outlined, size: 18),
                      label: Text(s.lightThemeLabel),
                    ),
                    ButtonSegment<ThemeMode>(
                      value: ThemeMode.dark,
                      icon: const Icon(Icons.dark_mode_outlined, size: 18),
                      label: Text(s.darkThemeLabel),
                    ),
                  ],
                  selected: <ThemeMode>{
                    p.isDark ? ThemeMode.dark : ThemeMode.light,
                  },
                  onSelectionChanged: (sel) => uiPrefs.setThemeMode(sel.first),
                ),
                const SizedBox(height: AppTokens.spaceLg),
                Text(
                  s.languageTitle,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                SegmentedButton<AppLanguage>(
                  segments: const <ButtonSegment<AppLanguage>>[
                    ButtonSegment<AppLanguage>(
                      value: AppLanguage.es,
                      label: Text('Español'),
                    ),
                    ButtonSegment<AppLanguage>(
                      value: AppLanguage.en,
                      label: Text('English'),
                    ),
                  ],
                  selected: <AppLanguage>{uiPrefs.language},
                  onSelectionChanged: (sel) => uiPrefs.setLanguage(sel.first),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ServerAddressDialog extends StatefulWidget {
  const _ServerAddressDialog({
    required this.initialUrl,
    required this.es,
    required this.cancelLabel,
  });

  final String initialUrl;
  final bool es;
  final String cancelLabel;

  @override
  State<_ServerAddressDialog> createState() => _ServerAddressDialogState();
}

class _ServerAddressDialogState extends State<_ServerAddressDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialUrl);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AlertDialog(
      backgroundColor: p.cardSurface,
      title: Text(widget.es ? 'Dirección del servicio' : 'Service Address'),
      content: TextField(
        key: const Key('profile_server_url_input'),
        controller: _ctrl,
        decoration: InputDecoration(
          labelText:
              widget.es ? 'Servidor de plataforma' : 'Platform server',
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.cancelLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
          child: Text(widget.es ? 'Guardar' : 'Save'),
        ),
      ],
    );
  }
}
