import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:network_info_plus/network_info_plus.dart';

import '../../core/crypto/crc8_esptouch.dart';
import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/discovered_candidate.dart';
import '../../domain/entities/provisioning_credentials.dart';
import '../../domain/repositories/i_smartconfig_repository.dart';
import '../../presentation/l10n/presentation_labels.dart';
import '../wifi/native_wifi_scanner_adapter.dart';

/// Pure-Dart implementation of Espressif ESP-Touch v0.3.4.6 and AirKiss
/// SmartConfig compatible with `WiFi.beginSmartConfig()` on ESP32 & ESP8266.
/// Acquires native `MulticastLock` on Android and parses both enriched JSON ACKs
/// (`chip_id`, `ip`, `port: 8081`) and legacy 11-byte binary ESP-Touch ACKs on UDP `:18266`.
final class EspTouchAirKissUdpAdapter implements ISmartConfigRepository {
  EspTouchAirKissUdpAdapter({IWifiScannerService? wifiScanner})
      : _wifiScanner = wifiScanner ?? NativeWifiScannerAdapter();

  static const int espTouchTargetPort = 7001;
  static const int espTouchAckListenPort = 18266;
  static const int airKissTargetPort = 10000;
  static const int extraLengthOffset = 40;

  final IWifiScannerService _wifiScanner;
  bool _running = false;
  RawDatagramSocket? _txSocket;
  RawDatagramSocket? _ackSocket;

  /// ESP-Touch v0.3.4.6 Guide Code UDP payload lengths `[515, 514, 513, 512]`.
  static List<int> buildEspTouchGuideLengths() =>
      const <int>[515, 514, 513, 512];

  /// Builds the exact ESP-Touch v0.3.4.6 Datum Code UDP payload lengths
  /// (`each datum byte -> three 9-bit length values + 40 offset`).
  static List<int> buildEspTouchDatumLengths({
    required String ssid,
    required String password,
    required List<int> ipBytes,
    List<int>? bssidBytes,
  }) {
    final ssidBytes = utf8.encode(ssid);
    final pwdBytes = utf8.encode(password);
    final bssid = (bssidBytes != null && bssidBytes.length == 6)
        ? bssidBytes
        : const <int>[0, 0, 0, 0, 0, 0];
    final ipv4 = ipBytes.length == 4 ? ipBytes : const <int>[192, 168, 1, 2];

    final totalLen = 5 + ipv4.length + pwdBytes.length + ssidBytes.length;
    final ssidCrc = ProvisioningCrc.espTouchCrc8(ssidBytes);
    final bssidCrc = ProvisioningCrc.espTouchCrc8(bssid);

    var totalXor = 0;
    totalXor ^= totalLen;
    totalXor ^= pwdBytes.length;
    totalXor ^= ssidCrc;
    totalXor ^= bssidCrc;
    for (final b in ipv4) {
      totalXor ^= (b & 0xFF);
    }
    for (final b in pwdBytes) {
      totalXor ^= (b & 0xFF);
    }
    for (final b in ssidBytes) {
      totalXor ^= (b & 0xFF);
    }

    final dataBytes = <int>[
      totalLen & 0xFF,
      pwdBytes.length & 0xFF,
      ssidCrc & 0xFF,
      bssidCrc & 0xFF,
      totalXor & 0xFF,
      ...ipv4,
      ...pwdBytes,
      ...ssidBytes,
    ];

    final lengths = <int>[];

    void appendDataCode(int u8Value, int index) {
      final high = (u8Value >> 4) & 0x0F;
      final low = u8Value & 0x0F;
      final crc = ProvisioningCrc.espTouchCrc8(<int>[u8Value, index & 0xFF]);
      final crcHigh = (crc >> 4) & 0x0F;
      final crcLow = crc & 0x0F;

      lengths.add(extraLengthOffset + ((crcHigh << 4) | high));
      lengths.add(extraLengthOffset + (0x0100 | (index & 0xFF)));
      lengths.add(extraLengthOffset + ((crcLow << 4) | low));
    }

    var bssidIdx = 0;
    for (var i = 0; i < dataBytes.length; i++) {
      if (i % 4 == 0 && bssidIdx < bssid.length) {
        appendDataCode(bssid[bssidIdx] & 0xFF, totalLen + bssidIdx);
        bssidIdx++;
      }
      appendDataCode(dataBytes[i] & 0xFF, i);
    }
    while (bssidIdx < bssid.length) {
      appendDataCode(bssid[bssidIdx] & 0xFF, totalLen + bssidIdx);
      bssidIdx++;
    }

    return lengths;
  }

