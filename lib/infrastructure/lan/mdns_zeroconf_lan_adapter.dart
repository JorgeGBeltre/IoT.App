import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:multicast_dns/multicast_dns.dart';

import '../../core/crypto/zeroconf_crypto.dart';
import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/device_configuration_state.dart';
import '../../domain/entities/discovered_candidate.dart';
import '../../domain/entities/switch_device.dart';
import '../../domain/repositories/i_lan_switch_repository.dart';
import '../../presentation/l10n/presentation_labels.dart';
import '../wifi/native_wifi_scanner_adapter.dart';

/// Implements mDNS (`_iot._tcp.local`) + UDP `:48899` (`IOT_DISCOVER`) local
/// network discovery, broker configuration injection (`/zeroconf/config`), and
/// encrypted LAN switch control.
final class MdnsZeroconfLanAdapter implements ILanSwitchRepository {
  MdnsZeroconfLanAdapter({
    http.Client? httpClient,
    IWifiScannerService? wifiScanner,
  })  : _http = httpClient ?? http.Client(),
        _wifiScanner = wifiScanner ?? NativeWifiScannerAdapter();

  static const String iotLanMdnsService = '_iot._tcp.local';
  static const int udpDiscoveryPort = 48899;

  final http.Client _http;
  final IWifiScannerService _wifiScanner;
  final Map<String, DeviceStateInspection> _latestInspectionsById =
      <String, DeviceStateInspection>{};
  final Map<String, Map<String, dynamic>> _latestUdpPayloadsById =
      <String, Map<String, dynamic>>{};

  DeviceStateInspection? lastInspectionFor(String deviceId) =>
      _latestInspectionsById[deviceId];

  /// Fast UDP `:48899` `"IOT_DISCOVER"` broadcast probe so devices on routers
  /// that block multicast mDNS (`224.0.0.251`) are still discovered with full
  /// `config_state` metadata.
  Future<List<DiscoveredCandidate>> probeUdpLanDevices({
    Duration timeout = const Duration(milliseconds: 750),
  }) async {
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
      return const <DiscoveredCandidate>[];
    }

    final found = <String, DiscoveredCandidate>{};
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      final probeBytes = utf8.encode('IOT_DISCOVER');
      socket.send(probeBytes, InternetAddress('255.255.255.255'), udpDiscoveryPort);

