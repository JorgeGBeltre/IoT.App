import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../domain/entities/wifi_network_entities.dart';

/// Minimal key-value port over native OS encrypted storage (Android Keystore +
/// iOS Keychain `unlocked_this_device`).
abstract interface class ISecureKeyValueBackend {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

final class FlutterSecureStorageBackend implements ISecureKeyValueBackend {
  FlutterSecureStorageBackend({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(
                encryptedSharedPreferences: true,
                resetOnError: true,
              ),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.unlocked_this_device,
              ),
            );

  final FlutterSecureStorage _storage;
  final Map<String, String> _testMemoryFallback = <String, String>{};

  bool get _isHeadlessFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  @override
  Future<String?> read(String key) async {
    if (_isHeadlessFlutterTest) return _testMemoryFallback[key];
    try {
      return await _storage.read(key: key);
    } on MissingPluginException {
      return _testMemoryFallback[key];
    }
  }

  @override
  Future<void> write(String key, String value) async {
    if (_isHeadlessFlutterTest) {
      _testMemoryFallback[key] = value;
      return;
    }
    try {
      await _storage.write(key: key, value: value);
    } on MissingPluginException {
      _testMemoryFallback[key] = value;
    }
  }

  @override
  Future<void> delete(String key) async {
    if (_isHeadlessFlutterTest) {
      _testMemoryFallback.remove(key);
      return;
    }
    try {
      await _storage.delete(key: key);
    } on MissingPluginException {
      _testMemoryFallback.remove(key);
    }
  }
}

/// Contract for encrypted, account-scoped Wi-Fi credential persistence.
/// Passwords never leave the mobile device, never appear in logs, and are isolated
/// per authenticated user account.
abstract interface class ISavedWifiCredentialStore {
  String? get activeScopeKey;

  void bindAccountSession({
    required String tenantId,
    required String userId,
  });

  Future<void> unbindAccountSession({bool wipeStoredVault = false});

  Future<List<SavedWifiProfile>> listSavedProfiles();

  Future<ResolvedWifiCredential?> findCredential({
    required String ssid,
    WifiSecurityType? securityType,
    String? bssid,
  });

  Future<SavedWifiProfile> saveOrUpdateCredential({
    required String ssid,
    required String password,
    required WifiSecurityType securityType,
    String? bssid,
    bool isHidden = false,
  });

  Future<void> deleteProfile(String profileId);

  Future<void> clearActiveAccountVault();
}

final class SavedWifiCredentialStore implements ISavedWifiCredentialStore {
  SavedWifiCredentialStore({
    ISecureKeyValueBackend? backend,
    String? initialTenantId,
    String? initialUserId,
  }) : _backend = backend ?? FlutterSecureStorageBackend() {
    if (initialUserId != null && initialUserId.trim().isNotEmpty) {
      bindAccountSession(
        tenantId: initialTenantId ?? 'default',
        userId: initialUserId,
      );
    }
  }

  static const String _keyPrefix = 'iot_app_wifi_vault_v1_';
  static const int _maxKnownBssidsPerProfile = 16;

  final ISecureKeyValueBackend _backend;
  String? _activeScopeHash;

  @override
  String? get activeScopeKey =>
      _activeScopeHash == null ? null : '$_keyPrefix$_activeScopeHash';

  @override
  void bindAccountSession({
    required String tenantId,
    required String userId,
  }) {
    final cleanUser = userId.trim();
    if (cleanUser.isEmpty) {
      _activeScopeHash = null;
      return;
    }
    final cleanTenant = tenantId.trim().isEmpty ? 'default' : tenantId.trim();
    _activeScopeHash = _sha256Hex('$cleanTenant:$cleanUser');
  }

  @override
  Future<void> unbindAccountSession({bool wipeStoredVault = false}) async {
    final key = activeScopeKey;
    _activeScopeHash = null;
    if (wipeStoredVault && key != null) {
      await _backend.delete(key);
    }
  }

  @override
  Future<List<SavedWifiProfile>> listSavedProfiles() async {
    final records = await _loadRecords();
    records.sort((a, b) => b.profile.lastUsedAt.compareTo(a.profile.lastUsedAt));
    return records.map((r) => r.profile).toList(growable: false);
  }

