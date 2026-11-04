import 'dart:async';
import 'dart:convert';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/discovered_candidate.dart';
import '../../domain/entities/provisioning_credentials.dart';
import '../../domain/repositories/i_ble_provisioning_repository.dart';
import '../../presentation/l10n/presentation_labels.dart';

final class BleGattProvisioningAdapter implements IBleProvisioningRepository {
  /// Standardized BLE Schema A (`Relay_Wifi_Esp32`, `GPS-ESP32`, `GLP_Presure`)
  static const String schemaAServiceUuid =
      '12345678-1234-1234-1234-123456789abc';
  static const String schemaASsidCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000012';
  static const String schemaAPassCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000013';
  static const String schemaAServerCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000004';
  static const String schemaAPortCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000005';
  static const String schemaAAccountCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000006';
  static const String schemaAMqttPassCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000007';
  static const String schemaADeviceIdCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000008';
  static const String schemaABulkJsonCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000014';
  static const String schemaADeviceKeyCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000015';
  static const String schemaABindTokenCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000016';
  static const String schemaASaveCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000099';

  /// Standardized BLE Schema B (`Fligo`, `Toour`, Smart Switch NimBLE firmwares)
  static const String schemaBServiceUuid =
      '4fafc201-1fb5-459e-8fcc-c5c9c331914b';
  static const String schemaBCharRxUuid =
      'beb5483e-36e1-4688-b7f5-ea07361b26a8';
  static const String schemaBCharTxUuid =
      'beb5483e-36e1-4688-b7f5-ea07361b26a9';

  /// Legacy / Auxiliary BLE Provisioning Service UUIDs (`0xFFF0`, `0xBBB0`, `0xFE07`, `0xFFF6`)
  static const String legacyFff0ServiceUuid =
      '0000fff0-0000-1000-8000-00805f9b34fb';
  static const String legacyFff2WriteCharUuid =
      '0000fff2-0000-1000-8000-00805f9b34fb';
  static const String quickSetupBleServiceUuid =
      '0000bbb0-0000-1000-8000-00805f9b34fb';
  static const String quickSetupBleCharUuid =
      '0000bbb1-0000-1000-8000-00805f9b34fb';
  static const String shortFe07ServiceUuid =
      '0000fe07-0000-1000-8000-00805f9b34fb';
  static const String matterBleServiceUuid =
      '0000fff6-0000-1000-8000-00805f9b34fb';

  static const Set<String> _supportedServiceUuids = <String>{
    schemaAServiceUuid,
    schemaBServiceUuid,
    legacyFff0ServiceUuid,
    quickSetupBleServiceUuid,
    shortFe07ServiceUuid,
    matterBleServiceUuid,
  };

  static const List<String> _knownNamePrefixes = <String>[
    'RELAY-',
    'IOT-',
    'DEVICE-',
    'SWITCH-',
    'VESIS-',
    'PLUG-',
    'MINIR-',
    'GPS-',
    'GLP-CONFIG-',
    'GLP-',
    'SENSOR-',
    'FLIGO-',
    'TOOUR-',
  ];

  final Map<String, BluetoothDevice> _deviceHandles =
      <String, BluetoothDevice>{};

