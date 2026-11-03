import 'package:iot_app/core/crypto/zeroconf_crypto.dart';
import 'package:flutter_test/flutter_test.dart';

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
  });
}