  @override
  Future<ResolvedWifiCredential?> findCredential({
    required String ssid,
    WifiSecurityType? securityType,
    String? bssid,
  }) async {
    final cleanSsid = ssid.trim();
    if (cleanSsid.isEmpty) return null;

    final records = await _loadRecords();
    if (records.isEmpty) return null;

    final normalizedBssid = _normalizeBssid(bssid);
    final sameSsid = records.where((r) => r.profile.ssid == cleanSsid).toList();
    if (sameSsid.isEmpty) return null;

    // 1. Exact (SSID + securityFamily + BSSID) match when BSSID is known
    if (securityType != null && normalizedBssid != null) {
      for (final rec in sameSsid) {
        if (rec.profile.securityType.securityFamily ==
                securityType.securityFamily &&
            rec.profile.knownBssids.contains(normalizedBssid)) {
          return ResolvedWifiCredential(
            profile: rec.profile,
            password: rec.password,
          );
        }
      }
    }

    // 2. Primary match: (SSID + securityFamily) tolerating mesh/router BSSID roaming
    if (securityType != null) {
      final bySecurity = sameSsid
          .where(
            (r) =>
                r.profile.securityType.securityFamily ==
                securityType.securityFamily,
          )
          .toList()
        ..sort((a, b) => b.profile.lastUsedAt.compareTo(a.profile.lastUsedAt));
      if (bySecurity.isNotEmpty) {
        return ResolvedWifiCredential(
          profile: bySecurity.first.profile,
          password: bySecurity.first.password,
        );
      }
      return null;
    }

    // 3. When securityType is unknown (e.g. iOS current SSID read), disambiguate via BSSID first
    if (normalizedBssid != null) {
      for (final rec in sameSsid) {
        if (rec.profile.knownBssids.contains(normalizedBssid)) {
          return ResolvedWifiCredential(
            profile: rec.profile,
            password: rec.password,
          );
        }
      }
    }

    sameSsid.sort(
      (a, b) => b.profile.lastUsedAt.compareTo(a.profile.lastUsedAt),
    );
    return ResolvedWifiCredential(
      profile: sameSsid.first.profile,
      password: sameSsid.first.password,
    );
  }

  @override
  Future<SavedWifiProfile> saveOrUpdateCredential({
    required String ssid,
    required String password,
    required WifiSecurityType securityType,
    String? bssid,
    bool isHidden = false,
  }) async {
    final cleanSsid = ssid.trim();
    if (cleanSsid.isEmpty) {
      throw ArgumentError.value(ssid, 'ssid', 'SSID must not be empty');
    }

    final scopeKey = activeScopeKey;
    final now = DateTime.now().toUtc();
    final normalizedBssid = _normalizeBssid(bssid);
    final effectivePassword = securityType.isProtected ? password : '';
    final profileId =
        _sha256Hex('$cleanSsid|${securityType.securityFamily}').substring(0, 24);

    if (scopeKey == null) {
      // Unauthenticated session: return transient profile without persisting to disk
      return SavedWifiProfile(
        profileId: profileId,
        ssid: cleanSsid,
        securityType: securityType,
        isHidden: isHidden,
        knownBssids: normalizedBssid != null
            ? <String>[normalizedBssid]
            : const <String>[],
        updatedAt: now,
        lastUsedAt: now,
      );
    }

    final records = await _loadRecords();
    final existingIdx = records.indexWhere(
      (r) =>
          r.profile.profileId == profileId ||
          (r.profile.ssid == cleanSsid &&
              r.profile.securityType.securityFamily ==
                  securityType.securityFamily),
    );

    final mergedBssids = <String>[
      if (normalizedBssid != null) normalizedBssid,
      if (existingIdx >= 0)
        for (final prev in records[existingIdx].profile.knownBssids)
          if (prev != normalizedBssid) prev,
    ];
    if (mergedBssids.length > _maxKnownBssidsPerProfile) {
      mergedBssids.removeRange(
        _maxKnownBssidsPerProfile,
        mergedBssids.length,
      );
    }

    final updatedProfile = SavedWifiProfile(
      profileId: profileId,
      ssid: cleanSsid,
      securityType: securityType,
      isHidden: isHidden ||
          (existingIdx >= 0 && records[existingIdx].profile.isHidden),
      knownBssids: mergedBssids,
      updatedAt: now,
      lastUsedAt: now,
    );

    final updatedRecord = _StoredWifiRecord(
      profile: updatedProfile,
      password: effectivePassword,
    );

    if (existingIdx >= 0) {
      records[existingIdx] = updatedRecord;
    } else {
      records.insert(0, updatedRecord);
    }

    await _saveRecords(scopeKey, records);
    return updatedProfile;
  }

  @override
  Future<void> deleteProfile(String profileId) async {
    final scopeKey = activeScopeKey;
    if (scopeKey == null || profileId.trim().isEmpty) return;
    final records = await _loadRecords();
    final filtered =
        records.where((r) => r.profile.profileId != profileId).toList();
    await _saveRecords(scopeKey, filtered);
  }

  @override
  Future<void> clearActiveAccountVault() async {
    final scopeKey = activeScopeKey;
    if (scopeKey == null) return;
    await _backend.delete(scopeKey);
  }

  Future<List<_StoredWifiRecord>> _loadRecords() async {
    final scopeKey = activeScopeKey;
    if (scopeKey == null) return <_StoredWifiRecord>[];
    try {
      final raw = await _backend.read(scopeKey);
      if (raw == null || raw.isEmpty) return <_StoredWifiRecord>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <_StoredWifiRecord>[];
      final out = <_StoredWifiRecord>[];
      for (final item in decoded) {
        if (item is Map) {
          final m = item.map((k, v) => MapEntry(k.toString(), v));
          final parsed = _StoredWifiRecord.fromJson(m);
          if (parsed != null) out.add(parsed);
        }
      }
      return out;
    } catch (_) {
      return <_StoredWifiRecord>[];
    }
  }

