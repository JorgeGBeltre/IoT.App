import '../../core/result/result.dart';
import '../entities/device_configuration_state.dart';
import '../entities/discovered_candidate.dart';
import '../entities/provisioning_credentials.dart';

abstract interface class IBleProvisioningRepository {
  /// Scans for nearby devices advertising supported BLE provisioning profiles:
  /// - Schema A (`12345678-1234-1234-1234-123456789abc`)
  /// - Schema B (`4fafc201-1fb5-459e-8fcc-c5c9c331914b`)
  /// - Compact BLE profiles (`0xFFF0`, `0xBBB0`, `0xFE07`, `0xFFF6`)
  Future<Result<List<DiscoveredCandidate>>> scanProvisionableDevices({
    Duration timeout = const Duration(seconds: 6),
  });

  /// Connects to [candidate], reads its identity characteristic (`CHAR_TX_UUID`
  /// when available), writes [credentials] to `CHAR_UUID`, and returns the
  /// confirmed deviceId / model metadata.
  Future<Result<DiscoveredCandidate>> provisionOverBleGatt({
    required DiscoveredCandidate candidate,
    required ProvisioningCredentials credentials,
  });

  Future<void> stopScan();
}

/// Optional capability implemented by BLE repositories that can explicitly query
/// a candidate device's verifiable NVS/radio configuration state (`0014` JSON).
abstract interface class IBleConfigurationInspector {
  Future<Result<DeviceStateInspection>> inspectCandidateConfiguration(
    DiscoveredCandidate candidate,
  );
}


