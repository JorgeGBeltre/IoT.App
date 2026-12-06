import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../../core/crypto/zeroconf_crypto.dart';
import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/platform_device.dart';
import '../../domain/entities/switch_device.dart';
import '../../domain/entities/user_session.dart';

/// Encrypted account credentials optionally remembered on this mobile device.
final class SavedAccountCredentials {
  const SavedAccountCredentials({
    required this.usernameOrEmail,
    required this.password,
  });

  final String usernameOrEmail;
  final String password;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'usernameOrEmail': usernameOrEmail,
        'password': password,
      };

  factory SavedAccountCredentials.fromJson(Map<String, dynamic> json) {
    return SavedAccountCredentials(
      usernameOrEmail: (json['usernameOrEmail'] ?? '').toString(),
      password: (json['password'] ?? '').toString(),
    );
  }
}

/// Port for secure persistence of authenticated user session & server base URL.
abstract interface class ISessionStorage {
  Future<UserSession?> readSession();
  Future<void> writeSession(UserSession session);
  Future<void> clearSession();

  Future<bool> readIntroSeen();
  Future<void> writeIntroSeen(bool seen);

  Future<String?> readApiBaseUrlOverride();
  Future<void> writeApiBaseUrlOverride(String? baseUrl);

  Future<SavedAccountCredentials?> readSavedAccountCredentials();
  Future<void> writeSavedAccountCredentials(
    SavedAccountCredentials? credentials,
  );
}

final class SecureSessionStorageAdapter implements ISessionStorage {
  SecureSessionStorageAdapter({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(
                encryptedSharedPreferences: true,
                resetOnError: true,
              ),
              // Token/refresh atados a ESTE dispositivo: no deben migrar por
              // backup/iCloud a otro equipo.
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.unlocked_this_device,
              ),
            );

