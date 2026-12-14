import 'operating_mode.dart';

sealed class VehicleCommand {
  const VehicleCommand();
}

/// Sends discrete directional movement ('F', 'B', 'L', 'R') to L298N on Arduino.
final class DirectionMoveCommand extends VehicleCommand {
  const DirectionMoveCommand(this.direction);

  final MoveDirection direction;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DirectionMoveCommand && direction == other.direction;

  @override
  int get hashCode => direction.hashCode;
}

/// Sends immediate 'S' (`xeDung()`) to halt all 4 L298N pins.
final class StopCommand extends VehicleCommand {
  const StopCommand();

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is StopCommand;

  @override
  int get hashCode => (StopCommand).hashCode;
}

/// Sends 'P' (`setPump(!pumpState)`) to toggle the water pump relay on pin D11.
final class TogglePumpCommand extends VehicleCommand {
  const TogglePumpCommand();

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is TogglePumpCommand;

  @override
  int get hashCode => (TogglePumpCommand).hashCode;
}

/// Sends `'V<angle>'` (`0..180`) to rotate Servo on pin D10 (0°=Right, 90°=Center, 180°=Left).
final class SetNozzleAngleCommand extends VehicleCommand {
  const SetNozzleAngleCommand(this.angleDegrees);

  final int angleDegrees;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SetNozzleAngleCommand && angleDegrees == other.angleDegrees;

  @override
  int get hashCode => angleDegrees.hashCode;
}

/// Sends 'M' (Manual), 'A' (Auto Zic-zac), or 'W' (Standby Trực chiến).
final class SetModeCommand extends VehicleCommand {
  const SetModeCommand(this.mode);

  final OperatingMode mode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is SetModeCommand && mode == other.mode;

  @override
  int get hashCode => mode.hashCode;
}

/// Sends 'H' heartbeat every ~450ms so Arduino HC-06 watchdog knows link is alive.
final class HeartbeatCommand extends VehicleCommand {
  const HeartbeatCommand();

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is HeartbeatCommand;

  @override
  int get hashCode => (HeartbeatCommand).hashCode;
}

/// Sends 'I' to request an immediate `DATA|FLAME=...,SMOKE=...,DIST=...` snapshot.
final class RequestSensorInfoCommand extends VehicleCommand {
  const RequestSensorInfoCommand();

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is RequestSensorInfoCommand;

  @override
  int get hashCode => (RequestSensorInfoCommand).hashCode;
}

/// Sends 'Z' to toggle buzzer mute state (`buzzerMuted`) on Arduino.
final class ToggleBuzzerMuteCommand extends VehicleCommand {
  const ToggleBuzzerMuteCommand();

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is ToggleBuzzerMuteCommand;

  @override
  int get hashCode => (ToggleBuzzerMuteCommand).hashCode;
}

/// Triggers an immediate HTTP `/status` fetch.
final class QueryStatusCommand extends VehicleCommand {
  const QueryStatusCommand();

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is QueryStatusCommand;

  @override
  int get hashCode => (QueryStatusCommand).hashCode;
}
