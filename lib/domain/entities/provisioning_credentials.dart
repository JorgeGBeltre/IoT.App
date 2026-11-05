/// Provisioning credentials sent to a smart switch during onboarding.
/// Never include [password] or [deviceKey] in `toString()` output.
final class ProvisioningCredentials {
  const ProvisioningCredentials({
    required this.ssid,
    required this.password,
    required this.deviceKey,
    required this.selfApiKey,
    this.bssid,
    this.serverName = 'iot.local',
    this.serverPort = 8080,
    this.apn,
    this.mqttHost,
    this.mqttPort,
    this.bindToken,
  });

  final String ssid;
  final String password;
  final String deviceKey;
  final String selfApiKey;
  final String? bssid;
  final String serverName;
  final int serverPort;
  final String? apn;
  final String? mqttHost;
  final int? mqttPort;
  final String? bindToken;

  Map<String, dynamic> toBleOrSoftApJson() {
    final map = <String, dynamic>{
      'ssid': ssid,
      'password': password,
      'devicekey': deviceKey,
      'apikey': selfApiKey,
      'serverName': serverName,
      'port': serverPort,
    };
    if (bindToken != null && bindToken!.trim().isNotEmpty) {
      map['bind_token'] = bindToken!.trim();
    }
    if (apn != null && apn!.trim().isNotEmpty) {
      map['apn'] = apn!.trim();
    }
    if (mqttHost != null && mqttHost!.trim().isNotEmpty) {
      map['mqttHost'] = mqttHost!.trim();
      if (mqttPort != null) {
        map['mqttPort'] = mqttPort;
      }
    }
    return map;
  }

  @override
  String toString() =>
      'ProvisioningCredentials(ssid: $ssid, bssid: ${bssid ?? "auto"}, secrets: [REDACTED])';
}

