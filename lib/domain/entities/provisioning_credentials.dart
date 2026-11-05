/// Provisioning credentials sent to a smart device during onboarding
/// (supports Wi-Fi, cellular APN, hybrid Wi-Fi+APN, and direct `adopt_only` account binding).
/// Never include [password], [apnPassword], or [deviceKey] in `toString()` output.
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
    this.apnUser,
    this.apnPassword,
    this.emergencyPhone,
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
  final String? apnUser;
  final String? apnPassword;
  final String? emergencyPhone;
  final String? mqttHost;
  final int? mqttPort;
  final String? bindToken;

  Map<String, dynamic> toBleOrSoftApJson() {
    final map = <String, dynamic>{
      if (ssid.trim().isNotEmpty) ...<String, dynamic>{
        'ssid': ssid,
        'password': password,
      },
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
    if (apnUser != null && apnUser!.trim().isNotEmpty) {
      map['apn_user'] = apnUser!.trim();
    }
    if (apnPassword != null && apnPassword!.isNotEmpty) {
      map['apn_pass'] = apnPassword!;
    }
    if (emergencyPhone != null && emergencyPhone!.trim().isNotEmpty) {
      map['emergency_phone'] = emergencyPhone!.trim();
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
      'ProvisioningCredentials(ssid: $ssid, apn: ${apn ?? "none"}, bssid: ${bssid ?? "auto"}, secrets: [REDACTED])';
}

