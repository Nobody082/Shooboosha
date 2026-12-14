import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shooboosha/domain/entities/connection_config.dart';
import 'package:shooboosha/domain/entities/connection_state_info.dart';
import 'package:shooboosha/domain/entities/operating_mode.dart';
import 'package:shooboosha/domain/entities/telemetry_data.dart';
import 'package:shooboosha/domain/entities/vehicle_command.dart';
import 'package:shooboosha/domain/repositories/vehicle_transport.dart';
import 'package:shooboosha/presentation/providers/vehicle_providers.dart';

class FakeVehicleTransport implements VehicleTransport {
  final StreamController<TransportEvent> controller =
      StreamController<TransportEvent>.broadcast();
  final List<VehicleCommand> sentCommands = [];
  bool _connected = false;

  @override
  Stream<TransportEvent> get events => controller.stream;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect(ConnectionConfig config) async {
    _connected = true;
  }

  @override
  void sendCommand(VehicleCommand command) {
    if (_connected) {
      sentCommands.add(command);
    }
  }

  void pushEvent(TransportEvent event) {
    controller.add(event);
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
  }

  @override
  Future<void> dispose() async {
    _connected = false;
  }
}

void main() {
  late FakeVehicleTransport fakeTransport;
  late ProviderContainer container;

  setUp(() {
    fakeTransport = FakeVehicleTransport();
    container = ProviderContainer(
      overrides: [
        transportBuilderProvider.overrideWithValue((_) => fakeTransport),
      ],
    );
  });

  tearDown(() {
    container.dispose();
    fakeTransport.controller.close();
  });

  test('deduplicates joystick direction holds and sends immediate STOP on release', () async {
    final notifier = container.read(vehicleControllerProvider.notifier);

    await notifier.connect();
    expect(
      container.read(vehicleControllerProvider).connection.status,
      ConnectionStatus.connected,
    );

    // Holding joystick in Forward zone sends 'F' ONLY ONCE (no HTTP/Serial spam!)
    notifier.updateJoystick(0.05, 0.75);
    notifier.updateJoystick(0.10, 0.92);
    notifier.updateJoystick(-0.08, 0.88);
    expect(
      fakeTransport.sentCommands,
      [const DirectionMoveCommand(MoveDirection.forward)],
    );

    // Sliding thumb to Left zone sends 'L'
    notifier.updateJoystick(-0.85, 0.1);
    expect(
      fakeTransport.sentCommands.last,
      const DirectionMoveCommand(MoveDirection.left),
    );

    // Lifting thumb sends immediate 'S'
    notifier.releaseJoystick();
    expect(fakeTransport.sentCommands.last, const StopCommand());
  });

  test('supports Manual, Auto, and Standby modes and Emergency Stop override', () async {
    final notifier = container.read(vehicleControllerProvider.notifier);
    await notifier.connect();
    fakeTransport.sentCommands.clear();

    // Switch to Standby ('W')
    notifier.setOperatingMode(OperatingMode.standby);
    expect(
      fakeTransport.sentCommands,
      [const SetModeCommand(OperatingMode.standby)],
    );
    expect(
      container.read(vehicleControllerProvider).canControlManualActuators,
      isFalse,
    );

    // Manual commands blocked while in Standby
    fakeTransport.sentCommands.clear();
    notifier.updateJoystick(0.0, 0.9);
    notifier.togglePump();
    expect(fakeTransport.sentCommands, isEmpty);

    // Emergency Stop overrides back to Manual ('M') + sends 'S'
    notifier.emergencyStop();
    expect(
      container.read(vehicleControllerProvider).telemetry.operatingMode,
      OperatingMode.manual,
    );
    expect(
      fakeTransport.sentCommands,
      [const SetModeCommand(OperatingMode.manual), const StopCommand()],
    );
  });

  test('synchronizes fire/smoke alerts and handles unexpected disconnect', () async {
    final notifier = container.read(vehicleControllerProvider.notifier);
    await notifier.connect();

    fakeTransport.pushEvent(
      const TelemetryReceivedEvent(
        TelemetryPatch(
          isDanger: true,
          fireDetected: true,
          latestAlert: '[CANH BAO] Phat hien lua tai goc 90 do!',
          pumpActive: true,
          operatingMode: OperatingMode.auto,
          scanLeftCm: 42,
          scanRightCm: 88,
        ),
      ),
    );
    await Future<void>.delayed(Duration.zero);

    var state = container.read(vehicleControllerProvider);
    expect(state.telemetry.isDanger, isTrue);
    expect(state.telemetry.fireDetected, isTrue);
    expect(state.telemetry.pumpActive, isTrue);
    expect(state.isAutoMode, isTrue);

    fakeTransport.pushEvent(
      const TransportDisconnectedEvent(
        reason: 'Mất sóng Robot_Cuu_Hoa',
        isUnexpected: true,
      ),
    );
    await Future<void>.delayed(Duration.zero);

    state = container.read(vehicleControllerProvider);
    expect(state.connection.isDisconnected, isTrue);
    expect(state.connection.isError, isTrue);
    expect(state.canControlManualActuators, isFalse);
  });

  test('supports buzzer mute (Z) in all modes and sensor info request (I)', () async {
    final notifier = container.read(vehicleControllerProvider.notifier);
    await notifier.connect();
    fakeTransport.sentCommands.clear();

    // Switch to AUTO mode, then toggle buzzer mute (allowed even in AUTO)
    notifier.setOperatingMode(OperatingMode.auto);
    notifier.toggleBuzzerMute();
    expect(
      container.read(vehicleControllerProvider).telemetry.buzzerMuted,
      isTrue,
    );
    expect(
      fakeTransport.sentCommands,
      contains(const ToggleBuzzerMuteCommand()),
    );

    notifier.requestSensorInfo();
    expect(
      fakeTransport.sentCommands.last,
      const RequestSensorInfoCommand(),
    );
  });
}
