enum ProvisioningStage {
  idle,
  validatingInput,
  scanningBle,
  connectingBle,
  broadcastingSmartConfig,
  connectingSoftAp,
  readingDeviceIdentity,
  sendingCredentials,
  playingSoundWave,
  restoringHomeWifi,
  awaitingLanMdns,
  completed,
  failedRecommendCompatibleAp,
  failed,
}

final class ProvisioningProgress {
  const ProvisioningProgress({
    required this.stage,
    required this.message,
    required this.progressFraction,
    this.deviceId,
    this.assignedIp,
    this.model,
    this.firmwareVersion,
  });

  static const ProvisioningProgress initial = ProvisioningProgress(
    stage: ProvisioningStage.idle,
    message: 'Ready to start device provisioning.',
    progressFraction: 0.0,
  );

  final ProvisioningStage stage;
  final String message;
  final double progressFraction;
  final String? deviceId;
  final String? assignedIp;
  final String? model;
  final String? firmwareVersion;

  bool get isCompleted => stage == ProvisioningStage.completed;

  bool get isRunning => switch (stage) {
        ProvisioningStage.idle ||
        ProvisioningStage.completed ||
        ProvisioningStage.failedRecommendCompatibleAp ||
        ProvisioningStage.failed =>
          false,
        _ => true,
      };
}