      final env = await _wifiScanner.getEnvironment();
      final localIp = env.currentIpv4;
      if (localIp != null && localIp.contains('.')) {
        final parts = localIp.split('.');
        if (parts.length == 4) {
          socket.send(
            probeBytes,
            InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'),
            udpDiscoveryPort,
          );
        }
      }

      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = socket?.receive();
        if (dg == null || dg.data.isEmpty) return;
        final map = _tryDecodeMap(utf8.decode(dg.data, allowMalformed: true));
        if (map == null) return;
        final id = (map['chip_id'] ?? map['device_id'] ?? map['deviceid'] ?? '')
            .toString()
            .trim();
        if (id.isEmpty) return;
        final ip = (map['ip']?.toString().trim().isNotEmpty == true)
            ? map['ip'].toString().trim()
            : dg.address.address;
        final port = (map['port'] is num)
            ? (map['port'] as num).toInt()
            : int.tryParse('${map['port'] ?? 8081}') ?? 8081;
        final model =
            (map['device_type'] ?? map['model'] ?? 'Relay-Wifi').toString();
        final inspection = DeviceStateInspection.fromPayloadMap(
          map,
          fallbackModel: model,
        );
        _latestInspectionsById[id] = inspection;
        _latestUdpPayloadsById[id] = map;
        found[id] = DiscoveredCandidate(
          id: id,
          displayName: PresentationLabels.sanitizeCandidateName(model, id),
          transport: CandidateTransport.mdnsLan,
          ipAddress: ip,
          port: port,
          macOrBssid: map['mac']?.toString(),
          model: model,
          firmwareVersion: map['version']?.toString(),
          inspection: inspection,
        );
      });

      await Future<void>.delayed(timeout);
    } catch (_) {
    } finally {
      try {
        socket?.close();
      } catch (_) {}
    }

    return found.values.toList(growable: false);
  }

  /// Injects cloud broker credentials (`mqtt_broker`, `mqtt_port`, `apikey`,
  /// `devicekey`, `bind_token`) into a device already associated with the LAN
  /// (e.g. immediately after SmartConfig Wi-Fi association or LAN adoption).
  Future<Result<void>> pushBrokerConfigToLanDevice({
    required String hostIp,
    int port = 8081,
    required String deviceId,
    String currentDeviceKey = '',
    String selfApiKey = '',
    required Map<String, dynamic> configPayload,
  }) async {
    final target = SwitchDevice(
      deviceId: deviceId,
      name: deviceId,
      hostIp: hostIp,
      port: port,
      deviceKey: currentDeviceKey,
      selfApiKey: selfApiKey,
      encryptedLan: currentDeviceKey.isNotEmpty,
    );
    final res = await _postZeroconf(
      device: target,
      endpoint: '/zeroconf/config',
      innerPayload: configPayload,
      timeout: const Duration(seconds: 6),
    );
    return res.fold(
      onOk: (_) => const Ok(null),
      onErr: Err.new,
    );
  }

  @override
  Future<Result<List<SwitchDevice>>> discoverMdnsSwitches({
    required Map<String, String> knownKeysByDeviceId,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final client = MDnsClient(
      rawDatagramSocketFactory: (
        dynamic host,
        int port, {
        bool? reuseAddress,
        bool? reusePort,
        int? ttl,
      }) {
        final allowReusePort =
            !kIsWeb && (Platform.isMacOS || Platform.isIOS) && (reusePort ?? false);
        return RawDatagramSocket.bind(
          host,
          port,
          reuseAddress: reuseAddress ?? true,
          reusePort: allowReusePort,
          ttl: ttl ?? 255,
        );
      },
    );
    final discovered = <String, SwitchDevice>{};

    await _wifiScanner.acquireMulticastLock();

    try {
      // Run fast UDP :48899 probe in parallel with mDNS PTR lookup
      final udpFuture = probeUdpLanDevices(
        timeout: timeout < const Duration(milliseconds: 900)
            ? timeout
            : const Duration(milliseconds: 800),
      );

      try {
        await client.start();

        await for (final PtrResourceRecord ptr in client
            .lookup<PtrResourceRecord>(
              ResourceRecordQuery.serverPointer(iotLanMdnsService),
            )
            .timeout(timeout, onTimeout: (sink) => sink.close())) {
          String? hostIp;
          var port = 8081;
          final txtMap = <String, String>{};

          await for (final SrvResourceRecord srv
              in client.lookup<SrvResourceRecord>(
            ResourceRecordQuery.service(ptr.domainName),
          )) {
            port = srv.port;
            await for (final IPAddressResourceRecord ipRec
                in client.lookup<IPAddressResourceRecord>(
              ResourceRecordQuery.addressIPv4(srv.target),
            )) {
              hostIp = ipRec.address.address;
              break;
            }
            break;
          }

          await for (final TxtResourceRecord txt
              in client.lookup<TxtResourceRecord>(
            ResourceRecordQuery.text(ptr.domainName),
          )) {
            for (final line in txt.text.split('\n')) {
              final eq = line.indexOf('=');
              if (eq > 0) {
                txtMap[line.substring(0, eq).trim()] =
                    line.substring(eq + 1).trim();
              }
            }
            break;
          }

          if (hostIp == null || hostIp.isEmpty || !_isPrivateLanHost(hostIp)) {
            continue;
          }

          final id = txtMap['id'] ?? _extractIdFromPtr(ptr.domainName);
          if (id == null || id.isEmpty) continue;

          final encrypted = txtMap['encrypt'] == 'true';
          final seq = int.tryParse(txtMap['seq'] ?? '0') ?? 0;
          final rawData =
              '${txtMap['data1'] ?? ''}${txtMap['data2'] ?? ''}${txtMap['data3'] ?? ''}${txtMap['data4'] ?? ''}';
          final knownKey = knownKeysByDeviceId[id] ?? '';

          Map<String, dynamic>? stateJson;
          if (rawData.isNotEmpty) {
            if (encrypted && knownKey.isNotEmpty && txtMap['iv'] != null) {
              final dec = ZeroconfCrypto.decryptZeroconfPayload(
                deviceKey: knownKey,
                ivBase64: txtMap['iv']!,
                dataBase64: rawData,
              );
              if (dec case Ok(:final value)) {
                stateJson = _tryDecodeMap(value);
              }
            } else if (!encrypted && knownKey.isEmpty) {
              stateJson = _tryDecodeMap(rawData);
            }
          }

          // Security: never let unauthenticated mDNS advertisements overwrite or bind
          // `hostIp:port` for an already keyed device unless ciphertext decrypted with `knownKey`.
          if (knownKey.isNotEmpty && (!encrypted || stateJson == null)) {
            continue;
          }

          if (stateJson != null) {
            _latestInspectionsById[id] = DeviceStateInspection.fromPayloadMap(
              stateJson,
              fallbackModel: txtMap['type'] ?? 'Relay-Wifi',
            );
          }

          final baseDevice = SwitchDevice(
            deviceId: id,
            name: 'Switch ${id.substring(id.length >= 4 ? id.length - 4 : 0)}',
            hostIp: hostIp,
            port: port,
            model: txtMap['type'] ?? 'Smart Switch',
            deviceKey: knownKey,
            encryptedLan: encrypted,
            sequence: seq,
            onlineLan: true,
          );

          discovered[id] = stateJson != null
              ? _applyInfoJson(baseDevice, stateJson)
              : baseDevice;
        }
      } catch (e) {
        final udpCandidates = await udpFuture;
        if (udpCandidates.isEmpty && discovered.isEmpty) {
          return Err(TransportFailure('mDNS LAN discovery error: $e'));
        }
      }

      final udpCandidates = await udpFuture;
      for (final c in udpCandidates) {
        if (discovered.containsKey(c.id)) continue;
        final candidateIp = (c.ipAddress ?? '').trim();
        if (candidateIp.isEmpty || !_isPrivateLanHost(candidateIp)) continue;

        final knownKey = knownKeysByDeviceId[c.id] ?? '';
        final base = SwitchDevice(
          deviceId: c.id,
          name: c.displayName,
          hostIp: candidateIp,
          port: c.port ?? 8081,
          model: c.model ?? 'Relay-Wifi',
          channelCount: c.inspection?.channelCount ?? 1,
          firmwareVersion: c.firmwareVersion ?? '0.0.9',
          deviceKey: knownKey,
          encryptedLan: knownKey.isNotEmpty,
          onlineLan: true,
        );

        if (knownKey.isNotEmpty) {
          // Verify paired device identity over authenticated Zeroconf before trusting UDP IP:port.
          final verified = await fetchSwitchInfo(base);
          if (verified case Ok(:final value)) {
            discovered[c.id] = value;
          }
          continue;
        }

        final udpMap = _latestUdpPayloadsById[c.id];
        discovered[c.id] = udpMap != null ? _applyInfoJson(base, udpMap) : base;
      }

      return Ok(discovered.values.toList());
    } finally {
      client.stop();
      await _wifiScanner.releaseMulticastLock();
    }
  }

  @override
  Future<Result<SwitchDevice>> fetchSwitchInfo(SwitchDevice device) async {
    final infoRes = await _postZeroconf(
      device: device,
      endpoint: '/zeroconf/info',
      innerPayload: const <String, dynamic>{},
    );

    return infoRes.fold(
      onOk: (dataMap) {
        _latestInspectionsById[device.deviceId] =
            DeviceStateInspection.fromPayloadMap(
          dataMap,
          fallbackModel: device.model,
        );
        final updated =
            _applyInfoJson(device.copyWith(onlineLan: true), dataMap);
        return Ok(updated);
      },
      onErr: Err.new,
    );
  }

  @override
  Future<Result<SwitchDevice>> setRelayState(
    SwitchDevice device, {
    required bool turnOn,
    int? channel,
    bool allChannels = false,
  }) async {
    final targetState = turnOn ? 'on' : 'off';
    final effectiveChannels = device.channelCount < 1 ? 1 : device.channelCount;
    final useMultiEndpoint =
        allChannels || effectiveChannels > 1 || (channel != null && channel > 1);

    final Map<String, dynamic> payload;
    if (allChannels && effectiveChannels > 1) {
      payload = <String, dynamic>{
        'switches': List<Map<String, dynamic>>.generate(
          effectiveChannels,
          (idx) => <String, dynamic>{'outlet': idx, 'switch': targetState},
        ),
      };
    } else if (useMultiEndpoint) {
      final targetCh = (channel ?? 1).clamp(1, 16);
      payload = <String, dynamic>{
        'switches': <Map<String, dynamic>>[
          <String, dynamic>{'outlet': targetCh - 1, 'switch': targetState},
        ],
      };
    } else {
      payload = <String, dynamic>{'switch': targetState};
    }

    final res = await _postZeroconf(
      device: device,
      endpoint: useMultiEndpoint ? '/zeroconf/switches' : '/zeroconf/switch',
      innerPayload: payload,
      timeout: const Duration(milliseconds: 1800),
    );
    return res.fold(
      onOk: (respData) {
        final nextDev = allChannels
            ? device.withAllChannelsState(turnOn)
            : device.withChannelState(channel ?? 1, turnOn);
        final applied = respData.isNotEmpty
            ? _applyInfoJson(nextDev, respData)
            : nextDev;
        return Ok(
          applied.copyWith(
            sequence: device.sequence + 1,
            stateVersion: applied.stateVersion > device.stateVersion
                ? applied.stateVersion
                : (device.stateVersion + 1),
            onlineLan: true,
          ),
        );
      },
      onErr: Err.new,
    );
  }

  @override
  Future<Result<SwitchDevice>> setStartupMode(
    SwitchDevice device,
    StartupMode mode,
  ) async {
    final res = await _postZeroconf(
      device: device,
      endpoint: '/zeroconf/startup',
      innerPayload: <String, dynamic>{'startup': mode.wireValue},
    );
    return res.fold(
      onOk: (_) => Ok(device.copyWith(startupMode: mode, onlineLan: true)),
      onErr: Err.new,
    );
  }

  @override
  Future<Result<SwitchDevice>> setPulseConfig(
    SwitchDevice device,
    PulseConfig config,
  ) async {
    final res = await _postZeroconf(
      device: device,
      endpoint: '/zeroconf/pulse',
      innerPayload: <String, dynamic>{
        'pulse': config.enabled ? 'on' : 'off',
        'pulseWidth': config.widthMs,
      },
    );
    return res.fold(
      onOk: (_) => Ok(device.copyWith(pulse: config, onlineLan: true)),
      onErr: Err.new,
    );
  }

  @override
  Future<Result<SwitchDevice>> setStatusLed(
    SwitchDevice device, {
    required bool enabled,
  }) async {
    final res = await _postZeroconf(
      device: device,
      endpoint: '/zeroconf/sled',
      innerPayload: <String, dynamic>{'sledOnline': enabled ? 'on' : 'off'},
    );
    return res.fold(
      onOk: (_) => Ok(device.copyWith(sledOnline: enabled, onlineLan: true)),
      onErr: Err.new,
    );
  }

  @override
  Future<Result<SwitchDevice>> setTimers(
    SwitchDevice device,
    List<ScheduledTimer> timers,
  ) async {
    final res = await _postZeroconf(
      device: device,
      endpoint: '/zeroconf/timers',
      innerPayload: <String, dynamic>{
        'timers': timers.map((t) => t.toZeroconfJson()).toList(),
      },
    );
    return res.fold(
      onOk: (_) => Ok(device.copyWith(timers: timers, onlineLan: true)),
      onErr: Err.new,
    );
  }

  @override
  Future<Result<void>> updateSwitchWifi(
    SwitchDevice device, {
    required String ssid,
    required String password,
  }) async {
    final res = await _postZeroconf(
      device: device,
      endpoint: '/zeroconf/wifi',
      innerPayload: <String, dynamic>{
        'ssid': ssid,
        'password': password,
      },
    );
    return res.fold(
      onOk: (_) => const Ok(null),
      onErr: Err.new,
    );
  }

  @override
  Future<Result<void>> triggerVerifiedLocalOta(
    SwitchDevice device, {
    required Uri firmwareUrl,
    required String sha256Hex,
  }) async {
    final unlockRes = await _postZeroconf(
      device: device,
      endpoint: '/zeroconf/ota_unlock',
      innerPayload: const <String, dynamic>{},
    );
    if (unlockRes case Err(:final failure)) {
      return Err(failure);
    }

    final flashRes = await _postZeroconf(
      device: device,
      endpoint: '/zeroconf/ota_flash',
      innerPayload: <String, dynamic>{
        'downloadUrl': firmwareUrl.toString(),
        'url': firmwareUrl.toString(),
        'sha256sum': sha256Hex,
        'sha256': sha256Hex,
      },
      timeout: const Duration(seconds: 25),
    );

    return flashRes.fold(
      onOk: (_) => const Ok(null),
      onErr: Err.new,
    );
  }

  Future<Result<Map<String, dynamic>>> _postZeroconf({
    required SwitchDevice device,
    required String endpoint,
    required Map<String, dynamic> innerPayload,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (device.hostIp.trim().isEmpty) {
      return const Err(
        TransportFailure(
          'Switch LAN IP address is unknown — run LAN discovery first.',
        ),
      );
    }

    final sequenceStr = DateTime.now().millisecondsSinceEpoch.toString();
    final innerJsonStr = jsonEncode(innerPayload);
    final useEncryption =
        device.hasDeviceKey && (device.encryptedLan || device.hasDeviceKey);

    const redactedSelfApiKey = '00000000-0000-0000-0000-000000000000';
    Map<String, dynamic> requestEnvelope;
    if (useEncryption) {
      final ivB64 = ZeroconfCrypto.generateRandomIvBase64();
      final encRes = ZeroconfCrypto.encryptZeroconfPayload(
        deviceKey: device.deviceKey,
        ivBase64: ivB64,
        plainJson: innerJsonStr,
      );
      if (encRes case Err(:final failure)) {
        return Err(failure);
      }
      final cipherB64 = encRes.valueOrNull!;
      final sigHex = ZeroconfCrypto.computeZeroconfSigHex(
        deviceKey: device.deviceKey,
        endpointPath: endpoint,
        sequence: sequenceStr,
        ivBase64: ivB64,
        dataBase64: cipherB64,
      );
      requestEnvelope = <String, dynamic>{
        'sequence': sequenceStr,
        'deviceid': device.deviceId,
        'selfApikey': redactedSelfApiKey,
        'iv': ivB64,
        'encrypt': true,
        'data': cipherB64,
        'sig': sigHex,
      };
    } else {
      requestEnvelope = <String, dynamic>{
        'sequence': sequenceStr,
        'deviceid': device.deviceId,
        'selfApikey': redactedSelfApiKey,
        'encrypt': false,
        'data': innerPayload,
      };
    }

    if (!_isPrivateLanHost(device.hostIp)) {
      return Err(
        ValidationFailure(
          'Refusing cleartext Zeroconf HTTP to non-local host: ${device.hostIp}.',
        ),
      );
    }

    try {
      final uri = Uri.http('${device.hostIp}:${device.port}', endpoint);
      final response = await _http
          .post(
            uri,
            headers: const <String, String>{
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: jsonEncode(requestEnvelope),
          )
          .timeout(timeout);

      if (response.statusCode != 200) {
        return Err(
          TransportFailure('POST $endpoint returned HTTP ${response.statusCode}.'),
        );
      }

      final respMap = _tryDecodeMap(response.body);
      if (respMap == null) {
        return const Err(
          TransportFailure('Malformed JSON response from switch.'),
        );
      }

      final errCode = respMap['error'];
      if (errCode != null && errCode != 0) {
        return Err(
          TransportFailure(
            'Switch returned Zeroconf error=$errCode on $endpoint (verify deviceKey if error=401/400).',
          ),
        );
      }

      final rawDataField = respMap['data'];
      if (respMap['encrypt'] == true &&
          rawDataField is String &&
          rawDataField.isNotEmpty) {
        final respIv = respMap['iv']?.toString() ?? '';
        final respSig = respMap['sig']?.toString().trim() ?? '';
        if (respSig.isNotEmpty) {
          final respSeq = respMap['sequence']?.toString() ?? sequenceStr;
          final macValid = ZeroconfCrypto.verifyZeroconfHmac(
            deviceKey: device.deviceKey,
            endpointPath: endpoint,
            sequence: respSeq,
            ivBase64: respIv,
            dataBase64: rawDataField,
            providedSigHex: respSig,
          );
          if (!macValid) {
            return const Err(
              CryptoFailure('Invalid Zeroconf HMAC signature from switch.'),
            );
          }
        }
        final decRes = ZeroconfCrypto.decryptZeroconfPayload(
          deviceKey: device.deviceKey,
          ivBase64: respIv,
          dataBase64: rawDataField,
        );
        return switch (decRes) {
          Ok(:final value) =>
            Ok(_tryDecodeMap(value) ?? const <String, dynamic>{}),
          Err(:final failure) => Err(failure),
        };
      }

      if (rawDataField is Map<String, dynamic>) {
        return Ok(rawDataField);
      }
      if (rawDataField is String && rawDataField.isNotEmpty) {
        return Ok(_tryDecodeMap(rawDataField) ?? const <String, dynamic>{});
      }
      return const Ok(<String, dynamic>{});
    } catch (e) {
      return Err(TransportFailure('LAN HTTP error on $endpoint: $e'));
    }
  }

  static SwitchDevice _applyInfoJson(
    SwitchDevice current,
    Map<String, dynamic> data,
  ) {
    var relayOn = current.relayOn;
    var channelCount = current.channelCount;
    final channelStates = Map<int, bool>.of(current.channelStates);

    final rawCount =
        data['channel_count'] ?? data['devices_count'] ?? data['channels'];
    if (rawCount != null) {
      final parsedCount = int.tryParse(rawCount.toString());
      if (parsedCount != null && parsedCount >= 1 && parsedCount <= 16) {
        channelCount = parsedCount > channelCount ? parsedCount : channelCount;
      }
    }

    if (data['switches'] is List && (data['switches'] as List).isNotEmpty) {
      final swList = data['switches'] as List;
      var idx = 0;
      for (final entry in swList) {
        idx++;
        if (entry is Map) {
          final rawOutlet = entry['outlet'];
          final rawCh = entry['channel'];
          final ch = rawOutlet is num
              ? (rawOutlet.toInt() + 1)
              : (rawCh is num ? rawCh.toInt() : idx);
          if (ch >= 1 && ch <= 16 && entry['switch'] != null) {
            final isOn = entry['switch'].toString().toLowerCase() == 'on';
            channelStates[ch] = isOn;
            if (ch == 1) relayOn = isOn;
            if (ch > channelCount) channelCount = ch;
          }
        }
      }
    } else if (data['switch'] is String) {
      relayOn = (data['switch'] as String).toLowerCase() == 'on';
      channelStates[1] = relayOn;
    }

    final startup = data['startup'] != null
        ? StartupMode.fromWire(data['startup'].toString())
        : current.startupMode;

    final pulseEnabled = data['pulse'] != null
        ? data['pulse'].toString().toLowerCase() == 'on'
        : current.pulse.enabled;
    final pulseWidth = int.tryParse('${data['pulseWidth'] ?? ''}') ??
        current.pulse.widthMs;

    final sledOnline = data['sledOnline'] != null
        ? data['sledOnline'].toString().toLowerCase() == 'on'
        : current.sledOnline;

    final rssi = int.tryParse('${data['rssi'] ?? data['signalStrength'] ?? ''}') ??
        current.rssiDbm;

    final rawSsid = data['ssid']?.toString().trim();
    final cfgSsid = data['configured_ssid']?.toString().trim();
    final resolvedSsid = (rawSsid != null && rawSsid.isNotEmpty)
        ? rawSsid
        : ((cfgSsid != null && cfgSsid.isNotEmpty) ? cfgSsid : current.ssid);

    final rawLocalIp = data['local_ip']?.toString().trim();
    final resolvedHostIp = current.hostIp.trim().isNotEmpty
        ? current.hostIp
        : ((rawLocalIp != null && rawLocalIp.isNotEmpty) ? rawLocalIp : '');

    final rawLanProof = data['lan_proof']?.toString().trim();
    final resolvedLanProof = (rawLanProof != null && rawLanProof.isNotEmpty)
        ? rawLanProof
        : current.lanProof;

    List<ScheduledTimer> parsedTimers = current.timers;
    if (data['timers'] is List) {
      final rawTimers = data['timers'] as List;
      parsedTimers = <ScheduledTimer>[
        for (final item in rawTimers)
          if (item is Map<String, dynamic>)
            ScheduledTimer.fromJson(item)
          else if (item is Map)
            ScheduledTimer.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
      ];
    }

    PowerTelemetry? telemetry = current.telemetry;
    if (data.containsKey('power') || data.containsKey('voltage')) {
      telemetry = PowerTelemetry(
        voltageV: _parseDoubleFlexible(data['voltage']),
        currentA: _parseDoubleFlexible(data['current']),
        activePowerW: _parseDoubleFlexible(data['power']),
        dayKwh: _parseDoubleFlexible(data['dayKwh']),
        monthKwh: _parseDoubleFlexible(data['monthKwh']),
      );
    }

    final rawStateVer = data['state_version'] ?? data['stateVersion'];
    var resolvedStateVer = current.stateVersion;
    if (rawStateVer is num && rawStateVer > resolvedStateVer) {
      resolvedStateVer = rawStateVer.round();
    } else if (rawStateVer != null) {
      final parsedVer = int.tryParse(rawStateVer.toString().trim());
      if (parsedVer != null && parsedVer > resolvedStateVer) {
        resolvedStateVer = parsedVer;
      }
    }

    final resolvedFw =
        (data['fwVersion'] ?? data['version'])?.toString().trim();

    return current.copyWith(
      hostIp: resolvedHostIp,
      relayOn: relayOn,
      channelCount: channelCount,
      channelStates: channelStates,
      stateVersion: resolvedStateVer,
      startupMode: startup,
      pulse: PulseConfig(enabled: pulseEnabled, widthMs: pulseWidth),
      sledOnline: sledOnline,
      rssiDbm: rssi,
      ssid: resolvedSsid,
      lanProof: resolvedLanProof,
      timers: parsedTimers,
      firmwareVersion: (resolvedFw != null && resolvedFw.isNotEmpty)
          ? resolvedFw
          : current.firmwareVersion,
      telemetry: telemetry,
      onlineLan: true,
    );
  }

  /// Lightweight direct HTTP `GET /zeroconf/info` probe to confirm the caller
  /// shares the same local Wi-Fi network as the device and retrieve `lan_proof`.
  static Future<({bool reachable, String? ssid, String? localIp, String? lanProof})>
      probeDirectHttpInfo(
    String hostIp, {
    int port = 8081,
    http.Client? client,
    Duration timeout = const Duration(milliseconds: 2400),
  }) async {
    final cleanIp = hostIp.trim();
    if (cleanIp.isEmpty || !_isPrivateLanHost(cleanIp)) {
      return (reachable: false, ssid: null, localIp: null, lanProof: null);
    }
    if (!kIsWeb &&
        Platform.environment.containsKey('FLUTTER_TEST') &&
        client == null) {
      return (reachable: false, ssid: null, localIp: null, lanProof: null);
    }

    final owned = client == null;
    final httpClient = client ?? http.Client();
    try {
      final res = await httpClient
          .get(Uri.http('$cleanIp:$port', '/zeroconf/info'))
          .timeout(timeout);
      if (res.statusCode != 200) {
        return (reachable: false, ssid: null, localIp: null, lanProof: null);
      }
      final outer = _tryDecodeMap(res.body);
      if (outer == null) {
        return (reachable: false, ssid: null, localIp: null, lanProof: null);
      }
      final d = (outer['data'] is Map)
          ? (outer['data'] as Map).map((k, v) => MapEntry(k.toString(), v))
          : outer;
      final ssidRaw = (d['ssid'] ?? d['configured_ssid'])?.toString().trim();
      final ipRaw = d['local_ip']?.toString().trim();
      final proofRaw = d['lan_proof']?.toString().trim();
      return (
        reachable: true,
        ssid: (ssidRaw != null && ssidRaw.isNotEmpty) ? ssidRaw : null,
        localIp: (ipRaw != null && ipRaw.isNotEmpty) ? ipRaw : cleanIp,
        lanProof: (proofRaw != null && proofRaw.isNotEmpty) ? proofRaw : null,
      );
    } catch (_) {
      return (reachable: false, ssid: null, localIp: null, lanProof: null);
    } finally {
      if (owned) {
        httpClient.close();
      }
    }
  }

  static double _parseDoubleFlexible(Object? v) {
    if (v == null) return 0.0;
    if (v is num) return v.toDouble();
    final parsed = double.tryParse(v.toString());
    if (parsed == null) return 0.0;
    return parsed > 1000 ? parsed / 100.0 : parsed;
  }

  static String? _extractIdFromPtr(String domainName) {
    final match = RegExp(
      r'(?:iot|device|switch)_([0-9a-fA-F]{6,16})',
      caseSensitive: false,
    ).firstMatch(domainName);
    return match?.group(1);
  }

  static Map<String, dynamic>? _tryDecodeMap(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static bool _isPrivateLanHost(String rawHost) {
    final host = rawHost.trim().toLowerCase();
    if (host.isEmpty) return false;
    if (!kReleaseMode && (host == 'localhost' || host == '127.0.0.1')) {
      return true;
    }
    final parts = host.split('.');
    if (parts.length != 4) return false;
    final octets = <int>[];
    for (final p in parts) {
      final v = int.tryParse(p);
      if (v == null || v < 0 || v > 255) return false;
      octets.add(v);
    }
    final a = octets[0];
    final b = octets[1];
    if (a == 10) return true;
    if (a == 192 && b == 168) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    return false;
  }
}
