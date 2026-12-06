import 'package:flutter/material.dart';

import '../../application/controllers/auth_controller.dart';
import '../../application/controllers/platform_fleet_controller.dart';
import '../../application/controllers/provisioning_session_controller.dart';
import '../../application/controllers/switch_fleet_controller.dart';
import '../../infrastructure/provisioning/provisioning_manager.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/liquid_crystal_surface.dart';
import 'auth_screens.dart';
import 'dashboard_screen.dart';

/// Root entry gate handling:
/// 1. Splash / session restoration (`AuthStatus.initializing`)
/// 2. First-run commercial onboarding (`AuthStatus.introRequired`)
/// 3. Login / Registration / Password Recovery (`AuthStatus.unauthenticated`)
/// 4. Authenticated unified IoT shell (`AuthStatus.authenticated`)
class SplashGateScreen extends StatefulWidget {
  const SplashGateScreen({
    super.key,
    required this.authController,
    required this.platformFleetController,
    required this.fleetController,
    required this.sessionController,
    required this.provisioningManager,
    this.skipSignalRNegotiation = false,
    this.offlineMapTiles = false,
  });

  final AuthController authController;
  final PlatformFleetController platformFleetController;
  final SwitchFleetController fleetController;
  final ProvisioningSessionController sessionController;
  final ProvisioningManager provisioningManager;
  final bool skipSignalRNegotiation;
  final bool offlineMapTiles;

  @override
  State<SplashGateScreen> createState() => _SplashGateScreenState();
}

class _SplashGateScreenState extends State<SplashGateScreen> {
  String? _boundToken;
  String? _boundTenantId;
  String? _boundUserId;
  String? _boundServerOrigin;

  @override
  void initState() {
    super.initState();
    widget.authController.addListener(_syncAuthenticatedSession);
    if (widget.authController.status == AuthStatus.initializing) {
      widget.authController.initialize();
    } else {
      _syncAuthenticatedSession();
    }
  }

  @override
  void dispose() {
    widget.authController.removeListener(_syncAuthenticatedSession);
    super.dispose();
  }

  void _syncAuthenticatedSession() {
    final session = widget.authController.session;
    final currentOrigin = widget.authController.serverOrigin;
    if (widget.authController.status == AuthStatus.authenticated &&
        session != null) {
      final tokenChanged = _boundToken != session.token;
      final originChanged = _boundServerOrigin != currentOrigin;
      if (tokenChanged || originChanged) {
        final samePrincipalAndOrigin = _boundToken != null &&
            !originChanged &&
            _boundTenantId == session.tenantId &&
            _boundUserId == session.userId;
        _boundToken = session.token;
        _boundTenantId = session.tenantId;
        _boundUserId = session.userId;
        _boundServerOrigin = currentOrigin;
        if (samePrincipalAndOrigin) {
          widget.platformFleetController.updateRealtimeToken(session.token);
        } else {
          widget.provisioningManager.bindAccountSession(
            tenantId: session.tenantId,
            userId: session.userId,
          );
          widget.platformFleetController.bindSession(
            session,
            serverOrigin: currentOrigin,
            skipSignalRNegotiation: widget.skipSignalRNegotiation,
          );
        }
      }
    } else if (_boundToken != null) {
      _boundToken = null;
      _boundTenantId = null;
      _boundUserId = null;
      _boundServerOrigin = null;
      widget.provisioningManager.unbindAccountSession();
      widget.platformFleetController.unbindSession();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.authController,
      builder: (context, _) {
        return switch (widget.authController.status) {
          AuthStatus.initializing => const _SplashLoadingView(),
          AuthStatus.introRequired => OnboardingIntroScreen(
              onContinue: widget.authController.completeIntro,
            ),
          AuthStatus.unauthenticated => AuthLoginScreen(
              authController: widget.authController,
            ),
          AuthStatus.passwordChangeRequired => AuthForcePasswordChangeScreen(
              authController: widget.authController,
            ),
          AuthStatus.authenticated => DashboardScreen(
              fleetController: widget.fleetController,
              sessionController: widget.sessionController,
              authController: widget.authController,
              platformFleetController: widget.platformFleetController,
              provisioningManager: widget.provisioningManager,
              offlineMapTiles: widget.offlineMapTiles,
            ),
        };
      },
    );
  }
}

