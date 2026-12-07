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

/// Sends 'M' (Manual), 'A' (Auto RoverKit), or 'W' (Standby Trực chiến).
final class SetModeCommand extends VehicleCommand {
  const SetModeCommand(this.mode);

  final OperatingMode mode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is SetModeCommand && mode == other.mode;

  @override
  int get hashCode => mode.hashCode;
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
