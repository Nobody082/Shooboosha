import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/bluetooth_validator.dart';
import '../../core/utils/command_throttler.dart';
import '../../data/datasources/bluetooth_serial_client.dart';
import '../../data/datasources/bluetooth_vehicle_transport.dart';
import '../../data/datasources/mock_vehicle_transport.dart';
import '../../data/protocol/shooboosha_protocol.dart';
import '../../data/repositories/shared_prefs_settings_repository.dart';
import '../../domain/entities/bluetooth_device_info.dart';
import '../../domain/entities/connection_config.dart';
import '../../domain/entities/connection_state_info.dart';
import '../../domain/entities/dashboard_state.dart';
import '../../domain/entities/operating_mode.dart';
import '../../domain/entities/vehicle_command.dart';
import '../../domain/repositories/settings_repository.dart';
import '../../domain/repositories/vehicle_transport.dart';

class InMemorySettingsRepository implements SettingsRepository {
  ConnectionConfig _cached = const ConnectionConfig();

  @override
  Future<ConnectionConfig> loadConnectionConfig() async => _cached;

  @override
  Future<void> saveConnectionConfig(ConnectionConfig config) async {
    _cached = config;
  }
}

final sharedPreferencesProvider = Provider<SharedPreferences?>((ref) => null);

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  if (prefs != null) {
    return SharedPrefsSettingsRepository(prefs);
  }
  return InMemorySettingsRepository();
});

final bluetoothSerialClientProvider = Provider<BluetoothSerialClient>((ref) {
  final client = MethodChannelBluetoothSerialClient();
  ref.onDispose(() {
    unawaited(client.dispose());
  });
  return client;
});

typedef TransportBuilder = VehicleTransport Function(bool useMockMode);

final transportBuilderProvider = Provider<TransportBuilder>((ref) {
  final btClient = ref.watch(bluetoothSerialClientProvider);
  return (bool useMockMode) {
    if (useMockMode) {
      return MockVehicleTransport();
    }
    return BluetoothVehicleTransport(
      client: btClient,
      onDeviceResolved: (device) {
        ref
            .read(vehicleControllerProvider.notifier)
            .onBluetoothDeviceResolved(device);
      },
    );
  };
});

class BluetoothScannerState {
  const BluetoothScannerState({
    this.devices = const <BluetoothDeviceInfo>[],
    this.isScanning = false,
    this.isSupported = true,
    this.isEnabled = true,
    this.statusMessage,
    this.isError = false,
  });

  final List<BluetoothDeviceInfo> devices;
  final bool isScanning;
  final bool isSupported;
  final bool isEnabled;
  final String? statusMessage;
  final bool isError;

  BluetoothScannerState copyWith({
    List<BluetoothDeviceInfo>? devices,
    bool? isScanning,
    bool? isSupported,
    bool? isEnabled,
    String? statusMessage,
    bool clearMessage = false,
    bool? isError,
  }) {
    return BluetoothScannerState(
      devices: devices ?? this.devices,
      isScanning: isScanning ?? this.isScanning,
      isSupported: isSupported ?? this.isSupported,
      isEnabled: isEnabled ?? this.isEnabled,
      statusMessage: clearMessage ? null : (statusMessage ?? this.statusMessage),
      isError: isError ?? this.isError,
    );
  }
}

final bluetoothScannerProvider =
    NotifierProvider.autoDispose<BluetoothScannerNotifier, BluetoothScannerState>(
      BluetoothScannerNotifier.new,
    );

class BluetoothScannerNotifier extends Notifier<BluetoothScannerState> {
  StreamSubscription<BluetoothClientEvent>? _eventSub;
  final Map<String, BluetoothDeviceInfo> _deviceMap =
      <String, BluetoothDeviceInfo>{};
  bool _disposed = false;

  @override
  BluetoothScannerState build() {
    _disposed = false;
    _deviceMap.clear();
    final client = ref.watch(bluetoothSerialClientProvider);
    _eventSub = client.events.listen(_onClientEvent);

    ref.onDispose(() {
      _disposed = true;
      _eventSub?.cancel();
      unawaited(client.stopScan());
    });

    return const BluetoothScannerState();
  }

