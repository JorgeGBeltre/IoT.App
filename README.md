# Aplicación Móvil Unificada de Plataforma IoT (Flutter / Dart 3)

Aplicación móvil multiplataforma en **Flutter 3 / Dart 3** bajo **Clean Architecture**, integrada en tiempo real con el backend unificado (`IoT.Api` + `SignalR`) y equipada con emparejamiento multi-modo estandarizado, mapa interactivo de flota y control directo en red local.

---

## Capacidades Principales

1. **Autenticación y Sesión Segura (`IoT.Api`)**:
   - Inicio de sesión (`POST /api/v1/auth/login`), registro (`POST /api/v1/auth/register`), renovación automática de sesión (`POST /api/v1/auth/refresh`) ante expiración (`401`) y cierre de sesión con revocación en servidor (`POST /api/v1/auth/logout`).
   - Almacenamiento cifrado de tokens mediante `FlutterSecureStorage` (`EncryptedSharedPreferences` / `Keychain`).

2. **Sistema Estandarizado de Emparejamiento (`IProvisioningStrategy` + `ProvisioningManager`)**:
   - Flujo comercial unificado de 11 estados (`Buscando dispositivos` -> `Dispositivo encontrado` -> `Conectando` -> `Configurando Wi-Fi` -> `Enviando credenciales` -> `Esperando conexión` -> `Registrando dispositivo` -> `Dispositivo agregado` / `Error de emparejamiento` / `Tiempo de espera agotado` / `Dispositivo ya vinculado`).
   - Estrategias soportadas:
     - **Emparejamiento rápido por cercanía (`BleProvisioningStrategy`)**: Detección y provisión Bluetooth Low Energy multi-esquema para interruptores, sensores y rastreadores ESP32.
     - **Modo punto de acceso Wi-Fi (`SoftApProvisioningStrategy`)**: Provisión mediante red Wi-Fi temporal del equipo para ESP32 y ESP8266.
     - **Configuración inalámbrica en red (`SmartConfigProvisioningStrategy`)**: Difusión Wi-Fi 2.4 GHz para nodos en modo de escucha.
     - **Detección en red local (`LanSyncProvisioningStrategy`)**: Descubrimiento mDNS y adopción de equipos ya conectados a la red local.
     - **Vinculación por código de equipo (`ManualClaimProvisioningStrategy`)**: Registro directo para rastreadores celulares o equipos con código de seguridad.

3. **Mapa Interactivo en Tiempo Real (`FleetMapScreen`)**:
   - Visualización de posiciones en tiempo real (`SignalR` `DevicePositionUpdated`) y última ubicación conocida (`GET /api/v1/devices`).
   - Agrupación espacial de marcadores (*clustering*) según nivel de zoom, filtros por categoría y estado de conexión, centrado automático y ficha inferior con telemetría y acceso directo al detalle.
   - Configuración de teselas mediante `--dart-define=MAPBOX_ACCESS_TOKEN=<pk.*>` sin exponer secretos ni marcas técnicas en la interfaz.

4. **Control y Telemetría por Capacidad (`PlatformDeviceDetailScreen`)**:
   - Interruptores inteligentes de `1` a `4` canales (`POST /api/v1/devices/{id}/commands` + respaldo directo en red local), telemetría eléctrica (`W`, `V`, `A`, `kWh`), nivel y presión de sensores de tanque, ubicación vehicular y gestión del equipo (`PATCH /api/v1/devices/{id}` para renombrar/asignar espacio y `DELETE /api/v1/devices/{id}` para desvincular).

---

## Estructura Clean Architecture

```text
IoT.App/
├── assets/
│   ├── fonts/roboto_medium_numbers.ttf
│   └── images/{add_device,categories,fuse_pair,settings,shell,uiid32}/
├── lib/
│   ├── main.dart                        # Composition root (Auth + Fleet + SignalR + ProvisioningManager)
│   ├── core/                            # Result<T>, AppFailure, validadores y utilidades criptográficas
│   ├── domain/                          # Entidades (UserSession, PlatformDevice, SwitchDevice) y puertos (IProvisioningStrategy)
│   ├── application/                     # Controladores (AuthController, PlatformFleetController, SwitchFleetController) y casos de uso
│   ├── infrastructure/                  # IotApiClient, FleetSignalRService, ProvisioningManager, BLE, SoftAP, SmartConfig, LAN, Vault
│   └── presentation/                    # Sistema visual unificado Light/Dark, PresentationLabels y vistas comerciales ES/EN
└── test/                                # Suites unitarias, de widgets e integración de plataforma
```

---

## Ejecución y Verificación

Desde `IoT.App/`:

```bash
# 1. Instalar dependencias
flutter pub get

# 2. Análisis estático y pruebas automatizadas
flutter analyze
flutter test

# 3. Ejecución conectada al backend y proveedor de mapas
flutter run \
  --dart-define=IOT_API_BASE_URL=http://10.0.2.2:5000/api/v1 \
  --dart-define=MAPBOX_ACCESS_TOKEN=pk.tu_token_publico
```
