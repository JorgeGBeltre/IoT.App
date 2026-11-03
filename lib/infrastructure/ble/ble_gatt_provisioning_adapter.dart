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
  /// Standardized BLE Schema A (`GPS_*` & `Medidor_de_GLP_*` ESP32/ESP8266 firmwares)
  static const String schemaAServiceUuid =
      '12345678-1234-1234-1234-123456789abc';
  static const String schemaASsidCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000001';
  static const String schemaAPassCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000002';
  static const String schemaAServerCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000003';
  static const String schemaAPortCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000004';
  static const String schemaAAccountCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000005';
  static const String schemaABulkJsonCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000014';

  /// Standardized BLE Schema B (Smart Switch ESP32/ESP8266 firmwares)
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
    'GPS-',
    'GLP-',
    'SENSOR-',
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
            model: _inferModelFromAdv(advName, serviceUuids),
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
      try {
        await handle.requestMtu(256);
      } catch (_) {
        // Negotiated automatically on iOS.
      }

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

      if (txChar != null && txChar.properties.read) {
        final rawTx = await txChar.read();
        if (rawTx.isNotEmpty) {
          final parsed =
              _tryParseJsonMap(utf8.decode(rawTx, allowMalformed: true));
          if (parsed != null) {
            resolvedDeviceId =
                (parsed['device_id'] ?? parsed['chip_id'] ?? resolvedDeviceId)
                    .toString();
            resolvedModel = parsed['model']?.toString() ?? resolvedModel;
            resolvedFw = parsed['version']?.toString() ?? resolvedFw;
          }
        }
      }

      Completer<String>? txAckCompleter;
      StreamSubscription<List<int>>? notifySub;
      if (txChar != null && txChar.properties.notify) {
        txAckCompleter = Completer<String>();
        await txChar.setNotifyValue(true);
        notifySub = txChar.onValueReceived.listen((bytes) {
          if (bytes.isNotEmpty && !txAckCompleter!.isCompleted) {
            txAckCompleter.complete(utf8.decode(bytes, allowMalformed: true));
          }
        });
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
        await _writeChunked(bulkWriteChar, utf8.encode(jsonStr));
      } else if (isSchemaA && schemaAChars.isNotEmpty) {
        await _writeOptionalChar(schemaAChars[schemaASsidCharUuid], credentials.ssid);
        await _writeOptionalChar(schemaAChars[schemaAPassCharUuid], credentials.password);
        await _writeOptionalChar(
          schemaAChars[schemaAServerCharUuid],
          credentials.mqttHost ?? credentials.serverName,
        );
        await _writeOptionalChar(
          schemaAChars[schemaAPortCharUuid],
          '${credentials.mqttPort ?? credentials.serverPort}',
        );
        await _writeOptionalChar(
          schemaAChars[schemaAAccountCharUuid],
          credentials.selfApiKey,
        );
      } else if (bulkWriteChar != null) {
        final jsonStr =
            prebuiltSchemaBJson ?? jsonEncode(credentials.toBleOrSoftApJson());
        await _writeChunked(bulkWriteChar, utf8.encode(jsonStr));
      }

      if (txAckCompleter != null) {
        await txAckCompleter.future.timeout(
          const Duration(seconds: 3),
          onTimeout: () => '',
        );
      }
      await notifySub?.cancel();
      await handle.disconnect();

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
          firmwareVersion: resolvedFw ?? '3.7.1',
          macOrBssid: candidate.macOrBssid,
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
    String text,
  ) async {
    if (ch == null || text.isEmpty) return;
    await _writeChunked(ch, utf8.encode(text));
  }

  static Future<void> _writeChunked(
    BluetoothCharacteristic ch,
    List<int> bytes,
  ) async {
    final withoutResp = !ch.properties.write && ch.properties.writeWithoutResponse;
    const chunkSize = 180;
    for (var offset = 0; offset < bytes.length; offset += chunkSize) {
      final end =
          (offset + chunkSize < bytes.length) ? offset + chunkSize : bytes.length;
      await ch.write(
        bytes.sublist(offset, end),
        withoutResponse: withoutResp,
      );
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

  static String _inferModelFromAdv(String advName, Set<String> serviceUuids) {
    final upper = advName.toUpperCase();
    if (upper.startsWith('GPS-')) return 'GPS Tracker';
    if (upper.startsWith('GLP-') || upper.startsWith('SENSOR-')) {
      return 'GLP Sensor';
    }
    if (serviceUuids.contains(schemaAServiceUuid)) {
      return 'Telemetry / GPS Module';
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
