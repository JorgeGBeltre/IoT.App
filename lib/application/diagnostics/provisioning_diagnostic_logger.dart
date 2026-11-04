import 'package:flutter/foundation.dart';

import '../../core/errors/app_failure.dart';
import '../../domain/entities/provisioning_machine_state.dart';

/// Single redacted diagnostic log entry for provisioning auditing.
final class ProvisioningDiagnosticEntry {
  const ProvisioningDiagnosticEntry({
    required this.timestamp,
    required this.stage,
    required this.message,
    this.isError = false,
    this.reason,
    this.recoveryAction,
  });

  final DateTime timestamp;
  final ProvisioningMachineState stage;
  final String message;
  final bool isError;
  final String? reason;
  final String? recoveryAction;

  String toFormattedLine() {
    final safeMsg = AppFailure.redact(message);
    if (!isError) {
      return '[Provisioning] $safeMsg';
    }
    final safeReason = reason != null ? AppFailure.redact(reason!) : 'unknown';
    final safeRecovery =
        recoveryAction != null ? AppFailure.redact(recoveryAction!) : '';
    return '[Provisioning] ERROR (${stage.name}): $safeMsg | reason=$safeReason'
        '${safeRecovery.isNotEmpty ? ' | recovery=$safeRecovery' : ''}';
  }
}

/// Structured, secret-redacted diagnostic logger for all provisioning stages.
/// Never logs passwords, tokens, API keys, or claim secrets.
final class ProvisioningDiagnosticLogger {
  ProvisioningDiagnosticLogger({this.maxEntries = 150, this.printToDebug = true});

  final int maxEntries;
  final bool printToDebug;
  final List<ProvisioningDiagnosticEntry> _entries =
      <ProvisioningDiagnosticEntry>[];

  List<ProvisioningDiagnosticEntry> get entries =>
      List<ProvisioningDiagnosticEntry>.unmodifiable(_entries);

  void info(ProvisioningMachineState stage, String message) {
    final entry = ProvisioningDiagnosticEntry(
      timestamp: DateTime.now(),
      stage: stage,
      message: AppFailure.redact(message),
    );
    _append(entry);
  }

  void error(
    ProvisioningMachineState stage,
    String message, {
    required String reason,
    required String recoveryAction,
  }) {
    final entry = ProvisioningDiagnosticEntry(
      timestamp: DateTime.now(),
      stage: stage,
      message: AppFailure.redact(message),
      isError: true,
      reason: AppFailure.redact(reason),
      recoveryAction: AppFailure.redact(recoveryAction),
    );
    _append(entry);
  }

  void clear() => _entries.clear();

  void _append(ProvisioningDiagnosticEntry entry) {
    _entries.add(entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
    if (printToDebug) {
      debugPrint(entry.toFormattedLine());
    }
  }
}

