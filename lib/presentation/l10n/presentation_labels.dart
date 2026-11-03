import '../../domain/entities/platform_device.dart';
import '../../domain/ports/provisioning_strategy.dart';
import 'app_strings.dart';

/// Commercial presentation translation layer (`plan.md` §6.3, §8, §12).
/// Separates internal transport identifiers, protocol codes, ports, and hardware
/// model strings from user-facing labels across the mobile application.
final class PresentationLabels {
  const PresentationLabels._();

  static String onboardingStageTitle(
    OnboardingVisualStage stage, {
    AppLanguage language = AppLanguage.es,
  }) {
    final es = language == AppLanguage.es;
    return switch (stage) {
      OnboardingVisualStage.idle =>
        es ? 'Listo para vincular' : 'Ready to pair',
      OnboardingVisualStage.searching =>
        es ? 'Buscando dispositivos' : 'Searching for devices',
      OnboardingVisualStage.deviceFound =>
        es ? 'Dispositivo encontrado' : 'Device found',
      OnboardingVisualStage.connecting =>
        es ? 'Conectando' : 'Connecting',
      OnboardingVisualStage.configuringWifi =>
        es ? 'Configurando Wi-Fi' : 'Configuring Wi-Fi',
      OnboardingVisualStage.sendingCredentials =>
        es ? 'Enviando credenciales' : 'Sending credentials',
      OnboardingVisualStage.awaitingConnection =>
        es ? 'Esperando conexión' : 'Waiting for connection',
      OnboardingVisualStage.registeringDevice =>
        es ? 'Registrando dispositivo' : 'Registering device',
      OnboardingVisualStage.deviceAdded =>
        es ? 'Dispositivo agregado' : 'Device added',
      OnboardingVisualStage.pairingError =>
        es ? 'Error de emparejamiento' : 'Pairing error',
      OnboardingVisualStage.timeout =>
        es ? 'Tiempo de espera agotado' : 'Connection timed out',
      OnboardingVisualStage.alreadyBound =>
        es ? 'Dispositivo ya vinculado' : 'Device already linked',
    };
  }

  static String onboardingStageSubtitle(
    OnboardingVisualStage stage, {
    AppLanguage language = AppLanguage.es,
  }) {
    final es = language == AppLanguage.es;
    return switch (stage) {
      OnboardingVisualStage.idle => es
          ? 'Selecciona cómo deseas conectar tu nuevo equipo.'
          : 'Choose how you want to connect your new device.',
      OnboardingVisualStage.searching => es
          ? 'Acerca el teléfono al equipo y verifica que su indicador parpadee.'
          : 'Hold your phone near the device and check that its indicator is blinking.',
      OnboardingVisualStage.deviceFound => es
          ? 'Hemos detectado tu equipo y estamos preparando el enlace seguro.'
          : 'We detected your device and are preparing a secure link.',
      OnboardingVisualStage.connecting => es
          ? 'Estableciendo comunicación directa con el dispositivo.'
          : 'Establishing direct communication with the device.',
      OnboardingVisualStage.configuringWifi => es
          ? 'Preparando los datos de tu red inalámbrica de 2.4 GHz.'
          : 'Preparing your 2.4 GHz wireless network settings.',
      OnboardingVisualStage.sendingCredentials => es
          ? 'Transfiriendo de forma protegida el acceso a tu red.'
          : 'Securely transferring your network access.',
      OnboardingVisualStage.awaitingConnection => es
          ? 'Esperando a que el equipo se conecte a internet.'
          : 'Waiting for the device to come online.',
      OnboardingVisualStage.registeringDevice => es
          ? 'Asociando el equipo a tu cuenta y espacio seleccionado.'
          : 'Linking the device to your account and selected room.',
      OnboardingVisualStage.deviceAdded => es
          ? 'Tu equipo está listo para usarse desde cualquier lugar.'
          : 'Your device is ready to use from anywhere.',
      OnboardingVisualStage.pairingError => es
          ? 'No pudimos completar la vinculación. Revisa la contraseña Wi-Fi e inténtalo de nuevo.'
          : 'Could not complete pairing. Check your Wi-Fi password and try again.',
      OnboardingVisualStage.timeout => es
          ? 'El equipo tardó demasiado en responder. Asegúrate de usar una red 2.4 GHz con buena señal.'
          : 'The device took too long to respond. Ensure you use a 2.4 GHz network with strong signal.',
      OnboardingVisualStage.alreadyBound => es
          ? 'Este equipo ya pertenece a otra cuenta. Desvincúlalo primero desde su cuenta original.'
          : 'This device is already linked to another account. Unlink it from the original account first.',
    };
  }

