import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iot_app/application/controllers/auth_controller.dart';
import 'package:iot_app/core/crypto/zeroconf_crypto.dart';
import 'package:iot_app/domain/entities/switch_device.dart';
import 'package:iot_app/domain/entities/user_session.dart';
import 'package:iot_app/infrastructure/api/iot_api_client.dart';
import 'package:iot_app/infrastructure/lan/mdns_zeroconf_lan_adapter.dart';
import 'package:iot_app/infrastructure/storage/secure_device_vault_adapter.dart';

final class _MemorySessionStorage implements ISessionStorage {
  UserSession? saved;
  bool introSeen = true;
  String? baseUrl;

  @override
  Future<void> clearSession() async => saved = null;

  @override
  Future<String?> readApiBaseUrlOverride() async => baseUrl;

  @override
  Future<bool> readIntroSeen() async => introSeen;

  @override
  Future<UserSession?> readSession() async => saved;

  @override
  Future<void> writeApiBaseUrlOverride(String? next) async => baseUrl = next;

  @override
  Future<void> writeIntroSeen(bool seen) async => introSeen = seen;

  @override
  Future<void> writeSession(UserSession session) async => saved = session;

  SavedAccountCredentials? savedCreds;

  @override
  Future<SavedAccountCredentials?> readSavedAccountCredentials() async =>
      savedCreds;

  @override
  Future<void> writeSavedAccountCredentials(
    SavedAccountCredentials? credentials,
  ) async =>
      savedCreds = credentials;
}

