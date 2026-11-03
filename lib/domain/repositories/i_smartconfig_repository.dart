import '../../core/result/result.dart';
import '../entities/discovered_candidate.dart';
import '../entities/provisioning_credentials.dart';

abstract interface class ISmartConfigRepository {
  /// Reads the currently connected 2.4 GHz Wi-Fi SSID, BSSID, and phone IPv4.
  Future<Result<({String? ssid, String? bssid, String? localIpv4})>>
      readActiveWifiContext();

  /// Broadcasts interleaved ESP-Touch v0.3.4.6 guide/datum length-modulated UDP
  /// packets and AirKiss broadcast frames while listening on UDP `:18266` for
  /// the 11-byte device confirmation (`expectOneByte + 6B BSSID + 4B IPv4`).
  Future<Result<DiscoveredCandidate>> broadcastSmartConfig({
    required ProvisioningCredentials credentials,
    String? localIpv4,
    Duration timeout = const Duration(seconds: 40),
  });

  Future<void> stopSmartConfig();
}

