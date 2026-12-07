import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shooboosha/app.dart';
import 'package:shooboosha/domain/entities/connection_config.dart';
import 'package:shooboosha/domain/entities/operating_mode.dart';
import 'package:shooboosha/domain/entities/telemetry_data.dart';
import 'package:shooboosha/domain/entities/vehicle_command.dart';
import 'package:shooboosha/domain/repositories/vehicle_transport.dart';
import 'package:shooboosha/presentation/providers/vehicle_providers.dart';

class WidgetTestTransport implements VehicleTransport {
  final StreamController<TransportEvent> controller =
      StreamController<TransportEvent>.broadcast();
  bool _connected = false;

  @override
  Stream<TransportEvent> get events => controller.stream;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect(ConnectionConfig config) async {
    _connected = true;
    controller.add(
      const TelemetryReceivedEvent(
        TelemetryPatch(
          isDanger: true,
          fireDetected: true,
          latestAlert: '[CANH BAO] Phat hien lua tai goc 90 do!',
          pumpActive: true,
          operatingMode: OperatingMode.manual,
          scanLeftCm: 35,
          scanRightCm: 78,
          logLines: <String>[
            '[MODE] Che do THU CONG (Manual)',
            '[CANH BAO] Phat hien lua tai goc 90 do!',
          ],
        ),
      ),
    );
  }

  @override
  void sendCommand(VehicleCommand command) {}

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
  testWidgets(
    'Renders 3-mode RoverKit UI across Portrait & Landscape rotations without overflow',
    (WidgetTester tester) async {
      final fakeTransport = WidgetTestTransport();
      addTearDown(() => fakeTransport.controller.close());

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            transportBuilderProvider.overrideWithValue((_) => fakeTransport),
          ],
          child: const ShoobooshaApp(),
        ),
      );
      await tester.pump();

      expect(find.text('DISCONNECTED'), findsOneWidget);
      expect(find.text('192.168.4.1:80'), findsOneWidget);

      await tester.tap(find.text('Kết nối'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('CONNECTED'), findsOneWidget);
      expect(find.text('CẢNH BÁO PHÁT HIỆN LỬA / KHÓI!'), findsOneWidget);
      expect(find.text('CÓ LỬA!'), findsOneWidget);

      // Rotate to Landscape Gamepad mode (844x390)
      tester.view.physicalSize = const Size(844, 390);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('CONNECTED'), findsOneWidget);
      expect(find.text('CẢNH BÁO PHÁT HIỆN LỬA / KHÓI!'), findsOneWidget);

      // Compact Portrait screen check (360x580)
      tester.view.physicalSize = const Size(360, 580);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('CONNECTED'), findsOneWidget);
    },
  );
}
