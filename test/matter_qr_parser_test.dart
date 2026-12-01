import 'package:iot_app/domain/entities/matter_setup_payload.dart';
import 'package:iot_app/infrastructure/onboarding/qr_nfc_matter_parser_adapter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final parser = QrNfcMatterParserAdapter();

  group('QR / NFC / Matter Onboarding Payload Parser', () {
    test('Decodes standard Matter MT:Y.K9042C00KA0648G00 setup code', () {
      final res = parser.parsePayload('MT:Y.K9042C00KA0648G00');
      expect(res.isOk, isTrue);
      final payload = res.valueOrNull!;
      expect(payload.kind, OnboardingPayloadKind.matterSetupCode);
      expect(payload.matterPayload?.discriminator, 3840);
      expect(payload.matterPayload?.setupPinCode, 20202021);
    });

    test('Parses Compatible SoftAP URL (IOT-1000ae6123)', () {
      final res = parser.parsePayload(
        'https://iotplatform.local/add-ap-device?ssid=IOT-1000ae6123',
      );
      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.kind, OnboardingPayloadKind.compatibleApQrUrl);
      expect(res.valueOrNull!.softApSsid, 'IOT-1000ae6123');
      expect(res.valueOrNull!.deviceId, '1000ae6123');
    });

    test('Parses NFC tag URL', () {
      final res = parser.parsePayload(
        'https://iotplatform.local/nfc?type=NFC_TAG&id=tag9001',
      );
      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.kind, OnboardingPayloadKind.nfcDeviceTag);
      expect(res.valueOrNull!.nfcTagId, 'tag9001');
    });

    test('Parses PSC-B67-GL (UIID 32) JSON QR label', () {
      final res = parser.parsePayload(
        '{"id":"1000ae6123","uiid":32,"model":"PSC-B67-GL"}',
      );
      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.kind, OnboardingPayloadKind.deviceJsonQr);
      expect(res.valueOrNull!.deviceId, '1000ae6123');
      expect(res.valueOrNull!.uiid, 32);
      expect(res.valueOrNull!.model, 'PSC-B67-GL');
    });

    test('Strips untrusted devicekey from SoftAP URL and JSON QR payloads', () {
      final urlRes = parser.parsePayload(
        'https://iotplatform.local/add-ap-device?ssid=IOT-1000ae6123&devicekey=00000000-0000-0000-0000-000000000001',
      );
      expect(urlRes.isOk, isTrue);
      expect(urlRes.valueOrNull!.deviceKey, isNull);

      final jsonRes = parser.parsePayload(
        '{"id":"1000ae6123","uiid":32,"model":"PSC-B67-GL","devicekey":"00000000-0000-0000-0000-000000000001"}',
      );
      expect(jsonRes.isOk, isTrue);
      expect(jsonRes.valueOrNull!.deviceKey, isNull);
    });
  });
}

