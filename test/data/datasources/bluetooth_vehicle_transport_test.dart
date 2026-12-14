import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shooboosha/core/utils/bluetooth_validator.dart';
import 'package:shooboosha/data/datasources/bluetooth_serial_client.dart';
import 'package:shooboosha/data/datasources/bluetooth_vehicle_transport.dart';
import 'package:shooboosha/data/protocol/shooboosha_protocol.dart';
import 'package:shooboosha/domain/entities/bluetooth_device_info.dart';
import 'package:shooboosha/domain/entities/connection_config.dart';
import 'package:shooboosha/domain/entities/operating_mode.dart';
import 'package:shooboosha/domain/entities/telemetry_data.dart';
import 'package:shooboosha/domain/entities/vehicle_command.dart';
import 'package:shooboosha/domain/repositories/vehicle_transport.dart';

class FakeBluetoothSerialClient implements BluetoothSerialClient {
  final StreamController<BluetoothClientEvent> eventController =
      StreamController<BluetoothClientEvent>.broadcast();

  bool isSupported = true;
  bool isEnabled = true;
  bool isDiscovering = false;
  bool grantConnectPerm = true;
  bool grantScanPerm = true;
  bool allowEnableRequest = true;
  bool failWrites = false;

  List<BluetoothDeviceInfo> bondedDevices = <BluetoothDeviceInfo>[];
  final List<String> connectedAddresses = <String>[];
  final List<String> writtenFrames = <String>[];
  int startScanCalls = 0;
  int stopScanCalls = 0;
  int disconnectCalls = 0;

  void Function()? onStartScan;

  @override
  Stream<BluetoothClientEvent> get events => eventController.stream;

  @override
  Future<BluetoothAdapterState> getState() async {
    return BluetoothAdapterState(
      isSupported: isSupported,
      isEnabled: isEnabled,
      isDiscovering: isDiscovering,
      connectedAddress: connectedAddresses.isEmpty
          ? null
          : connectedAddresses.last,
    );
  }

  @override
  Future<bool> ensurePermissions({required bool forScan}) async {
    return forScan ? (grantConnectPerm && grantScanPerm) : grantConnectPerm;
  }

  @override
  Future<bool> requestEnable() async {
    if (allowEnableRequest) {
      isEnabled = true;
      return true;
    }
    return false;
  }

  @override
  Future<List<BluetoothDeviceInfo>> getBondedDevices() async {
    return List<BluetoothDeviceInfo>.from(bondedDevices);
  }

  @override
  Future<void> startScan() async {
    startScanCalls++;
    isDiscovering = true;
    eventController.add(const BluetoothScanStateClientEvent(true));
    onStartScan?.call();
  }

  @override
  Future<void> stopScan() async {
    stopScanCalls++;
    isDiscovering = false;
    eventController.add(const BluetoothScanStateClientEvent(false));
  }

  @override
  Future<BluetoothDeviceInfo> connect(String address) async {
    final normalized = address.trim().toUpperCase();
    connectedAddresses.add(normalized);
    final match = bondedDevices
        .where((d) => d.address.toUpperCase() == normalized)
        .firstOrNull;
    return BluetoothDeviceInfo(
      address: normalized,
      name: match?.name ?? 'HC-06',
      isBonded: true,
    );
  }

  @override
  Future<void> write(String data) async {
    if (failWrites) {
      throw const BluetoothTransportException(
        'Broken pipe',
        code: 'WRITE_FAILED',
      );
    }
    writtenFrames.add(data);
  }

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
  }

  @override
  Future<void> dispose() async {
    await eventController.close();
  }
}

