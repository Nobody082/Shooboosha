import 'dart:async';

import '../../core/constants/app_constants.dart';
import '../../core/utils/bluetooth_validator.dart';
import '../../domain/entities/bluetooth_device_info.dart';
import '../../domain/entities/connection_config.dart';
import '../../domain/entities/telemetry_data.dart';
import '../../domain/entities/vehicle_command.dart';
import '../../domain/repositories/vehicle_transport.dart';
import '../protocol/shooboosha_protocol.dart';
import 'bluetooth_serial_client.dart';

/// Communicates directly with the HC-06 Bluetooth Classic SPP module (`9600` baud 8N1)
/// wired to Arduino Uno (`uno_r3_robot.ino`):
/// - Sends `<CMD>\n` frames (`M`, `A`, `W`, `F`, `B`, `L`, `R`, `S`, `P`, `V<0..180>`, `H`, `I`, `Z`)
/// - Sends periodic `'H'` heartbeats (~450ms) so Arduino's 1.5s disconnect safety watchdog activates
/// - Continuously parses incoming `DATA|FLAME=...,SMOKE=...,DIST=...` packets & status log lines
class BluetoothVehicleTransport implements VehicleTransport {
  BluetoothVehicleTransport({
    required this.client,
    this.onDeviceResolved,
    this.autoResolveScanTimeout = AppConstants.bluetoothAutoResolveScanTimeout,
    this.connectTimeout = AppConstants.bluetoothConnectTimeout,
    this.heartbeatInterval = AppConstants.bluetoothHeartbeatInterval,
  });

  final BluetoothSerialClient client;
  final void Function(BluetoothDeviceInfo device)? onDeviceResolved;
  final Duration autoResolveScanTimeout;
  final Duration connectTimeout;
  final Duration? heartbeatInterval;

  final StreamController<TransportEvent> _eventController =
      StreamController<TransportEvent>.broadcast();

  StreamSubscription<BluetoothClientEvent>? _clientSub;
  Timer? _partialLineFlushTimer;
  Timer? _heartbeatTimer;

  final List<VehicleCommand> _commandQueue = <VehicleCommand>[];
  final List<String> _rollingLogs = <String>[];

  String _pendingRx = '';
  bool _currentDanger = false;
  bool _isDrainingCommands = false;
  Future<void>? _activeDrainFuture;
  bool _connected = false;
  bool _disposed = false;
  int _sessionId = 0;

  @override
  Stream<TransportEvent> get events => _eventController.stream;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect(ConnectionConfig config) async {
    await disconnect();
    final mySession = ++_sessionId;

    final adapterState = await client.getState();
    if (!adapterState.isSupported) {
      throw const BluetoothTransportException(
        'Thiết bị không hỗ trợ Bluetooth Classic (SPP) cho module HC-06. Bạn có thể bật "Giả lập xe" trong Cấu hình để kiểm thử.',
        code: 'UNSUPPORTED',
      );
    }

    final hasConnectPerm = await client.ensurePermissions(forScan: false);
    if (!hasConnectPerm) {
      throw const BluetoothTransportException(
        'Chưa được cấp quyền kết nối Bluetooth. Vui lòng cấp quyền Bluetooth cho ứng dụng.',
        code: 'PERMISSION_DENIED',
      );
    }

    if (!adapterState.isEnabled) {
      final enabled = await client.requestEnable();
      if (!enabled) {
        throw const BluetoothTransportException(
          'Bluetooth đang tắt. Hãy bật Bluetooth trên điện thoại để kết nối module HC-06.',
          code: 'BLUETOOTH_OFF',
        );
      }
    }

    if (_disposed || mySession != _sessionId) {
      throw const BluetoothTransportException(
        'Đã hủy kết nối Bluetooth',
        code: 'CANCELLED',
      );
    }

    final targetAddress = await _resolveTargetAddress(config, mySession);

    if (_disposed || mySession != _sessionId) {
      throw const BluetoothTransportException(
        'Đã hủy kết nối Bluetooth',
        code: 'CANCELLED',
      );
    }

    _pendingRx = '';
    _rollingLogs.clear();
    _currentDanger = false;

    await _clientSub?.cancel();
    _clientSub = client.events.listen(_onClientEvent);

    try {
      final resolvedDevice = await client
          .connect(targetAddress)
          .timeout(connectTimeout);

      if (_disposed || mySession != _sessionId) {
        await client.disconnect();
        throw const BluetoothTransportException(
          'Đã hủy kết nối Bluetooth',
          code: 'CANCELLED',
        );
      }

      _connected = true;
      onDeviceResolved?.call(resolvedDevice);
      _startHeartbeat();
      sendCommand(const RequestSensorInfoCommand());

      if (!_eventController.isClosed) {
        _eventController.add(
          TelemetryReceivedEvent(
            TelemetryPatch(
              isDanger: false,
              fireDetected: false,
              smokeDetected: false,
              latestAlert:
                  'Đã kết nối Bluetooth ${resolvedDevice.displayName} (${resolvedDevice.address})',
            ),
          ),
        );
      }
    } catch (error) {
      await _cleanupLocalSession(closeNativeSocket: true);
      rethrow;
    }
  }

