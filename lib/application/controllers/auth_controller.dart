import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/user_session.dart';
import '../../infrastructure/api/iot_api_client.dart';

enum AuthStatus {
  initializing,
  introRequired,
  unauthenticated,
  passwordChangeRequired,
  authenticated,
}

/// Manages user session lifecycle, intro gate, login, account registration,
/// password recovery, temporary password rotation, and secure logout against `IoT.Api`.
final class AuthController extends ChangeNotifier {
  AuthController({
    required IotApiClient apiClient,
    required ISessionStorage sessionStorage,
    Future<void> Function()? onLogout,
    String? compiledApiBaseUrlOverride,
  })  : _apiClient = apiClient,
        _storage = sessionStorage,
        _onLogout = onLogout,
        _compiledApiBaseUrl = compiledApiBaseUrlOverride ??
            const String.fromEnvironment('IOT_API_BASE_URL');

  final IotApiClient _apiClient;
  final ISessionStorage _storage;
  final String _compiledApiBaseUrl;

  /// Limpieza en memoria al cerrar sesión (desvincular sesión activa sin destruir
  /// los datos cifrados por cuenta persistidos en el dispositivo).
  final Future<void> Function()? _onLogout;

  AuthStatus _status = AuthStatus.initializing;
  UserSession? _session;
  SavedAccountCredentials? _savedAccountCredentials;
  bool _rememberAccountCredentials = true;
  bool _isBusy = false;
  AppFailure? _lastError;
  String? _pendingUsername;
  String? _pendingCurrentPassword;
  String? _pendingTenantId;

  AuthStatus get status => _status;
  UserSession? get session => _session;
  SavedAccountCredentials? get savedAccountCredentials =>
      _savedAccountCredentials;
  bool get rememberAccountCredentials => _rememberAccountCredentials;
  bool get isBusy => _isBusy;
  AppFailure? get lastError => _lastError;
  String get apiBaseUrl => _apiClient.baseUrl;
  String get serverOrigin => _apiClient.serverOrigin;
  String? get pendingUsername => _pendingUsername;
  String? get pendingCurrentPassword => _pendingCurrentPassword;
  String? get pendingTenantId => _pendingTenantId;

  void handleSessionRefreshed(UserSession nextSession) {
    _session = nextSession;
    if (_status != AuthStatus.authenticated &&
        !nextSession.mustChangePassword) {
      _status = AuthStatus.authenticated;
    }
    notifyListeners();
  }

  void clearError() {
    if (_lastError == null) return;
    _lastError = null;
    notifyListeners();
  }

  void setRememberAccountCredentials(bool value) {
    if (_rememberAccountCredentials == value) return;
    _rememberAccountCredentials = value;
    if (!value) {
      _savedAccountCredentials = null;
      unawaited(_storage.writeSavedAccountCredentials(null));
    }
    notifyListeners();
  }

  Future<void> _persistAccountCredentialsIfEnabled({
    required String usernameOrEmail,
    required String password,
  }) async {
    if (_rememberAccountCredentials && usernameOrEmail.trim().isNotEmpty) {
      final creds = SavedAccountCredentials(
        usernameOrEmail: usernameOrEmail.trim(),
        password: password,
      );
      _savedAccountCredentials = creds;
      await _storage.writeSavedAccountCredentials(creds);
    } else {
      _savedAccountCredentials = null;
      await _storage.writeSavedAccountCredentials(null);
    }
  }

  /// Restores saved session & API URL override during app launch (`SplashGateScreen`).
  Future<void> initialize() async {
    _status = AuthStatus.initializing;
    notifyListeners();

    _savedAccountCredentials = await _storage.readSavedAccountCredentials();

    final savedUrl = await _storage.readApiBaseUrlOverride();
    if (savedUrl != null && savedUrl.trim().isNotEmpty) {
      _apiClient.setBaseUrlInMemory(savedUrl);
    } else if (_compiledApiBaseUrl.trim().isNotEmpty) {
      _apiClient.setBaseUrlInMemory(_compiledApiBaseUrl);
    }

    final savedSession = await _storage.readSession();
    if (savedSession != null && savedSession.token.isNotEmpty) {
      _apiClient.setSessionInMemory(savedSession);
      if (savedSession.isExpired &&
          savedSession.refreshToken != null &&
          savedSession.refreshToken!.isNotEmpty) {
        final refreshed = await _apiClient.refreshSession();
        if (refreshed case Ok(:final value)) {
          _session = value;
          _status = AuthStatus.authenticated;
          notifyListeners();
          return;
        } else {
          await _storage.clearSession();
          _apiClient.setSessionInMemory(null);
        }
      } else {
        _session = savedSession;
        _status = AuthStatus.authenticated;
        notifyListeners();
        return;
      }
    }

    final introSeen = await _storage.readIntroSeen();
    _status =
        introSeen ? AuthStatus.unauthenticated : AuthStatus.introRequired;
    notifyListeners();
  }

  Future<void> completeIntro() async {
    await _storage.writeIntroSeen(true);
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }

  Future<Result<UserSession>> login({
    required String usernameOrEmail,
    required String password,
    String? tenantId,
  }) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();

    final res = await _apiClient.login(
      usernameOrEmail: usernameOrEmail,
      password: password,
      tenantId: tenantId,
    );

