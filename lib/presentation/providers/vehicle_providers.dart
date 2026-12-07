import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/command_throttler.dart';
import '../../core/utils/network_validator.dart';
import '../../data/datasources/http_vehicle_transport.dart';
import '../../data/datasources/mock_vehicle_transport.dart';
import '../../data/protocol/shooboosha_protocol.dart';
import '../../data/repositories/shared_prefs_settings_repository.dart';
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

typedef TransportBuilder = VehicleTransport Function(bool useMockMode);

final transportBuilderProvider = Provider<TransportBuilder>((ref) {
  return (bool useMockMode) {
    return useMockMode ? MockVehicleTransport() : HttpVehicleTransport();
  };
});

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

  Future<String?> updateConnectionConfig(
    ConnectionConfig newConfig, {
    bool connectImmediately = false,
  }) async {
    final trimmedIp = newConfig.ip.trim();
    final ipError = NetworkValidator.validateIp(trimmedIp);
    if (ipError != null) {
      return ipError;
    }
    final portError = NetworkValidator.validatePort('${newConfig.port}');
    if (portError != null) {
      return portError;
    }

    final normalized = newConfig.copyWith(ip: trimmedIp);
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
    final ipError = NetworkValidator.validateIp(config.ip);
    final portError = NetworkValidator.validatePort('${config.port}');
    if (ipError != null || portError != null) {
      state = state.copyWith(
        connection: ConnectionStateInfo(
          status: ConnectionStatus.disconnected,
          message: ipError ?? portError,
          isError: true,
        ),
      );
      return;
    }

    final currentGen = ++_connectGeneration;
    await _teardownActiveTransport();
    if (_disposed || currentGen != _connectGeneration) {
      return;
    }

    _lastSentDirection = MoveDirection.none;
    state = state.copyWith(
      joystickX: 0,
      joystickY: 0,
      activeDirection: MoveDirection.none,
      connection: ConnectionStateInfo(
        status: ConnectionStatus.connecting,
        message: 'Đang kết nối HTTP tới ${config.endpointDisplay}...',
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

      state = state.copyWith(
        connection: ConnectionStateInfo(
          status: ConnectionStatus.connected,
          message: config.useMockMode
              ? 'Đang mô phỏng Robot_Cuu_Hoa (${config.ip}:${config.port})'
              : 'Đã kết nối Robot_Cuu_Hoa (${config.ip}:${config.port})',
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
      ),
      connection: const ConnectionStateInfo(
        status: ConnectionStatus.disconnected,
        message: 'Đã ngắt kết nối',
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
            message: reason ?? 'Mất kết nối đột ngột với xe cứu hỏa',
            isError: true,
          ),
        );
    }
  }

  /// Converts 2D joystick drag into discrete `F / B / L / R / S` commands and
  /// ONLY transmits when the active direction changes (zero HTTP/Serial spam!).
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
      // On Arduino: 'M' calls xeDung(), setPump(false), setBuzzer(false)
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
    // Arduino expects single 'P' command which toggles `setPump(!pumpState)`
    _activeTransport?.sendCommand(const TogglePumpCommand());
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
    if (error is TimeoutException) {
      return 'Quá thời gian chờ ${config.ip}:${config.port}. Hãy nối Wi-Fi "${AppConstants.robotWifiSsid}" (MK: ${AppConstants.robotWifiPass}) và tắt 4G/5G.';
    }
    if (error is SocketException) {
      return 'Không thể kết nối ${config.ip}:${config.port}. Hãy nối Wi-Fi "${AppConstants.robotWifiSsid}" và tắt 4G/5G.';
    }
    return 'Lỗi kết nối: $error';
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
