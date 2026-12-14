import 'dart:async';

import '../../core/constants/app_constants.dart';
import '../../domain/entities/connection_config.dart';
import '../../domain/entities/operating_mode.dart';
import '../../domain/entities/vehicle_command.dart';
import '../../domain/repositories/vehicle_transport.dart';
import '../protocol/shooboosha_protocol.dart';

/// Simulates the exact Arduino Uno R3 (`uno_r3_robot.ino`) UART outputs over HC-06
/// (`DATA|FLAME=...,SMOKE=...,DIST=...` + compact status logs) for hardware-free testing.
class MockVehicleTransport implements VehicleTransport {
  final StreamController<TransportEvent> _eventController =
      StreamController<TransportEvent>.broadcast();

  Timer? _statusTimer;
  bool _connected = false;

  OperatingMode _mode = OperatingMode.manual;
  bool _pumpState = false;
  bool _buzzerMuted = false;
  bool _isDanger = false;
  int _servoAngle = AppConstants.defaultNozzleAngle;
  int _flameVal = 960;
  int _smokeVal = 180;
  int _distCm = 85;
  String _latestAlert = '=== ROBOT SAN SANG (M/A/W) ===';
  final List<String> _logs = <String>[
    '=== ROBOT SAN SANG (M/A/W) ===',
    '[BT] Heartbeat ON',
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
    if (line.contains('[FIRE') ||
        line.contains('[SMOKE]') ||
        line.contains('[STANDBY]') ||
        line.contains('Phun dap lua')) {
      _isDanger = true;
    } else if (line.contains('[OK] Da tat lua') || line.contains('[MODE]')) {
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
      _flameVal = 310;
      _smokeVal = 620;
      _distCm = 38;
      _addArduinoLog('[STANDBY] Phat hien canh bao -> AUTO');
    } else if (_mode == OperatingMode.auto) {
      final phase = _tick % 8;
      if (phase == 2) {
        _flameVal = 940;
        _smokeVal = 195;
        _distCm = 42;
      } else if (phase == 4) {
        _flameVal = 280;
        _smokeVal = 240;
        _distCm = 28;
        _addArduinoLog('[FIRE] Goc 90');
      } else if (phase == 5) {
        _pumpState = true;
        _flameVal = 320;
        _distCm = 24;
        _addArduinoLog('[PUMP] Phun dap lua...');
      } else if (phase == 7) {
        _pumpState = false;
        _flameVal = 955;
        _smokeVal = 175;
        _distCm = 120;
        _addArduinoLog('[OK] Da tat lua');
      }
    } else {
      _distCm = 60 + (_tick % 5) * 15;
    }

    _emitStatusSnapshot();
  }

  void _emitStatusSnapshot() {
    if (!_connected || _eventController.isClosed) {
      return;
    }
    final buffer = StringBuffer()
      ..writeln('${_isDanger ? "1|" : "0|"}$_latestAlert')
      ..writeln('DATA|FLAME=$_flameVal,SMOKE=$_smokeVal,DIST=$_distCm');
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
        _flameVal = 960;
        _smokeVal = 180;
        final msg = switch (mode) {
          OperatingMode.manual => '[MODE] THU CONG',
          OperatingMode.auto => '[MODE] TU DONG',
          OperatingMode.standby => '[MODE] TRUC CHIEN',
        };
        _addArduinoLog(msg);
        _emitStatusSnapshot();

      case DirectionMoveCommand(:final direction):
        if (_mode == OperatingMode.manual &&
            direction == MoveDirection.forward &&
            _tick % 3 == 0) {
          _flameVal = 320;
          _addArduinoLog('[FIRE] Goc $_servoAngle');
          _emitStatusSnapshot();
        }

      case StopCommand():
        break;

      case TogglePumpCommand():
        if (_mode == OperatingMode.manual) {
          _pumpState = !_pumpState;
          _addArduinoLog(_pumpState ? '[PUMP] ON' : '[PUMP] OFF');
          if (_pumpState && _isDanger) {
            _flameVal = 950;
            _smokeVal = 180;
            _addArduinoLog('[OK] Da tat lua');
          }
          _emitStatusSnapshot();
        }

      case SetNozzleAngleCommand(:final angleDegrees):
        if (_mode == OperatingMode.manual) {
          _servoAngle = angleDegrees.clamp(0, 180);
          _addArduinoLog('[SERVO] $_servoAngle');
          _emitStatusSnapshot();
        }

      case ToggleBuzzerMuteCommand():
        _buzzerMuted = !_buzzerMuted;
        _addArduinoLog(_buzzerMuted ? '[BUZZER] MUTE' : '[BUZZER] ON');
        _emitStatusSnapshot();

      case HeartbeatCommand():
        if (!_eventController.isClosed) {
          _eventController.add(const HeartbeatAckEvent());
        }

      case RequestSensorInfoCommand():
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