  /// Builds AirKiss broadcast length-encoded frames (Magic + Prefix + Sequence chunks).
  static List<int> buildAirKissFrameLengths({
    required String ssid,
    required String password,
    int randomByte = 0x5A,
  }) {
    final ssidBytes = utf8.encode(ssid);
    final pwdBytes = utf8.encode(password);
    final payload = <int>[...pwdBytes, randomByte & 0xFF, ...ssidBytes];
    final totalLen = payload.length;
    final ssidCrc = ProvisioningCrc.airKissCrc8(ssidBytes);
    final pwdLenCrc = ProvisioningCrc.airKissCrc8(<int>[pwdBytes.length]);

    final frames = <int>[
      0x000 | ((totalLen >> 4) & 0x0F),
      0x010 | (totalLen & 0x0F),
      0x020 | ((ssidCrc >> 4) & 0x0F),
      0x030 | (ssidCrc & 0x0F),
      0x040 | ((pwdBytes.length >> 4) & 0x0F),
      0x050 | (pwdBytes.length & 0x0F),
      0x060 | ((pwdLenCrc >> 4) & 0x0F),
      0x070 | (pwdLenCrc & 0x0F),
    ];

    final seqCount = (payload.length + 3) ~/ 4;
    for (var seq = 0; seq < seqCount; seq++) {
      final start = seq * 4;
      final end = (start + 4 <= payload.length) ? start + 4 : payload.length;
      final chunk = payload.sublist(start, end);
      final seqCrc =
          ProvisioningCrc.airKissCrc8(<int>[seq & 0x7F, ...chunk]) & 0x7F;
      frames.add(0x080 | seqCrc);
      frames.add(0x080 | (seq & 0x7F));
      for (final b in chunk) {
        frames.add(0x100 | (b & 0xFF));
      }
    }
    return frames;
  }

  @override
  Future<Result<({String? ssid, String? bssid, String? localIpv4})>>
      readActiveWifiContext() async {
    try {
      final env = await _wifiScanner.getEnvironment();
      if (env.currentSsid != null || env.currentIpv4 != null) {
        return Ok((
          ssid: env.currentSsid,
          bssid: env.currentBssid,
          localIpv4: env.currentIpv4,
        ));
      }

      final info = NetworkInfo();
      var rawSsid = await info.getWifiName();
      if (rawSsid != null &&
          rawSsid.length >= 2 &&
          rawSsid.startsWith('"') &&
          rawSsid.endsWith('"')) {
        rawSsid = rawSsid.substring(1, rawSsid.length - 1);
      }
      final bssid = await info.getWifiBSSID();
      final ipv4 = await info.getWifiIP();
      return Ok((ssid: rawSsid, bssid: bssid, localIpv4: ipv4));
    } catch (e) {
      return Err(
        TransportFailure('No fue posible inspeccionar la interfaz Wi-Fi activa: $e'),
      );
    }
  }

