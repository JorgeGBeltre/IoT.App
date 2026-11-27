import 'package:flutter/foundation.dart';

import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/user_session.dart';
import '../../infrastructure/api/iot_api_client.dart';

enum AuthStatus {
  initializing,
  introRequired,
  unauthenticated,
  authenticated,
}

/// Manages user session lifecycle, intro gate, login, account registration,
/// password recovery, and secure logout against `IoT.Api`.
final class AuthController extends ChangeNotifier {
  AuthController({
    required IotApiClient apiClient,
    required ISessionStorage sessionStorage,
    Future<void> Function()? onLogout,
  })  : _apiClient = apiClient,
        _storage = sessionStorage,
        _onLogout = onLogout;

  final IotApiClient _apiClient;
  final ISessionStorage _storage;

  /// Limpieza adicional al cerrar sesión explícitamente (p. ej. borrar el vault
  /// local de equipos y las credenciales Wi-Fi de la cuenta saliente).
  final Future<void> Function()? _onLogout;

  AuthStatus _status = AuthStatus.initializing;
  UserSession? _session;
  bool _isBusy = false;
  AppFailure? _lastError;

  AuthStatus get status => _status;
  UserSession? get session => _session;
  bool get isBusy => _isBusy;
  AppFailure? get lastError => _lastError;
  String get apiBaseUrl => _apiClient.baseUrl;
  String get serverOrigin => _apiClient.serverOrigin;

  void clearError() {
    if (_lastError == null) return;
    _lastError = null;
    notifyListeners();
  }

  /// Restores saved session & API URL override during app launch (`SplashGateScreen`).
  Future<void> initialize() async {
    _status = AuthStatus.initializing;
    notifyListeners();

    const compiledUrl = String.fromEnvironment('IOT_API_BASE_URL');
    final savedUrl = await _storage.readApiBaseUrlOverride();
    if (compiledUrl.trim().isNotEmpty) {
      await _apiClient.setBaseUrl(compiledUrl);
    } else if (savedUrl != null && savedUrl.isNotEmpty) {
      await _apiClient.setBaseUrl(savedUrl);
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
  }) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();

    final res = await _apiClient.login(
      usernameOrEmail: usernameOrEmail,
      password: password,
    );

    _isBusy = false;
    res.fold(
      onOk: (s) {
        _session = s;
        _status = AuthStatus.authenticated;
      },
      onErr: (f) => _lastError = f,
    );
    notifyListeners();
    return res;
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
    res.fold(
      onOk: (s) {
        _session = s;
        _status = AuthStatus.authenticated;
      },
      onErr: (f) => _lastError = f,
    );
    notifyListeners();
    return res;
  }

  Future<Result<String>> requestPasswordRecovery(String email) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    final res = await _apiClient.requestPasswordRecovery(email: email);
    _isBusy = false;
    if (res case Err(:final failure)) _lastError = failure;
    notifyListeners();
    return res;
  }

  Future<Result<void>> confirmPasswordReset({
    required String email,
    required String otpCode,
    required String newPassword,
  }) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();

    final verifyRes = await _apiClient.verifyRecoveryOtp(
      email: email,
      otpCode: otpCode,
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
      await _storage.clearSession();
      _apiClient.setSessionInMemory(null);
      if (_onLogout != null) {
        await _onLogout();
      }
      _session = null;
      _status = AuthStatus.unauthenticated;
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

