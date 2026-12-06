import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../domain/entities/platform_device.dart';

/// SignalR real-time position event (`DevicePositionUpdated`).
final class RealtimePositionEvent {
  const RealtimePositionEvent({
    required this.deviceId,
    required this.chipId,
    required this.position,
    this.deviceName,
  });

  final String deviceId;
  final String chipId;
  final String? deviceName;
  final DevicePosition position;
}

/// SignalR real-time telemetry event (`TelemetryReceived`).
final class RealtimeTelemetryEvent {
  const RealtimeTelemetryEvent({
    required this.deviceId,
    required this.chipId,
    required this.metrics,
    required this.recordedAt,
  });

  final String deviceId;
  final String chipId;
  final Map<String, Object?> metrics;
  final DateTime recordedAt;
}

/// SignalR real-time device status event (`DeviceStatusUpdated`).
final class RealtimeStatusEvent {
  const RealtimeStatusEvent({
    required this.deviceId,
    required this.chipId,
    required this.status,
    required this.timestamp,
  });

  final String deviceId;
  final String chipId;
  final String status;
  final DateTime timestamp;
}

/// SignalR real-time alert event (`DeviceAlertReceived`).
final class RealtimeAlertEvent {
  const RealtimeAlertEvent({
    required this.deviceId,
    required this.chipId,
    required this.alertType,
    required this.message,
    required this.timestamp,
  });

  final String deviceId;
  final String chipId;
  final String alertType;
  final String message;
  final DateTime timestamp;
}

/// SignalR real-time command status event (`CommandStatusUpdated`).
final class RealtimeCommandStatusEvent {
  const RealtimeCommandStatusEvent({
    required this.commandId,
    required this.deviceId,
    required this.status,
    required this.timestamp,
    this.resultJson,
  });

  final String commandId;
  final String deviceId;
  final String status;
  final String? resultJson;
  final DateTime timestamp;
}

/// SignalR real-time OTA progress event (`DeviceOtaProgressUpdated`).
final class RealtimeOtaProgressEvent {
  const RealtimeOtaProgressEvent({
    required this.chipId,
    required this.status,
    required this.percentage,
    required this.completed,
    required this.timestamp,
    this.deviceId,
    this.version,
    this.currentChunk = 0,
    this.totalChunks = 0,
    this.errorMessage,
  });

  final String? deviceId;
  final String chipId;
  final String? version;
  final int currentChunk;
  final int totalChunks;
  final int percentage;
  final String status;
  final bool completed;
  final String? errorMessage;
  final DateTime timestamp;
}

typedef WebSocketChannelFactory = WebSocketChannel Function(Uri uri);

/// Implements ASP.NET Core SignalR JSON Hub Protocol v1 (`\x1e` framing) against
/// `/hubs/fleet`, subscribing to the authenticated tenant's real-time group.
final class FleetSignalRService {
  FleetSignalRService({
    http.Client? httpClient,
    WebSocketChannelFactory? channelFactory,
    this.enableAutoReconnect = true,
  })  : _http = httpClient ?? http.Client(),
        _channelFactory = channelFactory ?? WebSocketChannel.connect;

  static const String _recordSeparator = '\x1e';

  final http.Client _http;
  final WebSocketChannelFactory _channelFactory;
  final bool enableAutoReconnect;

  final StreamController<RealtimePositionEvent> _positionCtrl =
      StreamController<RealtimePositionEvent>.broadcast();
  final StreamController<RealtimeTelemetryEvent> _telemetryCtrl =
      StreamController<RealtimeTelemetryEvent>.broadcast();
  final StreamController<RealtimeStatusEvent> _statusCtrl =
      StreamController<RealtimeStatusEvent>.broadcast();
  final StreamController<RealtimeAlertEvent> _alertCtrl =
      StreamController<RealtimeAlertEvent>.broadcast();
  final StreamController<RealtimeCommandStatusEvent> _commandCtrl =
      StreamController<RealtimeCommandStatusEvent>.broadcast();
  final StreamController<RealtimeOtaProgressEvent> _otaCtrl =
      StreamController<RealtimeOtaProgressEvent>.broadcast();
  final StreamController<bool> _connectionStateCtrl =
      StreamController<bool>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _wsSub;
  Timer? _pingTimer;
  Timer? _reconnectTimer;

  bool _isConnected = false;
  bool _manuallyStopped = false;
  int _reconnectAttempt = 0;
  int _invocationCounter = 0;

