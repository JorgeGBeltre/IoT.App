import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iot_app/domain/entities/platform_device.dart';
import 'package:iot_app/domain/entities/provisioning_machine_state.dart';
import 'package:iot_app/domain/ports/provisioning_strategy.dart';
import 'package:iot_app/presentation/l10n/app_strings.dart';
import 'package:iot_app/presentation/l10n/presentation_labels.dart';
import 'package:iot_app/presentation/screens/profile_center_screen.dart';
import 'package:iot_app/presentation/theme/app_theme.dart';
import 'package:iot_app/presentation/theme/app_tokens.dart';
import 'package:iot_app/presentation/widgets/liquid_crystal_surface.dart';

void main() {
  group('IotAppPalette Preservation & Liquid Crystal Primitives', () {
    test('preserves 100% of canonical IotAppPalette Light and Dark colors', () {
      const light = IotAppPalette.light;
      expect(light.pageBg, const Color(0xFFF6F7FB));
      expect(light.cardSurface, const Color(0xFFFFFFFF));
      expect(light.elevatedInput, const Color(0xFFF3F5F9));
      expect(light.dividerLine, const Color(0xFFE1E1E1));
      expect(light.brandPrimary, const Color(0xFF1D6FE8));
      expect(light.brandGradientEnd, const Color(0xFF1558C0));
      expect(light.brandTintFill, const Color(0xFFDBEEFC));
      expect(light.textPrimary, const Color(0xFF222222));
      expect(light.textSecondary, const Color(0xFF565B66));
      expect(light.textHint, const Color(0xFF666A73));
      expect(light.statusOnline, const Color(0xFF2E7D32));
      expect(light.statusWarning, const Color(0xFFB45309));
      expect(light.statusWarningTint, const Color(0xFFFCEECF));
      expect(light.statusDanger, const Color(0xFFC62828));
      expect(light.statusDangerTint, const Color(0x26F1524B));
      expect(light.cardShadowColor, const Color(0x0D000000));

      const dark = IotAppPalette.dark;
      expect(dark.pageBg, const Color(0xFF0D0D0D));
      expect(dark.cardSurface, const Color(0xFF1A1A1A));
      expect(dark.elevatedInput, const Color(0xFF26282B));
      expect(dark.dividerLine, const Color(0xFF2C2C2C));
      expect(dark.brandPrimary, const Color(0xFF498FFF));
      expect(dark.brandGradientEnd, const Color(0xFF2DADFE));
      expect(dark.brandTintFill, const Color(0xFF172B4D));
      expect(dark.textPrimary, const Color(0xFFF5F7FA));
      expect(dark.textSecondary, const Color(0xFFA8B0BD));
      expect(dark.textHint, const Color(0xFF8E96A4));
      expect(dark.statusOnline, const Color(0xFF61B334));
      expect(dark.statusWarning, const Color(0xFFEF961D));
      expect(dark.statusWarningTint, const Color(0x29EF961D));
      expect(dark.statusDanger, const Color(0xFFF1524B));
      expect(dark.statusDangerTint, const Color(0x33F1524B));
      expect(dark.cardShadowColor, const Color(0x33000000));

      expect(light.crystalChromeFill.a, lessThan(1.0));
      expect(dark.crystalChromeFill.a, lessThan(1.0));
      expect(light.crystalCardFill.a, greaterThan(0.75));
      expect(dark.crystalCardFill.a, greaterThan(0.75));
      expect(light.crystalShadows, isNotEmpty);
      expect(dark.crystalShadows, isNotEmpty);
    });

    testWidgets(
      'renders LiquidCrystalChrome with real blur and LiquidCrystalCard without per-row BackdropFilter',
      (tester) async {
        var tapped = false;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: ThemeMode.dark,
            home: Scaffold(
              body: LiquidCrystalAmbientBackground(
                child: Column(
                  children: <Widget>[
                    const LiquidCrystalChrome(
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('Barra superior cristal'),
                      ),
                    ),
                    LiquidCrystalCard(
                      onTap: () => tapped = true,
                      padding: const EdgeInsets.all(16),
                      child: const Row(
                        children: <Widget>[
                          Text('Tarjeta dispositivo'),
                          SizedBox(width: 8),
                          LiquidCrystalPill(child: Text('En vivo')),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        expect(find.text('Barra superior cristal'), findsOneWidget);
        expect(find.text('Tarjeta dispositivo'), findsOneWidget);
        expect(find.text('En vivo'), findsOneWidget);

        // Exactly 1 BackdropFilter (from LiquidCrystalChrome, NOT LiquidCrystalCard)
        expect(find.byType(BackdropFilter), findsOneWidget);

        await tester.tap(find.text('Tarjeta dispositivo'));
        await tester.pump();
        expect(tapped, isTrue);

        // Accessible navigation / reduced transparency fallback disables BackdropFilter
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(accessibleNavigation: true),
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(
                body: LiquidCrystalChrome(
                  child: Text('Cromo accesible sin blur'),
                ),
              ),
            ),
          ),
        );

        expect(find.text('Cromo accesible sin blur'), findsOneWidget);
        expect(find.byType(BackdropFilter), findsNothing);
      },
    );

    testWidgets(
      'defaults to English (EN), exposes zero manual theme controls, and tracks OS brightness automatically',
      (tester) async {
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

        final uiPrefs = UiPreferencesController();
        expect(uiPrefs.language, AppLanguage.en);
        expect(uiPrefs.themeMode, ThemeMode.system);
        expect(
          PresentationLabels.onboardingStageTitle(OnboardingVisualStage.idle),
          'Ready to pair',
        );
        expect(
          PresentationLabels.machineStateTitle(
            ProvisioningMachineState.completed,
          ),
          'Device added successfully',
        );
        expect(
          PresentationLabels.provisioningMethodTitle(
            ProvisioningMethodId.bleQuickPair,
          ),
          'Quick Proximity Pairing',
        );
        expect(
          PresentationLabels.formatCategoryLabel(
            PlatformDeviceCategory.smartSwitch,
          ),
          'Smart Switch',
        );
        expect(
          PresentationLabels.formatOperationalStatus('online'),
          'Online',
        );

        tester.platformDispatcher.platformBrightnessTestValue =
            Brightness.light;

        await tester.pumpWidget(
          UiPreferencesScope(
            controller: uiPrefs,
            child: ListenableBuilder(
              listenable: uiPrefs,
              builder: (context, _) {
                return MaterialApp(
                  theme: AppTheme.light(),
                  darkTheme: AppTheme.dark(),
                  themeMode: uiPrefs.themeMode,
                  home: const AppSettingsScreen(),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // English is rendered by default and zero manual theme toggles exist
        expect(find.text('App Language'), findsWidgets);
        expect(find.byIcon(Icons.light_mode_outlined), findsNothing);
        expect(find.byIcon(Icons.dark_mode_outlined), findsNothing);
        expect(find.byType(SegmentedButton<ThemeMode>), findsNothing);

        var scaffoldCtx = tester.element(find.byType(Scaffold));
        expect(scaffoldCtx.palette.isDark, isFalse);
        expect(scaffoldCtx.palette.pageBg, const Color(0xFFF6F7FB));
        expect(uiPrefs.isDarkEffective(scaffoldCtx), isFalse);

        // Phone switches to Dark Mode -> App follows automatically
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        tester.binding.handlePlatformBrightnessChanged();
        await tester.pumpAndSettle();

        scaffoldCtx = tester.element(find.byType(Scaffold));
        expect(scaffoldCtx.palette.isDark, isTrue);
        expect(scaffoldCtx.palette.pageBg, const Color(0xFF0D0D0D));
        expect(uiPrefs.isDarkEffective(scaffoldCtx), isTrue);

        // Phone switches back to Light Mode -> App follows automatically
        tester.platformDispatcher.platformBrightnessTestValue =
            Brightness.light;
        tester.binding.handlePlatformBrightnessChanged();
        await tester.pumpAndSettle();

        scaffoldCtx = tester.element(find.byType(Scaffold));
        expect(scaffoldCtx.palette.isDark, isFalse);
        expect(scaffoldCtx.palette.pageBg, const Color(0xFFF6F7FB));

        // Language switching between EN and ES remains functional
        await tester.tap(find.text('Español'));
        await tester.pumpAndSettle();
        expect(uiPrefs.language, AppLanguage.es);
        expect(find.text('Idioma de la aplicación'), findsWidgets);
      },
    );
  });
}