  static String provisioningMethodTitle(
    ProvisioningMethodId method, {
    AppLanguage language = AppLanguage.es,
  }) {
    final es = language == AppLanguage.es;
    return switch (method) {
      ProvisioningMethodId.bleQuickPair =>
        es ? 'Emparejamiento rápido por cercanía' : 'Quick Proximity Pairing',
      ProvisioningMethodId.wifiHotspot =>
        es ? 'Modo punto de acceso Wi-Fi' : 'Wi-Fi Hotspot Mode',
      ProvisioningMethodId.smartConfigBroadcast =>
        es ? 'Configuración inalámbrica en red' : 'Wireless Network Broadcast',
      ProvisioningMethodId.localNetworkSync =>
        es ? 'Detección en mi red local' : 'Local Network Detection',
      ProvisioningMethodId.manualClaimCode =>
        es ? 'Vincular con código del equipo' : 'Link with Device Code',
    };
  }

  static String provisioningMethodSubtitle(
    ProvisioningMethodId method, {
    AppLanguage language = AppLanguage.es,
  }) {
    final es = language == AppLanguage.es;
    return switch (method) {
      ProvisioningMethodId.bleQuickPair => es
          ? 'Detecta automáticamente interruptores, sensores y rastreadores cercanos con Bluetooth activo.'
          : 'Automatically detects nearby switches, sensors, and trackers with Bluetooth enabled.',
      ProvisioningMethodId.wifiHotspot => es
          ? 'Conéctate a la red temporal del equipo cuando el emparejamiento rápido no esté disponible.'
          : 'Connect to the temporary device network when quick pairing is unavailable.',
      ProvisioningMethodId.smartConfigBroadcast => es
          ? 'Envía la configuración Wi-Fi 2.4 GHz a dispositivos en modo de escucha.'
          : 'Sends 2.4 GHz Wi-Fi settings to devices in listening mode.',
      ProvisioningMethodId.localNetworkSync => es
          ? 'Adopta equipos que ya están conectados a la misma red Wi-Fi de tu hogar u oficina.'
          : 'Adopts devices already connected to your home or office Wi-Fi.',
      ProvisioningMethodId.manualClaimCode => es
          ? 'Registra rastreadores celulares o equipos mediante su identificador y código de seguridad.'
          : 'Registers cellular trackers or devices using their identifier and security code.',
    };
  }

  static String formatCategoryLabel(
    PlatformDeviceCategory category, {
    AppLanguage language = AppLanguage.es,
  }) {
    final es = language == AppLanguage.es;
    return switch (category) {
      PlatformDeviceCategory.smartSwitch =>
        es ? 'Interruptor inteligente' : 'Smart Switch',
      PlatformDeviceCategory.gpsTracker =>
        es ? 'Rastreador vehicular' : 'Vehicle Tracker',
      PlatformDeviceCategory.telemetrySensor =>
        es ? 'Sensor de monitoreo' : 'Monitoring Sensor',
      PlatformDeviceCategory.multiPurpose =>
        es ? 'Equipo multifunción' : 'Multi-function Device',
    };
  }

  static String formatOperationalStatus(
    String rawStatus, {
    bool onlineLanFallback = false,
    AppLanguage language = AppLanguage.es,
  }) {
    final es = language == AppLanguage.es;
    final norm = rawStatus.trim().toLowerCase();
    if (norm == 'online') return es ? 'En línea' : 'Online';
    if (norm == 'moving') return es ? 'En movimiento' : 'Moving';
    if (norm == 'idle') return es ? 'Detenido (en línea)' : 'Idle (online)';
    if (norm == 'inalert') return es ? 'Con alerta activa' : 'Active alert';
    if (norm == 'maintenance') return es ? 'En mantenimiento' : 'Maintenance';
    if (norm == 'degraded') return es ? 'Señal inestable' : 'Weak signal';
    if (onlineLanFallback) return es ? 'Disponible en red local' : 'Available locally';
    return es ? 'Sin conexión' : 'Offline';
  }

  static String formatRelativeUpdate(
    DateTime? timestamp, {
    AppLanguage language = AppLanguage.es,
    DateTime? now,
  }) {
    final es = language == AppLanguage.es;
    if (timestamp == null) {
      return es ? 'Sin reporte reciente' : 'No recent report';
    }
    final ref = (now ?? DateTime.now()).toUtc();
    final diff = ref.difference(timestamp.toUtc());
    if (diff.inSeconds < 45) {
      return es ? 'Hace unos segundos' : 'Just now';
    }
    if (diff.inMinutes < 60) {
      final m = diff.inMinutes;
      return es ? 'Hace $m min' : '${m}m ago';
    }
    if (diff.inHours < 24) {
      final h = diff.inHours;
      return es ? 'Hace $h h' : '${h}h ago';
    }
    final d = diff.inDays;
    return es ? 'Hace $d días' : '${d}d ago';
  }

