import '../../core/constants/app_constants.dart';
import 'connection_config.dart';
import 'connection_state_info.dart';
import 'operating_mode.dart';
import 'telemetry_data.dart';

class DashboardState {
  const DashboardState({
    this.config = const ConnectionConfig(),
    this.connection = const ConnectionStateInfo(),
    this.telemetry = const TelemetryData(),
    this.joystickX = 0,
    this.joystickY = 0,
    this.activeDirection = MoveDirection.none,
    this.targetNozzleAngle = AppConstants.defaultNozzleAngle,
  });

  final ConnectionConfig config;
  final ConnectionStateInfo connection;
  final TelemetryData telemetry;

  // Live UI control values
  final int joystickX;
  final int joystickY;
  final MoveDirection activeDirection;
  final int targetNozzleAngle;

  bool get isConnected => connection.isConnected;
  bool get isManualMode => telemetry.operatingMode == OperatingMode.manual;
  bool get isAutoMode => telemetry.operatingMode == OperatingMode.auto;
  bool get isStandbyMode => telemetry.operatingMode == OperatingMode.standby;

  /// Manual actuators (Joystick, D-Pad, Pump, Servo `V<angle>`) are only active
  /// when connected AND Arduino is in `MANUAL` ('M') mode.
  bool get canControlManualActuators => isConnected && isManualMode;

  /// Mode switch ('M' / 'A' / 'W') and Emergency Stop remain active whenever connected.
  bool get canSwitchMode => isConnected;
  bool get canEmergencyStop => isConnected;

  DashboardState copyWith({
    ConnectionConfig? config,
    ConnectionStateInfo? connection,
    TelemetryData? telemetry,
    int? joystickX,
    int? joystickY,
    MoveDirection? activeDirection,
    int? targetNozzleAngle,
  }) {
    return DashboardState(
      config: config ?? this.config,
      connection: connection ?? this.connection,
      telemetry: telemetry ?? this.telemetry,
      joystickX: joystickX ?? this.joystickX,
      joystickY: joystickY ?? this.joystickY,
      activeDirection: activeDirection ?? this.activeDirection,
      targetNozzleAngle: targetNozzleAngle ?? this.targetNozzleAngle,
    );
  }
}
