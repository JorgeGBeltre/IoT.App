import '../../core/result/result.dart';
import '../entities/switch_device.dart';

abstract interface class ILanSwitchRepository {
  /// Discovers switches advertising `_iot._tcp.local.` on the local LAN,
  /// merging TXT state (`id`, `seq`, `encrypt`, `iv`, `data1..data4`) with
  /// known `deviceKey` secrets from [knownKeysByDeviceId].
  Future<Result<List<SwitchDevice>>> discoverMdnsSwitches({
    required Map<String, String> knownKeysByDeviceId,
    Duration timeout = const Duration(seconds: 4),
  });

  /// Queries `POST /zeroconf/info` and `POST /zeroconf/signal_strength` to refresh
  /// full relay, startup, pulse, LED, RSSI, and CSE7766 power telemetry.
  Future<Result<SwitchDevice>> fetchSwitchInfo(SwitchDevice device);

  /// Actuates single or multi-outlet relay (`POST /zeroconf/switch` or `/zeroconf/switches`).
  Future<Result<SwitchDevice>> setRelayState(
    SwitchDevice device, {
    required bool turnOn,
    int? channel,
    bool allChannels = false,
  });

  /// Updates power-on behavior (`POST /zeroconf/startup`: `off | on | stay`).
  Future<Result<SwitchDevice>> setStartupMode(SwitchDevice device, StartupMode mode);

  /// Updates inching/auto-off (`POST /zeroconf/pulse`).
  Future<Result<SwitchDevice>> setPulseConfig(SwitchDevice device, PulseConfig config);

  /// Updates Wi-Fi status LED (`POST /zeroconf/sled`).
  Future<Result<SwitchDevice>> setStatusLed(SwitchDevice device, {required bool enabled});

  /// Programs up to 8 autonomous UTC scheduled timers (`POST /zeroconf/timers`).
  Future<Result<SwitchDevice>> setTimers(SwitchDevice device, List<ScheduledTimer> timers);

  /// Updates stored Wi-Fi SSID/password (`POST /zeroconf/wifi`).
  Future<Result<void>> updateSwitchWifi(
    SwitchDevice device, {
    required String ssid,
    required String password,
  });

  /// Unlocks OTA (`POST /zeroconf/ota_unlock`) and triggers verified firmware flash
  /// (`POST /zeroconf/ota_flash` with `sha256`).
  Future<Result<void>> triggerVerifiedLocalOta(
    SwitchDevice device, {
    required Uri firmwareUrl,
    required String sha256Hex,
  });
}

