enum ProvisioningMode {
  quickPairingFused(
    title: 'Emparejamiento rápido',
    subtitle: 'Detección automática por proximidad e inalámbrica (Recomendado)',
    ledPatternHint: '2 parpadeos cortos y 1 pausa (mantén pulsado el botón 5 s)',
  ),
  bleGattOnly(
    title: 'Emparejamiento por proximidad (Bluetooth)',
    subtitle: 'Conexión directa con dispositivos cercanos en modo emparejamiento',
    ledPatternHint: '2 parpadeos cortos y 1 pausa',
  ),
  espTouchSmartConfig(
    title: 'Configuración rápida Wi-Fi',
    subtitle: 'Transmisión inalámbrica en tu red Wi-Fi de 2.4 GHz',
    ledPatternHint: '2 parpadeos cortos y 1 pausa',
  ),
  compatibleSoftAp(
    title: 'Modo punto de acceso Wi-Fi',
    subtitle: 'Conexión a la red temporal emitida por el dispositivo',
    ledPatternHint: 'Parpadeo rápido continuo (mantén pulsado el botón otros 5 s)',
  ),
  soundWaveAcoustic(
    title: 'Vinculación por sonido',
    subtitle: 'Transmisión acústica de configuración hacia el altavoz receptor',
    ledPatternHint: 'Indicador acústico listo para recibir configuración',
  ),
  qrOrNfcOnboarding(
    title: 'Escanear código QR o etiqueta',
    subtitle: 'Escanea la etiqueta del dispositivo o acerca tu teléfono',
    ledPatternHint: 'Escanea el código impreso en la carcasa del equipo',
  );

  const ProvisioningMode({
    required this.title,
    required this.subtitle,
    required this.ledPatternHint,
  });

  final String title;
  final String subtitle;
  final String ledPatternHint;
}