  /// Cleans commercial candidate display names coming from BLE advertisements or SoftAP SSIDs.
  static String sanitizeCandidateName(String rawName, String fallbackId) {
    final trimmed = rawName.trim();
    if (trimmed.isEmpty) {
      final shortId = fallbackId.length > 6
          ? fallbackId.substring(fallbackId.length - 6)
          : fallbackId;
      return 'Equipo inteligente $shortId';
    }
    final cleaned = trimmed
        .replaceAll(
          RegExp(r'^(IOT|VESIS|DEV)[-_ ]*', caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'PSC-B67-GL', caseSensitive: false), 'Interruptor')
        .trim();
    if (cleaned.isEmpty) {
      return 'Equipo inteligente';
    }
    if (cleaned.toUpperCase().startsWith('RELAY-')) {
      return 'Interruptor ${cleaned.substring(6)}';
    }
    if (cleaned.toUpperCase().startsWith('GPS-')) {
      return 'Rastreador ${cleaned.substring(4)}';
    }
    if (cleaned.toUpperCase().startsWith('GLP-')) {
      return 'Sensor de tanque ${cleaned.substring(4)}';
    }
    return cleaned;
  }

  /// Strips internal URLs, IP addresses, ports, protocol identifiers, and vendor names
  /// before displaying any error message to the end user.
  static String sanitizeUserFacingError(
    Object? rawError, {
    AppLanguage language = AppLanguage.es,
  }) {
    final es = language == AppLanguage.es;
    if (rawError == null) {
      return es
          ? 'Ocurrió un inconveniente temporal. Inténtalo nuevamente.'
          : 'A temporary issue occurred. Please try again.';
    }
    final text = rawError.toString().trim();
    final lower = text.toLowerCase();

    if (lower.contains('permission') || lower.contains('permiso')) {
      return es
          ? 'Necesitamos permiso de Bluetooth y ubicación cercana para detectar dispositivos. Actívalos en Ajustes.'
          : 'Bluetooth and nearby location permissions are required to find devices. Enable them in Settings.';
    }
    if (lower.contains('already') ||
        lower.contains('ya está registrado') ||
        lower.contains('chipidtaken')) {
      return es
          ? 'Este dispositivo ya está vinculado a otra cuenta.'
          : 'This device is already linked to another account.';
    }
    if (lower.contains('401') ||
        lower.contains('unauthorized') ||
        lower.contains('credenciales inválidas') ||
        lower.contains('invalid credentials')) {
      return es
          ? 'Correo, usuario o contraseña incorrectos. Verifica tus datos.'
          : 'Incorrect username, email, or password. Check your details.';
    }
    if (lower.contains('timeout') ||
        lower.contains('timed out') ||
        lower.contains('tiempo de espera')) {
      return es
          ? 'El dispositivo no respondió a tiempo. Verifica tu conexión e inténtalo de nuevo.'
          : 'The device did not respond in time. Check your connection and try again.';
    }
    if (lower.contains('socketexception') ||
        lower.contains('clientexception') ||
        lower.contains('connection refused') ||
        lower.contains('failed host lookup')) {
      return es
          ? 'No fue posible conectar con el servicio en este momento. Revisa tu conexión a internet.'
          : 'Unable to reach the service right now. Please check your internet connection.';
    }

    // If the message contains technical tokens, replace with clean user-friendly copy;
    // otherwise preserve clean backend business validation messages (e.g. password length).
    final hasForbiddenTechnicalTokens = RegExp(
      r'psc-b67|gatt|uuid|0x[0-9a-f]{4}|zeroconf|\b10\.10\.7\.1\b|\b192\.168\.\d+\.\d+\b|:\d{2,5}|mqtt|http://|https://|ws://|wss://|aes-128|sha-256|gpio\d+|cse7766|chipid|mapbox',
      caseSensitive: false,
    ).hasMatch(text);

    if (hasForbiddenTechnicalTokens) {
      return es
          ? 'No se pudo completar la operación con el dispositivo. Verifica que esté encendido y cerca de tu teléfono.'
          : 'Could not complete the operation with the device. Make sure it is powered on and close to your phone.';
    }

    final strippedCode = text.replaceFirst(RegExp(r'^\[[A-Z0-9_]+\]\s*'), '');
    return strippedCode.isEmpty
        ? (es
            ? 'No se pudo completar la solicitud.'
            : 'Could not complete the request.')
        : strippedCode;
  }
}
