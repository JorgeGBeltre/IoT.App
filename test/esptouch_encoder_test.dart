import 'package:iot_app/core/validators/provisioning_validators.dart';
import 'package:iot_app/infrastructure/smartconfig/esptouch_airkiss_udp_adapter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ESP-Touch v0.3.4.6 & AirKiss Frame Encoders', () {
    test('Guide code matches [515, 514, 513, 512]', () {
      expect(
        EspTouchAirKissUdpAdapter.buildEspTouchGuideLengths(),
        equals(<int>[515, 514, 513, 512]),
      );
    });

    test('Datum code produces valid 9-bit triplet lengths + 40 offset', () {
      final datum = EspTouchAirKissUdpAdapter.buildEspTouchDatumLengths(
        ssid: 'HomeWiFi_2.4G',
        password: 'MyStrongPassword',
        ipBytes: const <int>[192, 168, 1, 34],
        bssidBytes: const <int>[0xAA, 0xBB, 0xCC, 0x11, 0x22, 0x33],
      );
      expect(datum.length % 3, 0);
      expect(datum.every((len) => len >= 40 && len <= 40 + 511), isTrue);
    });

    test('AirKiss encodes magic (4), prefix (4), and sequence blocks', () {
      final frames = EspTouchAirKissUdpAdapter.buildAirKissFrameLengths(
        ssid: 'My24G',
        password: 'secretpassword',
      );
      expect(frames.length, greaterThan(16));
      expect(frames[0] & 0xF0, 0x00);
      expect(frames[4] & 0xF0, 0x40);
    });

    test('Validators enforce 2.4 GHz warning and 500 ms pulse step', () {
      expect(
        ProvisioningValidators.looksLikeFiveGhzSsid('Office_WiFi_5G'),
        isTrue,
      );
      expect(
        ProvisioningValidators.looksLikeFiveGhzSsid('Office_WiFi_2.4G'),
        isFalse,
      );
      expect(ProvisioningValidators.validatePulseWidthMs(1500).isOk, isTrue);
      expect(ProvisioningValidators.validatePulseWidthMs(1250).isErr, isTrue);
    });
  });
}