void main() {
  group('ZeroconfCrypto local LAN symmetric payload compatibility', () {
    test('RFC 1321 MD5 matches standard digest for deviceKey', () {
      const deviceKey = '8f4c2e10-9a7b-4d3c-8e1f-52a0c91b77d4';
      final key = ZeroconfCrypto.deriveLanKey(deviceKey);
      expect(key.length, 16);
      final hex = key.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      expect(hex, 'f4eb4013e644929fdd772c7b43e3c6a6');
    });

    test('AES-128-CBC PKCS#7 round-trips /zeroconf/switch JSON payload', () {
      const deviceKey = '8f4c2e10-9a7b-4d3c-8e1f-52a0c91b77d4';
      const ivBase64 = 'MTIzNDU2Nzg5MGFiY2RlZg=='; // "1234567890abcdef"
      const innerJson = '{"switch":"on"}';

      final encRes = ZeroconfCrypto.encryptZeroconfPayload(
        deviceKey: deviceKey,
        ivBase64: ivBase64,
        plainJson: innerJson,
      );
      expect(encRes.isOk, isTrue);

      final decRes = ZeroconfCrypto.decryptZeroconfPayload(
        deviceKey: deviceKey,
        ivBase64: ivBase64,
        dataBase64: encRes.valueOrNull!,
      );
      expect(decRes.isOk, isTrue);
      expect(decRes.valueOrNull, innerJson);
    });

    test('Rejects wrong deviceKey during PKCS#7 validation', () {
      const ivBase64 = 'MTIzNDU2Nzg5MGFiY2RlZg==';
      final encRes = ZeroconfCrypto.encryptZeroconfPayload(
        deviceKey: '11111111-2222-4333-8444-555555555555',
        ivBase64: ivBase64,
        plainJson: '{"startup":"stay","pulse":"on","pulseWidth":1500}',
      );
      final wrongDec = ZeroconfCrypto.decryptZeroconfPayload(
        deviceKey: '99999999-8888-4777-8666-000000000000',
        ivBase64: ivBase64,
        dataBase64: encRes.valueOrNull!,
      );
      expect(wrongDec.isErr, isTrue);
    });

    test('Zeroconf v2 HMAC-SHA256 matches cross-language vector and rejects tampering', () {
      const deviceKey = '8f4c2e10-9a7b-4d3c-8e1f-52a0c91b77d4';
      const sequence = '1700000000123';
      const ivBase64 = 'MTIzNDU2Nzg5MGFiY2RlZg==';
      const dataBase64 = 'rU9x2mJ3c8p1bK7wQ5vL0A==';

      final macKeyHex = ZeroconfCrypto.deriveLanMacKey(deviceKey)
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      expect(
        macKeyHex,
        '3a780b017dd927022c5e326167a4d6f7ddd5fd73424b2caf9fa71f3c4ff77be4',
      );

      final sig = ZeroconfCrypto.computeZeroconfSigHex(
        deviceKey: deviceKey,
        endpointPath: '/zeroconf/switch',
        sequence: sequence,
        ivBase64: ivBase64,
        dataBase64: dataBase64,
      );
      expect(
        sig,
        '75ae57d992715f7fed1776ea0920f439ddbc99529d0bae0cd35d0856e7d865e0',
      );
      expect(
        ZeroconfCrypto.verifyZeroconfHmac(
          deviceKey: deviceKey,
          endpointPath: '/zeroconf/switch',
          sequence: sequence,
          ivBase64: ivBase64,
          dataBase64: dataBase64,
          providedSigHex: sig,
        ),
        isTrue,
      );
      expect(
        ZeroconfCrypto.verifyZeroconfHmac(
          deviceKey: deviceKey,
          endpointPath: '/zeroconf/ota_flash',
          sequence: sequence,
          ivBase64: ivBase64,
          dataBase64: dataBase64,
          providedSigHex: sig,
        ),
        isFalse,
      );
    });

    test('MdnsZeroconfLanAdapter scrubs selfApikey and rejects non-RFC1918 LAN targets', () async {
      const deviceKey = '8f4c2e10-9a7b-4d3c-8e1f-52a0c91b77d4';
      Map<String, dynamic>? capturedEnvelope;

      final mockHttp = MockClient((req) async {
        capturedEnvelope = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response('{"sequence":"1","error":0,"data":{}}', 200);
      });

      final adapter = MdnsZeroconfLanAdapter(httpClient: mockHttp);
      const sw = SwitchDevice(
        deviceId: 'A1B2C3D4',
        name: 'Sala',
        hostIp: '192.168.1.44',
        deviceKey: deviceKey,
        selfApiKey: 'dvk_live_secret_cloud_api_key',
        encryptedLan: true,
      );

      final okRes = await adapter.setRelayState(sw, turnOn: true);
      expect(okRes.isOk, isTrue);
      expect(capturedEnvelope, isNotNull);
      expect(
        capturedEnvelope!['selfApikey'],
        '00000000-0000-0000-0000-000000000000',
      );
      expect(
        ZeroconfCrypto.verifyZeroconfHmac(
          deviceKey: deviceKey,
          endpointPath: '/zeroconf/switch',
          sequence: capturedEnvelope!['sequence'].toString(),
          ivBase64: capturedEnvelope!['iv'].toString(),
          dataBase64: capturedEnvelope!['data'].toString(),
          providedSigHex: capturedEnvelope!['sig'].toString(),
        ),
        isTrue,
      );

      final blockedMdns = await adapter.setRelayState(
        sw.copyWith(hostIp: 'evil-device.local'),
        turnOn: false,
      );
      expect(blockedMdns.isErr, isTrue);
    });

    test('AuthController enforces mustChangePassword rotation without persisting temp token', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      FlutterSecureStorage.setMockInitialValues(<String, String>{});

      var rotated = false;
      final storage = _MemorySessionStorage();
      final mockHttp = MockClient((req) async {
        if (req.url.path.endsWith('/auth/login')) {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          if (!rotated) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'token': 'temp-jwt',
                'tenantId': 't-1',
                'userId': 'u-1',
                'username': body['username'],
                'email': 'op@iot.local',
                'fullName': 'Operador',
                'role': 'Operator',
                'mustChangePassword': true,
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode(<String, dynamic>{
              'token': 'final-jwt',
              'refreshToken': 'rt-1',
              'tenantId': 't-1',
              'userId': 'u-1',
              'username': body['username'],
              'email': 'op@iot.local',
              'fullName': 'Operador',
              'role': 'Operator',
              'mustChangePassword': false,
            }),
            200,
          );
        }
        if (req.url.path.endsWith('/auth/change-temporary-password')) {
          rotated = true;
          return http.Response('{"updated":true}', 200);
        }
        return http.Response('{}', 404);
      });

      final apiClient = IotApiClient(
        sessionStorage: storage,
        httpClient: mockHttp,
        initialBaseUrl: 'http://127.0.0.1:5000/api/v1',
      );
      final vault = SecureDeviceVaultAdapter();
      vault.bindNamespace('t-1_u-1');
      await vault.upsertSwitch(
        const SwitchDevice(
          deviceId: 'CHIP01',
          name: 'Bomba',
          hostIp: '192.168.1.20',
          deviceKey: '8f4c2e10-9a7b-4d3c-8e1f-52a0c91b77d4',
        ),
      );

      final auth = AuthController(
        apiClient: apiClient,
        sessionStorage: storage,
        onLogout: () async {
          vault.bindNamespace(null);
        },
      );

      await auth.login(usernameOrEmail: 'operador', password: 'TempPass!1');
      expect(auth.status, AuthStatus.passwordChangeRequired);
      expect(storage.saved, isNull);

      final fin = await auth.completeTemporaryPasswordChange(
        currentPassword: 'TempPass!1',
        newPassword: 'StrongPassword!2026',
      );
      expect(fin.isOk, isTrue);
      expect(auth.status, AuthStatus.authenticated);
      expect(storage.saved?.token, 'final-jwt');

      await auth.logout();
      expect(auth.status, AuthStatus.unauthenticated);
      // Re-binding the same account namespace preserves the user's encrypted vault.
      vault.bindNamespace('t-1_u-1');
      final preserved = await vault.loadSavedSwitches();
      expect(preserved.valueOrNull?.single.deviceId, 'CHIP01');
    });
  });
}
