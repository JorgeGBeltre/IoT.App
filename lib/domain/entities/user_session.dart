/// Authenticated session persisted in secure OS storage (`FlutterSecureStorage`).
/// Never expose [token] or [refreshToken] in `toString()`.
final class UserSession {
  const UserSession({
    required this.token,
    required this.tenantId,
    required this.userId,
    required this.username,
    required this.email,
    required this.fullName,
    required this.role,
    this.refreshToken,
    this.expiresAt,
    this.refreshExpiresAt,
    this.mustChangePassword = false,
  });

  final String token;
  final String? refreshToken;
  final DateTime? expiresAt;
  final DateTime? refreshExpiresAt;
  final String tenantId;
  final String userId;
  final String username;
  final String email;
  final String fullName;
  final String role;
  final bool mustChangePassword;

  bool get isExpired {
    if (expiresAt == null) return false;
    return DateTime.now().toUtc().isAfter(expiresAt!.toUtc());
  }

  String get displayIdentity {
    if (fullName.trim().isNotEmpty) return fullName.trim();
    if (username.trim().isNotEmpty) return username.trim();
    return email.trim();
  }

  UserSession copyWith({
    String? token,
    String? refreshToken,
    DateTime? expiresAt,
    DateTime? refreshExpiresAt,
    String? tenantId,
    String? userId,
    String? username,
    String? email,
    String? fullName,
    String? role,
    bool? mustChangePassword,
  }) {
    return UserSession(
      token: token ?? this.token,
      refreshToken: refreshToken ?? this.refreshToken,
      expiresAt: expiresAt ?? this.expiresAt,
      refreshExpiresAt: refreshExpiresAt ?? this.refreshExpiresAt,
      tenantId: tenantId ?? this.tenantId,
      userId: userId ?? this.userId,
      username: username ?? this.username,
      email: email ?? this.email,
      fullName: fullName ?? this.fullName,
      role: role ?? this.role,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
    );
  }

  factory UserSession.fromJson(Map<String, dynamic> json) {
    return UserSession(
      token: (json['token'] ?? '').toString(),
      refreshToken: json['refreshToken']?.toString(),
      expiresAt: _tryParseUtc(json['expiresAt']),
      refreshExpiresAt: _tryParseUtc(json['refreshExpiresAt']),
      tenantId: (json['tenantId'] ?? '').toString(),
      userId: (json['userId'] ?? json['id'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      fullName: (json['fullName'] ?? '').toString(),
      role: (json['role'] ?? json['roleName'] ?? 'Operator').toString(),
      mustChangePassword: json['mustChangePassword'] == true,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'token': token,
        if (refreshToken != null) 'refreshToken': refreshToken,
        if (expiresAt != null) 'expiresAt': expiresAt!.toUtc().toIso8601String(),
        if (refreshExpiresAt != null)
          'refreshExpiresAt': refreshExpiresAt!.toUtc().toIso8601String(),
        'tenantId': tenantId,
        'userId': userId,
        'username': username,
        'email': email,
        'fullName': fullName,
        'role': role,
        'mustChangePassword': mustChangePassword,
      };

  static DateTime? _tryParseUtc(Object? raw) {
    if (raw == null) return null;
    final parsed = DateTime.tryParse(raw.toString());
    return parsed?.toUtc();
  }

  @override
  String toString() =>
      'UserSession(userId: $userId, username: $username, tenantId: $tenantId, role: $role, tokens: [REDACTED])';
}

