import '../../core/result/result.dart';
import '../../domain/entities/matter_setup_payload.dart';
import '../../domain/repositories/i_qr_nfc_repository.dart';

final class ParseOnboardingPayloadUseCase {
  const ParseOnboardingPayloadUseCase(this._repository);

  final IQrNfcRepository _repository;

  Result<OnboardingPayload> parseRaw(String rawCode) {
    return _repository.parsePayload(rawCode);
  }

  Future<Result<OnboardingPayload>> scanNfcTag() {
    return _repository.readSingleNfcTag();
  }
}

