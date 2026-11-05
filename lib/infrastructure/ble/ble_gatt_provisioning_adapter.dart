import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/device_configuration_state.dart';
import '../../domain/entities/discovered_candidate.dart';
import '../../domain/entities/provisioning_credentials.dart';
import '../../domain/repositories/i_ble_provisioning_repository.dart';
import '../../presentation/l10n/presentation_labels.dart';

final class BleGattProvisioningAdapter
    implements IBleProvisioningRepository, IBleConfigurationInspector {
  /// Standardized BLE Schema A (`Relay_Wifi_Esp32`, `GPS-ESP32`, `GLP_Presure`)
  static const String schemaAServiceUuid =
      '12345678-1234-1234-1234-123456789abc';
  static const String schemaAApnCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000001';
  static const String schemaAApnUserCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000002';
  static const String schemaAApnPassCharUuid =
      'aaaaaaaa-bbbb-cccc-dddd-000000000003';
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

  Future<bool> _isBluetoothRadioOn() async {
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
      return true;
    }
    try {
      final state = await FlutterBluePlus.adapterState.first.timeout(
        const Duration(milliseconds: 1200),
        onTimeout: () => BluetoothAdapterState.on,
      );
      return state != BluetoothAdapterState.off &&
          state != BluetoothAdapterState.turningOff;
    } on MissingPluginException {
      return true;
    } catch (_) {
      return true;
    }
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
            recoveryHint:
                'Activa los permisos de dispositivos cercanos y ubicación en Ajustes.',
          ),
        );
      }

      if (!await _isBluetoothRadioOn()) {
        return const Err(
          BluetoothDisabledFailure(
            'El Bluetooth está desactivado en tu teléfono.',
            recoveryHint:
                'Activa Bluetooth para detectar y configurar dispositivos cercanos.',
          ),
        );
      }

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
          final inferredModel =
              inferModelFromAdvertisement(advName, serviceUuids);
          final advInspection = extractInspectionFromManufacturerData(
            r.advertisementData.manufacturerData,
            model: inferredModel,
            candidateName: advName,
          );
          final effectiveModel = (advInspection != null &&
                  advInspection.deviceFamily != DeviceFamilyId.unknown)
              ? advInspection.deviceFamily.canonicalModel
              : inferredModel;
          final commercialName = PresentationLabels.sanitizeCandidateName(
            advName,
            extractedId,
            family: advInspection?.deviceFamily,
          );

          found[remoteId] = DiscoveredCandidate(
            id: extractedId,
            displayName: commercialName,
            transport: CandidateTransport.bleGatt,
            rssi: r.rssi,
            serviceUuid: serviceUuids.isNotEmpty ? serviceUuids.first : null,
            macOrBssid: remoteId,
            model: effectiveModel,
            inspection: advInspection ?? found[remoteId]?.inspection,
          );
        }
      });

      await FlutterBluePlus.startScan(timeout: timeout);

      // Early exit once nearby candidates are discovered (after a 1.4s settle window)
      final startedAt = DateTime.now();
      while (DateTime.now().difference(startedAt) < timeout) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        final elapsed = DateTime.now().difference(startedAt);
        if (found.isNotEmpty &&
            elapsed >= const Duration(milliseconds: 1400)) {
          break;
        }
      }

      try {
        await FlutterBluePlus.stopScan();
      } catch (_) {}
      await sub.cancel();

      final sorted = found.values.toList()
        ..sort((a, b) => (b.rssi ?? -100).compareTo(a.rssi ?? -100));
      return Ok(sorted);
    } catch (e) {
      final lower = e.toString().toLowerCase();
      if (lower.contains('bluetooth must be turned on') ||
          lower.contains('adapter is off') ||
          lower.contains('bluetooth_off')) {
        return const Err(
          BluetoothDisabledFailure(
            'El Bluetooth está desactivado en tu teléfono.',
            recoveryHint: 'Activa Bluetooth e inténtalo nuevamente.',
          ),
        );
      }
      return Err(TransportFailure('No se pudo escanear por Bluetooth: $e'));
    }
  }

  /// Parses BLE Manufacturer Data (`0xFFFF` -> `'V', 'S', stateCode, [deviceCode, provFlags]`)
  /// emitted by platform firmware (5-byte legacy and 7-byte extended frames).
  static DeviceStateInspection? extractInspectionFromManufacturerData(
    Map<int, List<int>> manufacturerData, {
    String? model,
    String? candidateName,
  }) {
    for (final entry in manufacturerData.entries) {
      final bytes = entry.value;
      if (entry.key == 0xFFFF &&
          bytes.length >= 3 &&
          bytes[0] == 0x56 &&
          bytes[1] == 0x53) {
        return DeviceStateInspection.fromBleManufacturerStateByte(
          bytes[2],
          model: model,
          deviceCode: bytes.length >= 4 ? bytes[3] : null,
          provFlags: bytes.length >= 5 ? bytes[4] : null,
          candidateName: candidateName,
        );
      }
      if (bytes.length >= 5 &&
          bytes[0] == 0xFF &&
          bytes[1] == 0xFF &&
          bytes[2] == 0x56 &&
          bytes[3] == 0x53) {
        return DeviceStateInspection.fromBleManufacturerStateByte(
          bytes[4],
          model: model,
          deviceCode: bytes.length >= 6 ? bytes[5] : null,
          provFlags: bytes.length >= 7 ? bytes[6] : null,
          candidateName: candidateName,
        );
      }
    }
    return null;
  }

  @override
  Future<Result<DeviceStateInspection>> inspectCandidateConfiguration(
    DiscoveredCandidate candidate,
  ) async {
    final handle = _deviceHandles[candidate.macOrBssid ?? ''];
    if (handle == null) {
      if (candidate.inspection != null) {
        return Ok(candidate.inspection!);
      }
      return const Err(
        ConnectionLostFailure(
          'No se encontró el enlace cercano del dispositivo.',
          recoveryHint: 'Acerca tu teléfono al dispositivo y actualiza la búsqueda.',
        ),
      );
    }

    try {
      await _connectWithRetry(handle);
      try {
        await handle.requestMtu(512);
      } catch (_) {}

      final services = await handle.discoverServices();
      BluetoothCharacteristic? infoChar;
      for (final svc in services) {
        final svcId = svc.uuid.str128.toLowerCase();
        if (svcId == schemaAServiceUuid) {
          for (final ch in svc.characteristics) {
            if (ch.uuid.str128.toLowerCase() == schemaABulkJsonCharUuid &&
                ch.properties.read) {
              infoChar = ch;
              break;
            }
          }
        } else if (svcId == schemaBServiceUuid) {
          for (final ch in svc.characteristics) {
            if (ch.uuid.str128.toLowerCase() == schemaBCharTxUuid &&
                ch.properties.read) {
              infoChar = ch;
              break;
            }
          }
        }
      }

      if (infoChar == null) {
        await handle.disconnect();
        if (candidate.inspection != null) {
          return Ok(candidate.inspection!);
        }
        return Ok(
          DeviceStateInspection(
            status: DeviceConfigurationStatus.unknown,
            inProvisioningMode: true,
            compatibleMethods: DeviceStateInspection.resolveCompatibleMethods(
              model: candidate.model,
            ),
          ),
        );
      }

      final rawBytes = await infoChar.read();
      await handle.disconnect();

      if (rawBytes.isNotEmpty) {
        final parsed =
            _tryParseJsonMap(utf8.decode(rawBytes, allowMalformed: true));
        if (parsed != null) {
          return Ok(
            DeviceStateInspection.fromPayloadMap(
              parsed,
              fallbackModel: candidate.model,
              candidateName: candidate.displayName,
            ),
          );
        }
      }

      if (candidate.inspection != null) {
        return Ok(candidate.inspection!);
      }
      return Ok(
        DeviceStateInspection(
          status: DeviceConfigurationStatus.unknown,
          inProvisioningMode: true,
          compatibleMethods: DeviceStateInspection.resolveCompatibleMethods(
            model: candidate.model,
          ),
        ),
      );
    } catch (e) {
      try {
        await handle.disconnect();
      } catch (_) {}
      if (candidate.inspection != null) {
        return Ok(candidate.inspection!);
      }
      return Err(
        ConnectionLostFailure(
          'Se perdió la comunicación con el dispositivo al consultar su estado: $e',
          recoveryHint: 'Acerca tu teléfono al dispositivo e inténtalo nuevamente.',
        ),
      );
    }
  }

  Future<void> _connectWithRetry(BluetoothDevice handle) async {
    try {
      await handle.connect(timeout: const Duration(seconds: 10));
    } catch (_) {
      try {
        await handle.disconnect();
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 450));
      await handle.connect(timeout: const Duration(seconds: 10));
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
  /// Schema B (`RX`/`TX` notify ACK), `0xFFF0`, and `0xBBB0` / `0xFE07`,
  /// awaiting live Wi-Fi association confirmation (`wifi_connected` / `OK` vs `auth_failed`).
  Future<Result<DiscoveredCandidate>> provisionOverBleWithCustomPayload({
    required DiscoveredCandidate candidate,
    required ProvisioningCredentials credentials,
    String? prebuiltSchemaAJson,
    String? prebuiltSchemaBJson,
    VoidCallback? onDeviceConnectingWifi,
  }) async {
    if (!await _isBluetoothRadioOn()) {
      return const Err(
        BluetoothDisabledFailure(
          'El Bluetooth se desactivó antes de enviar la configuración.',
          recoveryHint: 'Activa Bluetooth e inténtalo nuevamente.',
        ),
      );
    }

    final handle = _deviceHandles[candidate.macOrBssid ?? ''];
    if (handle == null) {
      return const Err(
        ConnectionLostFailure(
          'La sesión del dispositivo expiró. Vuelve a buscar.',
          recoveryHint: 'Pulsa actualizar para volver a detectar el dispositivo.',
        ),
      );
    }

    try {
      await _connectWithRetry(handle);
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
      BluetoothCharacteristic? saveNotifyChar;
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
            } else if (chId == schemaASaveCharUuid && ch.properties.notify) {
              saveNotifyChar = ch;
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
      DeviceStateInspection? resolvedInspection = candidate.inspection;

      final identityReadChar = (isSchemaA &&
              bulkWriteChar != null &&
              bulkWriteChar.properties.read)
          ? bulkWriteChar
          : ((txChar != null && txChar.properties.read) ? txChar : null);

      if (identityReadChar != null) {
        try {
          final rawIdentity = await identityReadChar.read();
          if (rawIdentity.isNotEmpty) {
            final parsed = _tryParseJsonMap(
              utf8.decode(rawIdentity, allowMalformed: true),
            );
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
              resolvedInspection = DeviceStateInspection.fromPayloadMap(
                parsed,
                fallbackModel: resolvedModel,
                candidateName: candidate.displayName,
              );
              if (resolvedInspection.deviceFamily != DeviceFamilyId.unknown &&
                  (resolvedModel == null ||
                      resolvedModel.isEmpty ||
                      resolvedModel == 'Smart Switch')) {
                resolvedModel = resolvedInspection.deviceFamily.canonicalModel;
              }
            }
          }
        } catch (_) {
          // Optional identity/state read before write.
        }
      }

      final notifyChar = txChar ??
          ((bulkWriteChar != null && bulkWriteChar.properties.notify)
              ? bulkWriteChar
              : saveNotifyChar);

      Completer<String>? finalAckCompleter;
      StreamSubscription<List<int>>? notifySub;
      var receivedIntermediateConnecting = false;
      String? reportedDeviceIp;

      if (notifyChar != null && notifyChar.properties.notify) {
        finalAckCompleter = Completer<String>();
        try {
          await notifyChar.setNotifyValue(true);
          notifySub = notifyChar.onValueReceived.listen((bytes) {
            if (bytes.isEmpty || finalAckCompleter!.isCompleted) return;
            final text = utf8.decode(bytes, allowMalformed: true).trim();
            if (text.isEmpty) return;

            final parsed = _tryParseJsonMap(text);
            if (parsed != null) {
              final ackType = parsed['ack']?.toString().toLowerCase() ?? '';
              final stageType = parsed['stage']?.toString().toLowerCase() ?? '';
              if (ackType == 'received' ||
                  stageType == 'connecting_wifi' ||
                  stageType == 'connecting_cellular') {
                receivedIntermediateConnecting = true;
                onDeviceConnectingWifi?.call();
                return; // Wait for final wifi_connected / adopted or error notification!
              }
              final ipStr = parsed['ip']?.toString().trim();
              if (ipStr != null && ipStr.isNotEmpty) {
                reportedDeviceIp = ipStr;
              }
            }
            finalAckCompleter.complete(text);
          });
        } catch (_) {
          finalAckCompleter = null;
        }
      }

      if (isSchemaA && bulkWriteChar != null) {
        final jsonStr = buildSchemaAPayloadJson(
          credentials: credentials,
          resolvedDeviceId: resolvedDeviceId,
          prebuiltSchemaAJson: prebuiltSchemaAJson,
        );
        await _writeChunked(
          bulkWriteChar,
          utf8.encode(jsonStr),
          chunkSize: maxWriteChunk,
        );
      } else if (isSchemaA && schemaAChars.isNotEmpty) {
        if (credentials.ssid.trim().isNotEmpty) {
          await _writeOptionalChar(
            schemaAChars[schemaASsidCharUuid],
            credentials.ssid.trim(),
            chunkSize: maxWriteChunk,
          );
          await _writeOptionalChar(
            schemaAChars[schemaAPassCharUuid],
            credentials.password,
            chunkSize: maxWriteChunk,
            allowEmpty: true,
          );
        }
        if (credentials.apn != null && credentials.apn!.trim().isNotEmpty) {
          await _writeOptionalChar(
            schemaAChars[schemaAApnCharUuid],
            credentials.apn!.trim(),
            chunkSize: maxWriteChunk,
          );
        }
        if (credentials.apnUser != null &&
            credentials.apnUser!.trim().isNotEmpty) {
          await _writeOptionalChar(
            schemaAChars[schemaAApnUserCharUuid],
            credentials.apnUser!.trim(),
            chunkSize: maxWriteChunk,
          );
        }
        if (credentials.apnPassword != null &&
            credentials.apnPassword!.isNotEmpty) {
          await _writeOptionalChar(
            schemaAChars[schemaAApnPassCharUuid],
            credentials.apnPassword!,
            chunkSize: maxWriteChunk,
          );
        }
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
        if (credentials.bindToken != null &&
            credentials.bindToken!.trim().isNotEmpty) {
          await _writeOptionalChar(
            schemaAChars[schemaABindTokenCharUuid],
            credentials.bindToken!.trim(),
            chunkSize: maxWriteChunk,
          );
        }
        await _writeOptionalChar(
          schemaAChars[schemaASaveCharUuid],
          '1',
          chunkSize: maxWriteChunk,
        );
      } else if (bulkWriteChar != null) {
        final jsonStr = buildSchemaBPayloadJson(
          credentials: credentials,
          prebuiltSchemaBJson: prebuiltSchemaBJson,
        );
        await _writeChunked(
          bulkWriteChar,
          utf8.encode(jsonStr),
          chunkSize: maxWriteChunk,
        );
      }

      var ackText = '';
      if (finalAckCompleter != null) {
        // Wait up to 19.5s when firmware notifies `connecting_wifi` (live 13s STA test),
        // or 4.5s for legacy immediate-ACK firmwares.
        ackText = await finalAckCompleter.future.timeout(
          const Duration(milliseconds: 4500),
          onTimeout: () async {
            if (!receivedIntermediateConnecting) return '';
            return finalAckCompleter!.future.timeout(
              const Duration(seconds: 15),
              onTimeout: () => '',
            );
          },
        );
      }
      await notifySub?.cancel();
      await handle.disconnect();

      final failureFromAck = classifyBleAckFailure(ackText);
      if (failureFromAck != null) {
        return Err(failureFromAck);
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
          ipAddress: reportedDeviceIp ?? candidate.ipAddress,
          inspection: resolvedInspection,
        ),
      );
    } catch (e) {
      try {
        await handle.disconnect();
      } catch (_) {}
      return Err(
        ConnectionLostFailure(
          'Se interrumpió la conexión cercana con el dispositivo: $e',
          recoveryHint:
              'Mantén el teléfono cerca del dispositivo e inténtalo nuevamente.',
        ),
      );
    }
  }

  /// Maps firmware BLE notification error codes (`auth_failed`, `ap_not_found`,
  /// `connect_timeout`, `invalid_json`) to typed domain failures.
  static AppFailure? classifyBleAckFailure(String rawAck) {
    final trimmed = rawAck.trim();
    if (trimmed.isEmpty) return null;

    final parsed = _tryParseJsonMap(trimmed);
    if (parsed != null) {
      final ack = parsed['ack']?.toString().toLowerCase() ?? '';
      final status = parsed['status']?.toString().toUpperCase() ?? '';
      final reason = parsed['reason']?.toString().toLowerCase() ?? '';
      if (ack == 'error' || status.startsWith('ERROR')) {
        return switch (reason) {
          'auth_failed' => const InvalidCredentialsFailure(
              'No se pudo conectar a la red: la contraseña Wi-Fi es incorrecta.',
              recoveryHint:
                  'Verifica la contraseña de tu red Wi-Fi e inténtalo nuevamente.',
            ),
          'ap_not_found' => const InvalidCredentialsFailure(
              'No se pudo conectar a la red: el dispositivo no encontró la red seleccionada.',
              recoveryHint:
                  'Asegúrate de elegir una red Wi-Fi de 2.4 GHz con buena señal.',
            ),
          'connect_timeout' => const TimeoutFailure(
              'No se pudo conectar a la red dentro del tiempo esperado.',
              recoveryHint:
                  'Acerca el dispositivo al router Wi-Fi y verifica la contraseña.',
            ),
          'invalid_apn' => const InvalidCredentialsFailure(
              'No se pudo conectar con el APN indicado.',
              recoveryHint:
                  'Verifica el APN de datos móviles del operador e inténtalo nuevamente.',
            ),
          'sim_missing' || 'cellular_failed' => const InvalidCredentialsFailure(
              'No se detectó conexión de datos móviles en el dispositivo.',
              recoveryHint:
                  'Verifica que la tarjeta SIM esté insertada y tenga cobertura.',
            ),
          'invalid_ssid' || 'invalid_json' || 'invalid_frame' =>
            const DeviceRejectedCredentialsFailure(
              'El dispositivo rechazó el formato de configuración enviado.',
              recoveryHint:
                  'Verifica el nombre de la red Wi-Fi e inténtalo nuevamente.',
            ),
          _ => const InvalidCredentialsFailure(
              'No se pudo conectar a la red Wi-Fi seleccionada.',
              recoveryHint:
                  'Revisa la contraseña y que la red opere en 2.4 GHz.',
            ),
        };
      }
      return null;
    }

    final lower = trimmed.toLowerCase();
    if (lower.contains('invalid_json') || lower.contains('invalid_frame')) {
      return const DeviceRejectedCredentialsFailure(
        'El dispositivo rechazó la configuración enviada.',
        recoveryHint: 'Inténtalo nuevamente manteniendo el teléfono cerca.',
      );
    }
    if (lower.contains('wifi_failed') || lower.contains('auth_failed')) {
      return const InvalidCredentialsFailure(
        'No se pudo conectar a la red: verifica la contraseña Wi-Fi.',
        recoveryHint: 'Revisa la contraseña e inténtalo nuevamente.',
      );
    }
    if (lower.startsWith('error:')) {
      return const DeviceRejectedCredentialsFailure(
        'No se pudo aplicar la configuración en el dispositivo.',
        recoveryHint: 'Inténtalo nuevamente.',
      );
    }
    return null;
  }

  static Future<void> _writeOptionalChar(
    BluetoothCharacteristic? ch,
    String text, {
    int chunkSize = 180,
    bool allowEmpty = false,
  }) async {
    if (ch == null || (!allowEmpty && text.isEmpty)) return;
    await _writeChunked(ch, utf8.encode(text), chunkSize: chunkSize);
  }

  static Future<void> _writeChunked(
    BluetoothCharacteristic ch,
    List<int> bytes, {
    int chunkSize = 180,
  }) async {
    final withoutResp =
        !ch.properties.write && ch.properties.writeWithoutResponse;
    final effectiveChunk = chunkSize < 20 ? 180 : chunkSize;
    if (bytes.isEmpty) {
      await ch.write(const <int>[], withoutResponse: withoutResp);
      return;
    }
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
    if (upper.startsWith('FLIGO-')) {
      return 'Fligo-IoT';
    }
    if (upper.startsWith('TOOUR-')) {
      return 'Toour-IoT';
    }
    if (upper.startsWith('GLP-') ||
        upper.startsWith('SENSOR-') ||
        upper.startsWith('TANK-')) {
      return 'GLP-Sensor';
    }
    if (upper.startsWith('GPS-') ||
        upper.startsWith('GV50') ||
        upper.startsWith('TRACK-')) {
      return 'GPS-ESP32';
    }
    if (upper.startsWith('RELAY-') ||
        upper.startsWith('SWITCH-') ||
        upper.startsWith('VESIS-') ||
        upper.startsWith('PLUG-') ||
        upper.startsWith('MINIR')) {
      return 'Relay-Wifi';
    }
    return 'Smart Switch';
  }

  /// Builds Schema A JSON merging non-secret server bundle metadata (`bind_token`,
  /// `ota_hmac_key`) while strictly enforcing local phone Wi-Fi, APN, and broker credentials
  /// (and stripping empty Wi-Fi fields on `apn` / `adopt_only` flows so stored Wi-Fi is preserved).
  static String buildSchemaAPayloadJson({
    required ProvisioningCredentials credentials,
    required String resolvedDeviceId,
    String? prebuiltSchemaAJson,
  }) {
    final merged = <String, dynamic>{};
    if (prebuiltSchemaAJson != null && prebuiltSchemaAJson.trim().isNotEmpty) {
      final parsed = _tryParseJsonMap(prebuiltSchemaAJson);
      if (parsed != null) {
        merged.addAll(parsed);
      }
    }
    final effectiveHost = credentials.mqttHost ?? credentials.serverName;
    final effectivePort = credentials.mqttPort ?? credentials.serverPort;
    if (credentials.ssid.trim().isNotEmpty) {
      merged['wifi_ssid'] = credentials.ssid;
      merged['ssid'] = credentials.ssid;
      merged['wifi_pass'] = credentials.password;
      merged['pass'] = credentials.password;
      merged['password'] = credentials.password;
    } else {
      for (final key in const <String>[
        'wifi_ssid',
        'ssid',
        'wifi_pass',
        'pass',
        'password',
      ]) {
        if ((merged[key]?.toString() ?? '').isEmpty) {
          merged.remove(key);
        }
      }
    }
    if (credentials.apn != null && credentials.apn!.trim().isNotEmpty) {
      merged['apn'] = credentials.apn!.trim();
    }
    if (credentials.apnUser != null && credentials.apnUser!.trim().isNotEmpty) {
      merged['apn_user'] = credentials.apnUser!.trim();
    }
    if (credentials.apnPassword != null &&
        credentials.apnPassword!.isNotEmpty) {
      merged['apn_pass'] = credentials.apnPassword!;
    }
    if (credentials.emergencyPhone != null &&
        credentials.emergencyPhone!.trim().isNotEmpty) {
      merged['emergency_phone'] = credentials.emergencyPhone!.trim();
    }
    if (credentials.bindToken != null &&
        credentials.bindToken!.trim().isNotEmpty) {
      merged['bind_token'] = credentials.bindToken!.trim();
    }
    merged['mqtt_broker'] = effectiveHost;
    merged['server'] = effectiveHost;
    merged['mqtt_port'] = effectivePort;
    merged['port'] = effectivePort;
    if (credentials.selfApiKey.isNotEmpty) {
      merged['account'] = credentials.selfApiKey;
      merged['mqtt_user'] = credentials.selfApiKey;
      merged['mqtt_pass'] = credentials.selfApiKey;
    }
    if (resolvedDeviceId.isNotEmpty) {
      merged['device_id'] = resolvedDeviceId;
    }
    if (credentials.deviceKey.isNotEmpty) {
      merged['device_key'] = credentials.deviceKey;
      merged['devicekey'] = credentials.deviceKey;
    }
    return jsonEncode(merged);
  }

  /// Builds Schema B JSON merging server bundle fields while strictly enforcing
  /// local phone Wi-Fi / APN / account adoption credentials.
  static String buildSchemaBPayloadJson({
    required ProvisioningCredentials credentials,
    String? prebuiltSchemaBJson,
  }) {
    final merged = <String, dynamic>{};
    if (prebuiltSchemaBJson != null && prebuiltSchemaBJson.trim().isNotEmpty) {
      final parsed = _tryParseJsonMap(prebuiltSchemaBJson);
      if (parsed != null) {
        merged.addAll(parsed);
      }
    }
    merged.addAll(credentials.toBleOrSoftApJson());
    if (credentials.ssid.trim().isNotEmpty) {
      merged['ssid'] = credentials.ssid;
      merged['wifi_ssid'] = credentials.ssid;
      merged['password'] = credentials.password;
      merged['pass'] = credentials.password;
    } else {
      for (final key in const <String>[
        'wifi_ssid',
        'ssid',
        'wifi_pass',
        'pass',
        'password',
      ]) {
        if ((merged[key]?.toString() ?? '').isEmpty) {
          merged.remove(key);
        }
      }
    }
    final effectiveHost = credentials.mqttHost ?? credentials.serverName;
    final effectivePort = credentials.mqttPort ?? credentials.serverPort;
    merged['server'] = effectiveHost;
    merged['mqtt_broker'] = effectiveHost;
    merged['port'] = effectivePort;
    merged['mqtt_port'] = effectivePort;
    if (credentials.selfApiKey.isNotEmpty) {
      merged['account'] = credentials.selfApiKey;
      merged['mqtt_user'] = credentials.selfApiKey;
      merged['mqtt_pass'] = credentials.selfApiKey;
    }
    return jsonEncode(merged);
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
