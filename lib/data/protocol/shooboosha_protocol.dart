import 'dart:math' as math;

import '../../core/constants/app_constants.dart';
import '../../domain/entities/operating_mode.dart';
import '../../domain/entities/telemetry_data.dart';
import '../../domain/entities/vehicle_command.dart';
import '../../domain/repositories/vehicle_transport.dart';

class ShoobooshaProtocol {
  ShoobooshaProtocol._();

  static final RegExp _servoRegex = RegExp(
    r'Goc voi phun:\s*(\d+)',
    caseSensitive: false,
  );
  static final RegExp _scanRegex = RegExp(
    r'Trai:\s*(\d+)\s*cm\s*\|\s*Phai:\s*(\d+)\s*cm',
    caseSensitive: false,
  );

  /// Converts a [VehicleCommand] into the exact query token `c` expected by
  /// `ESP8266WebServer` (`GET /cmd?c=<token>`) and Arduino `xuLyLenh(String cmd)`.
  ///
  /// Returns `null` for [QueryStatusCommand] which uses `GET /status`.
  static String? serializeCommandToken(VehicleCommand command) {
    return switch (command) {
      DirectionMoveCommand(:final direction) => direction.commandCode,
      StopCommand() => 'S',
      TogglePumpCommand() => 'P',
      SetNozzleAngleCommand(:final angleDegrees) =>
        'V${angleDegrees.clamp(AppConstants.minNozzleAngle, AppConstants.maxNozzleAngle)}',
      SetModeCommand(:final mode) => mode.protocolCode,
      QueryStatusCommand() => null,
    };
  }

  static Uri? buildCommandUri(String ip, int port, VehicleCommand command) {
    final token = serializeCommandToken(command);
    if (token == null) {
      return null;
    }
    return Uri(
      scheme: 'http',
      host: ip.trim(),
      port: port,
      path: '/cmd',
      queryParameters: <String, String>{'c': token},
    );
  }

  static Uri buildStatusUri(String ip, int port) {
    return Uri(
      scheme: 'http',
      host: ip.trim(),
      port: port,
      path: '/status',
    );
  }

  /// Maps normalized 2D joystick coordinates `[-1.0..1.0]` to Arduino L298N
  /// discrete directions (`F`, `B`, `L`, `R`, or `none` -> `S`).
  static MoveDirection joystickToDirection(
    double normalizedX,
    double normalizedY, {
    double deadzone = AppConstants.joystickDeadzone,
  }) {
    final magnitude = math.sqrt(
      normalizedX * normalizedX + normalizedY * normalizedY,
    );
    if (magnitude < deadzone) {
      return MoveDirection.none;
    }
    if (normalizedY.abs() >= normalizedX.abs()) {
      return normalizedY >= 0 ? MoveDirection.forward : MoveDirection.backward;
    }
    return normalizedX >= 0 ? MoveDirection.right : MoveDirection.left;
  }

  /// Parses the plain-text response from `GET /status` on ESP-01:
  ///
  /// Line 1: `<0|1>|<latestAlert>`
  /// Line 2..N: Rolling log lines forwarded from Arduino Uno (`Serial.println`).
  static TelemetryReceivedEvent? parseStatusResponse(String rawBody) {
    final normalized = rawBody.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) {
      return null;
    }

    final rawLines = normalized.split('\n');
    final head = rawLines.first.trim();

    bool isDanger = false;
    String latestAlert = head;

    if (head.startsWith('1|') || head.startsWith('0|')) {
      isDanger = head.startsWith('1|');
      final extracted = head.substring(2).trim();
      latestAlert = extracted.isEmpty
          ? 'Đang hoạt động bình thường'
          : extracted;
    }

    final logLines = <String>[];
    for (var i = 1; i < rawLines.length; i++) {
      final line = rawLines[i].trim();
      if (line.isNotEmpty) {
        logLines.add(line);
      }
    }

    OperatingMode? detectedMode;
    bool? pumpActive;
    bool? fireDetected;
    bool? smokeDetected;
    int? nozzleAngle;
    int? scanLeftCm;
    int? scanRightCm;

    // Replay chronological Arduino log lines (oldest -> newest) + latestAlert
    final timeline = <String>[...logLines, latestAlert];
    for (final entry in timeline) {
      final upper = entry.toUpperCase();

      // 1. Operating Mode transitions
      if (upper.contains('CHE DO THU CONG') || upper.contains('(MANUAL)')) {
        detectedMode = OperatingMode.manual;
        pumpActive = false;
        fireDetected = false;
        smokeDetected = false;
      } else if (upper.contains('CHE DO TU DONG') ||
          upper.contains('CHUYEN SANG TU DONG')) {
        detectedMode = OperatingMode.auto;
        if (upper.contains('CHE DO TU DONG')) {
          pumpActive = false;
        }
      } else if (upper.contains('CHE DO TRUC CHIEN') ||
          upper.contains('(STANDBY)')) {
        detectedMode = OperatingMode.standby;
        pumpActive = false;
      }

      // 2. Water Pump transitions
      if (upper.contains('[PUMP] BAT BOM NUOC') ||
          upper.contains('DANG PHUN NUOC DAP LUA')) {
        pumpActive = true;
      } else if (upper.contains('[PUMP] TAT BOM NUOC') ||
          upper.contains('DA DAP TAT LUA')) {
        pumpActive = false;
      }

      // 3. Fire & Smoke sensor alerts
      if (upper.contains('PHAT HIEN LUA') ||
          upper.contains('VAN CON LUA') ||
          upper.contains('DANG PHUN NUOC DAP LUA')) {
        fireDetected = true;
      }
      if (upper.contains('PHAT HIEN KHOI')) {
        smokeDetected = true;
      }
      if (upper.contains('KHOI/LUA')) {
        fireDetected = true;
        smokeDetected = true;
      }
      if (upper.contains('DA DAP TAT LUA')) {
        fireDetected = false;
        smokeDetected = false;
      }

      // 4. Servo angle feedback: "[SERVO] Goc voi phun: 90"
      final servoMatch = _servoRegex.firstMatch(entry);
      if (servoMatch != null) {
        final parsed = int.tryParse(servoMatch.group(1)!);
        if (parsed != null) {
          nozzleAngle = parsed.clamp(
            AppConstants.minNozzleAngle,
            AppConstants.maxNozzleAngle,
          );
        }
      }

      // 5. RoverKit ultrasonic left/right scan: "[SCAN] Trai: 45cm | Phai: 80cm"
      final scanMatch = _scanRegex.firstMatch(entry);
      if (scanMatch != null) {
        scanLeftCm = int.tryParse(scanMatch.group(1)!);
        scanRightCm = int.tryParse(scanMatch.group(2)!);
      }
    }

    if (!isDanger) {
      fireDetected = false;
      smokeDetected = false;
    } else if (fireDetected != true && smokeDetected != true) {
      // Ensure generic `1|...` danger flag still highlights fire alert banner
      fireDetected = true;
    }

    return TelemetryReceivedEvent(
      TelemetryPatch(
        isDanger: isDanger,
        fireDetected: fireDetected,
        smokeDetected: smokeDetected,
        latestAlert: latestAlert,
        pumpActive: pumpActive,
        operatingMode: detectedMode,
        nozzleAngle: nozzleAngle,
        scanLeftCm: scanLeftCm,
        scanRightCm: scanRightCm,
        logLines: logLines,
      ),
    );
  }
}
