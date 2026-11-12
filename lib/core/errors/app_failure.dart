sealed class AppFailure {
  const AppFailure(this.message, {this.code, this.recoveryHint});

  final String message;
  final String? code;
  final String? recoveryHint;

  /// Redacts sensitive credential substrings before surfacing errors to UI/logs.
  static String redact(String raw) {
    return raw
        .replaceAll(
          RegExp(
            r'"(password|pass|wifi_pass|wifiPassword|devicekey|device_key|selfApikey|apikey|api_key|account|token|bind_token|ota_hmac_key|mqtt_pass|mqtt_user)"\s*:\s*"[^"]*"',
            caseSensitive: false,
          ),
          r'"$1":"[REDACTED]"',
        )
        .replaceAll(
          RegExp(
            r'(password|pass|wifi_pass|mqtt_pass|mqtt_user|apikey|token)=([^;&\s]+)',
            caseSensitive: false,
          ),
          r'$1=[REDACTED]',
        );
  }

  @override
  String toString() =>
      code == null ? redact(message) : '[$code] ${redact(message)}';
}

final class ValidationFailure extends AppFailure {
  const ValidationFailure(super.message, {super.recoveryHint})
      : super(code: 'VALIDATION_ERROR');
}

final class PermissionFailure extends AppFailure {
  const PermissionFailure(super.message, {super.recoveryHint})
      : super(code: 'PERMISSION_DENIED');
}

final class BluetoothDisabledFailure extends AppFailure {
  const BluetoothDisabledFailure(super.message, {super.recoveryHint})
      : super(code: 'BLUETOOTH_DISABLED');
}

final class WifiDisabledFailure extends AppFailure {
  const WifiDisabledFailure(super.message, {super.recoveryHint})
      : super(code: 'WIFI_DISABLED');
}

final class InvalidCredentialsFailure extends AppFailure {
  const InvalidCredentialsFailure(super.message, {super.recoveryHint})
      : super(code: 'INVALID_CREDENTIALS');
}

final class DeviceRejectedCredentialsFailure extends AppFailure {
  const DeviceRejectedCredentialsFailure(super.message, {super.recoveryHint})
      : super(code: 'DEVICE_REJECTED_CREDENTIALS');
}

final class ConnectionLostFailure extends AppFailure {
  const ConnectionLostFailure(super.message, {super.recoveryHint})
      : super(code: 'CONNECTION_LOST');
}

final class BackendRegistrationFailure extends AppFailure {
  const BackendRegistrationFailure(super.message, {super.recoveryHint})
      : super(code: 'BACKEND_REGISTRATION_FAILED');
}

final class CancelledFailure extends AppFailure {
  const CancelledFailure([super.message = 'Operación cancelada.'])
      : super(code: 'CANCELLED');
}

final class TransportFailure extends AppFailure {
  const TransportFailure(
    super.message, {
    super.code = 'TRANSPORT_ERROR',
    super.recoveryHint,
  });
}

final class CryptoFailure extends AppFailure {
  const CryptoFailure(super.message, {super.recoveryHint})
      : super(code: 'CRYPTO_ERROR');
}

final class TimeoutFailure extends AppFailure {
  const TimeoutFailure(super.message, {super.recoveryHint})
      : super(code: 'TIMEOUT');
}

final class AlreadyBoundFailure extends AppFailure {
  const AlreadyBoundFailure(super.message, {super.recoveryHint})
      : super(code: 'ALREADY_BOUND');
}
