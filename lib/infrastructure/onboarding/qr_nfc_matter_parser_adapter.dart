import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:nfc_manager/nfc_manager.dart';

import '../../core/errors/app_failure.dart';
import '../../core/result/result.dart';
import '../../domain/entities/matter_setup_payload.dart';
import '../../domain/repositories/i_qr_nfc_repository.dart';

/// Parses QR codes and NFC NDEF payloads supported by `IoT.App`:
/// 1. Matter `MT:...` Base-38 Setup Payloads
/// 2. Compatible SoftAP QR (`https://iotplatform.local/add-ap-device?ssid=IOT-...`)
/// 3. NFC tag (`https://iotplatform.local/nfc?type=NFC_TAG&id=...`)
/// 4. Device QR JSON (`{"id":"1000ae6123","devicekey":"...","uiid":32,"model":"PSC-B67-GL"}`)
/// 5. Standard `WIFI:S:<ssid>;T:WPA;P:<password>;;` QR codes
final class QrNfcMatterParserAdapter implements IQrNfcRepository {
  static const String _base38Alphabet =
      '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-.';

  @override
  Result<OnboardingPayload> parsePayload(String rawPayload) {
    final trimmed = rawPayload.trim();
    if (trimmed.isEmpty) {
      return const Err(ValidationFailure('Empty QR / NFC payload.'));
    }

    // 1. Matter Setup Code (`MT:...`)
    if (trimmed.toUpperCase().startsWith('MT:')) {
      return decodeMatterBase38(trimmed).fold(
        onOk: (matter) => Ok(
          OnboardingPayload(
            kind: OnboardingPayloadKind.matterSetupCode,
            rawValue: trimmed,
            matterPayload: matter,
          ),
        ),
        onErr: Err.new,
      );
    }

    // 2. Standard Wi-Fi QR (`WIFI:S:MySsid;T:WPA;P:MyPass;;`)
    if (trimmed.startsWith('WIFI:')) {
      // MECARD: los campos admiten caracteres escapados (\; \: \, \\), así que se
      // consume el escape como unidad y luego se des-escapa para no truncar en \;.
      final ssidMatch = RegExp(r'S:((?:\\.|[^;\\])*);').firstMatch(trimmed);
      final pwdMatch = RegExp(r'P:((?:\\.|[^;\\])*);').firstMatch(trimmed);
      if (ssidMatch == null) {
        return const Err(ValidationFailure('Malformed WIFI: QR code (missing S:).'));
      }
      String unescapeMecard(String v) =>
          v.replaceAllMapped(RegExp(r'\\(.)'), (m) => m.group(1)!);
      return Ok(
        OnboardingPayload(
          kind: OnboardingPayloadKind.wifiNetworkQr,
          rawValue: trimmed,
          wifiSsid: unescapeMecard(ssidMatch.group(1)!),
          wifiPassword: unescapeMecard(pwdMatch?.group(1) ?? ''),
        ),
      );
    }

    // 3. URL-based payloads (`add-ap-device` or `NFC_TAG`)
    final uri = Uri.tryParse(trimmed);
    if (uri != null && (uri.isScheme('http') || uri.isScheme('https'))) {
      final typeParam = uri.queryParameters['type']?.toUpperCase();
      if (typeParam == 'NFC_TAG' ||
          typeParam == 'NFC' ||
          uri.path.toLowerCase().contains('nfc')) {
        return Ok(
          OnboardingPayload(
            kind: OnboardingPayloadKind.nfcDeviceTag,
            rawValue: trimmed,
            nfcTagId: uri.queryParameters['id'] ?? trimmed,
          ),
        );
      }

      final apSsid = uri.queryParameters['ssid'];
      if (apSsid != null && apSsid.isNotEmpty) {
        final devId = apSsid.replaceFirst(
          RegExp(r'^(IOT-|VESIS-|DEVICE-|SWITCH-)', caseSensitive: false),
          '',
        );
        return Ok(
          OnboardingPayload(
            kind: OnboardingPayloadKind.compatibleApQrUrl,
            rawValue: trimmed,
            softApSsid: apSsid,
            deviceId: devId,
          ),
        );
      }
    }

    // 4. JSON Device Label QR (`{"id":"1000ae6123","uiid":32,"model":"PSC-B67-GL"}`)
    // Security: never accept `devicekey` from untrusted QR/NFC stickers; the key is
    // issued by `IoT.Api` or negotiated directly with the device during pairing.
    if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
      try {
        final map = jsonDecode(trimmed);
        if (map is Map<String, dynamic>) {
          final id = (map['deviceid'] ?? map['id'] ?? '').toString();
          final apSsid = map['ssid']?.toString() ??
              (id.isNotEmpty ? 'IOT-$id' : null);
          return Ok(
            OnboardingPayload(
              kind: OnboardingPayloadKind.deviceJsonQr,
              rawValue: trimmed,
              deviceId: id.isNotEmpty ? id : null,
              softApSsid: apSsid,
              model: map['model']?.toString(),
              uiid: int.tryParse('${map['uiid'] ?? ''}'),
            ),
          );
        }
      } catch (_) {
        return const Err(ValidationFailure('Invalid JSON in QR/NFC payload.'));
      }
    }

    // 5. Bare IOT-<deviceId> / VESIS-<deviceId> text label
    final prefixMatch = RegExp(
      r'^(IOT-|VESIS-|DEVICE-|SWITCH-)(.+)$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (prefixMatch != null) {
      return Ok(
        OnboardingPayload(
          kind: OnboardingPayloadKind.compatibleApQrUrl,
          rawValue: trimmed,
          softApSsid: trimmed,
          deviceId: prefixMatch.group(2),
        ),
      );
    }