class _SplashLoadingView extends StatelessWidget {
  const _SplashLoadingView();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final es = UiPreferencesScope.of(context).strings.isEs;

    return Scaffold(
      backgroundColor: p.pageBg,
      body: LiquidCrystalAmbientBackground(
        child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: p.brandGradient,
                boxShadow: p.cardShadows,
              ),
              child: const Icon(
                Icons.hub_rounded,
                color: Colors.white,
                size: 42,
              ),
            ),
            const SizedBox(height: AppTokens.spaceXl),
            Text(
              es ? ' Hogar y Flota Inteligente' : 'Smart Home & Fleet',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: AppTokens.spaceLg),
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                strokeWidth: 2.6,
                color: p.brandPrimary,
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

/// First-run 3-slide welcome experience (`plan.md` §7.2 `Onboarding inicial`).
class OnboardingIntroScreen extends StatefulWidget {
  const OnboardingIntroScreen({
    super.key,
    required this.onContinue,
  });

  final VoidCallback onContinue;

  @override
  State<OnboardingIntroScreen> createState() => _OnboardingIntroScreenState();
}

class _OnboardingIntroScreenState extends State<OnboardingIntroScreen> {
  final PageController _pageCtrl = PageController();
  int _index = 0;

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final uiPrefs = UiPreferencesScope.of(context);
    final es = uiPrefs.strings.isEs;

    final slides = <({IconData icon, String title, String body})>[
      (
        icon: Icons.power_settings_new_rounded,
        title: es
            ? 'Control total en un toque'
            : 'Complete control in one tap',
        body: es
            ? 'Enciende o apaga interruptores, programa horarios y consulta el consumo eléctrico en tiempo real.'
            : 'Turn switches on or off, set schedules, and inspect live power consumption.',
      ),
      (
        icon: Icons.bluetooth_searching_rounded,
        title: es
            ? 'Vinculación guiada sin complicaciones'
            : 'Guided effortless pairing',
        body: es
            ? 'Agrega nuevos equipos en segundos por cercanía, punto de acceso Wi-Fi o código del dispositivo.'
            : 'Add new devices in seconds by proximity, Wi-Fi hotspot, or device code.',
      ),
      (
        icon: Icons.location_on_rounded,
        title: es
            ? 'Mapa y sensores en vivo'
            : 'Live map and sensors',
        body: es
            ? 'Ubica tus vehículos y supervisa niveles de tanque, temperatura y alertas desde donde estés.'
            : 'Locate your vehicles and monitor tank levels, temperature, and alerts from anywhere.',
      ),
    ];

    return Scaffold(
      backgroundColor: p.pageBg,
      appBar: AppBar(
        actions: <Widget>[
          TextButton(
            onPressed: widget.onContinue,
            child: Text(es ? 'Omitir' : 'Skip'),
          ),
        ],
      ),
      body: LiquidCrystalAmbientBackground(
        child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.spaceXl),
          child: Column(
            children: <Widget>[
              Expanded(
                child: PageView.builder(
                  controller: _pageCtrl,
                  itemCount: slides.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (context, i) {
                    final slide = slides[i];
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Container(
                          width: 112,
                          height: 112,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: p.brandGradient,
                            boxShadow: p.cardShadows,
                          ),
                          child: Icon(
                            slide.icon,
                            size: 52,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: AppTokens.space2xl),
                        Text(
                          slide.title,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 23,
                            fontWeight: FontWeight.w800,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceMd),
                        Text(
                          slide.body,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.5,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List<Widget>.generate(slides.length, (i) {
                  final active = i == _index;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: active ? 22 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: active ? p.brandPrimary : p.dividerLine,
                      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                    ),
                  );
                }),
              ),
              const SizedBox(height: AppTokens.spaceXl),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton(
                  onPressed: () {
                    if (_index + 1 < slides.length) {
                      _pageCtrl.nextPage(
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOut,
                      );
                    } else {
                      widget.onContinue();
                    }
                  },
                  child: Text(
                    _index + 1 < slides.length
                        ? (es ? 'Siguiente' : 'Next')
                        : (es ? 'Comenzar' : 'Get Started'),
                  ),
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