  String? _lastServerOrigin;
  String? _lastToken;
  String? _lastTenantId;

  bool get isConnected => _isConnected;

  /// Updates the cached JWT access token after a background `refreshSession()`
  /// so subsequent SignalR reconnect handshakes never reuse an expired token.
  void updateAccessToken(String nextToken) {
    final trimmed = nextToken.trim();
    if (trimmed.isEmpty) return;
    final changed = _lastToken != trimmed;
    _lastToken = trimmed;
    if (changed &&
        !_isConnected &&
        !_manuallyStopped &&
        enableAutoReconnect &&
        _lastServerOrigin != null &&
        _lastTenantId != null) {
      _reconnectAttempt = 0;
      _reconnectTimer?.cancel();
      unawaited(
        connect(
          serverOrigin: _lastServerOrigin!,
          accessToken: trimmed,
          tenantId: _lastTenantId!,
        ),
      );
    }
  }

  Stream<RealtimePositionEvent> get onPositionUpdated => _positionCtrl.stream;
  Stream<RealtimeTelemetryEvent> get onTelemetryReceived =>
      _telemetryCtrl.stream;
  Stream<RealtimeStatusEvent> get onDeviceStatusUpdated => _statusCtrl.stream;
  Stream<RealtimeAlertEvent> get onDeviceAlertReceived => _alertCtrl.stream;
  Stream<RealtimeCommandStatusEvent> get onCommandStatusUpdated =>
      _commandCtrl.stream;
  Stream<RealtimeOtaProgressEvent> get onOtaProgressUpdated => _otaCtrl.stream;
  Stream<bool> get onConnectionChanged => _connectionStateCtrl.stream;

