import '../../core/result/result.dart';
import '../entities/matter_setup_payload.dart';

abstract interface class IQrNfcRepository {
  /// Parses raw QR string or NFC NDEF text/URI into a typed [OnboardingPayload]
  /// (`deviceJsonQr`, `compatibleApQrUrl`, `nfcDeviceTag`, `wifiNetworkQr`, `matterSetupCode`).
  Result<OnboardingPayload> parsePayload(String rawPayload);

  /// Starts a single-shot NFC tag read session (NDEF URI or JSON).
  Future<Result<OnboardingPayload>> readSingleNfcTag({
    Duration timeout = const Duration(seconds: 15),
  });
}