  static const String _sessionKey = 'iot_platform_user_session_v1';
  static const String _introKey = 'iot_platform_intro_seen_v1';
  static const String _apiUrlKey = 'iot_platform_api_base_url_v1';
  static const String _savedAccountCredsKey =
      'iot_platform_saved_account_creds_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<UserSession?> readSession() async {
    try {
      final raw = await _storage.read(key: _sessionKey);
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final session = UserSession.fromJson(decoded);
        return session.token.isNotEmpty ? session : null;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeSession(UserSession session) async {
    await _storage.write(
      key: _sessionKey,
      value: jsonEncode(session.toJson()),
    );
  }

  @override
  Future<void> clearSession() async {
    await _storage.delete(key: _sessionKey);
  }

  @override
  Future<bool> readIntroSeen() async {
    try {
      final v = await _storage.read(key: _introKey);
      return v == 'true';
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> writeIntroSeen(bool seen) async {
    await _storage.write(key: _introKey, value: seen ? 'true' : 'false');
  }

  @override
  Future<String?> readApiBaseUrlOverride() async {
    try {
      final v = await _storage.read(key: _apiUrlKey);
      return (v != null && v.trim().isNotEmpty) ? v.trim() : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeApiBaseUrlOverride(String? baseUrl) async {
    if (baseUrl == null || baseUrl.trim().isEmpty) {
      await _storage.delete(key: _apiUrlKey);
    } else {
      await _storage.write(key: _apiUrlKey, value: baseUrl.trim());
    }
  }

  @override
  Future<SavedAccountCredentials?> readSavedAccountCredentials() async {
    try {
      final raw = await _storage.read(key: _savedAccountCredsKey);
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final creds = SavedAccountCredentials.fromJson(decoded);
        return creds.usernameOrEmail.trim().isNotEmpty ? creds : null;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeSavedAccountCredentials(
    SavedAccountCredentials? credentials,
  ) async {
    if (credentials == null || credentials.usernameOrEmail.trim().isEmpty) {
      await _storage.delete(key: _savedAccountCredsKey);
    } else {
      await _storage.write(
        key: _savedAccountCredsKey,
        value: jsonEncode(credentials.toJson()),
      );
    }
  }
}

/// Deterministic in-memory storage used in widget/integration tests.
final class InMemorySessionStorage implements ISessionStorage {
  InMemorySessionStorage({
    UserSession? initialSession,
    bool initialIntroSeen = true,
    String? initialApiBaseUrl,
    SavedAccountCredentials? initialSavedCredentials,
  })  : _session = initialSession,
        _introSeen = initialIntroSeen,
        _apiBaseUrl = initialApiBaseUrl,
        _savedAccountCredentials = initialSavedCredentials;

  UserSession? _session;
  bool _introSeen;
  String? _apiBaseUrl;
  SavedAccountCredentials? _savedAccountCredentials;

  @override
  Future<UserSession?> readSession() async => _session;

  @override
  Future<void> writeSession(UserSession session) async {
    _session = session;
  }

  @override
  Future<void> clearSession() async {
    _session = null;
  }

  @override
  Future<bool> readIntroSeen() async => _introSeen;

  @override
  Future<void> writeIntroSeen(bool seen) async {
    _introSeen = seen;
  }

  @override
  Future<String?> readApiBaseUrlOverride() async => _apiBaseUrl;

  @override
  Future<void> writeApiBaseUrlOverride(String? baseUrl) async {
    _apiBaseUrl = baseUrl;
  }

  @override
  Future<SavedAccountCredentials?> readSavedAccountCredentials() async =>
      _savedAccountCredentials;

  @override
  Future<void> writeSavedAccountCredentials(
    SavedAccountCredentials? credentials,
  ) async {
    _savedAccountCredentials = credentials;
  }
}

/// Result returned by `POST /api/v1/devices/provision` or `POST /api/v1/devices/claim`.
final class ProvisionedDeviceBundle {
  const ProvisionedDeviceBundle({
    required this.created,
    required this.deviceId,
    required this.chipId,
    required this.brokerHost,
    required this.brokerPort,
    required this.apiKey,
    this.deviceKey = '',
    this.bindToken = '',
    this.bleSchemaAJson,
    this.bleSchemaBJson,
    this.softApPayloadJson,
    this.lanConfigPlainJson,
  });

  final bool created;
  final String deviceId;
  final String chipId;
  final String brokerHost;
  final int brokerPort;
  final String apiKey;
  final String deviceKey;
  final String bindToken;
  final String? bleSchemaAJson;
  final String? bleSchemaBJson;
  final String? softApPayloadJson;
  final String? lanConfigPlainJson;

  Map<String, dynamic> toTransportMap({
    required String wifiSsid,
    required String wifiPassword,
  }) {
    return <String, dynamic>{
      'deviceId': deviceId,
      'chipId': chipId,
      if (wifiSsid.trim().isNotEmpty) ...<String, dynamic>{
        'ssid': wifiSsid,
        'pass': wifiPassword,
        'password': wifiPassword,
      },
      'server': brokerHost,
      'serverName': brokerHost,
      'port': brokerPort,
      'mqttHost': brokerHost,
      'mqttPort': brokerPort,
      'apikey': apiKey,
      'account': apiKey,
      'mqtt_user': apiKey,
      'mqtt_pass': apiKey,
      'devicekey': deviceKey,
      'bind_token': bindToken,
      if (bleSchemaAJson != null) 'bleSchemaAJson': bleSchemaAJson,
      if (bleSchemaBJson != null) 'bleSchemaBJson': bleSchemaBJson,
      if (softApPayloadJson != null) 'softApPayloadJson': softApPayloadJson,
      if (lanConfigPlainJson != null) 'lanConfigPlainJson': lanConfigPlainJson,
    };
  }

  /// Ensures `brokerHost` and pre-built JSON bundles point to a LAN-reachable host
  /// when the backend returned `localhost` or a stale private IPv4 from another `/24` subnet.
  ProvisionedDeviceBundle resolveEffectiveHostForApi(String clientApiHost) {
    final effective = resolveEffectiveBrokerHost(brokerHost, clientApiHost);
    if (effective == brokerHost) return this;
    return ProvisionedDeviceBundle(
      created: created,
      deviceId: deviceId,
      chipId: chipId,
      brokerHost: effective,
      brokerPort: brokerPort,
      apiKey: apiKey,
      deviceKey: deviceKey,
      bindToken: bindToken,
      bleSchemaAJson: _rewriteHostInJson(bleSchemaAJson, brokerHost, effective),
      bleSchemaBJson: _rewriteHostInJson(bleSchemaBJson, brokerHost, effective),
      softApPayloadJson:
          _rewriteHostInJson(softApPayloadJson, brokerHost, effective),
      lanConfigPlainJson:
          _rewriteHostInJson(lanConfigPlainJson, brokerHost, effective),
    );
  }

  static String resolveEffectiveBrokerHost(
    String configuredHost,
    String clientApiHost,
  ) {
    final cfg = configuredHost.trim();
    final req = clientApiHost.trim();
    bool isLoopbackOrEmulator(String h) =>
        h.isEmpty ||
        h == 'localhost' ||
        h == '127.0.0.1' ||
        h == '::1' ||
        h == '0.0.0.0' ||
        h == '10.0.2.2' ||
        h == 'auto';

    if (isLoopbackOrEmulator(req)) {
      return cfg.isEmpty ? '127.0.0.1' : cfg;
    }
    if (isLoopbackOrEmulator(cfg)) {
      return req;
    }

    final cfgIp = _parsePrivateIpv4(cfg);
    final reqIp = _parsePrivateIpv4(req);
    if (cfgIp != null &&
        reqIp != null &&
        (cfgIp[0] != reqIp[0] || cfgIp[1] != reqIp[1] || cfgIp[2] != reqIp[2])) {
      return req;
    }
    return cfg;
  }

  static List<int>? _parsePrivateIpv4(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return null;
    final b = <int>[];
    for (final p in parts) {
      final n = int.tryParse(p);
      if (n == null || n < 0 || n > 255) return null;
      b.add(n);
    }
    final isRfc1918 = b[0] == 10 ||
        (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
        (b[0] == 192 && b[1] == 168);
    return isRfc1918 ? b : null;
  }

  static String? _rewriteHostInJson(
    String? rawJson,
    String oldHost,
    String newHost,
  ) {
    if (rawJson == null || rawJson.isEmpty || oldHost == newHost) {
      return rawJson;
    }
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return rawJson;
      final map = decoded.map((k, v) => MapEntry(k.toString(), v));
      for (final k in const <String>[
        'server',
        'mqtt_broker',
        'mqtt_server',
        'mqttHost',
        'broker',
      ]) {
        if (map[k] == oldHost) {
          map[k] = newHost;
        }
      }
      return jsonEncode(map);
    } catch (_) {
      return rawJson;
    }
  }

  factory ProvisionedDeviceBundle.fromJson(Map<String, dynamic> json) {
    final creds = (json['credentials'] is Map)
        ? (json['credentials'] as Map).map((k, v) => MapEntry(k.toString(), v))
        : const <String, dynamic>{};
    final bundles = (json['bundles'] is Map)
        ? (json['bundles'] as Map).map((k, v) => MapEntry(k.toString(), v))
        : const <String, dynamic>{};

    return ProvisionedDeviceBundle(
      created: json['created'] == true,
      deviceId: (creds['deviceId'] ?? json['deviceId'] ?? '').toString(),
      chipId: (creds['chipId'] ?? json['chipId'] ?? '').toString(),
      brokerHost: (creds['brokerHost'] ?? '127.0.0.1').toString(),
      brokerPort: (creds['brokerPort'] is num)
          ? (creds['brokerPort'] as num).toInt()
          : int.tryParse((creds['brokerPort'] ?? '1883').toString()) ?? 1883,
      apiKey: (creds['mqttPasswordPlaintext'] ??
              creds['mqttUsername'] ??
              creds['apiKey'] ??
              '')
          .toString(),
      deviceKey: (json['deviceKey'] ?? '').toString(),
      bindToken: (json['bindToken'] ?? '').toString(),
      bleSchemaAJson: bundles['bleSchemaAJson']?.toString(),
      bleSchemaBJson: bundles['bleSchemaBJson']?.toString(),
      softApPayloadJson: bundles['softApPayloadJson']?.toString(),
      lanConfigPlainJson: bundles['lanZeroconfConfigPlainJson']?.toString(),
    );
  }
}

/// REST client connecting Mobile (`IoT.App`) to the unified `IoT.Api` backend.
final class IotApiClient {
  IotApiClient({
    required ISessionStorage sessionStorage,
    http.Client? httpClient,
    String? initialBaseUrl,
    this.onUnauthorizedLogout,
    this.onSessionRefreshed,
  })  : _storage = sessionStorage,
        _http = httpClient ?? http.Client(),
        _baseUrl = _normalizeBaseUrl(
          initialBaseUrl ??
              const String.fromEnvironment('IOT_API_BASE_URL'),
        );

  static const String _releaseDefaultBaseUrl =
      'https://api.iotplatform.local/api/v1';
  static const String _debugDefaultBaseUrl = 'http://10.0.2.2:5000/api/v1';

  final ISessionStorage _storage;
  final http.Client _http;
  final void Function()? onUnauthorizedLogout;
  final void Function(UserSession refreshed)? onSessionRefreshed;

  String _baseUrl;
  UserSession? _activeSession;
  Completer<Result<UserSession>>? _refreshInFlight;

  String get baseUrl => _baseUrl;
  String get apiHost => Uri.tryParse(_baseUrl)?.host ?? '';
  UserSession? get activeSession => _activeSession;

  /// Resolves the SignalR hub base origin (`http://host:port`) from [baseUrl].
  String get serverOrigin {
    final stripped = _baseUrl.replaceFirst(RegExp(r'/api/v\d+/?$'), '');
    return stripped.endsWith('/')
        ? stripped.substring(0, stripped.length - 1)
        : stripped;
  }

  void setSessionInMemory(UserSession? session) {
    _activeSession = session;
  }

  void setBaseUrlInMemory(String nextBaseUrl) {
    _baseUrl = _normalizeBaseUrl(nextBaseUrl);
  }

  Future<void> setBaseUrl(String nextBaseUrl) async {
    _baseUrl = _normalizeBaseUrl(nextBaseUrl);
    await _storage.writeApiBaseUrlOverride(_baseUrl);
  }

  /// Checks whether the active JWT session is accepted by the newly configured
  /// server URL (e.g. when the same backend instance moved to a new DHCP LAN IP).
  /// Returns `false` only when the server explicitly rejects authentication (`401`/`403`).
  Future<bool> isCurrentSessionAcceptedByServer() async {
    if (_activeSession == null || _activeSession!.token.isEmpty) {
      return false;
    }
    try {
      final res = await _http
          .get(_uri('/devices'), headers: _headers(authenticated: true))
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 401 &&
          _activeSession?.refreshToken != null &&
          _activeSession!.refreshToken!.isNotEmpty) {
        final refreshed = await refreshSession();
        if (refreshed.isOk) {
          return true;
        }
        return false;
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        return false;
      }
      return true;
    } catch (_) {
      return true;
    }
  }

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return kReleaseMode ? _releaseDefaultBaseUrl : _debugDefaultBaseUrl;
    }
    var noTrailing = trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
    // Forzar HTTPS siempre en `kReleaseMode` y para cualquier host público en debug.
    final parsed = Uri.tryParse(noTrailing);
    if (parsed != null &&
        parsed.scheme == 'http' &&
        !_isPrivateHost(parsed.host)) {
      noTrailing = noTrailing.replaceFirst('http://', 'https://');
    }
    if (RegExp(r'/api/v\d+$').hasMatch(noTrailing)) {
      return noTrailing;
    }
    return '$noTrailing/api/v1';
  }

  /// Loopback y rangos RFC1918 se admiten en texto plano únicamente fuera de release.
  /// En `kReleaseMode` se exige HTTPS sin excepciones (incluido `10.0.2.2`).
  static bool _isPrivateHost(String host) {
    if (kReleaseMode) {
      return false;
    }
    final h = host.toLowerCase();
    if (h == 'localhost' || h == '127.0.0.1' || h == '10.0.2.2' || h == '::1') {
      return true;
    }
    if (h.endsWith('.local')) return true;
    if (h.startsWith('10.') || h.startsWith('192.168.')) return true;
    final m = RegExp(r'^172\.(\d{1,3})\.').firstMatch(h);
    if (m != null) {
      final second = int.tryParse(m.group(1)!) ?? 0;
      if (second >= 16 && second <= 31) return true;
    }
    return false;
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final parsed = Uri.parse('$_baseUrl$cleanPath');
    if (query == null || query.isEmpty) return parsed;
    return parsed.replace(queryParameters: query);
  }

  Map<String, String> _headers({
    bool authenticated = true,
    Map<String, String>? extra,
  }) {
    final map = <String, String>{
      'Content-Type': 'application/json; charset=utf-8',
      'Accept': 'application/json',
    };
    if (authenticated &&
        _activeSession != null &&
        _activeSession!.token.isNotEmpty) {
      map['Authorization'] = 'Bearer ${_activeSession!.token}';
    }
    if (extra != null) {
      map.addAll(extra);
    }
    return map;
  }

  Future<http.Response> _sendAuthorized(
    Future<http.Response> Function(Map<String, String> headers) sendFn, {
    Map<String, String>? extraHeaders,
  }) async {
    var response = await sendFn(
      _headers(authenticated: true, extra: extraHeaders),
    ).timeout(const Duration(seconds: 12));

    if (response.statusCode == 401) {
      if (_activeSession?.refreshToken != null &&
          _activeSession!.refreshToken!.isNotEmpty) {
        final refreshed = await refreshSession();
        if (refreshed.isOk) {
          response = await sendFn(
            _headers(authenticated: true, extra: extraHeaders),
          ).timeout(const Duration(seconds: 12));
          if (response.statusCode != 401) {
            return response;
          }
        }
      }
      await _storage.clearSession();
      _activeSession = null;
      onUnauthorizedLogout?.call();
    }
    return response;
  }

  // =========================================================================
  // Auth Endpoints (`/api/v1/auth/*`)
  // =========================================================================

  Future<Result<UserSession>> login({
    required String usernameOrEmail,
    required String password,
    String? tenantId,
  }) async {
    try {
      final body = <String, dynamic>{
        'username': usernameOrEmail.trim(),
        'password': password,
        if (tenantId != null && tenantId.trim().isNotEmpty)
          'tenantId': tenantId.trim(),
      };
      final res = await _http
          .post(
            _uri('/auth/login'),
            headers: _headers(authenticated: false),
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 12));

      if (res.statusCode != 200) {
        return Err(ValidationFailure(_extractErrorMessage(res)));
      }
      final decoded = _decodeJsonObject(res.body);
      if (decoded == null) {
        return const Err(TransportFailure('Respuesta de sesión inválida.'));
      }
      final session = UserSession.fromJson(decoded);
      if (session.mustChangePassword) {
        _activeSession = null;
      } else {
        _activeSession = session;
        await _storage.writeSession(session);
      }
      return Ok(session);
    } on TimeoutException {
      return const Err(TimeoutFailure('Tiempo de espera agotado al iniciar sesión.'));
    } catch (e) {
      return Err(TransportFailure('Error de conexión: $e'));
    }
  }

  Future<Result<UserSession>> register({
    required String fullName,
    required String email,
    required String password,
    String? organizationName,
    String? username,
  }) async {
    try {
      final body = <String, dynamic>{
        'fullName': fullName.trim(),
        'email': email.trim(),
        'password': password,
        if (organizationName != null && organizationName.trim().isNotEmpty)
          'organizationName': organizationName.trim(),
        if (username != null && username.trim().isNotEmpty)
          'username': username.trim(),
      };
      final res = await _http
          .post(
            _uri('/auth/register'),
            headers: _headers(authenticated: false),
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 12));

      if (res.statusCode != 200 && res.statusCode != 201) {
        return Err(ValidationFailure(_extractErrorMessage(res)));
      }
      final decoded = _decodeJsonObject(res.body);
      if (decoded == null) {
        return const Err(TransportFailure('Respuesta de registro inválida.'));
      }
      final session = UserSession.fromJson(decoded);
      if (session.mustChangePassword) {
        _activeSession = null;
      } else {
        _activeSession = session;
        await _storage.writeSession(session);
      }
      return Ok(session);
    } on TimeoutException {
      return const Err(TimeoutFailure('Tiempo de espera agotado al crear la cuenta.'));
    } catch (e) {
      return Err(TransportFailure('Error de conexión: $e'));
    }
  }

  Future<Result<UserSession>> refreshSession() async {
    if (_refreshInFlight != null) {
      return _refreshInFlight!.future;
    }
    final currentRefresh = _activeSession?.refreshToken;
    if (currentRefresh == null || currentRefresh.isEmpty) {
      return const Err(ValidationFailure('Sesión expirada.'));
    }

    final completer = Completer<Result<UserSession>>();
    _refreshInFlight = completer;

    try {
      final res = await _http
          .post(
            _uri('/auth/refresh'),
            headers: _headers(authenticated: false),
            body: jsonEncode(<String, dynamic>{'refreshToken': currentRefresh}),
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode != 200) {
        const err = Err<UserSession>(ValidationFailure('Sesión expirada.'));
        completer.complete(err);
        return err;
      }

      final decoded = _decodeJsonObject(res.body);
      if (decoded == null) {
        const err = Err<UserSession>(TransportFailure('Sesión inválida.'));
        completer.complete(err);
        return err;
      }

      final nextSession = UserSession.fromJson(decoded);
      _activeSession = nextSession;
      await _storage.writeSession(nextSession);
      onSessionRefreshed?.call(nextSession);
      final ok = Ok<UserSession>(nextSession);
      completer.complete(ok);
      return ok;
    } catch (e) {
      final err = Err<UserSession>(TransportFailure('Error al renovar sesión: $e'));
      completer.complete(err);
      return err;
    } finally {
      _refreshInFlight = null;
    }
  }

  Future<Result<void>> changeTemporaryPassword({
    required String username,
    required String currentPassword,
    required String newPassword,
    String? tenantId,
  }) async {
    try {
      final body = <String, dynamic>{
        'username': username.trim(),
        'currentPassword': currentPassword,
        'newPassword': newPassword,
        if (tenantId != null && tenantId.trim().isNotEmpty)
          'tenantId': tenantId.trim(),
      };
      final res = await _http
          .post(
            _uri('/auth/change-temporary-password'),
            headers: _headers(authenticated: false),
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return const Ok(null);
      }
      return Err(ValidationFailure(_extractErrorMessage(res)));
    } on TimeoutException {
      return const Err(
        TimeoutFailure('Tiempo de espera agotado al actualizar la contraseña.'),
      );
    } catch (e) {
      return Err(TransportFailure('Error de conexión: $e'));
    }
  }

  Future<void> logout() async {
    try {
      if (_activeSession != null && _activeSession!.token.isNotEmpty) {
        await _http
            .post(_uri('/auth/logout'), headers: _headers(authenticated: true))
            .timeout(const Duration(seconds: 5));
      }
    } catch (_) {
      // Always clear local session even if network is unreachable.
    } finally {
      _activeSession = null;
      await _storage.clearSession();
    }
  }

  Future<Result<String>> requestPasswordRecovery({
    required String email,
    String? tenantId,
  }) async {
    try {
      final res = await _http
          .post(
            _uri('/auth/forgot-password'),
            headers: _headers(authenticated: false),
            body: jsonEncode(<String, dynamic>{
              'email': email.trim(),
              if (tenantId != null && tenantId.trim().isNotEmpty)
                'tenantId': tenantId.trim(),
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = _decodeJsonObject(res.body);
        final msg = decoded?['message']?.toString() ??
            'Si el correo existe, recibirás un código de verificación.';
        return Ok(msg);
      }
      return Err(ValidationFailure(_extractErrorMessage(res)));
    } catch (e) {
      return Err(TransportFailure('Error de conexión: $e'));
    }
  }

  Future<Result<String>> verifyRecoveryOtp({
    required String email,
    required String otpCode,
    String? tenantId,
  }) async {
    try {
      final res = await _http
          .post(
            _uri('/auth/verify-otp'),
            headers: _headers(authenticated: false),
            body: jsonEncode(<String, dynamic>{
              'email': email.trim(),
              'otpCode': otpCode.trim(),
              if (tenantId != null && tenantId.trim().isNotEmpty)
                'tenantId': tenantId.trim(),
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = _decodeJsonObject(res.body);
        final resetToken =
            (decoded?['resetToken'] ?? decoded?['token'] ?? otpCode.trim())
                .toString();
        return Ok(resetToken);
      }
      return Err(ValidationFailure(_extractErrorMessage(res)));
    } catch (e) {
      return Err(TransportFailure('Error de conexión: $e'));
    }
  }

  Future<Result<void>> resetPassword({
    required String email,
    required String resetToken,
    required String newPassword,
    String? tenantId,
  }) async {
    try {
      final res = await _http
          .post(
            _uri('/auth/reset-password'),
            headers: _headers(authenticated: false),
            body: jsonEncode(<String, dynamic>{
              'email': email.trim(),
              'resetToken': resetToken.trim(),
              'newPassword': newPassword,
              if (tenantId != null && tenantId.trim().isNotEmpty)
                'tenantId': tenantId.trim(),
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return const Ok(null);
      }
      return Err(ValidationFailure(_extractErrorMessage(res)));
    } catch (e) {
      return Err(TransportFailure('Error de conexión: $e'));
    }
  }

  Future<Result<UserSession>> verifyCurrentUser() async {
    final current = _activeSession;
    if (current == null) {
      return const Err(ValidationFailure('Sin sesión activa.'));
    }
    try {
      final res = await _sendAuthorized(
        (headers) => _http.get(_uri('/auth/me'), headers: headers),
      );
      if (res.statusCode != 200) {
        return Err(ValidationFailure(_extractErrorMessage(res)));
      }
      final decoded = _decodeJsonObject(res.body);
      if (decoded == null) return Ok(current);
      final updated = current.copyWith(
        userId: decoded['id']?.toString() ?? current.userId,
        username: decoded['username']?.toString() ?? current.username,
        email: decoded['email']?.toString() ?? current.email,
        fullName: decoded['fullName']?.toString() ?? current.fullName,
        role: decoded['role']?.toString() ?? current.role,
        tenantId: decoded['tenantId']?.toString() ?? current.tenantId,
      );
      _activeSession = updated;
      await _storage.writeSession(updated);
      return Ok(updated);
    } catch (e) {
      return Err(TransportFailure('No se pudo verificar la sesión: $e'));
    }
  }

  // =========================================================================
  // Devices, Provisioning, Commands & Positions (`/api/v1/devices/*`)
  // =========================================================================

  Future<Result<List<PlatformDevice>>> getDevices() async {
    try {
      final res = await _sendAuthorized(
        (headers) => _http.get(_uri('/devices'), headers: headers),
      );
      if (res.statusCode != 200) {
        return Err(TransportFailure(_extractErrorMessage(res)));
      }
      final decoded = jsonDecode(res.body);
      final List<dynamic> rawItems;
      if (decoded is List) {
        rawItems = decoded;
      } else if (decoded is Map && decoded['items'] is List) {
        rawItems = decoded['items'] as List<dynamic>;
      } else if (decoded is Map && decoded['data'] is List) {
        rawItems = decoded['data'] as List<dynamic>;
      } else {
        return const Ok(<PlatformDevice>[]);
      }
      final list = <PlatformDevice>[];
      for (final item in rawItems) {
        if (item is Map<String, dynamic>) {
          list.add(PlatformDevice.fromJson(item));
        } else if (item is Map) {
          list.add(
            PlatformDevice.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
          );
        }
      }
      return Ok(list);
    } on TimeoutException {
      return const Err(TimeoutFailure('Tiempo de espera agotado al consultar dispositivos.'));
    } catch (e) {
      return Err(TransportFailure('Error al obtener dispositivos: $e'));
    }
  }

  Future<Result<PlatformDevice>> getDeviceById(String deviceId) async {
    try {
      final res = await _sendAuthorized(
        (headers) => _http.get(_uri('/devices/$deviceId'), headers: headers),
      );
      if (res.statusCode != 200) {
        return Err(TransportFailure(_extractErrorMessage(res)));
      }
      final decoded = _decodeJsonObject(res.body);
      if (decoded == null) {
        return const Err(TransportFailure('Dispositivo inválido.'));
      }
      return Ok(PlatformDevice.fromJson(decoded));
    } catch (e) {
      return Err(TransportFailure('Error al obtener dispositivo: $e'));
    }
  }

  Future<Result<PlatformDevice>> updateDevice({
    required String deviceId,
    String? name,
    String? room,
    String? displayAs,
    bool? lanControlEnabled,
    bool? pushNoticeEnabled,
    bool? offlineAlertEnabled,
    String? tempUnit,
    String? model,
    String? manufacturer,
  }) async {
    try {
      final body = <String, dynamic>{
        if (name != null) 'name': name.trim(),
        if (room != null) 'room': room.trim(),
        if (displayAs != null) 'displayAs': displayAs.trim(),
        if (lanControlEnabled != null) 'lanControlEnabled': lanControlEnabled,
        if (pushNoticeEnabled != null) 'pushNoticeEnabled': pushNoticeEnabled,
        if (offlineAlertEnabled != null)
          'offlineAlertEnabled': offlineAlertEnabled,
        if (tempUnit != null) 'tempUnit': tempUnit.trim(),
        if (model != null) 'model': model.trim(),
        if (manufacturer != null) 'manufacturer': manufacturer.trim(),
      };
      final res = await _sendAuthorized(
        (headers) => _http.patch(
          _uri('/devices/$deviceId'),
          headers: headers,
          body: jsonEncode(body),
        ),
      );
      if (res.statusCode != 200) {
        return Err(ValidationFailure(_extractErrorMessage(res)));
      }
      final decoded = _decodeJsonObject(res.body);
      if (decoded == null) {
        return const Err(TransportFailure('Respuesta inválida al actualizar.'));
      }
      return Ok(PlatformDevice.fromJson(decoded));
    } catch (e) {
      return Err(TransportFailure('No se pudo actualizar el dispositivo: $e'));
    }
  }

  Future<Result<List<DeviceEventLogItem>>> getDeviceEvents(
    String deviceId, {
    int limit = 60,
  }) async {
    try {
      final res = await _sendAuthorized(
        (headers) => _http.get(
          // Ruta por-dispositivo: el backend filtra por el {deviceId} de la ruta
          // (EventsController.cs:30). La query `deviceId` NO la liga el backend
          // (espera `queryDeviceId`), así que enviarla devolvía los eventos de TODO
          // el tenant — fuga intra-tenant. Esta ruta la evita.
          _uri('/devices/$deviceId/events', <String, String>{
            'limit': limit.toString(),
          }),
          headers: headers,
        ),
      );
      if (res.statusCode != 200) {
        return Err(TransportFailure(_extractErrorMessage(res)));
      }
      final decoded = jsonDecode(res.body);
      final List<dynamic> rawItems;
      if (decoded is List) {
        rawItems = decoded;
      } else if (decoded is Map && decoded['items'] is List) {
        rawItems = decoded['items'] as List<dynamic>;
      } else {
        return const Ok(<DeviceEventLogItem>[]);
      }
      final events = <DeviceEventLogItem>[];
      for (final item in rawItems) {
        if (item is Map<String, dynamic>) {
          events.add(DeviceEventLogItem.fromJson(item));
        } else if (item is Map) {
          events.add(
            DeviceEventLogItem.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
          );
        }
      }
      return Ok(events);
    } catch (e) {
      return Err(TransportFailure('No se pudieron cargar los registros: $e'));
    }
  }

  Future<Result<Map<String, dynamic>>> unlinkDevice(String deviceId) async {
    try {
      final res = await _sendAuthorized(
        (headers) => _http.post(
          _uri('/devices/$deviceId/unlink'),
          headers: headers,
          body: '{}',
        ),
      );
      if (res.statusCode == 404 || res.statusCode == 405) {
        final fallback = await deleteDevice(deviceId);
        if (fallback case Err(:final failure)) {
          return Err(failure);
        }
        return const Ok(<String, dynamic>{'unlinked': true});
      }
      if (res.statusCode != 200 && res.statusCode != 204) {
        return Err(ValidationFailure(_extractErrorMessage(res)));
      }
      final decoded = _decodeJsonObject(res.body);
      return Ok(decoded ?? const <String, dynamic>{'unlinked': true});
    } catch (e) {
      return Err(TransportFailure('No se pudo desvincular el dispositivo: $e'));
    }
  }

  Future<bool> sendLanUnlinkBestEffort({
    required String localIp,
    required String chipId,
    required String unlinkProof,
    String? deviceKey,
    int port = 8081,
  }) async {
    final host = localIp.trim();
    final proof = unlinkProof.trim();
    final key = (deviceKey ?? '').trim();
    if (!_isPrivateIpv4(host) || proof.length != 32) {
      return false;
    }
    try {
      final uri = Uri.http('$host:$port', '/zeroconf/unlink');
      final seq = DateTime.now().millisecondsSinceEpoch.toString();
      final innerData = <String, Object?>{'unlink_proof': proof};
      Map<String, Object?> envelopeMap;
      if (key.isNotEmpty) {
        final ivB64 = ZeroconfCrypto.generateRandomIvBase64();
        final encRes = ZeroconfCrypto.encryptZeroconfPayload(
          deviceKey: key,
          ivBase64: ivB64,
          plainJson: jsonEncode(innerData),
        );
        if (encRes case Ok(:final value)) {
          envelopeMap = <String, Object?>{
            'sequence': seq,
            'deviceid': chipId,
            'selfApikey': '00000000-0000-0000-0000-000000000000',
            'iv': ivB64,
            'encrypt': true,
            'data': value,
            'sig': ZeroconfCrypto.computeZeroconfSigHex(
              deviceKey: key,
              endpointPath: '/zeroconf/unlink',
              sequence: seq,
              ivBase64: ivB64,
              dataBase64: value,
            ),
          };
        } else {
          return false;
        }
      } else {
        envelopeMap = <String, Object?>{
          'sequence': seq,
          'deviceid': chipId,
          'selfApikey': '00000000-0000-0000-0000-000000000000',
          'encrypt': false,
          'data': innerData,
        };
      }
      final envelope = jsonEncode(envelopeMap);
      final res = await _http
          .post(
            uri,
            headers: const <String, String>{
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: envelope,
          )
          .timeout(const Duration(milliseconds: 1200));
      if (res.statusCode != 200) return false;
      final decoded = _decodeJsonObject(res.body);
      return decoded != null && (decoded['error'] == 0 || decoded['error'] == null);
    } catch (_) {
      return false;
    }
  }

  static bool _isPrivateIpv4(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return false;
    final octets = <int>[];
    for (final p in parts) {
      final v = int.tryParse(p);
      if (v == null || v < 0 || v > 255) return false;
      octets.add(v);
    }
    return octets[0] == 10 ||
        (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31) ||
        (octets[0] == 192 && octets[1] == 168);
  }

  Future<Result<void>> deleteDevice(String deviceId) async {
    try {
      final res = await _sendAuthorized(
        (headers) => _http.delete(_uri('/devices/$deviceId'), headers: headers),
      );
      if (res.statusCode != 200 && res.statusCode != 204) {
        return Err(ValidationFailure(_extractErrorMessage(res)));
      }
      return const Ok(null);
    } catch (e) {
      return Err(TransportFailure('No se pudo desvincular el dispositivo: $e'));
    }
  }

  Future<Result<ProvisionedDeviceBundle>> provisionDevice({
    required String chipId,
    String? macAddress,
    String? name,
    String? model,
    String? manufacturer,
    List<String>? capabilities,
    String? pairingMode,
    String? wifiSsid,
    String? wifiPassword,
    Map<String, String?>? deviceParameters,
  }) async {
    try {
      final body = <String, dynamic>{
        'chipId': chipId.trim(),
        if (macAddress != null && macAddress.trim().isNotEmpty)
          'macAddress': macAddress.trim(),
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
        if (model != null && model.trim().isNotEmpty) 'model': model.trim(),
        if (manufacturer != null && manufacturer.trim().isNotEmpty)
          'manufacturer': manufacturer.trim(),
        if (capabilities != null && capabilities.isNotEmpty)
          'capabilities': capabilities,
        if (pairingMode != null && pairingMode.trim().isNotEmpty)
          'pairingMode': pairingMode.trim(),
        if (wifiSsid != null && wifiSsid.isNotEmpty) 'wifiSsid': wifiSsid,
        if (wifiPassword != null && wifiPassword.isNotEmpty)
          'wifiPassword': wifiPassword,
        if (deviceParameters != null && deviceParameters.isNotEmpty)
          'deviceParameters': deviceParameters,
      };
      final res = await _sendAuthorized(
        (headers) => _http.post(
          _uri('/devices/provision'),
          headers: headers,
          body: jsonEncode(body),
        ),
      );

      if (res.statusCode == 409) {
        return Err(AlreadyBoundFailure(_extractErrorMessage(res)));
      }
      if (res.statusCode != 200 && res.statusCode != 201) {
        final msg = _extractErrorMessage(res);
        final lower = msg.toLowerCase();
        if (lower.contains('ya está registrado') ||
            lower.contains('chipidtaken') ||
            lower.contains('already')) {
          return Err(AlreadyBoundFailure(msg));
        }
        if (res.statusCode >= 500 ||
            res.statusCode == 408 ||
            res.statusCode == 429) {
          return Err(TransportFailure(msg));
        }
        return Err(ValidationFailure(msg));
      }

      final decoded = _decodeJsonObject(res.body);
      if (decoded == null) {
        return const Err(TransportFailure('Paquete de provisión inválido.'));
      }
      return Ok(ProvisionedDeviceBundle.fromJson(decoded));
    } on TimeoutException {
      return const Err(TimeoutFailure('Tiempo de espera agotado al registrar el dispositivo.'));
    } catch (e) {
      return Err(TransportFailure('Error al registrar el dispositivo: $e'));
    }
  }

  Future<Result<ProvisionedDeviceBundle>> claimDevice({
    required String chipId,
    required String claimSecret,
    String? name,
    String? model,
  }) async {
    try {
      final body = <String, dynamic>{
        'chipId': chipId.trim(),
        'claimSecret': claimSecret.trim(),
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
        if (model != null && model.trim().isNotEmpty) 'model': model.trim(),
      };
      final res = await _sendAuthorized(
        (headers) => _http.post(
          _uri('/devices/claim'),
          headers: headers,
          body: jsonEncode(body),
        ),
      );
      if (res.statusCode == 409) {
        return Err(AlreadyBoundFailure(_extractErrorMessage(res)));
      }
      if (res.statusCode != 200 && res.statusCode != 201) {
        final msg = _extractErrorMessage(res);
        if (msg.toLowerCase().contains('ya está registrado') ||
            msg.toLowerCase().contains('already')) {
          return Err(AlreadyBoundFailure(msg));
        }
        return Err(ValidationFailure(msg));
      }
      final decoded = _decodeJsonObject(res.body);
      if (decoded == null) {
        return const Err(TransportFailure('Respuesta de vinculación inválida.'));
      }
      return Ok(ProvisionedDeviceBundle.fromJson(decoded));
    } catch (e) {
      return Err(TransportFailure('Error al vincular con código: $e'));
    }
  }

  Future<Result<String>> sendCommand({
    required String deviceId,
    required String commandName,
    Map<String, dynamic>? payload,
    String? clientRequestId,
    bool allowOfflineQueueing = false,
  }) async {
    try {
      final idempotencyKey =
          (clientRequestId != null && clientRequestId.trim().isNotEmpty)
              ? clientRequestId.trim()
              : _generateUuidV4();
      final res = await _sendAuthorized(
        (headers) => _http.post(
          _uri('/devices/$deviceId/commands'),
          headers: headers,
          body: jsonEncode(<String, dynamic>{
            'commandName': commandName,
            'payloadJson': payload != null ? jsonEncode(payload) : null,
            'clientRequestId': idempotencyKey,
            'allowOfflineQueueing': allowOfflineQueueing,
          }),
        ),
        extraHeaders: <String, String>{'Idempotency-Key': idempotencyKey},
      );
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return Err(TransportFailure(_extractErrorMessage(res)));
      }
      final decoded = _decodeJsonObject(res.body);
      return Ok(
        (decoded?['commandId'] ?? decoded?['id'] ?? idempotencyKey).toString(),
      );
    } catch (e) {
      return Err(TransportFailure('No se pudo enviar la acción: $e'));
    }
  }

  Future<Result<DeviceFirmwareAvailability>> getAvailableDeviceFirmware(
    String deviceId,
  ) async {
    try {
      final res = await _sendAuthorized(
        (headers) => _http.get(
          _uri('/firmware/devices/$deviceId/available'),
          headers: headers,
        ),
      );
      if (res.statusCode != 200) {
        return Err(TransportFailure(_extractErrorMessage(res)));
      }
      final decoded = _decodeJsonObject(res.body);
      if (decoded == null) {
        return Ok(
          DeviceFirmwareAvailability(
            deviceId: deviceId,
            currentVersion: '',
            updateAvailable: false,
          ),
        );
      }
      return Ok(DeviceFirmwareAvailability.fromJson(decoded));
    } catch (e) {
      return Err(
        TransportFailure('No se pudo verificar disponibilidad de software: $e'),
      );
    }
  }

  Future<Result<void>> applyAvailableDeviceFirmware(String deviceId) async {
    try {
      final res = await _sendAuthorized(
        (headers) => _http.post(
          _uri('/firmware/devices/$deviceId/apply-available'),
          headers: headers,
        ),
      );
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return Err(ValidationFailure(_extractErrorMessage(res)));
      }
      return const Ok(null);
    } catch (e) {
      return Err(
        TransportFailure('No se pudo iniciar la actualización del equipo: $e'),
      );
    }
  }

  Future<Result<Map<String, dynamic>>> getDeviceOtaStatus(
    String deviceId,
  ) async {
    try {
      final res = await _sendAuthorized(
        (headers) => _http.get(
          _uri('/firmware/devices/$deviceId/status'),
          headers: headers,
        ),
      );
      if (res.statusCode != 200) {
        return Err(TransportFailure(_extractErrorMessage(res)));
      }
      return Ok(_decodeJsonObject(res.body) ?? const <String, dynamic>{});
    } catch (e) {
      return Err(TransportFailure('Error al consultar estado OTA: $e'));
    }
  }

  Future<Result<List<DevicePosition>>> getDevicePositions(
    String deviceId,
  ) async {
    try {
      final res = await _sendAuthorized(
        (headers) =>
            _http.get(_uri('/devices/$deviceId/positions'), headers: headers),
      );
      if (res.statusCode != 200) {
        return Err(TransportFailure(_extractErrorMessage(res)));
      }
      final decoded = _decodeJsonObject(res.body);
      final rawList = decoded?['positions'];
      if (rawList is! List) return const Ok(<DevicePosition>[]);
      final out = <DevicePosition>[];
      for (final item in rawList) {
        if (item is Map) {
          final pos = DevicePosition.fromJson(
            item.map((k, v) => MapEntry(k.toString(), v)),
          );
          if (pos.isValid) out.add(pos);
        }
      }
      return Ok(out);
    } catch (e) {
      return Err(TransportFailure('Error al consultar historial de ubicación: $e'));
    }
  }

  Future<Result<List<ScheduledTimer>>> getDeviceTimers(String deviceId) async {
    try {
      final res = await _sendAuthorized(
        (headers) => _http.get(_uri('/devices/$deviceId/timers'), headers: headers),
      );
      if (res.statusCode != 200) {
        return Err(TransportFailure(_extractErrorMessage(res)));
      }
      final decoded = _decodeJsonObject(res.body);
      final rawTimers = decoded?['timers'];
      if (rawTimers is! List) return const Ok(<ScheduledTimer>[]);
      final out = <ScheduledTimer>[];
      for (final item in rawTimers) {
        if (item is Map<String, dynamic>) {
          out.add(ScheduledTimer.fromJson(item));
        } else if (item is Map) {
          out.add(
            ScheduledTimer.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
          );
        }
      }
      return Ok(out);
    } catch (e) {
      return Err(TransportFailure('No se pudieron cargar los temporizadores: $e'));
    }
  }

  Future<Result<List<ScheduledTimer>>> updateDeviceTimers({
    required String deviceId,
    required List<ScheduledTimer> timers,
  }) async {
    try {
      final res = await _sendAuthorized(
        (headers) => _http.put(
          _uri('/devices/$deviceId/timers'),
          headers: headers,
          body: jsonEncode(<String, dynamic>{
            'timers': timers.map((t) => t.toApiJson()).toList(),
          }),
        ),
      );
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return Err(ValidationFailure(_extractErrorMessage(res)));
      }
      final decoded = _decodeJsonObject(res.body);
      final rawTimers = decoded?['timers'];
      if (rawTimers is List) {
        final parsed = <ScheduledTimer>[
          for (final item in rawTimers)
            if (item is Map<String, dynamic>)
              ScheduledTimer.fromJson(item)
            else if (item is Map)
              ScheduledTimer.fromJson(
                item.map((k, v) => MapEntry(k.toString(), v)),
              ),
        ];
        return Ok(parsed);
      }
      return Ok(timers);
    } catch (e) {
      return Err(TransportFailure('No se pudo guardar la programación: $e'));
    }
  }

  Future<Result<String>> changeDeviceWifi({
    required String deviceId,
    required String ssid,
    required String password,
    String? clientWifiSsid,
    String? lanProof,
    String clientPlatform = 'mobile',
  }) async {
    try {
      final body = <String, dynamic>{
        'ssid': ssid.trim(),
        'password': password,
        'clientPlatform': clientPlatform,
        if (clientWifiSsid != null && clientWifiSsid.trim().isNotEmpty)
          'clientWifiSsid': clientWifiSsid.trim(),
        if (lanProof != null && lanProof.trim().isNotEmpty)
          'lanProof': lanProof.trim(),
      };
      final res = await _sendAuthorized(
        (headers) => _http.post(
          _uri('/devices/$deviceId/wifi'),
          headers: headers,
          body: jsonEncode(body),
        ),
      );
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return Err(ValidationFailure(_extractErrorMessage(res)));
      }
      final decoded = _decodeJsonObject(res.body);
      return Ok((decoded?['requestId'] ?? '').toString());
    } catch (e) {
      return Err(
        TransportFailure('No se pudo cambiar la red Wi-Fi del dispositivo: $e'),
      );
    }
  }

  static Map<String, dynamic>? _decodeJsonObject(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v));
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static String _extractErrorMessage(http.Response res) {
    final decoded = _decodeJsonObject(res.body);
    if (decoded != null) {
      final candidate = decoded['detail'] ??
          decoded['error'] ??
          decoded['message'] ??
          decoded['title'];
      if (candidate != null && candidate.toString().trim().isNotEmpty) {
        return candidate.toString().trim();
      }
    }
    return 'Solicitud rechazada (${res.statusCode}).';
  }

  static String _generateUuidV4() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
  }
}
