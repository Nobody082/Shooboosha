import 'dart:async';

import '../../core/constants/app_constants.dart';
import '../../domain/entities/connection_config.dart';
import '../../domain/entities/operating_mode.dart';
import '../../domain/entities/vehicle_command.dart';
import '../../domain/repositories/vehicle_transport.dart';
import '../protocol/shooboosha_protocol.dart';

/// Simulates the exact ESP-01 `ESP8266WebServer` + Arduino Uno RoverKit outputs
/// (`0|...` / `1|...` + 8 rolling Serial log lines) for hardware-free testing.
class MockVehicleTransport implements VehicleTransport {
  final StreamController<TransportEvent> _eventController =
      StreamController<TransportEvent>.broadcast();

  Timer? _statusTimer;
  bool _connected = false;

  OperatingMode _mode = OperatingMode.manual;
  bool _pumpState = false;
  bool _isDanger = false;
  int _servoAngle = AppConstants.defaultNozzleAngle;
  String _latestAlert = 'Hệ thống sẵn sàng (Chế độ Thủ công)';
  final List<String> _logs = <String>[
    '=== ROBOT CUU HOA SAN SANG (THUAT TOAN ROVERKIT) ===',
    'Lenh: M (Thu cong) | A (Tu dong) | W (Truc chien)',
  ];
  int _tick = 0;

  @override
  Stream<TransportEvent> get events => _eventController.stream;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect(ConnectionConfig config) async {
    await disconnect();
    await Future<void>.delayed(const Duration(milliseconds: 240));
    _connected = true;
    _tick = 0;
    _emitStatusSnapshot();

    _statusTimer = Timer.periodic(
      AppConstants.statusPollInterval,
      (_) => _stepSimulation(),
    );
  }

  void _addArduinoLog(String line) {
    _latestAlert = line;
    if (line.contains('CANH BAO') ||
        line.contains('KHAN CAP') ||
        line.contains('HANH DONG')) {
      _isDanger = true;
    } else if (line.contains('HOAN TAT') || line.contains('[MODE]')) {
      _isDanger = false;
    }

    if (_logs.length >= 8) {
      _logs.removeAt(0);
    }
    _logs.add(line);
  }

  void _stepSimulation() {
    if (!_connected) {
      return;
    }
    _tick++;

    if (_mode == OperatingMode.standby && _tick % 6 == 4) {
      _mode = OperatingMode.auto;
      _addArduinoLog('[KHAN CAP] Phat hien KHOI/LUA! Chuyen sang TU DONG!');
    } else if (_mode == OperatingMode.auto) {
      final phase = _tick % 8;
      if (phase == 2) {
        _addArduinoLog('[SCAN] Trai: 68cm | Phai: 34cm');
      } else if (phase == 4) {
        _addArduinoLog('[CANH BAO] Phat hien lua tai goc 90 do!');
      } else if (phase == 5) {
        _pumpState = true;
        _addArduinoLog('[HANH DONG] Dang phun nuoc dap lua...');
      } else if (phase == 7) {
        _pumpState = false;
        _addArduinoLog('[HOAN TAT] Da dap tat lua! Tiep tuc ra soat...');
      }
    }

    _emitStatusSnapshot();
  }

  void _emitStatusSnapshot() {
    if (!_connected || _eventController.isClosed) {
      return;
    }
    final buffer = StringBuffer()
      ..writeln('${_isDanger ? "1|" : "0|"}$_latestAlert');
    for (final line in _logs) {
      buffer.writeln(line);
    }
    final parsed = ShoobooshaProtocol.parseStatusResponse(buffer.toString());
    if (parsed != null) {
      _eventController.add(parsed);
    }
  }

  @override
  void sendCommand(VehicleCommand command) {
    if (!_connected) {
      return;
    }

    switch (command) {
      case SetModeCommand(:final mode):
        _mode = mode;
        _pumpState = false;
        final msg = switch (mode) {
          OperatingMode.manual => '[MODE] Che do THU CONG (Manual)',
          OperatingMode.auto =>
            '[MODE] Che do TU DONG ra phong (Auto - RoverKit)',
          OperatingMode.standby => '[MODE] Che do TRUC CHIEN (Standby)',
        };
        _addArduinoLog(msg);
        _emitStatusSnapshot();

      case DirectionMoveCommand(:final direction):
        if (_mode == OperatingMode.manual &&
            direction == MoveDirection.forward &&
            _tick % 3 == 0) {
          _addArduinoLog('[CANH BAO] Phat hien lua tai goc $_servoAngle do!');
          _emitStatusSnapshot();
        }

      case StopCommand():
        break;

      case TogglePumpCommand():
        if (_mode == OperatingMode.manual) {
          _pumpState = !_pumpState;
          _addArduinoLog(
            _pumpState ? '[PUMP] Bat bom nuoc' : '[PUMP] Tat bom nuoc',
          );
          if (_pumpState && _isDanger) {
            _addArduinoLog('[HOAN TAT] Da dap tat lua! Tiep tuc ra soat...');
          }
          _emitStatusSnapshot();
        }

      case SetNozzleAngleCommand(:final angleDegrees):
        if (_mode == OperatingMode.manual) {
          _servoAngle = angleDegrees.clamp(0, 180);
          _addArduinoLog('[SERVO] Goc voi phun: $_servoAngle');
          _emitStatusSnapshot();
        }

      case QueryStatusCommand():
        _emitStatusSnapshot();
    }
  }

  @override
  Future<void> disconnect() async {
    final wasConnected = _connected;
    _connected = false;
    _statusTimer?.cancel();
    _statusTimer = null;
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
