import 'package:flutter/material.dart';

import '../../domain/entities/provisioning_mode.dart';

enum AppLanguage {
  es('ES', 'Español'),
  en('EN', 'English');

  const AppLanguage(this.code, this.displayName);
  final String code;
  final String displayName;
}

/// Commercial Spanish & English localization strings with zero internal
/// protocol or vendor identifiers exposed to the end user.
final class AppStrings {
  const AppStrings(this.language);

  final AppLanguage language;

  bool get isEs => language == AppLanguage.es;

  // Navigation & Shell
  String get navHome => isEs ? 'Inicio' : 'Home';
  String get navScenes => isEs ? 'Escena' : 'Scene';
  String get navTimers => isEs ? 'Programación' : 'Schedule';
  String get navInsight => isEs ? 'Energía' : 'Energy';
  String get navMap => isEs ? 'Mapa' : 'Map';
  String get navMessages => isEs ? 'Actividad' : 'Activity';
  String get navProfile => isEs ? 'Perfil' : 'Profile';

  String get searchDevicesTitle =>
      isEs ? 'Buscar dispositivos' : 'Search Devices';
  String get roomManagerTitle =>
      isEs ? 'Gestión de espacios' : 'Room Management';
  String get scenesTitle => isEs ? 'Escenas inteligentes' : 'Smart Scenes';
  String get createSceneTitle => isEs ? 'Crear escena' : 'Create Scene';
  String get sceneLogsTitle =>
      isEs ? 'Historial de escenas' : 'Scene History';
  String get messagesTitle =>
      isEs ? 'Actividad y alertas' : 'Activity & Alerts';
  String get deviceSettingsTitle =>
      isEs ? 'Ajustes del dispositivo' : 'Device Settings';
  String get powerStatsTitle =>
      isEs ? 'Estadísticas de consumo' : 'Power Consumption';
  String get allCategoriesTitle =>
      isEs ? 'Añadir por categoría' : 'Add by Category';
  String get manualPairTitle =>
      isEs ? 'Vincular con código del equipo' : 'Link with Device Code';
  String get prepareDeviceTitle =>
      isEs ? 'Preparar el dispositivo' : 'Prepare the Device';
  String get renameSuccessTitle =>
      isEs ? 'Dispositivo agregado' : 'Device Added';
  String get localOnlySuccessTitle => isEs
      ? 'Equipo listo en tu red local'
      : 'Device ready on your local network';
  String get localOnlyBadge =>
      isEs ? 'Conectado en tu red local' : 'Connected on your local network';
  String get localOnlyProvisionNote => isEs
      ? 'Guardado en este teléfono y tu red local. Este equipo no queda registrado en la plataforma.'
      : 'Saved on this phone and your local network. This device is not registered on the platform.';
  String get localDeviceBadge => isEs ? 'Local' : 'Local';
  String get pairFailedTitle =>
      isEs ? 'Error de emparejamiento' : 'Pairing Error';

  String get homeTitle => isEs ? 'Mis dispositivos' : 'My Devices';
  String get addDevice => isEs ? 'Agregar dispositivo' : 'Add Device';
  String get lanModeActive =>
      isEs ? 'Disponible en tu red local' : 'Available on local network';
  String get lanControlBadge => isEs ? 'Red local' : 'Local network';
  String get filterAll => isEs ? 'Todos' : 'All';
  String get filterSwitches => isEs ? 'Interruptores' : 'Switches';
  String get filterLanOnline => isEs ? 'En línea' : 'Online';

  String get emptyFleetTitle =>
      isEs ? 'Aún no tienes dispositivos' : 'No Devices Linked Yet';
  String get emptyFleetSubtitle => isEs
      ? 'Pulsa "+" para agregar un interruptor inteligente, sensor de monitoreo o rastreador vehicular en segundos.'
      : 'Tap "+" to add a smart switch, monitoring sensor, or vehicle tracker in seconds.';

  String get manualLanBindTitle =>
      isEs ? 'Adoptar equipo en red local' : 'Adopt Local Device';
  String get cancel => isEs ? 'Cancelar' : 'Cancel';
  String get connectLan => isEs ? 'Vincular equipo' : 'Link Device';

