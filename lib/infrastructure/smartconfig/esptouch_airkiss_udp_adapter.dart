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

/// Pure-Dart implementation of Espressif ESP-Touch v0.3.4.6 and AirKiss
/// SmartConfig compatible with `WiFi.beginSmartConfig()` on ESP32 & ESP8266.
final class EspTouchAirKissUdpAdapter implements ISmartConfigRepository {
  static const int espTouchTargetPort = 7001;
  static const int espTouchAckListenPort = 18266;
  static const int airKissTargetPort = 10000;
  static const int extraLengthOffset = 40;

  bool _running = false;
  RawDatagramSocket? _txSocket;
  RawDatagramSocket? _ackSocket;

  /// ESP-Touch v0.3.4.6 Guide Code UDP payload lengths `[515, 514, 513, 512]`.
  static List<int> buildEspTouchGuideLengths() => const <int>[515, 514, 513, 512];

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

    // Interleave BSSID bytes every 4 datum entries per Esptouch DatumCode.java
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
      // Magic Code (4 nibbles)
      0x000 | ((totalLen >> 4) & 0x0F),
      0x010 | (totalLen & 0x0F),
      0x020 | ((ssidCrc >> 4) & 0x0F),
      0x030 | (ssidCrc & 0x0F),
      // Prefix Code (4 nibbles)
      0x040 | ((pwdBytes.length >> 4) & 0x0F),
      0x050 | (pwdBytes.length & 0x0F),
      0x060 | ((pwdLenCrc >> 4) & 0x0F),
      0x070 | (pwdLenCrc & 0x0F),
    ];

    // Sequence records (up to 4 bytes per sequence block)
    final seqCount = (payload.length + 3) ~/ 4;
    for (var seq = 0; seq < seqCount; seq++) {
      final start = seq * 4;
      final end = (start + 4 <= payload.length) ? start + 4 : payload.length;
      final chunk = payload.sublist(start, end);
      final seqCrc = ProvisioningCrc.airKissCrc8(<int>[seq & 0x7F, ...chunk]) & 0x7F;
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
      return Err(TransportFailure('Unable to inspect active Wi-Fi interface: $e'));
    }
  }

  @override
  Future<Result<DiscoveredCandidate>> broadcastSmartConfig({
    required ProvisioningCredentials credentials,
    String? localIpv4,
    Duration timeout = const Duration(seconds: 40),
  }) async {
    await stopSmartConfig();
    _running = true;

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
        if (dg == null) return;
        final data = dg.data;
        // ESP-Touch v0.3.4.6 11-byte ACK: [expectOneByte, bssid[0..5], ip[0..3]]
        if (data.length >= 11 && data[0] == expectedFirstByte) {
          final macHex = data
              .sublist(1, 7)
              .map((b) => b.toRadixString(16).padLeft(2, '0'))
              .join(':');
          final devIp = '${data[7]}.${data[8]}.${data[9]}.${data[10]}';
          final shortId = data
              .sublist(3, 7)
              .map((b) => b.toRadixString(16).padLeft(2, '0'))
              .join();
          if (!ackCompleter.isCompleted) {
            ackCompleter.complete(
              DiscoveredCandidate(
                id: '10$shortId',
                displayName: 'SmartConfig Switch ($devIp)',
                transport: CandidateTransport.smartConfigAck,
                macOrBssid: macHex,
                ipAddress: devIp,
              ),
            );
          }
        }
      });

      final broadcastAddr = InternetAddress('255.255.255.255');
      final deadline = DateTime.now().add(timeout);
      var mcastIndex = 1;

      while (_running &&
          !ackCompleter.isCompleted &&
          DateTime.now().isBefore(deadline)) {
        // 1. Guide Code burst
        for (var r = 0; r < 12 && _running && !ackCompleter.isCompleted; r++) {
          for (final len in guideLengths) {
            _txSocket?.send(Uint8List(len), broadcastAddr, espTouchTargetPort);
            await Future<void>.delayed(const Duration(milliseconds: 8));
          }
        }

        // 2. Datum Code burst (broadcast + multicast 234.x.x.x)
        for (var r = 0; r < 3 && _running && !ackCompleter.isCompleted; r++) {
          for (final len in datumLengths) {
            final mcastAddr = InternetAddress(
              '234.$mcastIndex.$mcastIndex.$mcastIndex',
            );
            mcastIndex = (mcastIndex % 100) + 1;
            _txSocket?.send(Uint8List(len), broadcastAddr, espTouchTargetPort);
            _txSocket?.send(Uint8List(len), mcastAddr, espTouchTargetPort);
            await Future<void>.delayed(const Duration(milliseconds: 6));
          }
        }

        // 3. Interleaved AirKiss burst
        for (final len in airKissLengths) {
          if (!_running || ackCompleter.isCompleted) break;
          _txSocket?.send(Uint8List(len), broadcastAddr, airKissTargetPort);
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
        TimeoutFailure('No ESP-Touch / AirKiss ACK received on UDP :18266.'),
      );
    } catch (e) {
      await stopSmartConfig();
      return Err(TransportFailure('SmartConfig UDP error: $e'));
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