  Future<bool> _ensureBlePermissions() async {
    final statuses = await <Permission>[
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();
    return statuses[Permission.bluetoothScan]?.isGranted != false &&
        statuses[Permission.bluetoothConnect]?.isGranted != false;
  }

  @override
  Future<Result<List<DiscoveredCandidate>>> scanProvisionableDevices({
    Duration timeout = const Duration(seconds: 6),
  }) async {
    try {
      final granted = await _ensureBlePermissions();
      if (!granted) {
        return const Err(
          PermissionFailure(
            'Permisos de Bluetooth y cercanía requeridos para buscar dispositivos.',
          ),
        );
      }

      _deviceHandles.clear();
      final found = <String, DiscoveredCandidate>{};

      final sub = FlutterBluePlus.onScanResults.listen((results) {
        for (final r in results) {
          final advName = r.advertisementData.advName.isNotEmpty
              ? r.advertisementData.advName
              : r.device.platformName;
          final serviceUuids = r.advertisementData.serviceUuids
              .map((g) => g.str128.toLowerCase())
              .toSet();

          final matchesUuid =
              serviceUuids.any(_supportedServiceUuids.contains);
          final matchesPrefix = _knownNamePrefixes.any(
            (p) => advName.toUpperCase().startsWith(p.toUpperCase()),
          );

          if (!matchesUuid && !matchesPrefix) continue;

          final remoteId = r.device.remoteId.str;
          _deviceHandles[remoteId] = r.device;

          final extractedId = _extractDeviceIdFromName(advName) ?? remoteId;
          final commercialName =
              PresentationLabels.sanitizeCandidateName(advName, extractedId);

          found[remoteId] = DiscoveredCandidate(
            id: extractedId,
            displayName: commercialName,
            transport: CandidateTransport.bleGatt,
            rssi: r.rssi,
            serviceUuid: serviceUuids.isNotEmpty ? serviceUuids.first : null,
            macOrBssid: remoteId,
            model: inferModelFromAdvertisement(advName, serviceUuids),
          );
        }
      });

      await FlutterBluePlus.startScan(timeout: timeout);
      await Future<void>.delayed(timeout + const Duration(milliseconds: 250));
      await sub.cancel();

      final sorted = found.values.toList()
        ..sort((a, b) => (b.rssi ?? -100).compareTo(a.rssi ?? -100));
      return Ok(sorted);
    } catch (e) {
      return Err(TransportFailure('No se pudo escanear por Bluetooth: $e'));
    }
  }

  @override
  Future<Result<DiscoveredCandidate>> provisionOverBleGatt({
    required DiscoveredCandidate candidate,
    required ProvisioningCredentials credentials,
  }) async {
    return provisionOverBleWithCustomPayload(
      candidate: candidate,
      credentials: credentials,
    );
  }

  /// Extended BLE provisioning supporting Schema A (bulk JSON + individual characteristics),
  /// Schema B (`RX`/`TX` notify ACK), `0xFFF0`, and `0xBBB0` / `0xFE07`.
  Future<Result<DiscoveredCandidate>> provisionOverBleWithCustomPayload({
    required DiscoveredCandidate candidate,
    required ProvisioningCredentials credentials,
    String? prebuiltSchemaAJson,
    String? prebuiltSchemaBJson,
  }) async {
    final handle = _deviceHandles[candidate.macOrBssid ?? ''];
    if (handle == null) {
      return const Err(
        TransportFailure('La sesión del dispositivo expiró. Vuelve a buscar.'),
      );
    }

    try {
      await handle.connect(timeout: const Duration(seconds: 10));
      var negotiatedMtu = 23;
      try {
        negotiatedMtu = await handle.requestMtu(512);
      } catch (_) {
        // Negotiated automatically on iOS.
      }
      final maxWriteChunk =
          (negotiatedMtu > 26) ? (negotiatedMtu - 3).clamp(180, 490) : 180;

      final services = await handle.discoverServices();
      BluetoothCharacteristic? bulkWriteChar;
      BluetoothCharacteristic? txChar;
      var isSchemaA = false;
      final schemaAChars = <String, BluetoothCharacteristic>{};

      for (final svc in services) {
        final svcId = svc.uuid.str128.toLowerCase();
        if (svcId == schemaAServiceUuid) {
          isSchemaA = true;
          for (final ch in svc.characteristics) {
            final chId = ch.uuid.str128.toLowerCase();
            schemaAChars[chId] = ch;
            if (chId == schemaABulkJsonCharUuid) {
              bulkWriteChar = ch;
            }
          }
        } else if (svcId == schemaBServiceUuid ||
            svcId == legacyFff0ServiceUuid ||
            svcId == quickSetupBleServiceUuid ||
            svcId == shortFe07ServiceUuid) {
          for (final ch in svc.characteristics) {
            final chId = ch.uuid.str128.toLowerCase();
            if (chId == schemaBCharRxUuid ||
                chId == legacyFff2WriteCharUuid ||
                chId == quickSetupBleCharUuid) {
              bulkWriteChar = ch;
            } else if (chId == schemaBCharTxUuid) {
              txChar = ch;
            } else if (bulkWriteChar == null &&
                (ch.properties.write || ch.properties.writeWithoutResponse)) {
              bulkWriteChar = ch;
            }
          }
        }
      }

      if (bulkWriteChar == null && schemaAChars.isEmpty) {
        await handle.disconnect();
        return const Err(
          TransportFailure(
            'El dispositivo cercano no admite configuración inalámbrica directa.',
          ),
        );
      }

      var resolvedDeviceId = candidate.id;
      String? resolvedModel = candidate.model;
      String? resolvedFw = candidate.firmwareVersion;
      String? resolvedMac = candidate.macOrBssid;

      final identityReadChar = (isSchemaA &&
              bulkWriteChar != null &&
              bulkWriteChar.properties.read)
          ? bulkWriteChar
          : ((txChar != null && txChar.properties.read) ? txChar : null);

      if (identityReadChar != null) {
        try {
          final rawIdentity = await identityReadChar.read();
          if (rawIdentity.isNotEmpty) {
            final parsed =
                _tryParseJsonMap(utf8.decode(rawIdentity, allowMalformed: true));
            if (parsed != null) {
              final idVal = (parsed['device_id'] ??
                      parsed['chip_id'] ??
                      parsed['deviceid'] ??
                      '')
                  .toString()
                  .trim();
              if (idVal.isNotEmpty) {
                resolvedDeviceId = idVal;
              }
              final typeVal =
                  (parsed['device_type'] ?? parsed['model'] ?? parsed['device'])
                      ?.toString()
                      .trim();
              if (typeVal != null && typeVal.isNotEmpty) {
                resolvedModel = typeVal;
              }
              final verVal = parsed['version']?.toString().trim();
              if (verVal != null && verVal.isNotEmpty) {
                resolvedFw = verVal;
              }
              final macVal = parsed['mac']?.toString().trim();
              if (macVal != null && macVal.isNotEmpty) {
                resolvedMac = macVal;
              }
            }
          }
        } catch (_) {
          // Optional read before write.
        }
      }

      final notifyChar = txChar ??
          ((bulkWriteChar != null && bulkWriteChar.properties.notify)
              ? bulkWriteChar
              : null);

      Completer<String>? txAckCompleter;
      StreamSubscription<List<int>>? notifySub;
      if (notifyChar != null && notifyChar.properties.notify) {
        txAckCompleter = Completer<String>();
        try {
          await notifyChar.setNotifyValue(true);
          notifySub = notifyChar.onValueReceived.listen((bytes) {
            if (bytes.isNotEmpty && !txAckCompleter!.isCompleted) {
              txAckCompleter.complete(utf8.decode(bytes, allowMalformed: true));
            }
          });
        } catch (_) {
          txAckCompleter = null;
        }
      }

      if (isSchemaA && bulkWriteChar != null) {
        final jsonStr = prebuiltSchemaAJson ??
            jsonEncode(<String, dynamic>{
              'ssid': credentials.ssid,
              'pass': credentials.password,
              'password': credentials.password,
              'server': credentials.mqttHost ?? credentials.serverName,
              'port': credentials.mqttPort ?? credentials.serverPort,
              'account': credentials.selfApiKey,
              'mqtt_user': credentials.selfApiKey,
              'mqtt_pass': credentials.selfApiKey,
              'device_id': resolvedDeviceId,
              'devicekey': credentials.deviceKey,
            });
        await _writeChunked(
          bulkWriteChar,
          utf8.encode(jsonStr),
          chunkSize: maxWriteChunk,
        );
      } else if (isSchemaA && schemaAChars.isNotEmpty) {
        await _writeOptionalChar(
          schemaAChars[schemaASsidCharUuid],
          credentials.ssid,
          chunkSize: maxWriteChunk,
        );
        await _writeOptionalChar(
          schemaAChars[schemaAPassCharUuid],
          credentials.password,
          chunkSize: maxWriteChunk,
        );
        await _writeOptionalChar(
          schemaAChars[schemaAServerCharUuid],
          credentials.mqttHost ?? credentials.serverName,
          chunkSize: maxWriteChunk,
        );
        await _writeOptionalChar(
          schemaAChars[schemaAPortCharUuid],
          '${credentials.mqttPort ?? credentials.serverPort}',
          chunkSize: maxWriteChunk,
        );
        await _writeOptionalChar(
          schemaAChars[schemaAAccountCharUuid],
          credentials.selfApiKey,
          chunkSize: maxWriteChunk,
        );
        await _writeOptionalChar(
          schemaAChars[schemaAMqttPassCharUuid],
          credentials.selfApiKey,
          chunkSize: maxWriteChunk,
        );
        await _writeOptionalChar(
          schemaAChars[schemaADeviceIdCharUuid],
          resolvedDeviceId,
          chunkSize: maxWriteChunk,
        );
        await _writeOptionalChar(
          schemaAChars[schemaADeviceKeyCharUuid],
          credentials.deviceKey,
          chunkSize: maxWriteChunk,
        );
        await _writeOptionalChar(
          schemaAChars[schemaASaveCharUuid],
          '1',
          chunkSize: maxWriteChunk,
        );
      } else if (bulkWriteChar != null) {
        final jsonStr =
            prebuiltSchemaBJson ?? jsonEncode(credentials.toBleOrSoftApJson());
        await _writeChunked(
          bulkWriteChar,
          utf8.encode(jsonStr),
          chunkSize: maxWriteChunk,
        );
      }

      var ackText = '';
      if (txAckCompleter != null) {
        ackText = await txAckCompleter.future.timeout(
          const Duration(milliseconds: 2500),
          onTimeout: () => '',
        );
      }
      await notifySub?.cancel();
      await handle.disconnect();

      final lowerAck = ackText.trim().toLowerCase();
      if (lowerAck.startsWith('error:') ||
          lowerAck.contains('"error"') ||
          lowerAck.contains('invalid_json')) {
        return Err(
          TransportFailure(
            'El dispositivo rechazó los datos de red ($ackText). Verifica el Wi-Fi e inténtalo nuevamente.',
          ),
        );
      }

      return Ok(
        DiscoveredCandidate(
          id: resolvedDeviceId,
          displayName: PresentationLabels.sanitizeCandidateName(
            candidate.displayName,
            resolvedDeviceId,
          ),
          transport: CandidateTransport.bleGatt,
          rssi: candidate.rssi,
          model: resolvedModel ?? 'Smart Switch',
          firmwareVersion: resolvedFw ?? '0.0.8',
          macOrBssid: resolvedMac,
        ),
      );
    } catch (e) {
      try {
        await handle.disconnect();
      } catch (_) {}
      return Err(TransportFailure('Error durante el envío inalámbrico: $e'));
    }
  }

  static Future<void> _writeOptionalChar(
    BluetoothCharacteristic? ch,
    String text, {
    int chunkSize = 180,
  }) async {
    if (ch == null || text.isEmpty) return;
    await _writeChunked(ch, utf8.encode(text), chunkSize: chunkSize);
  }

  static Future<void> _writeChunked(
    BluetoothCharacteristic ch,
    List<int> bytes, {
    int chunkSize = 180,
  }) async {
    final withoutResp = !ch.properties.write && ch.properties.writeWithoutResponse;
    final effectiveChunk = chunkSize < 20 ? 180 : chunkSize;
    for (var offset = 0; offset < bytes.length; offset += effectiveChunk) {
      final end = (offset + effectiveChunk < bytes.length)
          ? offset + effectiveChunk
          : bytes.length;
      await ch.write(
        bytes.sublist(offset, end),
        withoutResponse: withoutResp,
      );
      if (end < bytes.length) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    }
  }

  @override
  Future<void> stopScan() async {
    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {}
  }

  static String? _extractDeviceIdFromName(String advName) {
    for (final prefix in _knownNamePrefixes) {
      if (advName.toUpperCase().startsWith(prefix.toUpperCase()) &&
          advName.length > prefix.length) {
        return advName.substring(prefix.length).trim();
      }
    }
    return null;
  }

  static String inferModelFromAdvertisement(
    String advName,
    Set<String> serviceUuids,
  ) {
    final upper = advName.trim().toUpperCase();
    if (upper.startsWith('RELAY-') ||
        upper.startsWith('SWITCH-') ||
        upper.startsWith('VESIS-') ||
        upper.startsWith('PLUG-') ||
        upper.startsWith('MINIR')) {
      return 'Relay-Wifi';
    }
    if (upper.startsWith('GPS-') ||
        upper.startsWith('GV50') ||
        upper.startsWith('TRACK-')) {
      return 'GPS Tracker';
    }
    if (upper.startsWith('GLP-') ||
        upper.startsWith('SENSOR-') ||
        upper.startsWith('TANK-')) {
      return 'GLP Sensor';
    }
    if (upper.startsWith('FLIGO-') || upper.startsWith('TOOUR-')) {
      return 'Transit Validator';
    }
    return 'Smart Switch';
  }

  static Map<String, dynamic>? _tryParseJsonMap(String text) {
    try {
      final decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}