  /// Parses an incoming UDP `:18266` SmartConfig confirmation datagram (either
  /// JSON `{"ack":"smartconfig_connected","chip_id":"...","ip":"..."}` or
  /// 11-byte binary ESP-Touch v0.3.4.6 `[expectOneByte, bssid[0..5], ip[0..3]]`).
  static DiscoveredCandidate? parseAckDatagram(
    Uint8List data, {
    required int expectedFirstByte,
    String? senderAddress,
  }) {
    if (data.isEmpty) return null;

    // 1. Enriched JSON ACK emitted by `Relay_Wifi_Esp32` & compatible firmwares
    if (data[0] == 0x7B /* '{' */) {
      try {
        final decoded = jsonDecode(utf8.decode(data, allowMalformed: true));
        if (decoded is Map) {
          final m = decoded.map((k, v) => MapEntry(k.toString(), v));
          final id = (m['chip_id'] ?? m['device_id'] ?? m['deviceid'] ?? '')
              .toString()
              .trim();
          if (id.isNotEmpty) {
            final ip = (m['ip']?.toString().trim().isNotEmpty == true)
                ? m['ip'].toString().trim()
                : senderAddress;
            final port = (m['port'] is num)
                ? (m['port'] as num).toInt()
                : int.tryParse('${m['port'] ?? 8081}') ?? 8081;
            final model =
                (m['device_type'] ?? m['model'] ?? 'Relay-Wifi').toString();
            return DiscoveredCandidate(
              id: id,
              displayName: PresentationLabels.sanitizeCandidateName(
                model,
                id,
              ),
              transport: CandidateTransport.smartConfigAck,
              macOrBssid: m['mac']?.toString(),
              ipAddress: ip,
              port: port,
              model: model,
              firmwareVersion: m['version']?.toString(),
            );
          }
        }
      } catch (_) {}
    }

    // 2. Standard 11-byte binary ESP-Touch ACK (`[expectOneByte, mac[0..5], ip[0..3]]`)
    if (data.length >= 11 && data[0] == expectedFirstByte) {
      final macBytes = data.sublist(1, 7);
      final macHex = macBytes
          .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
          .join(':');
      final canonicalMacId = macBytes
          .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
          .join();
      final devIp = '${data[7]}.${data[8]}.${data[9]}.${data[10]}';
      return DiscoveredCandidate(
        id: canonicalMacId,
        displayName: PresentationLabels.sanitizeCandidateName(
          'Interruptor',
          canonicalMacId,
        ),
        transport: CandidateTransport.smartConfigAck,
        macOrBssid: macHex,
        ipAddress: devIp,
        port: 8081,
        model: 'Smart Switch',
      );
    }

    return null;
  }

