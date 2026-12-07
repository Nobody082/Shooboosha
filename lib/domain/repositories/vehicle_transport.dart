import '../entities/connection_config.dart';
import '../entities/telemetry_data.dart';
import '../entities/vehicle_command.dart';

sealed class TransportEvent {
  const TransportEvent();
}

final class TelemetryReceivedEvent extends TransportEvent {
  const TelemetryReceivedEvent(this.patch);

  final TelemetryPatch patch;
}

final class HeartbeatAckEvent extends TransportEvent {
  const HeartbeatAckEvent();
}

final class TransportDisconnectedEvent extends TransportEvent {
  const TransportDisconnectedEvent({this.reason, this.isUnexpected = false});

  final String? reason;
  final bool isUnexpected;
}

abstract interface class VehicleTransport {
  Stream<TransportEvent> get events;

  bool get isConnected;

  Future<void> connect(ConnectionConfig config);

  void sendCommand(VehicleCommand command);

  Future<void> disconnect();

  Future<void> dispose();
}