    _isBusy = false;
    if (res case Ok(:final value)) {
      if (value.mustChangePassword) {
        _pendingUsername =
            value.username.isNotEmpty ? value.username : usernameOrEmail.trim();
        _pendingCurrentPassword = password;
        _pendingTenantId =
            value.tenantId.isNotEmpty ? value.tenantId : tenantId;
        _session = null;
        _status = AuthStatus.passwordChangeRequired;
      } else {
        await _persistAccountCredentialsIfEnabled(
          usernameOrEmail: usernameOrEmail,
          password: password,
        );
        _pendingUsername = null;
        _pendingCurrentPassword = null;
        _pendingTenantId = null;
        _session = value;
        _status = AuthStatus.authenticated;
      }
    } else if (res case Err(:final failure)) {
      _lastError = failure;
    }
    notifyListeners();
    return res;
  }

  Future<Result<UserSession>> completeTemporaryPasswordChange({
    required String currentPassword,
    required String newPassword,
  }) async {
    final username = (_pendingUsername ?? '').trim();
    if (username.isEmpty) {
      const err = ValidationFailure(
        'La sesión temporal expiró. Vuelve a iniciar sesión.',
      );
      _lastError = err;
      _status = AuthStatus.unauthenticated;
      notifyListeners();
      return const Err(err);
    }
    if (newPassword.length < 10) {
      const err = ValidationFailure(
        'La nueva contraseña debe tener al menos 10 caracteres.',
      );
      _lastError = err;
      notifyListeners();
      return const Err(err);
    }

    _isBusy = true;
    _lastError = null;
    notifyListeners();

    final changeRes = await _apiClient.changeTemporaryPassword(
      username: username,
      currentPassword: currentPassword,
      newPassword: newPassword,
      tenantId: _pendingTenantId,
    );
    if (changeRes case Err(:final failure)) {
      _isBusy = false;
      _lastError = failure;
      notifyListeners();
      return Err(failure);
    }

    final loginRes = await _apiClient.login(
      usernameOrEmail: username,
      password: newPassword,
      tenantId: _pendingTenantId,
    );
    _isBusy = false;
    if (loginRes case Ok(:final value)) {
      await _persistAccountCredentialsIfEnabled(
        usernameOrEmail: username,
        password: newPassword,
      );
      _pendingUsername = null;
      _pendingCurrentPassword = null;
      _pendingTenantId = null;
      _session = value;
      _status = AuthStatus.authenticated;
    } else if (loginRes case Err(:final failure)) {
      _lastError = failure;
    }
    notifyListeners();
    return loginRes;
  }

  void cancelTemporaryPasswordChange() {
    _pendingUsername = null;
    _pendingCurrentPassword = null;
    _pendingTenantId = null;
    _lastError = null;
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }

  Future<Result<UserSession>> register({
    required String fullName,
    required String email,
    required String password,
    String? organizationName,
  }) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();

    final res = await _apiClient.register(
      fullName: fullName,
      email: email,
      password: password,
      organizationName: organizationName,
    );

    _isBusy = false;
    if (res case Ok(:final value)) {
      await _persistAccountCredentialsIfEnabled(
        usernameOrEmail: email,
        password: password,
      );
      _session = value;
      _status = AuthStatus.authenticated;
    } else if (res case Err(:final failure)) {
      _lastError = failure;
    }
    notifyListeners();
    return res;
  }

  Future<Result<String>> requestPasswordRecovery(
    String email, {
    String? tenantId,
  }) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    final res = await _apiClient.requestPasswordRecovery(
      email: email,
      tenantId: tenantId,
    );
    _isBusy = false;
    if (res case Err(:final failure)) _lastError = failure;
    notifyListeners();
    return res;
  }

  Future<Result<void>> confirmPasswordReset({
    required String email,
    required String otpCode,
    required String newPassword,
    String? tenantId,
  }) async {
    if (newPassword.length < 10) {
      const err = ValidationFailure(
        'La nueva contraseña debe tener al menos 10 caracteres.',
      );
      _lastError = err;
      notifyListeners();
      return const Err(err);
    }

    _isBusy = true;
    _lastError = null;
    notifyListeners();

    final verifyRes = await _apiClient.verifyRecoveryOtp(
      email: email,
      otpCode: otpCode,
      tenantId: tenantId,
    );
    if (verifyRes case Err(:final failure)) {
      _isBusy = false;
      _lastError = failure;
      notifyListeners();
      return Err(failure);
    }

    final resetRes = await _apiClient.resetPassword(
      email: email,
      resetToken: verifyRes.valueOrNull!,
      newPassword: newPassword,
      tenantId: tenantId,
    );
    _isBusy = false;
    if (resetRes case Err(:final failure)) _lastError = failure;
    notifyListeners();
    return resetRes;
  }

  Future<void> updateServerBaseUrl(String nextUrl) async {
    final previousOrigin = _apiClient.serverOrigin;
    await _apiClient.setBaseUrl(nextUrl);
    if (_session != null && _apiClient.serverOrigin != previousOrigin) {
      final accepted = await _apiClient.isCurrentSessionAcceptedByServer();
      if (!accepted) {
        await _storage.clearSession();
        _apiClient.setSessionInMemory(null);
        if (_onLogout != null) {
          await _onLogout();
        }
        _session = null;
        _status = AuthStatus.unauthenticated;
      } else {
        _session = _apiClient.activeSession ?? _session;
      }
    }
    notifyListeners();
  }

  Future<void> handleForcedUnauthorized() async {
    if (_onLogout != null) {
      await _onLogout();
    }
    _session = null;
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }

  Future<void> logout() async {
    _isBusy = true;
    notifyListeners();
    await _apiClient.logout();
    if (_onLogout != null) {
      await _onLogout();
    }
    _session = null;
    _isBusy = false;
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }
}

