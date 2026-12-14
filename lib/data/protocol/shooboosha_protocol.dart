import 'dart:math' as math;

import '../../core/constants/app_constants.dart';
import '../../domain/entities/operating_mode.dart';
import '../../domain/entities/telemetry_data.dart';
import '../../domain/entities/vehicle_command.dart';
import '../../domain/repositories/vehicle_transport.dart';

class ShoobooshaProtocol {
  ShoobooshaProtocol._();

  static final RegExp _dataPacketRegex = RegExp(
    r'DATA\|FLAME=(\d+),SMOKE=(\d+),DIST=(\d+)',
    caseSensitive: false,
  );
  static final RegExp _servoRegex = RegExp(
    r'(?:Goc voi phun:\s*|\[SERVO\]\s*)(\d+)',
    caseSensitive: false,
  );
  static final RegExp _scanRegex = RegExp(
    r'Trai:\s*(\d+)\s*cm\s*\|\s*Phai:\s*(\d+)\s*cm',
    caseSensitive: false,
  );
  static final RegExp _controlCharsRegex = RegExp(
    r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]',
  );

  /// Converts a [VehicleCommand] into the exact command token expected by
  /// Arduino Uno `xuLyLenh` / `docLenhTuStream` (`M`, `A`, `W`, `F`, `B`, `L`, `R`, `S`, `P`, `V<0..180>`, `H`, `I`, `Z`).
  ///
  /// Returns `null` for [QueryStatusCommand].
  static String? serializeCommandToken(VehicleCommand command) {
    return switch (command) {
      DirectionMoveCommand(:final direction) => direction.commandCode,
      StopCommand() => 'S',
      TogglePumpCommand() => 'P',
      SetNozzleAngleCommand(:final angleDegrees) =>
        'V${angleDegrees.clamp(AppConstants.minNozzleAngle, AppConstants.maxNozzleAngle)}',
      SetModeCommand(:final mode) => mode.protocolCode,
      HeartbeatCommand() => 'H',
      RequestSensorInfoCommand() => 'I',
      ToggleBuzzerMuteCommand() => 'Z',
      QueryStatusCommand() => null,
    };
  }

  /// Formats a [VehicleCommand] as a newline-terminated UART ASCII frame (`<TOKEN>\n`)
  /// transmitted over Bluetooth Classic SPP (HC-06 at 9600 baud 8N1) to Arduino Uno.
  static String? serializeBluetoothFrame(VehicleCommand command) {
    final token = serializeCommandToken(command);
    if (token == null) {
      return null;
    }
    return '$token\n';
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

  /// Parses a single real-time UART Serial line arriving directly from Arduino Uno
  /// over Bluetooth HC-06 (`9600` baud).
  ///
  /// Supports `DATA|FLAME=...,SMOKE=...,DIST=...` telemetry packets, new compact
  /// `uno_r3_robot.ino` logs (`[MODE] THU CONG`, `[FIRE] Goc 90`, `[PUMP] ON`,
  /// `[OK] Da tat lua`, `[SERVO] 90`, `[BUZZER] MUTE`), legacy RoverKit logs, and
  /// `<0|1>|<message>` prefixed status lines.
  static TelemetryReceivedEvent? parseSerialLine(
    String rawLine, {
    List<String> existingLogs = const <String>[],
    bool currentIsDanger = false,
  }) {
    final sanitized = rawLine
        .replaceAll('\r', '')
        .replaceAll('\n', '')
        .replaceAll(_controlCharsRegex, '')
        .trim();
    if (sanitized.isEmpty) {
      return null;
    }

    bool? explicitDanger;
    String cleanLine = sanitized;
    if (sanitized.startsWith('1|') || sanitized.startsWith('0|')) {
      explicitDanger = sanitized.startsWith('1|');
      final extracted = sanitized.substring(2).trim();
      cleanLine = extracted.isEmpty
          ? (explicitDanger
                ? 'Cảnh báo phát hiện lửa / khói!'
                : 'Đang hoạt động bình thường')
          : extracted;
    }

    // 0. Periodic sensor telemetry packet: DATA|FLAME=950,SMOKE=180,DIST=45
    final dataMatch = _dataPacketRegex.firstMatch(cleanLine);
    if (dataMatch != null) {
      final flameVal = int.tryParse(dataMatch.group(1)!);
      final smokeVal = int.tryParse(dataMatch.group(2)!);
      final distCm = int.tryParse(dataMatch.group(3)!);
      final fire = flameVal != null && flameVal < AppConstants.flameThreshold;
      final smoke = smokeVal != null && smokeVal > AppConstants.smokeThreshold;
      final danger = fire || smoke;

      String? nextAlert;
      if (danger && !currentIsDanger) {
        if (fire && smoke) {
          nextAlert = 'Cảnh báo phát hiện LỬA & KHÓI!';
        } else if (fire) {
          nextAlert = 'Cảnh báo phát hiện LỬA!';
        } else {
          nextAlert = 'Cảnh báo phát hiện KHÓI!';
        }
      }

      return TelemetryReceivedEvent(
        TelemetryPatch(
          isDanger: danger,
          fireDetected: fire,
          smokeDetected: smoke,
          latestAlert: nextAlert,
          flameValue: flameVal,
          smokeValue: smokeVal,
          distanceCm: distCm,
        ),
      );
    }

    final normalizedClean = _normalizeAsciiUpper(cleanLine);
    OperatingMode? detectedMode;
    bool? pumpActive;
    bool? buzzerMuted;
    bool? isDanger;
    bool? fireDetected;
    bool? smokeDetected;
    int? nozzleAngle;
    int? scanLeftCm;
    int? scanRightCm;

    // 1. Operating Mode transitions
    if (normalizedClean.contains('[MODE] THU CONG') ||
        normalizedClean.contains('CHE DO THU CONG') ||
        normalizedClean.contains('(MANUAL)')) {
      detectedMode = OperatingMode.manual;
      pumpActive = false;
      isDanger = false;
      fireDetected = false;
      smokeDetected = false;
    } else if (normalizedClean.contains('[MODE] TU DONG') ||
        normalizedClean.contains('CHE DO TU DONG')) {
      detectedMode = OperatingMode.auto;
      pumpActive = false;
      isDanger = false;
      fireDetected = false;
      smokeDetected = false;
    } else if (normalizedClean.contains('[STANDBY] PHAT HIEN CANH BAO -> AUTO') ||
        normalizedClean.contains('CHUYEN SANG TU DONG')) {
      detectedMode = OperatingMode.auto;
      isDanger = true;
    } else if (normalizedClean.contains('[MODE] TRUC CHIEN') ||
        normalizedClean.contains('CHE DO TRUC CHIEN') ||
        normalizedClean.contains('(STANDBY)')) {
      detectedMode = OperatingMode.standby;
      pumpActive = false;
      isDanger = false;
      fireDetected = false;
      smokeDetected = false;
    } else if (normalizedClean.contains('[BT] MAT KET NOI BLUETOOTH')) {
      detectedMode = OperatingMode.manual;
      pumpActive = false;
      nozzleAngle = AppConstants.defaultNozzleAngle;
    }

    // 2. Water Pump transitions
    if (normalizedClean.contains('[PUMP] ON') ||
        normalizedClean.contains('[PUMP] PHUN DAP LUA') ||
        normalizedClean.contains('[PUMP] BAT BOM') ||
        normalizedClean.contains('BAT BOM NUOC') ||
        normalizedClean.contains('DANG PHUN NUOC DAP LUA')) {
      pumpActive = true;
    } else if (normalizedClean.contains('[PUMP] OFF') ||
        normalizedClean.contains('[OK] DA TAT LUA') ||
        normalizedClean.contains('[PUMP] TAT BOM') ||
        normalizedClean.contains('TAT BOM NUOC') ||
        normalizedClean.contains('DA DAP TAT LUA')) {
      pumpActive = false;
    }

    // 2b. Buzzer mute transitions
    if (normalizedClean.contains('[BUZZER] MUTE')) {
      buzzerMuted = true;
    } else if (normalizedClean.contains('[BUZZER] ON')) {
      buzzerMuted = false;
    }

    // 3. Fire & Smoke sensor alerts and danger lifecycle
    if (normalizedClean.contains('[FIRE+SMOKE]') ||
        normalizedClean.contains('KHOI/LUA')) {
      fireDetected = true;
      smokeDetected = true;
      isDanger = true;
    }
    if (normalizedClean.contains('[FIRE]') ||
        normalizedClean.contains('[PUMP] PHUN DAP LUA') ||
        normalizedClean.contains('PHAT HIEN LUA') ||
        normalizedClean.contains('VAN CON LUA') ||
        normalizedClean.contains('DANG PHUN NUOC DAP LUA')) {
      fireDetected = true;
      isDanger = true;
    }
    if (normalizedClean.contains('[SMOKE]') ||
        normalizedClean.contains('PHAT HIEN KHOI')) {
      smokeDetected = true;
      isDanger = true;
    }
    if (normalizedClean.contains('[CANH BAO]') ||
        normalizedClean.contains('[KHAN CAP]') ||
        normalizedClean.contains('[HANH DONG]')) {
      isDanger = true;
      if (fireDetected != true && smokeDetected != true) {
        fireDetected = true;
      }
    }
    if (normalizedClean.contains('[OK] DA TAT LUA') ||
        normalizedClean.contains('DA DAP TAT LUA') ||
        normalizedClean.contains('[HOAN TAT]') ||
        normalizedClean.contains('ROBOT SAN SANG') ||
        normalizedClean.contains('ROBOT CUU HOA SAN SANG') ||
        normalizedClean.contains('HE THONG SAN SANG')) {
      isDanger = false;
      fireDetected = false;
      smokeDetected = false;
    }

    if (explicitDanger == false) {
      isDanger = false;
      fireDetected = false;
      smokeDetected = false;
    } else if (explicitDanger == true) {
      isDanger = true;
      if (fireDetected != true && smokeDetected != true) {
        fireDetected = true;
      }
    }

    // 4. Servo angle feedback: "[SERVO] 90" or legacy "[SERVO] Goc voi phun: 90"
    final asciiLine = _stripVietnameseDiacritics(cleanLine);
    final servoMatch = _servoRegex.firstMatch(asciiLine);
    if (servoMatch != null) {
      final parsed = int.tryParse(servoMatch.group(1)!);
      if (parsed != null) {
        nozzleAngle = parsed.clamp(
          AppConstants.minNozzleAngle,
          AppConstants.maxNozzleAngle,
        );
      }
    }

    // 5. Legacy RoverKit ultrasonic left/right scan: "[SCAN] Trai: 45cm | Phai: 80cm"
    final scanMatch = _scanRegex.firstMatch(asciiLine);
    if (scanMatch != null) {
      scanLeftCm = int.tryParse(scanMatch.group(1)!);
      scanRightCm = int.tryParse(scanMatch.group(2)!);
    }

    final updatedLogs = <String>[...existingLogs, cleanLine];
    final cappedLogs = updatedLogs.length > AppConstants.maxSerialLogLines
        ? updatedLogs.sublist(
            updatedLogs.length - AppConstants.maxSerialLogLines,
          )
        : updatedLogs;

    final isRoutineReadout =
        (servoMatch != null ||
            scanMatch != null ||
            buzzerMuted != null ||
            normalizedClean.contains('[BT] HEARTBEAT')) &&
        isDanger == null &&
        detectedMode == null &&
        pumpActive == null;
    final String? nextAlert = (isRoutineReadout && currentIsDanger)
        ? null
        : cleanLine;

    return TelemetryReceivedEvent(
      TelemetryPatch(
        isDanger: isDanger,
        fireDetected: fireDetected,
        smokeDetected: smokeDetected,
        latestAlert: nextAlert,
        pumpActive: pumpActive,
        buzzerMuted: buzzerMuted,
        operatingMode: detectedMode,
        nozzleAngle: nozzleAngle,
        scanLeftCm: scanLeftCm,
        scanRightCm: scanRightCm,
        logLines: cappedLogs,
      ),
    );
  }

  /// Parses multi-line status snapshots (`<0|1>|<latestAlert>` + rolling Arduino log lines).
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
    bool? buzzerMuted;
    bool? fireDetected;
    bool? smokeDetected;
    int? nozzleAngle;
    int? flameValue;
    int? smokeValue;
    int? distanceCm;
    int? scanLeftCm;
    int? scanRightCm;

    // Replay chronological Arduino log lines (oldest -> newest) + latestAlert
    final timeline = <String>[...logLines, latestAlert];
    for (final entry in timeline) {
      final dataMatch = _dataPacketRegex.firstMatch(entry);
      if (dataMatch != null) {
        flameValue = int.tryParse(dataMatch.group(1)!);
        smokeValue = int.tryParse(dataMatch.group(2)!);
        distanceCm = int.tryParse(dataMatch.group(3)!);
        if (flameValue != null) {
          fireDetected = flameValue < AppConstants.flameThreshold;
        }
        if (smokeValue != null) {
          smokeDetected = smokeValue > AppConstants.smokeThreshold;
        }
        continue;
      }

      final upper = _normalizeAsciiUpper(entry);

      // 1. Operating Mode transitions
      if (upper.contains('[MODE] THU CONG') ||
          upper.contains('CHE DO THU CONG') ||
          upper.contains('(MANUAL)')) {
        detectedMode = OperatingMode.manual;
        pumpActive = false;
        fireDetected = false;
        smokeDetected = false;
      } else if (upper.contains('[MODE] TU DONG') ||
          upper.contains('CHE DO TU DONG')) {
        detectedMode = OperatingMode.auto;
        pumpActive = false;
      } else if (upper.contains('[STANDBY] PHAT HIEN CANH BAO -> AUTO') ||
          upper.contains('CHUYEN SANG TU DONG')) {
        detectedMode = OperatingMode.auto;
      } else if (upper.contains('[MODE] TRUC CHIEN') ||
          upper.contains('CHE DO TRUC CHIEN') ||
          upper.contains('(STANDBY)')) {
        detectedMode = OperatingMode.standby;
        pumpActive = false;
      }

      // 2. Water Pump transitions
      if (upper.contains('[PUMP] ON') ||
          upper.contains('[PUMP] PHUN DAP LUA') ||
          upper.contains('[PUMP] BAT BOM NUOC') ||
          upper.contains('DANG PHUN NUOC DAP LUA')) {
        pumpActive = true;
      } else if (upper.contains('[PUMP] OFF') ||
          upper.contains('[OK] DA TAT LUA') ||
          upper.contains('[PUMP] TAT BOM NUOC') ||
          upper.contains('DA DAP TAT LUA')) {
        pumpActive = false;
      }

      // 2b. Buzzer mute transitions
      if (upper.contains('[BUZZER] MUTE')) {
        buzzerMuted = true;
      } else if (upper.contains('[BUZZER] ON')) {
        buzzerMuted = false;
      }

      // 3. Fire & Smoke sensor alerts
      if (upper.contains('[FIRE+SMOKE]') || upper.contains('KHOI/LUA')) {
        fireDetected = true;
        smokeDetected = true;
      }
      if (upper.contains('[FIRE]') ||
          upper.contains('[PUMP] PHUN DAP LUA') ||
          upper.contains('PHAT HIEN LUA') ||
          upper.contains('VAN CON LUA') ||
          upper.contains('DANG PHUN NUOC DAP LUA')) {
        fireDetected = true;
      }
      if (upper.contains('[SMOKE]') || upper.contains('PHAT HIEN KHOI')) {
        smokeDetected = true;
      }
      if (upper.contains('[OK] DA TAT LUA') ||
          upper.contains('DA DAP TAT LUA')) {
        fireDetected = false;
        smokeDetected = false;
      }

      // 4. Servo angle feedback: "[SERVO] 90" or "[SERVO] Goc voi phun: 90"
      final asciiEntry = _stripVietnameseDiacritics(entry);
      final servoMatch = _servoRegex.firstMatch(asciiEntry);
      if (servoMatch != null) {
        final parsed = int.tryParse(servoMatch.group(1)!);
        if (parsed != null) {
          nozzleAngle = parsed.clamp(
            AppConstants.minNozzleAngle,
            AppConstants.maxNozzleAngle,
          );
        }
      }

      // 5. Legacy RoverKit ultrasonic left/right scan: "[SCAN] Trai: 45cm | Phai: 80cm"
      final scanMatch = _scanRegex.firstMatch(asciiEntry);
      if (scanMatch != null) {
        scanLeftCm = int.tryParse(scanMatch.group(1)!);
        scanRightCm = int.tryParse(scanMatch.group(2)!);
      }
    }

    if (!isDanger) {
      fireDetected = false;
      smokeDetected = false;
    } else if (fireDetected != true && smokeDetected != true) {
      fireDetected = true;
    }

    final displayLogs = logLines
        .where((line) => !_dataPacketRegex.hasMatch(line))
        .toList();

    return TelemetryReceivedEvent(
      TelemetryPatch(
        isDanger: isDanger,
        fireDetected: fireDetected,
        smokeDetected: smokeDetected,
        latestAlert: latestAlert,
        pumpActive: pumpActive,
        buzzerMuted: buzzerMuted,
        operatingMode: detectedMode,
        nozzleAngle: nozzleAngle,
        flameValue: flameValue,
        smokeValue: smokeValue,
        distanceCm: distanceCm,
        scanLeftCm: scanLeftCm,
        scanRightCm: scanRightCm,
        logLines: displayLogs,
      ),
    );
  }

  static String _normalizeAsciiUpper(String input) =>
      _stripVietnameseDiacritics(input).toUpperCase();

  static String _stripVietnameseDiacritics(String input) {
    const groups = <String, String>{
      'a': 'àáạảãâầấậẩẫăằắặẳẵ',
      'A': 'ÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴ',
      'e': 'èéẹẻẽêềếệểễ',
      'E': 'ÈÉẸẺẼÊỀẾỆỂỄ',
      'i': 'ìíịỉĩ',
      'I': 'ÌÍỊỈĨ',
      'o': 'òóọỏõôồốộổỗơờớợởỡ',
      'O': 'ÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠ',
      'u': 'ùúụủũưừứựửữ',
      'U': 'ÙÚỤỦŨƯỪỨỰỬỮ',
      'y': 'ỳýỵỷỹ',
      'Y': 'ỲÝỴỶỸ',
      'd': 'đ',
      'D': 'Đ',
    };
    var out = input;
    groups.forEach((ascii, chars) {
      for (var i = 0; i < chars.length; i++) {
        out = out.replaceAll(chars[i], ascii);
      }
    });
    return out;
  }
}
