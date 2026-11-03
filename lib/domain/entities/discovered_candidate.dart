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
}

