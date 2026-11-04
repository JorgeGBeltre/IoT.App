import 'device_configuration_state.dart';

enum CandidateTransport {
  bleGatt,
  softAp,
  smartConfigAck,
  mdnsLan,
  qrOrNfc,
}

final class DiscoveredCandidate {
  const DiscoveredCandidate({
    required this.id,
    required this.displayName,
    required this.transport,
    this.rssi,
    this.serviceUuid,
    this.model,
    this.firmwareVersion,
    this.macOrBssid,
    this.ipAddress,
    this.port,
    this.inspection,
  });

  final String id;
  final String displayName;
  final CandidateTransport transport;
  final int? rssi;
  final String? serviceUuid;
  final String? model;
  final String? firmwareVersion;
  final String? macOrBssid;
  final String? ipAddress;
  final int? port;
  final DeviceStateInspection? inspection;

  DiscoveredCandidate copyWith({
    String? id,
    String? displayName,
    CandidateTransport? transport,
    int? rssi,
    String? serviceUuid,
    String? model,
    String? firmwareVersion,
    String? macOrBssid,
    String? ipAddress,
    int? port,
    DeviceStateInspection? inspection,
  }) {
    return DiscoveredCandidate(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      transport: transport ?? this.transport,
      rssi: rssi ?? this.rssi,
      serviceUuid: serviceUuid ?? this.serviceUuid,
      model: model ?? this.model,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      macOrBssid: macOrBssid ?? this.macOrBssid,
      ipAddress: ipAddress ?? this.ipAddress,
      port: port ?? this.port,
      inspection: inspection ?? this.inspection,
    );
  }
}
