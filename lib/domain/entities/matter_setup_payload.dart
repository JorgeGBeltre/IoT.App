enum OnboardingPayloadKind {
  deviceJsonQr,
  compatibleApQrUrl,
  nfcDeviceTag,
  wifiNetworkQr,
  matterSetupCode,
}

final class MatterSetupPayload {
  const MatterSetupPayload({
    required this.version,
    required this.vendorId,
    required this.productId,
    required this.commissioningFlow,
    required this.discoveryCapabilitiesMask,
    required this.discriminator,
    required this.setupPinCode,
  });

  final int version;
  final int vendorId;
  final int productId;
  final int commissioningFlow;
  final int discoveryCapabilitiesMask;
  final int discriminator;
  final int setupPinCode;

  bool get supportsSoftAp => (discoveryCapabilitiesMask & 0x01) != 0;
  bool get supportsBle => (discoveryCapabilitiesMask & 0x02) != 0;
  bool get supportsOnNetworkMdns => (discoveryCapabilitiesMask & 0x04) != 0;
}

final class OnboardingPayload {
  const OnboardingPayload({
    required this.kind,
    required this.rawValue,
    this.deviceId,
    this.softApSsid,
    this.model,
    this.uiid,
    this.deviceKey,
    this.wifiSsid,
    this.wifiPassword,
    this.nfcTagId,
    this.matterPayload,
  });

  final OnboardingPayloadKind kind;
  final String rawValue;
  final String? deviceId;
  final String? softApSsid;
  final String? model;
  final int? uiid;
  final String? deviceKey;
  final String? wifiSsid;
  final String? wifiPassword;
  final String? nfcTagId;
  final MatterSetupPayload? matterPayload;
}

