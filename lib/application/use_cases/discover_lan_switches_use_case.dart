import '../../core/result/result.dart';
import '../../domain/entities/switch_device.dart';
import '../../domain/repositories/i_device_vault_repository.dart';
import '../../domain/repositories/i_lan_switch_repository.dart';

/// Merges persisted vault switches (`deviceKey` secrets) with live mDNS
/// `_iot._tcp.local.` LAN discovery and `/zeroconf/info` polling.
final class DiscoverLanSwitchesUseCase {
  const DiscoverLanSwitchesUseCase({
    required ILanSwitchRepository lanRepository,
    required IDeviceVaultRepository vaultRepository,
  })  : _lanRepository = lanRepository,
        _vaultRepository = vaultRepository;

  final ILanSwitchRepository _lanRepository;
  final IDeviceVaultRepository _vaultRepository;

  Future<Result<List<SwitchDevice>>> execute({
    bool Function()? shouldAbort,
  }) async {
    final vaultRes = await _vaultRepository.loadSavedSwitches();
    if (shouldAbort != null && shouldAbort()) {
      return const Ok(<SwitchDevice>[]);
    }
    final savedList = vaultRes.valueOrNull ?? const <SwitchDevice>[];

    final byId = <String, SwitchDevice>{
      for (final d in savedList) d.deviceId: d.copyWith(onlineLan: false),
    };
    final knownKeys = <String, String>{
      for (final d in savedList)
        if (d.hasDeviceKey) d.deviceId: d.deviceKey,
    };

    final mdnsRes = await _lanRepository.discoverMdnsSwitches(
      knownKeysByDeviceId: knownKeys,
    );
    if (shouldAbort != null && shouldAbort()) {
      return const Ok(<SwitchDevice>[]);
    }

    if (mdnsRes case Ok(:final value)) {
      for (final live in value) {
        final existing = byId[live.deviceId];
        final merged = existing == null
            ? live.copyWith(onlineLan: true)
            : existing.copyWith(
                hostIp: live.hostIp,
                port: live.port,
                encryptedLan: live.encryptedLan,
                relayOn: live.relayOn,
                sequence: live.sequence,
                onlineLan: true,
              );
        byId[live.deviceId] = merged;
      }
    }

    // Refresh `/zeroconf/info` for reachable switches that have a known hostIp
    final refreshed = <SwitchDevice>[];
    for (final dev in byId.values) {
      if (shouldAbort != null && shouldAbort()) {
        return const Ok(<SwitchDevice>[]);
      }
      if (dev.hostIp.isNotEmpty) {
        final infoRes = await _lanRepository.fetchSwitchInfo(dev);
        if (shouldAbort != null && shouldAbort()) {
          return const Ok(<SwitchDevice>[]);
        }
        if (infoRes case Ok(:final value)) {
          await _vaultRepository.upsertSwitch(value);
          refreshed.add(value);
          continue;
        }
      }
      refreshed.add(dev);
    }

    refreshed.sort((a, b) {
      if (a.onlineLan != b.onlineLan) {
        return a.onlineLan ? -1 : 1;
      }
      return a.name.compareTo(b.name);
    });

    return Ok(refreshed);
  }
}