  Future<String> _resolveTargetAddress(
    ConnectionConfig config,
    int session,
  ) async {
    if (config.hasDeviceAddress) {
      final normalized = BluetoothValidator.tryNormalizeMac(
        config.deviceAddress,
      );
      if (normalized == null || normalized.isEmpty) {
        throw BluetoothTransportException(
          'Địa chỉ MAC Bluetooth không hợp lệ: "${config.deviceAddress}"',
          code: 'INVALID_ADDRESS',
        );
      }
      return normalized;
    }

    final targetName = config.targetNameDisplay;

    // 1. Check already paired (bonded) Bluetooth devices first for instant 0ms resolution
    final bondedDevices = await client.getBondedDevices();
    final matchedBonded = _pickBestMatchingDevice(bondedDevices, targetName);
    if (matchedBonded != null) {
      return matchedBonded.address;
    }

    // 2. Not paired yet -> actively scan nearby Bluetooth signals for powered-on HC-06
    final hasScanPerm = await client.ensurePermissions(forScan: true);
    if (!hasScanPerm) {
      throw BluetoothTransportException(
        'Chưa thấy "$targetName" trong danh sách đã ghép đôi và thiếu quyền Dò Bluetooth / Vị trí để quét sóng trực tiếp.',
        code: 'PERMISSION_DENIED',
      );
    }

    final completer = Completer<BluetoothDeviceInfo?>();
    StreamSubscription<BluetoothClientEvent>? scanSub;
    Timer? scanTimer;

    scanSub = client.events.listen((event) {
      if (completer.isCompleted) {
        return;
      }
      if (event is BluetoothDeviceFoundClientEvent) {
        if (BluetoothValidator.matchesTargetDevice(
          event.device.name,
          targetName,
        )) {
          completer.complete(event.device);
        }
      }
    });

    try {
      await client.startScan();
      scanTimer = Timer(autoResolveScanTimeout, () {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      });

      final discovered = await completer.future;
      if (_disposed || session != _sessionId) {
        throw const BluetoothTransportException(
          'Đã hủy dò sóng Bluetooth',
          code: 'CANCELLED',
        );
      }
      if (discovered != null) {
        return discovered.address;
      }
    } finally {
      scanTimer?.cancel();
      await scanSub.cancel();
      await client.stopScan();
    }

    throw BluetoothTransportException(
      'Không tìm thấy sóng Bluetooth "$targetName". Hãy chắc chắn xe đang bật (đèn LED trên HC-06 nhấp nháy) hoặc mở nút Dò Bluetooth để chọn thiết bị.',
      code: 'DEVICE_NOT_FOUND',
    );
  }

  BluetoothDeviceInfo? _pickBestMatchingDevice(
    List<BluetoothDeviceInfo> devices,
    String targetName,
  ) {
    final targetUpper = targetName.trim().toUpperCase();
    final compactTarget = targetUpper.replaceAll(RegExp(r'[^A-Z0-9]'), '');

    // Priority 1: Exact case-insensitive or alphanumeric match (e.g. "HC-06" == "HC06")
    for (final d in devices) {
      final nameUpper = d.name.trim().toUpperCase();
      final compactName = nameUpper.replaceAll(RegExp(r'[^A-Z0-9]'), '');
      if (nameUpper == targetUpper ||
          (compactTarget.isNotEmpty && compactName == compactTarget)) {
        return d;
      }
    }

    // Priority 2: Contains "HC-06" / "HC06" specifically
    for (final d in devices) {
      final compactName = d.name.toUpperCase().replaceAll(
        RegExp(r'[^A-Z0-9]'),
        '',
      );
      if (compactName.contains('HC06')) {
        return d;
      }
    }

    // Priority 3: General target / FireBot / HC-05 fallback match
    for (final d in devices) {
      if (BluetoothValidator.matchesTargetDevice(d.name, targetName)) {
        return d;
      }
    }
    return null;
  }

  void _onClientEvent(BluetoothClientEvent event) {
    if (_disposed || !_connected) {
      return;
    }

    switch (event) {
      case BluetoothDataChunkClientEvent(:final chunk):
        _onDataChunk(chunk);

      case BluetoothDisconnectedClientEvent(:final reason, :final isUnexpected):
        unawaited(
          _handleRemoteDisconnect(
            reason: reason ?? 'Mất kết nối Bluetooth với module HC-06',
            isUnexpected: isUnexpected,
          ),
        );

      case BluetoothDeviceFoundClientEvent():
      case BluetoothScanStateClientEvent():
      case BluetoothBondStateClientEvent():
        break;
    }
  }

