import '../../core/result/result.dart';
import '../entities/device_configuration_state.dart';
import '../entities/discovered_candidate.dart';
import '../entities/platform_device.dart';
import '../entities/wifi_network_entities.dart';

export '../../core/errors/app_failure.dart' show AlreadyBoundFailure;

/// Standardized 11-state commercial onboarding lifecycle (`plan.md` §6.3 & §13.11)
/// plus `idle` before an attempt starts.
enum OnboardingVisualStage {
  idle,
  searching,
  deviceFound,
  connecting,
  configuringWifi,
  sendingCredentials,
  awaitingConnection,
  registeringDevice,
  deviceAdded,
  pairingError,
  timeout,
  alreadyBound,
}

/// Supported standardized provisioning methods (`PROVISIONING-STANDARDIZATION.md`).
enum ProvisioningMethodId {
  bleQuickPair,
  wifiHotspot,
  smartConfigBroadcast,
  localNetworkSync,
  manualClaimCode,
}

/// Input context passed to an [IProvisioningStrategy] execution.
/// Never persist [wifiPassword] or [cellularApnPassword] after the session finishes.
final class ProvisioningRequestContext {
  const ProvisioningRequestContext({
    required this.method,
    this.wifiSsid = '',
    this.wifiPassword = '',
    this.wifiSecurityType,
    this.wifiBssid,
    this.isHiddenWifi = false,
    this.customDeviceName,
    this.roomName,
    this.targetCandidate,
    this.hotspotSsid,
    this.hotspotPassword = '',
    this.hotspotSecurityType,
    this.manualHost,
    this.manualDeviceId,
    this.claimCode,
    this.cellularApn,
    this.cellularApnUser,
    this.cellularApnPassword,
    this.emergencyPhone,
    this.credentialMode,
    this.deviceFamily,
  });

  final ProvisioningMethodId method;
  final String wifiSsid;
  final String wifiPassword;
  final WifiSecurityType? wifiSecurityType;
  final String? wifiBssid;
  final bool isHiddenWifi;
  final String? customDeviceName;
  final String? roomName;
  final DiscoveredCandidate? targetCandidate;
  final String? hotspotSsid;
  final String hotspotPassword;
  final WifiSecurityType? hotspotSecurityType;
  final String? manualHost;
  final String? manualDeviceId;
  final String? claimCode;
  final String? cellularApn;
  final String? cellularApnUser;
  final String? cellularApnPassword;
  final String? emergencyPhone;
  final DeviceCredentialMode? credentialMode;
  final DeviceFamilyId? deviceFamily;

  @override
  String toString() =>
      'ProvisioningRequestContext(method: $method, mode: ${credentialMode?.wireValue ?? "auto"}, ssid: $wifiSsid, apn: ${cellularApn ?? "none"}, secrets: [REDACTED])';
}

/// Standardized outcome returned by [IProvisioningStrategy] / `ProvisioningManager`.
final class ProvisioningOutcome {
  const ProvisioningOutcome({
    required this.device,
    required this.method,
    required this.verifiedOnline,
  });

  final PlatformDevice device;
  final ProvisioningMethodId method;
  final bool verifiedOnline;
}

typedef OnboardingStageCallback = void Function(
  OnboardingVisualStage stage, {
  DiscoveredCandidate? candidate,
});

/// Strategy port unifying BLE (Schema A/B/0xFFF0/0xBBB0), SoftAP (`192.168.4.1` & `10.10.7.1`),
/// SmartConfig, Local Network Discovery, and Claim Code / Cellular onboarding.
abstract interface class IProvisioningStrategy {
  ProvisioningMethodId get methodId;

  bool get isSupportedOnCurrentPlatform;

  Future<Result<List<DiscoveredCandidate>>> discoverCandidates({
    Duration timeout = const Duration(seconds: 6),
  });

  Future<Result<DiscoveredCandidate>> transferCredentials({
    required ProvisioningRequestContext context,
    required Map<String, dynamic> transportBundle,
    required OnboardingStageCallback onStageChanged,
  });

  Future<void> cancel();
}