  Future<void> connect({
    required String serverOrigin,
    required String accessToken,
    required String tenantId,
    bool skipNegotiation = false,
  }) async {
    if (_isConnected &&
        !_manuallyStopped &&
        _channel != null &&
        _lastServerOrigin == serverOrigin &&
        _lastToken == accessToken &&
        _lastTenantId == tenantId) {
      return;
    }
    _manuallyStopped = false;
    _lastServerOrigin = serverOrigin;
    _lastToken = accessToken;
    _lastTenantId = tenantId;

    await _closeCurrentSocket();

    try {
      String? connectionToken;
      if (!skipNegotiation) {
        connectionToken = await _negotiateConnectionToken(
          serverOrigin: serverOrigin,
          accessToken: accessToken,
        );
      }

      final wsUri = _buildWebSocketUri(
        serverOrigin: serverOrigin,
        accessToken: accessToken,
        connectionToken: connectionToken,
      );

      final channel = _channelFactory(wsUri);
      _channel = channel;
      await channel.ready;

      _wsSub = channel.stream.listen(
        _handleIncomingFrameChunk,
        onError: (_) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
        cancelOnError: true,
      );

      // 1. SignalR JSON protocol v1 handshake
      _sendRawJson(<String, dynamic>{'protocol': 'json', 'version': 1});

      // 2. Join authenticated tenant fleet group
      if (tenantId.trim().isNotEmpty) {
        _invocationCounter += 1;
        _sendRawJson(<String, dynamic>{
          'type': 1,
          'invocationId': '$_invocationCounter',
          'target': 'JoinTenantFleet',
          'arguments': <String>[tenantId.trim()],
        });
      }

      _setConnected(true);
      _reconnectAttempt = 0;

      _pingTimer?.cancel();
      _pingTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (_isConnected) {
          _sendRawJson(const <String, dynamic>{'type': 6});
        }
      });
    } catch (_) {
      _setConnected(false);
      _scheduleReconnect();
    }
  }

  /// Allows injecting a SignalR JSON frame directly in tests or local bridges.
  void handleRawFrameForTesting(String rawText) {
    _handleIncomingFrameChunk(rawText);
  }

  void _handleIncomingFrameChunk(dynamic raw) {
    final text = raw is String
        ? raw
        : (raw is List<int> ? utf8.decode(raw, allowMalformed: true) : '');
    if (text.isEmpty) return;

    final frames = text.split(_recordSeparator);
    for (final frame in frames) {
      final trimmed = frame.trim();
      if (trimmed.isEmpty) continue;
      Map<String, dynamic>? msg;
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          msg = decoded;
        } else if (decoded is Map) {
          msg = decoded.map((k, v) => MapEntry(k.toString(), v));
        }
      } catch (_) {
        continue;
      }
      if (msg == null) continue;

      final type = msg['type'];
      if (type == 6) {
        // Ping keep-alive
        continue;
      }
      if (type == 7) {
        // Server close message
        _scheduleReconnect();
        continue;
      }
      if (type == 3 && msg['error'] != null) {
        // Hub invocation failed (e.g. unauthorized group join)
        _setConnected(false);
        continue;
      }
      if (type == 1) {
        final target = (msg['target'] ?? '').toString();
        final args = msg['arguments'];
        if (args is List && args.isNotEmpty && args.first is Map) {
          final payload = (args.first as Map)
              .map((k, v) => MapEntry(k.toString(), v));
          _dispatchHubInvocation(target, payload);
        }
      }
    }
  }

  void _dispatchHubInvocation(String target, Map<String, dynamic> payload) {
    final deviceId = (payload['deviceId'] ?? '').toString();
    final chipId = (payload['chipId'] ?? '').toString();

    switch (target) {
      case 'DevicePositionUpdated':
        final pos = DevicePosition.fromJson(payload, isLiveStream: true);
        if (pos.isValid && !_positionCtrl.isClosed) {
          _positionCtrl.add(
            RealtimePositionEvent(
              deviceId: deviceId,
              chipId: chipId,
              deviceName: payload['name']?.toString(),
              position: pos,
            ),
          );
        }
      case 'TelemetryReceived':
        final rawMetrics = payload['metrics'];
        final metrics = <String, Object?>{};
        if (rawMetrics is Map) {
          for (final entry in rawMetrics.entries) {
            metrics[entry.key.toString()] = entry.value;
          }
        }
        final recorded = DateTime.tryParse(
              (payload['recordedAt'] ?? '').toString(),
            )?.toUtc() ??
            DateTime.now().toUtc();
        if (!_telemetryCtrl.isClosed) {
          _telemetryCtrl.add(
            RealtimeTelemetryEvent(
              deviceId: deviceId,
              chipId: chipId,
              metrics: metrics,
              recordedAt: recorded,
            ),
          );
        }
      case 'DeviceStatusUpdated':
        final status = (payload['status'] ?? 'Offline').toString();
        final ts = DateTime.tryParse(
              (payload['timestamp'] ?? '').toString(),
            )?.toUtc() ??
            DateTime.now().toUtc();
        if (!_statusCtrl.isClosed) {
          _statusCtrl.add(
            RealtimeStatusEvent(
              deviceId: deviceId,
              chipId: chipId,
              status: status,
              timestamp: ts,
            ),
          );
        }
      case 'DeviceAlertReceived':
        final alertType = (payload['alertType'] ?? 'Alert').toString();
        final message = (payload['message'] ?? '').toString();
        final ts = DateTime.tryParse(
              (payload['timestamp'] ?? '').toString(),
            )?.toUtc() ??
            DateTime.now().toUtc();
        if (!_alertCtrl.isClosed) {
          _alertCtrl.add(
            RealtimeAlertEvent(
              deviceId: deviceId,
              chipId: chipId,
              alertType: alertType,
              message: message,
              timestamp: ts,
            ),
          );
        }
      case 'CommandStatusUpdated':
        final cmdId = (payload['commandId'] ?? '').toString();
        final status = (payload['status'] ?? '').toString();
        final resultJson = payload['resultJson']?.toString();
        final ts = DateTime.tryParse(
              (payload['timestamp'] ?? payload['confirmedAt'] ?? '').toString(),
            )?.toUtc() ??
            DateTime.now().toUtc();
        if (cmdId.isNotEmpty && !_commandCtrl.isClosed) {
          _commandCtrl.add(
            RealtimeCommandStatusEvent(
              commandId: cmdId,
              deviceId: deviceId,
              status: status,
              resultJson: resultJson,
              timestamp: ts,
            ),
          );
        }
      case 'DeviceOtaProgressUpdated':
      case 'OtaProgressUpdated':
        final currentChunk = payload['currentChunk'] is num
            ? (payload['currentChunk'] as num).toInt()
            : (payload['lastChunkSent'] is num
                ? (payload['lastChunkSent'] as num).toInt()
                : 0);
        final totalChunks = payload['totalChunks'] is num
            ? (payload['totalChunks'] as num).toInt()
            : 0;
        final status = (payload['status'] ?? '').toString();
        final pct = payload['percentage'] is num
            ? (payload['percentage'] as num).round()
            : (totalChunks > 0 ? ((currentChunk * 100) ~/ totalChunks) : 0);
        final completed = payload['completed'] == true ||
            status.trim().toLowerCase() == 'completed';
        final effectivePct = completed ? 100 : pct.clamp(0, 99);
        final errMsg = payload['errorMessage']?.toString();
        final ts = DateTime.tryParse(
              (payload['timestamp'] ?? '').toString(),
            )?.toUtc() ??
            DateTime.now().toUtc();
        if (!_otaCtrl.isClosed) {
          _otaCtrl.add(
            RealtimeOtaProgressEvent(
              deviceId: deviceId.isNotEmpty ? deviceId : null,
              chipId: chipId,
              version: payload['version']?.toString(),
              currentChunk: currentChunk,
              totalChunks: totalChunks,
              percentage: effectivePct,
              status: status.isNotEmpty
                  ? status
                  : (completed ? 'Completed' : 'InProgress'),
              completed: completed,
              errorMessage:
                  (errMsg != null && errMsg.trim().isNotEmpty) ? errMsg : null,
              timestamp: ts,
            ),
          );
        }
    }
  }

  Future<String?> _negotiateConnectionToken({
    required String serverOrigin,
    required String accessToken,
  }) async {
    try {
      final base = serverOrigin.endsWith('/')
          ? serverOrigin.substring(0, serverOrigin.length - 1)
          : serverOrigin;
      final uri = Uri.parse('$base/hubs/fleet/negotiate?negotiateVersion=1');
      final res = await _http.post(
        uri,
        headers: <String, String>{
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
      ).timeout(const Duration(seconds: 6));

      if (res.statusCode == 200 && res.body.isNotEmpty) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) {
          return (decoded['connectionToken'] ?? decoded['connectionId'])
              ?.toString();
        }
      }
    } catch (_) {
      // Fallback to direct WebSocket handshake if negotiate is skipped/unreachable.
    }
    return null;
  }

  Uri _buildWebSocketUri({
    required String serverOrigin,
    required String accessToken,
    String? connectionToken,
  }) {
    final parsed = Uri.parse(serverOrigin);
    final wsScheme = parsed.scheme == 'https' ? 'wss' : 'ws';
    final query = <String, String>{
      'access_token': accessToken,
      if (connectionToken != null && connectionToken.isNotEmpty)
        'id': connectionToken,
    };
    return Uri(
      scheme: wsScheme,
      host: parsed.host,
      port: parsed.hasPort ? parsed.port : null,
      path: '/hubs/fleet',
      queryParameters: query,
    );
  }

  void _sendRawJson(Map<String, dynamic> message) {
    try {
      _channel?.sink.add('${jsonEncode(message)}$_recordSeparator');
    } catch (_) {}
  }

  void _setConnected(bool next) {
    if (_isConnected == next) return;
    _isConnected = next;
    if (!_connectionStateCtrl.isClosed) {
      _connectionStateCtrl.add(next);
    }
  }

  void _scheduleReconnect() {
    _setConnected(false);
    _pingTimer?.cancel();
    if (_manuallyStopped || !enableAutoReconnect) return;
    if (_lastServerOrigin == null ||
        _lastToken == null ||
        _lastTenantId == null) {
      return;
    }
    _reconnectTimer?.cancel();
    final delaySecs = (1 << _reconnectAttempt.clamp(0, 4)) * 2;
    _reconnectAttempt += 1;
    _reconnectTimer = Timer(Duration(seconds: delaySecs), () {
      if (_manuallyStopped) return;
      connect(
        serverOrigin: _lastServerOrigin!,
        accessToken: _lastToken!,
        tenantId: _lastTenantId!,
      );
    });
  }

  Future<void> _closeCurrentSocket() async {
    _pingTimer?.cancel();
    _reconnectTimer?.cancel();
    await _wsSub?.cancel();
    _wsSub = null;
    try {
      await _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    _setConnected(false);
  }

  Future<void> disconnect() async {
    _manuallyStopped = true;
    await _closeCurrentSocket();
  }

  Future<void> dispose() async {
    await disconnect();
    await _positionCtrl.close();
    await _telemetryCtrl.close();
    await _statusCtrl.close();
    await _alertCtrl.close();
    await _commandCtrl.close();
    await _otaCtrl.close();
    await _connectionStateCtrl.close();
  }
}