void main() {
  group('BluetoothValidator & ShoobooshaProtocol Bluetooth framing', () {
    test('normalizes valid MAC formats and rejects malformed addresses', () {
      expect(BluetoothValidator.tryNormalizeMac(''), '');
      expect(BluetoothValidator.tryNormalizeMac('   '), '');
      expect(
        BluetoothValidator.tryNormalizeMac('98:d3:31:fd:4a:12'),
        '98:D3:31:FD:4A:12',
      );
      expect(
        BluetoothValidator.tryNormalizeMac('98-D3-31-FD-4A-12'),
        '98:D3:31:FD:4A:12',
      );
      expect(
        BluetoothValidator.tryNormalizeMac('98d331fd4a12'),
        '98:D3:31:FD:4A:12',
      );

      expect(BluetoothValidator.tryNormalizeMac('98:D3:31:FD:4A'), isNull);
      expect(BluetoothValidator.tryNormalizeMac('98:D3:31:FD:4A:GG'), isNull);
      expect(BluetoothValidator.validateOptionalMac('invalid-mac'), isNotNull);
      expect(BluetoothValidator.validateOptionalMac(''), isNull);
    });

    test('serializes newline-terminated HC-06 UART command frames', () {
      expect(
        ShoobooshaProtocol.serializeBluetoothFrame(
          const DirectionMoveCommand(MoveDirection.forward),
        ),
        'F\n',
      );
      expect(
        ShoobooshaProtocol.serializeBluetoothFrame(
          const DirectionMoveCommand(MoveDirection.backward),
        ),
        'B\n',
      );
      expect(
        ShoobooshaProtocol.serializeBluetoothFrame(
          const DirectionMoveCommand(MoveDirection.left),
        ),
        'L\n',
      );
      expect(
        ShoobooshaProtocol.serializeBluetoothFrame(
          const DirectionMoveCommand(MoveDirection.right),
        ),
        'R\n',
      );
      expect(
        ShoobooshaProtocol.serializeBluetoothFrame(const StopCommand()),
        'S\n',
      );
      expect(
        ShoobooshaProtocol.serializeBluetoothFrame(const TogglePumpCommand()),
        'P\n',
      );
      expect(
        ShoobooshaProtocol.serializeBluetoothFrame(
          const SetNozzleAngleCommand(90),
        ),
        'V90\n',
      );
      expect(
        ShoobooshaProtocol.serializeBluetoothFrame(
          const SetModeCommand(OperatingMode.manual),
        ),
        'M\n',
      );
      expect(
        ShoobooshaProtocol.serializeBluetoothFrame(
          const SetModeCommand(OperatingMode.auto),
        ),
        'A\n',
      );
      expect(
        ShoobooshaProtocol.serializeBluetoothFrame(
          const SetModeCommand(OperatingMode.standby),
        ),
        'W\n',
      );
      expect(
        ShoobooshaProtocol.serializeBluetoothFrame(const HeartbeatCommand()),
        'H\n',
      );
      expect(
        ShoobooshaProtocol.serializeBluetoothFrame(
          const RequestSensorInfoCommand(),
        ),
        'I\n',
      );
      expect(
        ShoobooshaProtocol.serializeBluetoothFrame(
          const ToggleBuzzerMuteCommand(),
        ),
        'Z\n',
      );
      expect(
        ShoobooshaProtocol.serializeBluetoothFrame(const QueryStatusCommand()),
        isNull,
      );
    });

    test(
      'parseSerialLine parses new uno_r3_robot.ino DATA| telemetry and compact event logs',
      () {
        var telemetry = const TelemetryData();

        // 1. Periodic DATA| packet updates FLAME, SMOKE, DIST without flooding logLines
        final safeData = ShoobooshaProtocol.parseSerialLine(
          'DATA|FLAME=950,SMOKE=180,DIST=45',
          existingLogs: telemetry.logLines,
          currentIsDanger: telemetry.isDanger,
        );
        expect(safeData, isNotNull);
        telemetry = telemetry.applyPatch(safeData!.patch);
        expect(telemetry.flameValue, 950);
        expect(telemetry.smokeValue, 180);
        expect(telemetry.distanceCm, 45);
        expect(telemetry.isDanger, isFalse);
        expect(telemetry.logLines, isEmpty);

        // 2. DATA| packet crossing thresholds triggers fire/smoke alert
        final fireData = ShoobooshaProtocol.parseSerialLine(
          'DATA|FLAME=310,SMOKE=620,DIST=22',
          existingLogs: telemetry.logLines,
          currentIsDanger: telemetry.isDanger,
        );
        telemetry = telemetry.applyPatch(fireData!.patch);
        expect(telemetry.isDanger, isTrue);
        expect(telemetry.fireDetected, isTrue);
        expect(telemetry.smokeDetected, isTrue);
        expect(telemetry.isObstacleNear, isTrue);

        // 3. Compact mode, standby escalation, pump, servo, buzzer, and clear logs
        final standbyAuto = ShoobooshaProtocol.parseSerialLine(
          '[STANDBY] Phat hien canh bao -> AUTO',
          existingLogs: telemetry.logLines,
          currentIsDanger: telemetry.isDanger,
        );
        telemetry = telemetry.applyPatch(standbyAuto!.patch);
        expect(telemetry.operatingMode, OperatingMode.auto);
        expect(telemetry.isDanger, isTrue);

        final spray = ShoobooshaProtocol.parseSerialLine(
          '[PUMP] Phun dap lua...',
          existingLogs: telemetry.logLines,
          currentIsDanger: telemetry.isDanger,
        );
        telemetry = telemetry.applyPatch(spray!.patch);
        expect(telemetry.pumpActive, isTrue);
        expect(telemetry.fireDetected, isTrue);

        final mute = ShoobooshaProtocol.parseSerialLine(
          '[BUZZER] MUTE',
          existingLogs: telemetry.logLines,
          currentIsDanger: telemetry.isDanger,
        );
        telemetry = telemetry.applyPatch(mute!.patch);
        expect(telemetry.buzzerMuted, isTrue);
        expect(telemetry.isDanger, isTrue);

        final servo = ShoobooshaProtocol.parseSerialLine(
          '[SERVO] 135',
          existingLogs: telemetry.logLines,
          currentIsDanger: telemetry.isDanger,
        );
        telemetry = telemetry.applyPatch(servo!.patch);
        expect(telemetry.nozzleAngle, 135);

        final extinguished = ShoobooshaProtocol.parseSerialLine(
          '[OK] Da tat lua',
          existingLogs: telemetry.logLines,
          currentIsDanger: telemetry.isDanger,
        );
        telemetry = telemetry.applyPatch(extinguished!.patch);
        expect(telemetry.isDanger, isFalse);
        expect(telemetry.fireDetected, isFalse);
        expect(telemetry.pumpActive, isFalse);

        final manualMode = ShoobooshaProtocol.parseSerialLine(
          '[MODE] THU CONG',
          existingLogs: telemetry.logLines,
          currentIsDanger: telemetry.isDanger,
        );
        telemetry = telemetry.applyPatch(manualMode!.patch);
        expect(telemetry.operatingMode, OperatingMode.manual);
      },
    );

    test(
      'parseSerialLine handles raw Arduino lines without 0|/1| prefix and preserves active fire alert across servo moves',
      () {
        var telemetry = const TelemetryData();

        // 1. Raw fire warning line directly from Arduino over HC-06 (no '1|' prefix!)
        final fireEvt = ShoobooshaProtocol.parseSerialLine(
          '\x00[CANH BAO] Phat hien lua tai goc 90 do!\r\n',
          existingLogs: telemetry.logLines,
          currentIsDanger: telemetry.isDanger,
        );
        expect(fireEvt, isNotNull);
        telemetry = telemetry.applyPatch(fireEvt!.patch);
        expect(telemetry.isDanger, isTrue);
        expect(telemetry.fireDetected, isTrue);
        expect(telemetry.latestAlert, '[CANH BAO] Phat hien lua tai goc 90 do!');

        // 2. Operator aims nozzle while fire is active -> updates angle, keeps fire alert subtitle!
        final servoEvt = ShoobooshaProtocol.parseSerialLine(
          '[SERVO] Goc voi phun: 120',
          existingLogs: telemetry.logLines,
          currentIsDanger: telemetry.isDanger,
        );
        telemetry = telemetry.applyPatch(servoEvt!.patch);
        expect(telemetry.nozzleAngle, 120);
        expect(telemetry.isDanger, isTrue);
        expect(telemetry.latestAlert, '[CANH BAO] Phat hien lua tai goc 90 do!');

        // 3. Extinguished line clears danger and pump
        final clearEvt = ShoobooshaProtocol.parseSerialLine(
          '[HOAN TAT] Da dap tat lua! Tiep tuc ra soat...',
          existingLogs: telemetry.logLines,
          currentIsDanger: telemetry.isDanger,
        );
        telemetry = telemetry.applyPatch(clearEvt!.patch);
        expect(telemetry.isDanger, isFalse);
        expect(telemetry.fireDetected, isFalse);
        expect(telemetry.pumpActive, isFalse);
      },
    );
  });

  group('BluetoothVehicleTransport HC-06 RFCOMM lifecycle & edge cases', () {
    late FakeBluetoothSerialClient fakeClient;

    setUp(() {
      fakeClient = FakeBluetoothSerialClient();
    });

    tearDown(() async {
      await fakeClient.dispose();
    });

    test('auto-resolves bonded HC-06 when MAC address is empty', () async {
      fakeClient.bondedDevices = const <BluetoothDeviceInfo>[
        BluetoothDeviceInfo(
          address: '11:22:33:44:55:66',
          name: 'JBL Speaker',
          isBonded: true,
        ),
        BluetoothDeviceInfo(
          address: '98:D3:31:FD:4A:12',
          name: 'HC-06',
          isBonded: true,
        ),
      ];

      BluetoothDeviceInfo? resolvedCallbackDevice;
      final transport = BluetoothVehicleTransport(
        client: fakeClient,
        onDeviceResolved: (d) => resolvedCallbackDevice = d,
      );

      await transport.connect(const ConnectionConfig());
      expect(transport.isConnected, isTrue);
      expect(fakeClient.connectedAddresses, ['98:D3:31:FD:4A:12']);
      expect(fakeClient.startScanCalls, 0);
      expect(resolvedCallbackDevice?.address, '98:D3:31:FD:4A:12');

      await transport.dispose();
    });

    test(
      'actively scans Bluetooth signals when HC-06 is not yet paired and connects immediately on discovery',
      () async {
        fakeClient.onStartScan = () {
          Future<void>.delayed(const Duration(milliseconds: 30), () {
            fakeClient.eventController.add(
              const BluetoothDeviceFoundClientEvent(
                BluetoothDeviceInfo(
                  address: '00:21:13:01:A5:B9',
                  name: 'HC-06',
                  isBonded: false,
                  rssi: -54,
                ),
              ),
            );
          });
        };

        final transport = BluetoothVehicleTransport(
          client: fakeClient,
          autoResolveScanTimeout: const Duration(seconds: 1),
        );

        await transport.connect(const ConnectionConfig());
        expect(transport.isConnected, isTrue);
        expect(fakeClient.startScanCalls, 1);
        expect(fakeClient.stopScanCalls, greaterThanOrEqualTo(1));
        expect(fakeClient.connectedAddresses, ['00:21:13:01:A5:B9']);

        await transport.dispose();
      },
    );

    test(
      'reassembles fragmented UART chunks, coalesces motor commands, and flushes STOP before disconnect',
      () async {
        final transport = BluetoothVehicleTransport(client: fakeClient);
        final received = <TelemetryPatch>[];
        final sub = transport.events.listen((evt) {
          if (evt is TelemetryReceivedEvent) {
            received.add(evt.patch);
          }
        });

        await transport.connect(
          const ConnectionConfig(
            deviceName: 'HC-06',
            deviceAddress: '98:D3:31:FD:4A:12',
          ),
        );

        // Fragmented incoming 9600-baud UART stream split across 3 RFCOMM packets
        fakeClient.eventController.add(
          const BluetoothDataChunkClientEvent('[KHAN CAP] Phat hien '),
        );
        fakeClient.eventController.add(
          const BluetoothDataChunkClientEvent(
            'KHOI/LUA! Chuyen sang TU DONG!\r\n[SCAN] Trai: 52',
          ),
        );
        fakeClient.eventController.add(
          const BluetoothDataChunkClientEvent('cm | Phai: 89cm\n'),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(
          received.any(
            (p) =>
                p.isDanger == true &&
                p.fireDetected == true &&
                p.smokeDetected == true &&
                p.operatingMode == OperatingMode.auto,
          ),
          isTrue,
        );
        expect(
          received.any((p) => p.scanLeftCm == 52 && p.scanRightCm == 89),
          isTrue,
        );

        // Non-newline partial line flushed after idle delay
        fakeClient.eventController.add(
          const BluetoothDataChunkClientEvent('[PUMP] Bat bom nuoc'),
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(received.any((p) => p.pumpActive == true), isTrue);

        // Outgoing commands + final STOP before disconnect
        expect(fakeClient.writtenFrames, contains('H\n'));
        expect(fakeClient.writtenFrames, contains('I\n'));
        transport.sendCommand(
          const DirectionMoveCommand(MoveDirection.forward),
        );
        transport.sendCommand(const SetNozzleAngleCommand(45));
        transport.sendCommand(const SetNozzleAngleCommand(90));
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(fakeClient.writtenFrames, contains('F\n'));
        expect(fakeClient.writtenFrames.last, 'V90\n');

        // Send STOP immediately followed by disconnect() -> STOP must be written before socket closes!
        transport.sendCommand(const StopCommand());
        await transport.disconnect();
        expect(fakeClient.writtenFrames.last, 'S\n');

        await sub.cancel();
        await transport.dispose();
      },
    );

    test(
      'handles unsupported adapter, declined Bluetooth enable, scan timeout, and unexpected link drop',
      () async {
        // 1. Unsupported hardware
        fakeClient.isSupported = false;
        final t1 = BluetoothVehicleTransport(client: fakeClient);
        await expectLater(
          t1.connect(const ConnectionConfig()),
          throwsA(isA<BluetoothTransportException>()),
        );
        await t1.dispose();

        // 2. Bluetooth disabled & user declined enabling
        fakeClient.isSupported = true;
        fakeClient.isEnabled = false;
        fakeClient.allowEnableRequest = false;
        final t2 = BluetoothVehicleTransport(client: fakeClient);
        await expectLater(
          t2.connect(const ConnectionConfig()),
          throwsA(isA<BluetoothTransportException>()),
        );
        await t2.dispose();

        // 3. Scan timeout when car is powered off / out of range
        fakeClient.isEnabled = true;
        final t3 = BluetoothVehicleTransport(
          client: fakeClient,
          autoResolveScanTimeout: const Duration(milliseconds: 80),
        );
        await expectLater(
          t3.connect(const ConnectionConfig()),
          throwsA(isA<BluetoothTransportException>()),
        );
        await t3.dispose();

        // 4. Unexpected ACL_DISCONNECTED while connected
        final t4 = BluetoothVehicleTransport(client: fakeClient);
        final disconnects = <TransportDisconnectedEvent>[];
        final sub = t4.events.listen((e) {
          if (e is TransportDisconnectedEvent) {
            disconnects.add(e);
          }
        });
        await t4.connect(
          const ConnectionConfig(
            deviceName: 'HC-06',
            deviceAddress: '98:D3:31:FD:4A:12',
          ),
        );
        fakeClient.eventController.add(
          const BluetoothDisconnectedClientEvent(
            reason: 'Mất sóng HC-06',
            isUnexpected: true,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(t4.isConnected, isFalse);
        expect(disconnects.single.isUnexpected, isTrue);

        await sub.cancel();
        await t4.dispose();
      },
    );
  });
}