  @override
  Future<Result<DiscoveredCandidate>> broadcastSmartConfig({
    required ProvisioningCredentials credentials,
    String? localIpv4,
    Duration timeout = const Duration(seconds: 40),
  }) async {
    await stopSmartConfig();
    _running = true;

    await _wifiScanner.acquireMulticastLock();

    final ssidBytes = utf8.encode(credentials.ssid);
    final pwdBytes = utf8.encode(credentials.password);
    final expectedFirstByte = (ssidBytes.length + pwdBytes.length + 9) & 0xFF;

    final ipv4Bytes = _parseIpv4(localIpv4) ?? const <int>[192, 168, 1, 2];
    final bssidBytes = _parseMac(credentials.bssid);

    final guideLengths = buildEspTouchGuideLengths();
    final datumLengths = buildEspTouchDatumLengths(
      ssid: credentials.ssid,
      password: credentials.password,
      ipBytes: ipv4Bytes,
      bssidBytes: bssidBytes,
    );
    final airKissLengths = buildAirKissFrameLengths(
      ssid: credentials.ssid,
      password: credentials.password,
    );

    final ackCompleter = Completer<DiscoveredCandidate>();

    try {
      _ackSocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        espTouchAckListenPort,
        reuseAddress: true,
      );
      _txSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      _txSocket!.broadcastEnabled = true;

      _ackSocket!.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = _ackSocket?.receive();
        if (dg == null || ackCompleter.isCompleted) return;
        final parsed = parseAckDatagram(
          dg.data,
          expectedFirstByte: expectedFirstByte,
          senderAddress: dg.address.address,
        );
        if (parsed != null && !ackCompleter.isCompleted) {
          ackCompleter.complete(parsed);
        }
      });

      final broadcastAddr = InternetAddress('255.255.255.255');
      final subnetBroadcastAddr =
          InternetAddress('${ipv4Bytes[0]}.${ipv4Bytes[1]}.${ipv4Bytes[2]}.255');
      final deadline = DateTime.now().add(timeout);
      var mcastIndex = 1;

      while (_running &&
          !ackCompleter.isCompleted &&
          DateTime.now().isBefore(deadline)) {
        // 1. Guide Code burst
        for (var r = 0; r < 10 && _running && !ackCompleter.isCompleted; r++) {
          for (final len in guideLengths) {
            final pkt = Uint8List(len);
            _txSocket?.send(pkt, broadcastAddr, espTouchTargetPort);
            _txSocket?.send(pkt, subnetBroadcastAddr, espTouchTargetPort);
            await Future<void>.delayed(const Duration(milliseconds: 7));
          }
        }

        // 2. Datum Code burst (broadcast + subnet broadcast + multicast 234.x.x.x)
        for (var r = 0; r < 3 && _running && !ackCompleter.isCompleted; r++) {
          for (final len in datumLengths) {
            final mcastAddr = InternetAddress(
              '234.$mcastIndex.$mcastIndex.$mcastIndex',
            );
            mcastIndex = (mcastIndex % 100) + 1;
            final pkt = Uint8List(len);
            _txSocket?.send(pkt, broadcastAddr, espTouchTargetPort);
            _txSocket?.send(pkt, subnetBroadcastAddr, espTouchTargetPort);
            _txSocket?.send(pkt, mcastAddr, espTouchTargetPort);
            await Future<void>.delayed(const Duration(milliseconds: 6));
          }
        }

        // 3. Interleaved AirKiss burst
        for (final len in airKissLengths) {
          if (!_running || ackCompleter.isCompleted) break;
          final pkt = Uint8List(len);
          _txSocket?.send(pkt, broadcastAddr, airKissTargetPort);
          _txSocket?.send(pkt, subnetBroadcastAddr, airKissTargetPort);
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      }

      if (ackCompleter.isCompleted) {
        final winner = await ackCompleter.future;
        await stopSmartConfig();
        return Ok(winner);
      }

      await stopSmartConfig();
      return const Err(
        TimeoutFailure(
          'El dispositivo no confirmó la recepción inalámbrica a tiempo.',
          recoveryHint:
              'Verifica que tu teléfono esté conectado a una red Wi-Fi de 2.4 GHz o usa Emparejamiento rápido.',
        ),
      );
    } catch (e) {
      await stopSmartConfig();
      return Err(
        TransportFailure('Error durante la difusión inalámbrica en red: $e'),
      );
    }
  }

  @override
  Future<void> stopSmartConfig() async {
    _running = false;
    try {
      _txSocket?.close();
    } catch (_) {}
    try {
      _ackSocket?.close();
    } catch (_) {}
    _txSocket = null;
    _ackSocket = null;
    await _wifiScanner.releaseMulticastLock();
  }

  static List<int>? _parseIpv4(String? ip) {
    if (ip == null || ip.isEmpty) return null;
    final parts = ip.split('.');
    if (parts.length != 4) return null;
    final nums = parts.map(int.tryParse).toList();
    if (nums.any((n) => n == null || n < 0 || n > 255)) return null;
    return nums.cast<int>();
  }

  static List<int>? _parseMac(String? mac) {
    if (mac == null || mac.isEmpty) return null;
    final parts = mac.split(RegExp(r'[:-]'));
    if (parts.length != 6) return null;
    final bytes = parts.map((h) => int.tryParse(h, radix: 16)).toList();
    if (bytes.any((b) => b == null || b < 0 || b > 255)) return null;
    return bytes.cast<int>();
  }
}
