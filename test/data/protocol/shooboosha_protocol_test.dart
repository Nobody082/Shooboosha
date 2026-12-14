import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shooboosha/data/datasources/http_vehicle_transport.dart';
import 'package:shooboosha/data/protocol/shooboosha_protocol.dart';
import 'package:shooboosha/domain/entities/connection_config.dart';
import 'package:shooboosha/domain/entities/operating_mode.dart';
import 'package:shooboosha/domain/entities/vehicle_command.dart';
import 'package:shooboosha/domain/repositories/vehicle_transport.dart';

void main() {
  group('ShoobooshaProtocol command serialization & joystick mapping', () {
    test('serializes exact Arduino RoverKit command tokens', () {
      expect(
        ShoobooshaProtocol.serializeCommandToken(
          const SetModeCommand(OperatingMode.manual),
        ),
        'M',
      );
      expect(
        ShoobooshaProtocol.serializeCommandToken(
          const SetModeCommand(OperatingMode.auto),
        ),
        'A',
      );
      expect(
        ShoobooshaProtocol.serializeCommandToken(
          const SetModeCommand(OperatingMode.standby),
        ),
        'W',
      );
      expect(
        ShoobooshaProtocol.serializeCommandToken(
          const DirectionMoveCommand(MoveDirection.forward),
        ),
        'F',
      );
      expect(
        ShoobooshaProtocol.serializeCommandToken(
          const DirectionMoveCommand(MoveDirection.left),
        ),
        'L',
      );
      expect(
        ShoobooshaProtocol.serializeCommandToken(const StopCommand()),
        'S',
      );
      expect(
        ShoobooshaProtocol.serializeCommandToken(const TogglePumpCommand()),
        'P',
      );
      expect(
        ShoobooshaProtocol.serializeCommandToken(
          const SetNozzleAngleCommand(135),
        ),
        'V135',
      );
      expect(
        ShoobooshaProtocol.serializeCommandToken(
          const SetNozzleAngleCommand(250),
        ),
        'V180',
      );
      expect(
        ShoobooshaProtocol.serializeCommandToken(const HeartbeatCommand()),
        'H',
      );
      expect(
        ShoobooshaProtocol.serializeCommandToken(
          const RequestSensorInfoCommand(),
        ),
        'I',
      );
      expect(
        ShoobooshaProtocol.serializeCommandToken(
          const ToggleBuzzerMuteCommand(),
        ),
        'Z',
      );
    });

    test('maps 2D joystick vectors into F / B / L / R / none cleanly', () {
      expect(ShoobooshaProtocol.joystickToDirection(0.0, 0.1), MoveDirection.none);
      expect(
        ShoobooshaProtocol.joystickToDirection(0.1, 0.85),
        MoveDirection.forward,
      );
      expect(
        ShoobooshaProtocol.joystickToDirection(-0.1, -0.7),
        MoveDirection.backward,
      );
      expect(
        ShoobooshaProtocol.joystickToDirection(-0.8, 0.2),
        MoveDirection.left,
      );
      expect(
        ShoobooshaProtocol.joystickToDirection(0.9, -0.2),
        MoveDirection.right,
      );
    });
  });

  group('ShoobooshaProtocol.parseStatusResponse', () {
    test('extracts danger alert, mode escalation, pump, servo, and scan distances', () {
      const sampleStatus = '''
1|[HANH DONG] Dang phun nuoc dap lua...
[MODE] Che do TRUC CHIEN (Standby)
[KHAN CAP] Phat hien KHOI/LUA! Chuyen sang TU DONG!
[SCAN] Trai: 48cm | Phai: 76cm
[SERVO] Goc voi phun: 110
[CANH BAO] Phat hien lua tai goc 90 do!
[HANH DONG] Dang phun nuoc dap lua...
''';

      final event = ShoobooshaProtocol.parseStatusResponse(sampleStatus);
      expect(event, isA<TelemetryReceivedEvent>());
      final patch = event!.patch;

      expect(patch.isDanger, isTrue);
      expect(patch.fireDetected, isTrue);
      expect(patch.smokeDetected, isTrue);
      expect(patch.operatingMode, OperatingMode.auto);
      expect(patch.pumpActive, isTrue);
      expect(patch.nozzleAngle, 110);
      expect(patch.scanLeftCm, 48);
      expect(patch.scanRightCm, 76);
      expect(patch.logLines?.length, 6);
    });

    test('clears danger and pump state when fire is extinguished', () {
      const extinguishedStatus = '''
0|[HOAN TAT] Da dap tat lua! Tiep tuc ra soat...
[CANH BAO] Phat hien lua tai goc 90 do!
[HANH DONG] Dang phun nuoc dap lua...
[HOAN TAT] Da dap tat lua! Tiep tuc ra soat...
''';

      final event = ShoobooshaProtocol.parseStatusResponse(extinguishedStatus);
      expect(event, isNotNull);
      final patch = event!.patch;

      expect(patch.isDanger, isFalse);
      expect(patch.fireDetected, isFalse);
      expect(patch.pumpActive, isFalse);
    });
  });

  group('HttpVehicleTransport loopback ESP8266WebServer integration', () {
    test('connects to /status and sends /cmd?c=... queries accurately', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final receivedCmds = <String>[];

      server.listen((HttpRequest req) {
        if (req.uri.path == '/status') {
          req.response
            ..statusCode = HttpStatus.ok
            ..write('0|Hệ thống sẵn sàng\n[MODE] Che do THU CONG (Manual)\n')
            ..close();
        } else if (req.uri.path == '/cmd') {
          receivedCmds.add(req.uri.queryParameters['c'] ?? '');
          req.response
            ..statusCode = HttpStatus.ok
            ..write('OK')
            ..close();
        } else {
          req.response
            ..statusCode = HttpStatus.notFound
            ..close();
        }
      });

      final transport = HttpVehicleTransport();
      final events = <TransportEvent>[];
      final sub = transport.events.listen(events.add);

      await transport.connect(
        ConnectionConfig(
          ip: InternetAddress.loopbackIPv4.address,
          port: server.port,
        ),
      );

      transport.sendCommand(const DirectionMoveCommand(MoveDirection.forward));
      transport.sendCommand(const StopCommand());
      transport.sendCommand(const SetNozzleAngleCommand(90));
      await Future<void>.delayed(const Duration(milliseconds: 180));

      expect(events.whereType<TelemetryReceivedEvent>(), isNotEmpty);
      expect(receivedCmds, contains('S'));
      expect(receivedCmds, contains('V90'));

      await sub.cancel();
      await transport.dispose();
      await server.close(force: true);
    });
  });
}