  void _onClientEvent(BluetoothClientEvent event) {
    if (_disposed) {
      return;
    }
    switch (event) {
      case BluetoothDeviceFoundClientEvent(:final device):
        _upsertDevice(device);

      case BluetoothScanStateClientEvent(:final isScanning):
        state = state.copyWith(isScanning: isScanning);

      case BluetoothBondStateClientEvent(:final address, :final isBonded):
        final key = address.toUpperCase();
        final existing = _deviceMap[key];
        if (existing != null) {
          _deviceMap[key] = existing.copyWith(isBonded: isBonded);
          state = state.copyWith(devices: _sortedDevices());
        }

      case BluetoothDataChunkClientEvent():
      case BluetoothDisconnectedClientEvent():
        break;
    }
  }

  void _upsertDevice(BluetoothDeviceInfo incoming) {
    final key = incoming.address.trim().toUpperCase();
    if (key.isEmpty) {
      return;
    }
    final normalized = incoming.copyWith(address: key);
    final existing = _deviceMap[key];
    _deviceMap[key] = existing == null
        ? normalized
        : existing.mergeWith(normalized);
    state = state.copyWith(devices: _sortedDevices());
  }

  List<BluetoothDeviceInfo> _sortedDevices() {
    final list = _deviceMap.values.toList();
    list.sort((a, b) {
      if (a.isHc06Candidate != b.isHc06Candidate) {
        return a.isHc06Candidate ? -1 : 1;
      }
      if (a.isBonded != b.isBonded) {
        return a.isBonded ? -1 : 1;
      }
      final rssiA = a.rssi ?? -999;
      final rssiB = b.rssi ?? -999;
      if (rssiA != rssiB) {
        return rssiB.compareTo(rssiA);
      }
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return list;
  }

  Future<void> refreshAndScan() async {
    final client = ref.read(bluetoothSerialClientProvider);
    state = state.copyWith(
      clearMessage: true,
      isError: false,
    );

    try {
      final adapterState = await client.getState();
      if (_disposed) {
        return;
      }
      if (!adapterState.isSupported) {
        state = state.copyWith(
          isSupported: false,
          isEnabled: false,
          isScanning: false,
          statusMessage:
              'Thiết bị hiện tại không hỗ trợ quét Bluetooth Classic (SPP). Hãy chạy trên điện thoại Android hoặc bật Giả lập xe.',
          isError: false,
        );
        return;
      }

      state = state.copyWith(
        isSupported: true,
        isEnabled: adapterState.isEnabled,
      );

      if (!adapterState.isEnabled) {
        final enabled = await client.requestEnable();
        if (_disposed) {
          return;
        }
        state = state.copyWith(isEnabled: enabled);
        if (!enabled) {
          state = state.copyWith(
            isScanning: false,
            statusMessage: 'Bluetooth đang tắt. Hãy bật Bluetooth để dò HC-06.',
            isError: true,
          );
          return;
        }
      }

      // Load already-paired devices immediately even before active inquiry finishes
      final bonded = await client.getBondedDevices();
      if (_disposed) {
        return;
      }
      for (final d in bonded) {
        _upsertDevice(d);
      }

      state = state.copyWith(
        isScanning: true,
        statusMessage: 'Đang dò sóng Bluetooth xung quanh (HC-06)...',
        isError: false,
      );
      await client.startScan();
    } on BluetoothTransportException catch (e) {
      if (_disposed) {
        return;
      }
      state = state.copyWith(
        isScanning: false,
        statusMessage: e.message,
        isError: true,
      );
    } catch (e) {
      if (_disposed) {
        return;
      }
      state = state.copyWith(
        isScanning: false,
        statusMessage: 'Không thể quét Bluetooth: $e',
        isError: true,
      );
    }
  }

  Future<void> stopScan() async {
    final client = ref.read(bluetoothSerialClientProvider);
    await client.stopScan();
    if (!_disposed) {
      state = state.copyWith(isScanning: false, clearMessage: true);
    }
  }
}

final vehicleControllerProvider =
    NotifierProvider<VehicleControllerNotifier, DashboardState>(
      VehicleControllerNotifier.new,
    );

class VehicleControllerNotifier extends Notifier<DashboardState> {
  late final CommandThrottler _nozzleThrottler;

  VehicleTransport? _activeTransport;
  StreamSubscription<TransportEvent>? _transportSub;
  int _connectGeneration = 0;
  MoveDirection _lastSentDirection = MoveDirection.none;
  bool _disposed = false;

  @override
  DashboardState build() {
    _disposed = false;
    _nozzleThrottler = CommandThrottler(
      interval: AppConstants.servoThrottleInterval,
    );

    ref.onDispose(_disposeResources);

    Future<void>.microtask(_loadInitialSettings);
    return const DashboardState();
  }

  Future<void> _loadInitialSettings() async {
    final repo = ref.read(settingsRepositoryProvider);
    final loaded = await repo.loadConnectionConfig();
    if (_disposed) {
      return;
    }
    if (state.connection.isDisconnected) {
      state = state.copyWith(config: loaded);
    }
  }

  void onBluetoothDeviceResolved(BluetoothDeviceInfo resolved) {
    if (_disposed || state.config.useMockMode) {
      return;
    }
    final normalizedAddr =
        BluetoothValidator.tryNormalizeMac(resolved.address) ?? '';
    if (normalizedAddr.isEmpty) {
      return;
    }
    final nextName = resolved.name.trim().isNotEmpty
        ? resolved.name.trim()
        : state.config.targetNameDisplay;
    final updatedConfig = state.config.copyWith(
      deviceName: nextName,
      deviceAddress: normalizedAddr,
    );
    state = state.copyWith(config: updatedConfig);
    unawaited(
      ref.read(settingsRepositoryProvider).saveConnectionConfig(updatedConfig),
    );
  }

  Future<String?> updateConnectionConfig(
    ConnectionConfig newConfig, {
    bool connectImmediately = false,
  }) async {
    final macError = BluetoothValidator.validateOptionalMac(
      newConfig.deviceAddress,
    );
    if (macError != null) {
      return macError;
    }
    final nameError = BluetoothValidator.validateDeviceName(
      newConfig.deviceName,
      macAddress: newConfig.deviceAddress,
    );
    if (nameError != null) {
      return nameError;
    }

    final normalizedMac =
        BluetoothValidator.tryNormalizeMac(newConfig.deviceAddress) ?? '';
    final trimmedName = newConfig.deviceName.trim().isEmpty
        ? AppConstants.defaultBluetoothName
        : newConfig.deviceName.trim();

    final normalized = newConfig.copyWith(
      deviceName: trimmedName,
      deviceAddress: normalizedMac,
    );
    await ref.read(settingsRepositoryProvider).saveConnectionConfig(normalized);
    if (_disposed) {
      return null;
    }

    state = state.copyWith(config: normalized);

    if (connectImmediately) {
      await connect();
    }
    return null;
  }

  Future<void> connect() async {
    if (state.connection.isConnecting) {
      return;
    }

    final config = state.config;
    if (!config.useMockMode) {
      final macError = BluetoothValidator.validateOptionalMac(
        config.deviceAddress,
      );
      if (macError != null) {
        state = state.copyWith(
          connection: ConnectionStateInfo(
            status: ConnectionStatus.disconnected,
            message: macError,
            isError: true,
          ),
        );
        return;
      }
    }

    final currentGen = ++_connectGeneration;
    await _teardownActiveTransport();
    if (_disposed || currentGen != _connectGeneration) {
      return;
    }

    _lastSentDirection = MoveDirection.none;
    final connectingMsg = config.useMockMode
        ? 'Đang khởi tạo mô phỏng ${config.targetNameDisplay}...'
        : (config.hasDeviceAddress
              ? 'Đang kết nối Bluetooth tới ${config.endpointDisplay}...'
              : 'Đang dò sóng & kết nối Bluetooth ${config.targetNameDisplay}...');

    state = state.copyWith(
      joystickX: 0,
      joystickY: 0,
      activeDirection: MoveDirection.none,
      connection: ConnectionStateInfo(
        status: ConnectionStatus.connecting,
        message: connectingMsg,
      ),
    );

    final transport = ref.read(transportBuilderProvider)(config.useMockMode);
    _activeTransport = transport;
    _transportSub = transport.events.listen(_onTransportEvent);

    try {
      await transport.connect(config);
      if (_disposed || currentGen != _connectGeneration) {
        await transport.dispose();
        return;
      }

      final activeCfg = state.config;
      state = state.copyWith(
        connection: ConnectionStateInfo(
          status: ConnectionStatus.connected,
          message: activeCfg.useMockMode
              ? 'Đang mô phỏng Bluetooth ${activeCfg.targetNameDisplay}'
              : 'Đã kết nối Bluetooth ${activeCfg.endpointDisplay}',
        ),
      );
    } catch (error) {
      if (_disposed || currentGen != _connectGeneration) {
        return;
      }
      await _teardownActiveTransport();
      state = state.copyWith(
        joystickX: 0,
        joystickY: 0,
        activeDirection: MoveDirection.none,
        connection: ConnectionStateInfo(
          status: ConnectionStatus.disconnected,
          message: _formatConnectError(error, config),
          isError: true,
        ),
      );
    }
  }

  Future<void> disconnect() async {
    _connectGeneration++;
    _nozzleThrottler.cancel();
    _lastSentDirection = MoveDirection.none;

    final transport = _activeTransport;
    if (transport != null && transport.isConnected) {
      transport.sendCommand(const StopCommand());
    }

    await _teardownActiveTransport();
    if (_disposed) {
      return;
    }

    state = state.copyWith(
      joystickX: 0,
      joystickY: 0,
      activeDirection: MoveDirection.none,
      telemetry: state.telemetry.copyWith(
        isDanger: false,
        fireDetected: false,
        smokeDetected: false,
        pumpActive: false,
        buzzerMuted: false,
      ),
      connection: const ConnectionStateInfo(
        status: ConnectionStatus.disconnected,
        message: 'Đã ngắt kết nối Bluetooth',
      ),
    );
  }

  Future<void> toggleConnection() async {
    if (state.connection.isConnected || state.connection.isConnecting) {
      await disconnect();
    } else {
      await connect();
    }
  }

  void _onTransportEvent(TransportEvent event) {
    if (_disposed) {
      return;
    }

    switch (event) {
      case TelemetryReceivedEvent(:final patch):
        final updatedTelemetry = state.telemetry.applyPatch(patch);
        final lockedManual =
            updatedTelemetry.operatingMode != OperatingMode.manual;

        if (lockedManual) {
          _lastSentDirection = MoveDirection.none;
        }

        state = state.copyWith(
          telemetry: updatedTelemetry,
          joystickX: lockedManual ? 0 : state.joystickX,
          joystickY: lockedManual ? 0 : state.joystickY,
          activeDirection: lockedManual
              ? MoveDirection.none
              : state.activeDirection,
          targetNozzleAngle: patch.nozzleAngle ?? state.targetNozzleAngle,
        );

      case HeartbeatAckEvent():
        break;

      case TransportDisconnectedEvent(:final reason, :final isUnexpected):
        if (!isUnexpected) {
          return;
        }
        _nozzleThrottler.cancel();
        _lastSentDirection = MoveDirection.none;
        unawaited(_teardownActiveTransport());

        state = state.copyWith(
          joystickX: 0,
          joystickY: 0,
          activeDirection: MoveDirection.none,
          telemetry: state.telemetry.copyWith(pumpActive: false),
          connection: ConnectionStateInfo(
            status: ConnectionStatus.disconnected,
            message: reason ?? 'Mất kết nối Bluetooth đột ngột với xe cứu hỏa',
            isError: true,
          ),
        );
    }
  }

  /// Converts 2D joystick drag into discrete `F / B / L / R / S` commands and
  /// ONLY transmits when the active direction changes (zero Serial buffer spam!).
  void updateJoystick(double normalizedX, double normalizedY) {
    if (!state.canControlManualActuators) {
      return;
    }

    final x = (normalizedX * 100).round().clamp(-100, 100);
    final y = (normalizedY * 100).round().clamp(-100, 100);
    final nextDir = ShoobooshaProtocol.joystickToDirection(
      normalizedX,
      normalizedY,
    );

    state = state.copyWith(
      joystickX: x,
      joystickY: y,
      activeDirection: nextDir,
    );

    if (nextDir == _lastSentDirection) {
      return;
    }
    _lastSentDirection = nextDir;

    if (nextDir == MoveDirection.none) {
      _activeTransport?.sendCommand(const StopCommand());
    } else {
      _activeTransport?.sendCommand(DirectionMoveCommand(nextDir));
    }
  }

  /// Sends discrete direction directly (e.g. from D-pad buttons or testing).
  void holdDirection(MoveDirection direction) {
    if (!state.canControlManualActuators) {
      return;
    }
    if (direction == MoveDirection.none) {
      releaseJoystick();
      return;
    }
    state = state.copyWith(activeDirection: direction);
    if (_lastSentDirection != direction) {
      _lastSentDirection = direction;
      _activeTransport?.sendCommand(DirectionMoveCommand(direction));
    }
  }

  /// Immediately halts wheel motors (`S`) when thumb lifts from joystick/D-pad.
  void releaseJoystick() {
    _lastSentDirection = MoveDirection.none;

    if (state.joystickX != 0 ||
        state.joystickY != 0 ||
        state.activeDirection != MoveDirection.none) {
      state = state.copyWith(
        joystickX: 0,
        joystickY: 0,
        activeDirection: MoveDirection.none,
      );
    }

    if (state.canControlManualActuators) {
      _activeTransport?.sendCommand(const StopCommand());
    }
  }

  /// Emergency Stop: switches back to Manual (`M` automatically stops wheels,
  /// pump, and buzzer on Arduino!) + sends an explicit `S` safety stop.
  void emergencyStop() {
    if (!state.canEmergencyStop) {
      return;
    }

    _nozzleThrottler.cancel();
    _lastSentDirection = MoveDirection.none;

    if (!state.isManualMode) {
      _activeTransport?.sendCommand(const SetModeCommand(OperatingMode.manual));
    }
    _activeTransport?.sendCommand(const StopCommand());

    state = state.copyWith(
      joystickX: 0,
      joystickY: 0,
      activeDirection: MoveDirection.none,
      telemetry: state.telemetry.copyWith(
        operatingMode: OperatingMode.manual,
        pumpActive: false,
      ),
    );
  }

  void setNozzleAngle(int angleDegrees, {bool immediate = false}) {
    if (!state.canControlManualActuators) {
      return;
    }

    final clamped = angleDegrees.clamp(
      AppConstants.minNozzleAngle,
      AppConstants.maxNozzleAngle,
    );
    state = state.copyWith(
      targetNozzleAngle: clamped,
      telemetry: state.telemetry.copyWith(nozzleAngle: clamped),
    );

    if (immediate) {
      _nozzleThrottler.cancel();
      _activeTransport?.sendCommand(SetNozzleAngleCommand(clamped));
    } else {
      _nozzleThrottler.run(() {
        if (!_disposed && state.canControlManualActuators) {
          _activeTransport?.sendCommand(SetNozzleAngleCommand(clamped));
        }
      });
    }
  }

  void togglePump() {
    if (!state.canControlManualActuators) {
      return;
    }

    final nextPump = !state.telemetry.pumpActive;
    state = state.copyWith(
      telemetry: state.telemetry.copyWith(pumpActive: nextPump),
    );
    _activeTransport?.sendCommand(const TogglePumpCommand());
  }

  /// Toggles Arduino buzzer mute (`Z`). Works in all operating modes while connected.
  void toggleBuzzerMute() {
    if (!state.isConnected) {
      return;
    }

    final nextMuted = !state.telemetry.buzzerMuted;
    state = state.copyWith(
      telemetry: state.telemetry.copyWith(buzzerMuted: nextMuted),
    );
    _activeTransport?.sendCommand(const ToggleBuzzerMuteCommand());
  }

  /// Requests an immediate `DATA|FLAME=...,SMOKE=...,DIST=...` packet (`I`).
  void requestSensorInfo() {
    if (!state.isConnected) {
      return;
    }
    _activeTransport?.sendCommand(const RequestSensorInfoCommand());
  }

  void setOperatingMode(OperatingMode targetMode) {
    if (!state.canSwitchMode || state.telemetry.operatingMode == targetMode) {
      return;
    }

    _nozzleThrottler.cancel();
    _lastSentDirection = MoveDirection.none;

    _activeTransport?.sendCommand(SetModeCommand(targetMode));

    state = state.copyWith(
      joystickX: 0,
      joystickY: 0,
      activeDirection: MoveDirection.none,
      telemetry: state.telemetry.copyWith(
        operatingMode: targetMode,
        pumpActive: false,
      ),
    );
  }

  String _formatConnectError(Object error, ConnectionConfig config) {
    if (error is BluetoothTransportException) {
      return error.message;
    }
    if (error is TimeoutException) {
      return 'Quá thời gian chờ Bluetooth ${config.targetNameDisplay}. Hãy kiểm tra nguồn xe HC-06 và nhập mã PIN ${AppConstants.defaultBluetoothPin} nếu được hỏi.';
    }
    return 'Lỗi kết nối Bluetooth: $error';
  }

  Future<void> _teardownActiveTransport() async {
    await _transportSub?.cancel();
    _transportSub = null;
    final old = _activeTransport;
    _activeTransport = null;
    if (old != null) {
      await old.dispose();
    }
  }

  void _disposeResources() {
    _disposed = true;
    _nozzleThrottler.dispose();
    _transportSub?.cancel();
    _activeTransport?.dispose();
  }
}