  Future<void> _saveRecords(
    String scopeKey,
    List<_StoredWifiRecord> records,
  ) async {
    final payload = jsonEncode(records.map((r) => r.toJson()).toList());
    await _backend.write(scopeKey, payload);
  }

  static String? _normalizeBssid(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim().toUpperCase();
    if (clean.isEmpty ||
        clean == '02:00:00:00:00:00' ||
        clean == '00:00:00:00:00:00') {
      return null;
    }
    return clean;
  }

  /// Standard FIPS 180-4 SHA-256 hex digest for account & profile identifiers
  /// without adding extra external packages.
  static String _sha256Hex(String input) {
    const k = <int>[
      0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5,
      0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
      0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
      0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
      0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc,
      0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
      0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
      0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
      0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
      0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
      0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
      0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
      0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5,
      0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
      0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
      0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ];

    int rotr(int x, int n) => ((x & 0xffffffff) >>> n) | ((x << (32 - n)) & 0xffffffff);

    final msg = utf8.encode(input);
    final bitLen = msg.length * 8;
    final padLen = ((56 - (msg.length + 1) % 64) + 64) % 64;
    final padded = Uint8List(msg.length + 1 + padLen + 8);
    padded.setRange(0, msg.length, msg);
    padded[msg.length] = 0x80;
    final bd = ByteData.sublistView(padded);
    bd.setUint32(padded.length - 8, (bitLen ~/ 0x100000000) & 0xffffffff);
    bd.setUint32(padded.length - 4, bitLen & 0xffffffff);

    var h0 = 0x6a09e667;
    var h1 = 0xbb67ae85;
    var h2 = 0x3c6ef372;
    var h3 = 0xa54ff53a;
    var h4 = 0x510e527f;
    var h5 = 0x9b05688c;
    var h6 = 0x1f83d9ab;
    var h7 = 0x5be0cd19;

    final w = Uint32List(64);
    for (var offset = 0; offset < padded.length; offset += 64) {
      for (var i = 0; i < 16; i++) {
        w[i] = bd.getUint32(offset + i * 4);
      }
      for (var i = 16; i < 64; i++) {
        final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }

      var a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
      for (var i = 0; i < 64; i++) {
        final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        final ch = (e & f) ^ ((~e & 0xffffffff) & g);
        final temp1 = (h + s1 + ch + k[i] + w[i]) & 0xffffffff;
        final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xffffffff;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }

      h0 = (h0 + a) & 0xffffffff;
      h1 = (h1 + b) & 0xffffffff;
      h2 = (h2 + c) & 0xffffffff;
      h3 = (h3 + d) & 0xffffffff;
      h4 = (h4 + e) & 0xffffffff;
      h5 = (h5 + f) & 0xffffffff;
      h6 = (h6 + g) & 0xffffffff;
      h7 = (h7 + h) & 0xffffffff;
    }

    final words = <int>[h0, h1, h2, h3, h4, h5, h6, h7];
    return words.map((v) => v.toRadixString(16).padLeft(8, '0')).join();
  }
}

final class _StoredWifiRecord {
  const _StoredWifiRecord({
    required this.profile,
    required this.password,
  });

  final SavedWifiProfile profile;
  final String password;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': profile.profileId,
        'ssid': profile.ssid,
        'security': profile.securityType.wireValue,
        'hidden': profile.isHidden,
        'bssids': profile.knownBssids,
        'updatedAt': profile.updatedAt.toUtc().toIso8601String(),
        'lastUsedAt': profile.lastUsedAt.toUtc().toIso8601String(),
        'secret': password,
      };

  static _StoredWifiRecord? fromJson(Map<String, dynamic> m) {
    final ssid = (m['ssid'] ?? '').toString().trim();
    if (ssid.isEmpty) return null;
    final sec = WifiSecurityType.fromWire(m['security']?.toString());
    final id = (m['id'] ?? '').toString().trim();
    final bssids = (m['bssids'] is List)
        ? (m['bssids'] as List)
            .map((e) => e.toString())
            .where((s) => s.isNotEmpty)
            .toList(growable: false)
        : const <String>[];
    final now = DateTime.now().toUtc();
    final updated = DateTime.tryParse(m['updatedAt']?.toString() ?? '')?.toUtc() ?? now;
    final used = DateTime.tryParse(m['lastUsedAt']?.toString() ?? '')?.toUtc() ?? updated;

    return _StoredWifiRecord(
      profile: SavedWifiProfile(
        profileId: id.isEmpty ? ssid : id,
        ssid: ssid,
        securityType: sec,
        isHidden: m['hidden'] == true,
        knownBssids: bssids,
        updatedAt: updated,
        lastUsedAt: used,
      ),
      password: (m['secret'] ?? '').toString(),
    );
  }
}

