import '../../core/result/result.dart';
import '../entities/discovered_candidate.dart';
import '../entities/provisioning_credentials.dart';
import '../entities/wifi_network_entities.dart';

abstract interface class ISoftApProvisioningRepository {
  /// Associates the mobile Wi-Fi interface with the switch's SoftAP
  /// (`IOT-<deviceId>`, `VESIS-<id>`, etc., default PSK `12345678`).
  Future<Result<void>> connectToDeviceSoftAp({
    required String softApSsid,
    String softApPassword = '',
    WifiSecurityType? hotspotSecurityType,
  });

  /// Calls `GET http://10.10.7.1/device` to retrieve `{deviceid, apikey, chipid, accept}`.
  Future<Result<DiscoveredCandidate>> fetchSoftApDeviceIdentity({
    String gatewayIp = '10.10.7.1',
    int port = 80,
  });

  /// Sends `POST http://10.10.7.1/ap` with `{ssid, password, devicekey, apikey, serverName, port}`.
  Future<Result<void>> postSoftApCredentials({
    required ProvisioningCredentials credentials,
    String gatewayIp = '10.10.7.1',
    int port = 80,
  });

  /// Disconnects from the temporary SoftAP so the OS restores the 2.4 GHz home router.
  Future<Result<void>> restoreHomeWifiConnection();
}