  void _onDataChunk(String chunk) {
    if (chunk.isEmpty || !_connected) {
      return;
    }
    _partialLineFlushTimer?.cancel();
    _pendingRx += chunk;

    while (true) {
      final nlIndex = _pendingRx.indexOf('\n');
      if (nlIndex < 0) {
        break;
      }
      final line = _pendingRx.substring(0, nlIndex);
      _pendingRx = _pendingRx.substring(nlIndex + 1);
      _processSerialLine(line);
    }

    if (_pendingRx.length > 512) {
      final overflowLine = _pendingRx;
      _pendingRx = '';
      _processSerialLine(overflowLine);
    } else if (_pendingRx.trim().isNotEmpty) {
      _partialLineFlushTimer = Timer(
        AppConstants.serialPartialLineFlushDelay,
        _flushPendingPartialLine,
      );
    }
  }

  void _flushPendingPartialLine() {
    if (!_connected || _pendingRx.isEmpty) {
      return;
    }
    final remaining = _pendingRx;
    _pendingRx = '';
    _processSerialLine(remaining);
  }

  void _processSerialLine(String rawLine) {
    final parsed = ShoobooshaProtocol.parseSerialLine(
      rawLine,
      existingLogs: _rollingLogs,
      currentIsDanger: _currentDanger,
    );
    if (parsed == null) {
      return;
    }

    if (parsed.patch.logLines != null) {
      _rollingLogs
        ..clear()
        ..addAll(parsed.patch.logLines!);
    }
    if (parsed.patch.isDanger != null) {
      _currentDanger = parsed.patch.isDanger!;
    }

    if (!_eventController.isClosed) {
      _eventController.add(parsed);
    }
  }

  @override
  void sendCommand(VehicleCommand command) {
    if (!_connected) {
      return;
    }

    if (command is QueryStatusCommand) {
      if (!_eventController.isClosed) {
        _eventController.add(const HeartbeatAckEvent());
      }
      return;
    }

    // Coalesce queued commands so Arduino 9600-baud SoftwareSerial RX buffer never lags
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
      case HeartbeatCommand():
        if (_commandQueue.isNotEmpty) {
          return;
        }
        _commandQueue.add(command);
      default:
        _commandQueue.add(command);
    }

    _activeDrainFuture = _drainCommandQueue();
    unawaited(_activeDrainFuture);
  }

  Future<void> _drainCommandQueue() async {
    if (_isDrainingCommands || !_connected) {
      return;
    }
    _isDrainingCommands = true;

    try {
      while (_connected && _commandQueue.isNotEmpty) {
        final next = _commandQueue.removeAt(0);
        final frame = ShoobooshaProtocol.serializeBluetoothFrame(next);
        if (frame == null) {
          continue;
        }
        try {
          await client.write(frame);
        } catch (error) {
          await _handleRemoteDisconnect(
            reason: 'Mất kết nối Bluetooth HC-06 khi truyền lệnh ($error)',
            isUnexpected: true,
          );
          break;
        }
      }
    } finally {
      _isDrainingCommands = false;
    }
  }

  Future<void> _handleRemoteDisconnect({
    required String reason,
    required bool isUnexpected,
  }) async {
    if (!_connected) {
      return;
    }
    await _cleanupLocalSession(closeNativeSocket: true);
    if (!_eventController.isClosed) {
      _eventController.add(
        TransportDisconnectedEvent(
          reason: reason,
          isUnexpected: isUnexpected,
        ),
      );
    }
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    final interval = heartbeatInterval;
    if (interval == null || interval <= Duration.zero) {
      return;
    }
    // Activate Arduino's HC-06 disconnect watchdog immediately, then keep it alive
    sendCommand(const HeartbeatCommand());
    _heartbeatTimer = Timer.periodic(interval, (_) {
      if (_connected && !_disposed) {
        sendCommand(const HeartbeatCommand());
      }
    });
  }

  Future<void> _cleanupLocalSession({required bool closeNativeSocket}) async {
    _connected = false;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _partialLineFlushTimer?.cancel();
    _partialLineFlushTimer = null;
    _pendingRx = '';
    _commandQueue.clear();
    await _clientSub?.cancel();
    _clientSub = null;
    if (closeNativeSocket) {
      await client.disconnect();
    }
  }

  @override
  Future<void> disconnect() async {
    _sessionId++;
    final wasConnected = _connected;
    final pendingDrain = _activeDrainFuture;
    if (wasConnected && pendingDrain != null) {
      try {
        await pendingDrain.timeout(const Duration(milliseconds: 150));
      } catch (_) {}
    }
    await _cleanupLocalSession(closeNativeSocket: true);
    if (wasConnected && !_eventController.isClosed) {
      _eventController.add(
        const TransportDisconnectedEvent(isUnexpected: false),
      );
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    await _eventController.close();
  }
}