  // Add Device Hub
  String get quickPairingTitle =>
      isEs ? 'Emparejamiento rápido' : 'Quick Pairing';
  String get quickPairingSubtitle => isEs
      ? 'Detecta y agrega automáticamente dispositivos Wi-Fi y Bluetooth cercanos'
      : 'Automatically detect and add nearby Wi-Fi and Bluetooth devices';
  String get scanQrTitle => isEs ? 'Escanear código QR' : 'Scan QR code';
  String get scanQrSubtitle =>
      isEs ? 'Código impreso en el equipo' : 'Code printed on the device';
  String get blePairingTitle =>
      isEs ? 'Emparejamiento por cercanía' : 'Proximity Pairing';
  String get blePairingSubtitle => isEs
      ? 'Conexión directa por Bluetooth'
      : 'Direct Bluetooth connection';
  String get voicePairingTitle =>
      isEs ? 'Emparejamiento por sonido' : 'Sound Pairing';
  String get voicePairingSubtitle =>
      isEs ? 'Configuración acústica cercana' : 'Nearby acoustic setup';
  String get espTouchTitle =>
      isEs ? 'Configuración inalámbrica' : 'Wireless Broadcast';
  String get espTouchSubtitle =>
      isEs ? 'Envío directo en red Wi-Fi 2.4 GHz' : '2.4 GHz Wi-Fi setup';
  String get matterTitle => isEs ? 'Dispositivo estándar' : 'Standard Smart Home';
  String get matterSubtitle =>
      isEs ? 'Vinculación con código numérico' : 'Setup code pairing';
  String get nfcTitle => isEs ? 'Etiqueta sin contacto' : 'Contactless Tag';
  String get nfcSubtitle =>
      isEs ? 'Acerca tu teléfono a la etiqueta' : 'Hold phone near tag';
  String get compatibleApTitle =>
      isEs ? 'Modo punto de acceso Wi-Fi' : 'Wi-Fi Hotspot Mode';
  String get compatibleApSubtitle => isEs
      ? 'Conéctate a la red temporal del dispositivo'
      : 'Connect to the temporary device network';

  String modeTitle(ProvisioningMode mode) => switch (mode) {
        ProvisioningMode.quickPairingFused => quickPairingTitle,
        ProvisioningMode.bleGattOnly => blePairingTitle,
        ProvisioningMode.espTouchSmartConfig => espTouchTitle,
        ProvisioningMode.compatibleSoftAp => compatibleApTitle,
        ProvisioningMode.soundWaveAcoustic => voicePairingTitle,
        ProvisioningMode.qrOrNfcOnboarding => scanQrTitle,
      };

  String modeLedHint(ProvisioningMode mode) => switch (mode) {
        ProvisioningMode.compatibleSoftAp => isEs
            ? 'Parpadeo rápido continuo (mantén pulsado el botón durante 5 segundos nuevamente)'
            : 'Continuous rapid blink (hold button for 5 seconds again)',
        ProvisioningMode.soundWaveAcoustic => isEs
            ? 'Acerca el altavoz del teléfono a menos de 30 cm del dispositivo'
            : 'Hold phone speaker within 30 cm of the device',
        ProvisioningMode.qrOrNfcOnboarding => isEs
            ? 'Escanea el código impreso o acerca el teléfono a la etiqueta'
            : 'Scan the printed code or hold your phone near the tag',
        _ => isEs
            ? '2 parpadeos cortos y 1 pausa (mantén pulsado el botón durante 5 segundos)'
            : '2 short blinks and 1 pause (hold button for 5 seconds)',
      };

  // Choose Wi-Fi & Wizard
  String get selectWifiTitle => isEs ? 'Selecciona tu Wi-Fi' : 'Select Wi-Fi';
  String get only24GhzWifi => isEs
      ? 'Compatible con redes Wi-Fi de 2.4 GHz'
      : 'Supports 2.4 GHz Wi-Fi networks';
  String get chooseWifiEnterPwd => isEs
      ? 'Elige una red Wi-Fi de 2.4 GHz e ingresa la contraseña correcta'
      : 'Choose a 2.4 GHz Wi-Fi network and enter its password';
  String get fiveGhzWarning => isEs
      ? 'Esta red parece ser de 5 GHz. Selecciona una red de 2.4 GHz para completar la conexión.'
      : 'This network looks like 5 GHz. Please select a 2.4 GHz Wi-Fi network.';
  String get wifiSsidLabel =>
      isEs ? 'Nombre de red Wi-Fi (2.4 GHz)' : 'Wi-Fi Network Name (2.4 GHz)';
  String get wifiPasswordLabel =>
      isEs ? 'Contraseña de Wi-Fi' : 'Wi-Fi Password';
  String get softApSectionTitle => isEs
      ? 'Red temporal del dispositivo'
      : 'Temporary Device Network';
  String get advancedOptions => isEs
      ? 'Opciones adicionales de conexión'
      : 'Additional Connection Options';
  String get expectedStatusLed => isEs
      ? 'Indicador luminoso del equipo'
      : 'Device Indicator Light';
  String get lookingForDevice =>
      isEs ? 'Buscando dispositivos' : 'Searching for devices';
  String get sendingWifiCredentials =>
      isEs ? 'Enviando credenciales' : 'Sending credentials';
  String get confirmingLanMdns =>
      isEs ? 'Esperando conexión' : 'Waiting for connection';
  String get startPairingCta => isEs ? 'Siguiente' : 'Next';
  String get cancelPairingCta =>
      isEs ? 'Detener emparejamiento' : 'Cancel Pairing';
  String get fallbackCompatibleCta => isEs
      ? 'Probar con punto de acceso Wi-Fi'
      : 'Try Wi-Fi Hotspot Mode';