    return const Err(
      ValidationFailure(
        'Código de vinculación no reconocido. Escanea el código QR de la etiqueta del equipo.',
      ),
    );
  }

  /// Decodes a Matter Base-38 `MT:...` string into its 88-bit commissioning fields.
  static Result<MatterSetupPayload> decodeMatterBase38(String code) {
    final clean = code.trim().toUpperCase();
    if (!clean.startsWith('MT:')) {
      return const Err(ValidationFailure('Matter setup code must start with MT:'));
    }
    final body = clean.substring(3);
    if (body.length < 19) {
      return const Err(
        ValidationFailure('Matter Base-38 payload must be at least 19 characters.'),
      );
    }

    final bytes = <int>[];
    var i = 0;
    while (i < body.length) {
      final rem = body.length - i;
      final chunkLen = rem >= 5 ? 5 : (rem >= 4 ? 4 : 2);
      if (i + chunkLen > body.length) {
        return const Err(ValidationFailure('Truncated Matter Base-38 group.'));
      }

      var value = 0;
      var multiplier = 1;
      for (var j = 0; j < chunkLen; j++) {
        final idx = _base38Alphabet.indexOf(body[i + j]);
        if (idx < 0) {
          return Err(
            ValidationFailure('Invalid Base-38 character "${body[i + j]}".'),
          );
        }
        value += idx * multiplier;
        multiplier *= 38;
      }

      final outByteCount = chunkLen == 5 ? 3 : (chunkLen == 4 ? 2 : 1);
      for (var b = 0; b < outByteCount; b++) {
        bytes.add((value >> (b * 8)) & 0xFF);
      }
      i += chunkLen;
    }

    if (bytes.length < 11) {
      return const Err(ValidationFailure('Decoded Matter payload shorter than 11 bytes.'));
    }

    int readBits(Uint8List buf, int bitOffset, int bitCount) {
      var result = 0;
      for (var k = 0; k < bitCount; k++) {
        final bitPos = bitOffset + k;
        final byteIdx = bitPos >> 3;
        final bitInByte = bitPos & 7;
        final bit = (buf[byteIdx] >> bitInByte) & 1;
        result |= (bit << k);
      }
      return result;
    }

    final raw = Uint8List.fromList(bytes);
    final version = readBits(raw, 0, 3);
    final vendorId = readBits(raw, 3, 16);
    final productId = readBits(raw, 19, 16);
    final commissioningFlow = readBits(raw, 35, 2);
    final discoveryMask = readBits(raw, 37, 8);
    final discriminator = readBits(raw, 45, 12);
    final passcode = readBits(raw, 57, 27);

    return Ok(
      MatterSetupPayload(
        version: version,
        vendorId: vendorId,
        productId: productId,
        commissioningFlow: commissioningFlow,
        discoveryCapabilitiesMask: discoveryMask,
        discriminator: discriminator,
        setupPinCode: passcode,
      ),
    );
  }

  @override
  Future<Result<OnboardingPayload>> readSingleNfcTag({
    Duration timeout = const Duration(seconds: 15),
  }) async {
    try {
      final available = await NfcManager.instance.isAvailable();
      if (!available) {
        return const Err(
          PermissionFailure('NFC hardware is disabled or unavailable on this phone.'),
        );
      }

      final completer = Completer<Result<OnboardingPayload>>();

      await NfcManager.instance.startSession(
        onDiscovered: (NfcTag tag) async {
          try {
            final ndef = Ndef.from(tag);
            final cached = ndef?.cachedMessage;
            if (cached == null || cached.records.isEmpty) {
              if (!completer.isCompleted) {
                completer.complete(
                  const Err(ValidationFailure('NFC tag contains no NDEF records.')),
                );
              }
              return;
            }

            for (final rec in cached.records) {
              final text = _decodeNdefRecordPayload(rec);
              if (text != null && text.isNotEmpty) {
                final parsed = parsePayload(text);
                if (parsed.isOk && !completer.isCompleted) {
                  completer.complete(parsed);
                  return;
                }
              }
            }

            if (!completer.isCompleted) {
              completer.complete(
                const Err(
                  ValidationFailure('NFC tag NDEF payload is not a valid IoT.App device record.'),
                ),
              );
            }
          } finally {
            await NfcManager.instance.stopSession();
          }
        },
      );

      return await completer.future.timeout(
        timeout,
        onTimeout: () async {
          await NfcManager.instance.stopSession();
          return const Err(TimeoutFailure('NFC tag scan timed out.'));
        },
      );
    } catch (e) {
      try {
        await NfcManager.instance.stopSession();
      } catch (_) {}
      return Err(TransportFailure('NFC read error: $e'));
    }
  }

  static String? _decodeNdefRecordPayload(NdefRecord record) {
    final payload = record.payload;
    if (payload.isEmpty) return null;

    // Well-known URI record ('U' = 0x55)
    if (record.typeNameFormat == NdefTypeNameFormat.nfcWellknown &&
        record.type.length == 1 &&
        record.type[0] == 0x55) {
      const prefixes = <String>[
        '',
        'http://www.',
        'https://www.',
        'http://',
        'https://',
      ];
      final code = payload[0];
      final prefix = code < prefixes.length ? prefixes[code] : '';
      return '$prefix${utf8.decode(payload.sublist(1), allowMalformed: true)}';
    }

    // Well-known Text record ('T' = 0x54)
    if (record.typeNameFormat == NdefTypeNameFormat.nfcWellknown &&
        record.type.length == 1 &&
        record.type[0] == 0x54) {
      final langLen = payload[0] & 0x3F;
      if (payload.length > 1 + langLen) {
        return utf8.decode(payload.sublist(1 + langLen), allowMalformed: true);
      }
    }

    return utf8.decode(payload, allowMalformed: true);
  }
}
