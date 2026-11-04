/// Unified 25-state provisioning state machine (Section 8) enforcing explicit
/// preconditions, timeouts, and recovery actions across all pairing methods.
enum ProvisioningMachineState {
  idle,
  discovering,
  deviceIdentified,
  checkingConfiguration,
  unconfigured,
  configured,
  quickPairing,
  methodSelection,
  recoveryReconfiguration,
  provisioning,
  waitingForDevice,
  verifyingConnection,
  registering,
  completed,

  // Explicit guard, failure, and recovery states
  permissionRequired,
  bluetoothDisabled,
  wifiDisabled,
  deviceNotFound,
  connectionLost,
  invalidCredentials,
  provisioningTimeout,
  deviceRejectedCredentials,
  backendRegistrationFailed,
  cancelled,
  recoveryRequired;

  bool get isTerminalOrActionRequired => switch (this) {
        ProvisioningMachineState.idle ||
        ProvisioningMachineState.quickPairing ||
        ProvisioningMachineState.methodSelection ||
        ProvisioningMachineState.recoveryReconfiguration ||
        ProvisioningMachineState.completed ||
        ProvisioningMachineState.permissionRequired ||
        ProvisioningMachineState.bluetoothDisabled ||
        ProvisioningMachineState.wifiDisabled ||
        ProvisioningMachineState.deviceNotFound ||
        ProvisioningMachineState.connectionLost ||
        ProvisioningMachineState.invalidCredentials ||
        ProvisioningMachineState.provisioningTimeout ||
        ProvisioningMachineState.deviceRejectedCredentials ||
        ProvisioningMachineState.backendRegistrationFailed ||
        ProvisioningMachineState.cancelled ||
        ProvisioningMachineState.recoveryRequired =>
          true,
        _ => false,
      };

  bool get isActiveTransfer => switch (this) {
        ProvisioningMachineState.provisioning ||
        ProvisioningMachineState.waitingForDevice ||
        ProvisioningMachineState.verifyingConnection ||
        ProvisioningMachineState.registering =>
          true,
        _ => false,
      };

  bool get isErrorState => switch (this) {
        ProvisioningMachineState.permissionRequired ||
        ProvisioningMachineState.bluetoothDisabled ||
        ProvisioningMachineState.wifiDisabled ||
        ProvisioningMachineState.deviceNotFound ||
        ProvisioningMachineState.connectionLost ||
        ProvisioningMachineState.invalidCredentials ||
        ProvisioningMachineState.provisioningTimeout ||
        ProvisioningMachineState.deviceRejectedCredentials ||
        ProvisioningMachineState.backendRegistrationFailed ||
        ProvisioningMachineState.recoveryRequired =>
          true,
        _ => false,
      };
}

