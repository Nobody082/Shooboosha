import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shooboosha/app.dart';
import 'package:shooboosha/data/datasources/bluetooth_serial_client.dart';
import 'package:shooboosha/domain/entities/bluetooth_device_info.dart';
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
      expect(find.text('HC-06 (Tự dò BT)'), findsOneWidget);
      expect(find.text('Góc vòi phun'), findsNothing);

      await tester.tap(find.text('Kết nối'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('CONNECTED'), findsOneWidget);
      expect(find.text('CẢNH BÁO PHÁT HIỆN LỬA / KHÓI!'), findsOneWidget);
      expect(find.text('Góc vòi phun'), findsNothing);
      expect(find.text('CÓ LỬA!'), findsOneWidget);

      // Rotate to Landscape Gamepad mode (844x390)
      tester.view.physicalSize = const Size(844, 390);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('CONNECTED'), findsOneWidget);
      expect(find.text('CẢNH BÁO PHÁT HIỆN LỬA / KHÓI!'), findsOneWidget);
      expect(find.text('Góc vòi phun'), findsNothing);

      // Compact Portrait screen check (360x580)
      tester.view.physicalSize = const Size(360, 580);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('CONNECTED'), findsOneWidget);
    },
  );

  testWidgets(
    'Scans live HC-06 Bluetooth signal in dialog, connects via SPP, and sends control commands',
    (WidgetTester tester) async {
      final dialogBtClient = _DialogTestBluetoothClient();
      addTearDown(dialogBtClient.dispose);

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bluetoothSerialClientProvider.overrideWithValue(dialogBtClient),
          ],
          child: const ShoobooshaApp(),
        ),
      );
      await tester.pump();

      // Open Bluetooth HC-06 Scanner Dialog (indeterminate scan spinner active)
      await tester.tap(find.byTooltip('Dò & Cấu hình Bluetooth HC-06'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Bluetooth HC-06'), findsOneWidget);

      // Simulate live over-the-air HC-06 signal arriving during scan
      dialogBtClient.eventsController.add(
        const BluetoothDeviceFoundClientEvent(
          BluetoothDeviceInfo(
            address: '98:D3:31:FD:4A:12',
            name: 'HC-06',
            isBonded: false,
            rssi: -52,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('XE HC-06'), findsOneWidget);
      expect(find.textContaining('98:D3:31:FD:4A:12'), findsOneWidget);

      // Verify dialog also renders cleanly in compact Landscape (844x390) without overflow
      tester.view.physicalSize = const Size(844, 390);
      await tester.pump();
      tester.view.physicalSize = const Size(390, 844);
      await tester.pump();

      // Select & connect directly to discovered HC-06
      await tester.tap(find.text('Chọn & Nối'));
      await tester.pumpAndSettle();

      expect(find.text('CONNECTED'), findsOneWidget);
      expect(find.text('HC-06 (98:D3:31:FD:4A:12)'), findsOneWidget);

      // Exercise actuator commands over Bluetooth SPP
      await tester.tap(find.text('XỊT NƯỚC'));
      await tester.pump();
      expect(dialogBtClient.writtenFrames, contains('P\n'));

      await tester.tap(find.text('Tự động [A]'));
      await tester.pump();
      expect(dialogBtClient.writtenFrames, contains('A\n'));
    },
  );
}

class _DialogTestBluetoothClient implements BluetoothSerialClient {
  final StreamController<BluetoothClientEvent> eventsController =
      StreamController<BluetoothClientEvent>.broadcast();
  final List<String> writtenFrames = <String>[];

  @override
  Stream<BluetoothClientEvent> get events => eventsController.stream;

  @override
  Future<BluetoothAdapterState> getState() async =>
      const BluetoothAdapterState(isSupported: true, isEnabled: true);

  @override
  Future<bool> ensurePermissions({required bool forScan}) async => true;

  @override
  Future<bool> requestEnable() async => true;

  @override
  Future<List<BluetoothDeviceInfo>> getBondedDevices() async =>
      const <BluetoothDeviceInfo>[];

  @override
  Future<void> startScan() async {
    eventsController.add(const BluetoothScanStateClientEvent(true));
  }

  @override
  Future<void> stopScan() async {
    eventsController.add(const BluetoothScanStateClientEvent(false));
  }

  @override
  Future<BluetoothDeviceInfo> connect(String address) async =>
      BluetoothDeviceInfo(address: address, name: 'HC-06', isBonded: true);

  @override
  Future<void> write(String data) async {
    writtenFrames.add(data);
  }

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> dispose() async {
    await eventsController.close();
  }
}
