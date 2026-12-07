import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../core/constants/app_constants.dart';
import '../../domain/entities/connection_config.dart';
import '../../domain/entities/vehicle_command.dart';
import '../../domain/repositories/vehicle_transport.dart';
import '../protocol/shooboosha_protocol.dart';

/// Communicates with the ESP-01 `ESP8266WebServer` over HTTP:
/// - `GET /cmd?c=<CMD>` for real-time control commands (`M`, `A`, `W`, `F`, `B`, `L`, `R`, `S`, `P`, `V<angle>`)
/// - `GET /status` every 800ms for danger state and Arduino Serial log telemetry
class HttpVehicleTransport implements VehicleTransport {
  HttpVehicleTransport({HttpClient Function()? clientFactory})
    : _clientFactory = clientFactory ?? HttpClient.new;

  final HttpClient Function() _clientFactory;
  final StreamController<TransportEvent> _eventController =
      StreamController<TransportEvent>.broadcast();

  HttpClient? _httpClient;
  ConnectionConfig? _activeConfig;
  Timer? _pollTimer;

  final List<VehicleCommand> _commandQueue = <VehicleCommand>[];
  bool _isDrainingCommands = false;
  bool _isPollingStatus = false;
  bool _connected = false;
  int _consecutiveFailures = 0;

  @override
  Stream<TransportEvent> get events => _eventController.stream;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect(ConnectionConfig config) async {
    await disconnect();

    final client = _clientFactory()
      ..connectionTimeout = AppConstants.connectTimeout
      ..idleTimeout = const Duration(seconds: 3)
      ..maxConnectionsPerHost = 2;

    _httpClient = client;
    _activeConfig = config;
    _consecutiveFailures = 0;

    try {
      final initialBody = await _fetchText(
        ShoobooshaProtocol.buildStatusUri(config.ip, config.port),
        timeout: AppConstants.connectTimeout,
      );

      _connected = true;
      final initialEvent = ShoobooshaProtocol.parseStatusResponse(initialBody);
      if (initialEvent != null && !_eventController.isClosed) {
        _eventController.add(initialEvent);
      }

      _startStatusPolling();
    } catch (error) {
      _cleanupResources();
      rethrow;
    }
  }

  void _startStatusPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      AppConstants.statusPollInterval,
      (_) => unawaited(_pollStatusOnce()),
    );
  }

  Future<void> _pollStatusOnce() async {
    if (!_connected || _isPollingStatus || _isDrainingCommands) {
      return;
    }
    final config = _activeConfig;
    if (config == null) {
      return;
    }

    _isPollingStatus = true;
    try {
      final body = await _fetchText(
        ShoobooshaProtocol.buildStatusUri(config.ip, config.port),
        timeout: AppConstants.commandTimeout,
      );
      _consecutiveFailures = 0;

      final event = ShoobooshaProtocol.parseStatusResponse(body);
      if (event != null && !_eventController.isClosed) {
        _eventController.add(event);
      } else if (!_eventController.isClosed) {
        _eventController.add(const HeartbeatAckEvent());
      }
    } catch (error) {
      _recordNetworkFailure(error);
    } finally {
      _isPollingStatus = false;
    }
  }

  @override
  void sendCommand(VehicleCommand command) {
    if (!_connected) {
      return;
    }

    if (command is QueryStatusCommand) {
      unawaited(_pollStatusOnce());
      return;
    }

    // Coalesce queued commands so ESP-01 single-threaded web server never lags
    switch (command) {
      case StopCommand():
        _commandQueue.removeWhere((c) => c is DirectionMoveCommand);
        _commandQueue.insert(0, command);
      case DirectionMoveCommand():
        _commandQueue.removeWhere((c) => c is DirectionMoveCommand);
        _commandQueue.add(command);
      case SetNozzleAngleCommand():
        _commandQueue.removeWhere((c) => c is SetNozzleAngleCommand);
        _commandQueue.add(command);
      default:
        _commandQueue.add(command);
    }

    unawaited(_drainCommandQueue());
  }

  Future<void> _drainCommandQueue() async {
    if (_isDrainingCommands || !_connected) {
      return;
    }
    _isDrainingCommands = true;

    try {
      while (_connected && _commandQueue.isNotEmpty) {
        final next = _commandQueue.removeAt(0);
        final config = _activeConfig;
        if (config == null) {
          break;
        }
        final uri = ShoobooshaProtocol.buildCommandUri(
          config.ip,
          config.port,
          next,
        );
        if (uri == null) {
          continue;
        }

        try {
          await _fetchText(uri, timeout: AppConstants.commandTimeout);
          _consecutiveFailures = 0;
        } catch (error) {
          _recordNetworkFailure(error);
        }
      }
    } finally {
      _isDrainingCommands = false;
    }
  }

  Future<String> _fetchText(Uri uri, {required Duration timeout}) async {
    final client = _httpClient;
    if (client == null) {
      throw const SocketException('HTTP client đã đóng');
    }

    final request = await client.getUrl(uri).timeout(timeout);
    request.headers.set(HttpHeaders.connectionHeader, 'close');
    final response = await request.close().timeout(timeout);
    final body = await utf8.decoder.bind(response).join().timeout(timeout);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException(
        'ESP-01 trả về mã lỗi HTTP ${response.statusCode}',
        uri: uri,
      );
    }
    return body;
  }

  void _recordNetworkFailure(Object error) {
    if (!_connected) {
      return;
    }
    _consecutiveFailures++;
    if (_consecutiveFailures >= AppConstants.maxConsecutivePollFailures) {
      _cleanupResources();
      if (!_eventController.isClosed) {
        _eventController.add(
          TransportDisconnectedEvent(
            reason:
                'Mất kết nối Wi-Fi tới xe (kiểm tra mạng "${AppConstants.robotWifiSsid}" hoặc nguồn ESP-01)',
            isUnexpected: true,
          ),
        );
      }
    }
  }

  void _cleanupResources() {
    _connected = false;
    _pollTimer?.cancel();
    _pollTimer = null;
    _commandQueue.clear();
    _httpClient?.close(force: true);
    _httpClient = null;
    _activeConfig = null;
  }

  @override
  Future<void> disconnect() async {
    final wasConnected = _connected;
    _cleanupResources();
    if (wasConnected && !_eventController.isClosed) {
      _eventController.add(
        const TransportDisconnectedEvent(isUnexpected: false),
      );
    }
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    await _eventController.close();
  }
}
