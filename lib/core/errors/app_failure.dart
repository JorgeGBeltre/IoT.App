sealed class AppFailure {
  const AppFailure(this.message, {this.code});

  final String message;
  final String? code;

  /// Redacts sensitive credential substrings before surfacing errors to UI/logs.
  static String redact(String raw) {
    return raw
        .replaceAll(
          RegExp(r'"(password|pass|devicekey|selfApikey)"\s*:\s*"[^"]*"',
              caseSensitive: false),
          r'"$1":"[REDACTED]"',
        );
  }

  @override
  String toString() =>
      code == null ? redact(message) : '[$code] ${redact(message)}';
}

final class ValidationFailure extends AppFailure {
  const ValidationFailure(super.message) : super(code: 'VALIDATION_ERROR');
}

final class PermissionFailure extends AppFailure {
  const PermissionFailure(super.message) : super(code: 'PERMISSION_DENIED');
}

final class TransportFailure extends AppFailure {
  const TransportFailure(super.message, {super.code = 'TRANSPORT_ERROR'});
}

final class CryptoFailure extends AppFailure {
  const CryptoFailure(super.message) : super(code: 'CRYPTO_ERROR');
}

final class TimeoutFailure extends AppFailure {
  const TimeoutFailure(super.message) : super(code: 'TIMEOUT');
}

final class AlreadyBoundFailure extends AppFailure {
  const AlreadyBoundFailure(super.message) : super(code: 'ALREADY_BOUND');
}