  // Switch Detail & Telemetry
  String get relayOnLabel => isEs ? 'ENCENDIDO' : 'ON';
  String get relayOffLabel => isEs ? 'APAGADO' : 'OFF';
  String get tapToToggleHint => isEs
      ? 'Toca el botón central para encender o apagar el equipo'
      : 'Tap the central button to turn the device on or off';
  String get powerLabel => isEs ? 'Potencia' : 'Power';
  String get voltageLabel => isEs ? 'Voltaje' : 'Voltage';
  String get currentLabel => isEs ? 'Corriente' : 'Current';
  String get todayEnergyLabel => isEs ? 'Consumo hoy' : 'Today';
  String get scheduleAction => isEs ? 'Programación' : 'Schedule';
  String get timerAction => isEs ? 'Temporizador' : 'Timer';
  String get loopTimerAction => isEs ? 'Ciclo' : 'Loop';
  String get powerStatsAction => isEs ? 'Consumo' : 'Energy';
  String get inchingAction => isEs ? 'Auto-apagado' : 'Inching';
  String get powerOnStateTitle =>
      isEs ? 'Estado de encendido' : 'Power-on State';
  String get networkIndicatorTitle =>
      isEs ? 'Indicador de red' : 'Network Indicator';
  String get inchingTitle =>
      isEs ? 'Auto-apagado' : 'Inching Settings';
  String get inchingRangeHint => isEs
      ? 'Duración configurable desde medio segundo hasta 10 horas'
      : 'Configurable duration from 0.5 seconds up to 10 hours';
  String get localOtaTitle => isEs
      ? 'Actualización de software'
      : 'Software Update';
  String get wifiUpdateTitle => isEs
      ? 'Cambiar red Wi-Fi'
      : 'Change Wi-Fi Network';

  // Profile / Appearance Settings
  String get appearanceTitle =>
      isEs ? 'Apariencia e idioma' : 'Appearance & Language';
  String get lightThemeLabel => isEs ? 'Modo claro' : 'Light Mode';
  String get darkThemeLabel => isEs ? 'Modo oscuro' : 'Dark Mode';
  String get languageTitle => isEs ? 'Idioma de la aplicación' : 'App Language';
}

final class UiPreferencesController extends ChangeNotifier {
  UiPreferencesController({
    ThemeMode initialThemeMode = ThemeMode.light,
    AppLanguage initialLanguage = AppLanguage.es,
  })  : _themeMode = initialThemeMode,
        _language = initialLanguage;

  ThemeMode _themeMode;
  AppLanguage _language;

  ThemeMode get themeMode => _themeMode;
  AppLanguage get language => _language;
  AppStrings get strings => AppStrings(_language);

  bool isDarkEffective(BuildContext context) {
    if (_themeMode == ThemeMode.dark) return true;
    if (_themeMode == ThemeMode.light) return false;
    return MediaQuery.platformBrightnessOf(context) == Brightness.dark;
  }

  void setThemeMode(ThemeMode next) {
    if (_themeMode == next) return;
    _themeMode = next;
    notifyListeners();
  }

  void toggleTheme() {
    _themeMode =
        _themeMode == ThemeMode.light ? ThemeMode.dark : ThemeMode.light;
    notifyListeners();
  }

  void setLanguage(AppLanguage next) {
    if (_language == next) return;
    _language = next;
    notifyListeners();
  }

  void toggleLanguage() {
    _language =
        _language == AppLanguage.es ? AppLanguage.en : AppLanguage.es;
    notifyListeners();
  }
}

class UiPreferencesScope extends InheritedNotifier<UiPreferencesController> {
  const UiPreferencesScope({
    super.key,
    required UiPreferencesController controller,
    required super.child,
  }) : super(notifier: controller);

  static UiPreferencesController of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<UiPreferencesScope>();
    assert(scope != null, 'UiPreferencesScope not found in widget tree.');
    return scope!.notifier!;
  }
}
