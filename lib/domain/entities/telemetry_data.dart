import '../../core/constants/app_constants.dart';
import 'operating_mode.dart';

class TelemetryData {
  const TelemetryData({
    this.isDanger = false,
    this.fireDetected = false,
    this.smokeDetected = false,
    this.latestAlert = 'Chờ kết nối với xe cứu hỏa...',
    this.pumpActive = false,
    this.buzzerMuted = false,
    this.operatingMode = OperatingMode.manual,
    this.nozzleAngle = AppConstants.defaultNozzleAngle,
    this.flameValue,
    this.smokeValue,
    this.distanceCm,
    this.scanLeftCm,
    this.scanRightCm,
    this.logLines = const <String>[],
    this.lastUpdated,
  });

  final bool isDanger;
  final bool fireDetected;
  final bool smokeDetected;
  final String latestAlert;
  final bool pumpActive;
  final bool buzzerMuted;
  final OperatingMode operatingMode;
  final int nozzleAngle;
  final int? flameValue;
  final int? smokeValue;
  final int? distanceCm;
  final int? scanLeftCm;
  final int? scanRightCm;
  final List<String> logLines;
  final DateTime? lastUpdated;

  bool get hasLiveSensors =>
      flameValue != null || smokeValue != null || distanceCm != null;

  bool get hasScanReading =>
      distanceCm != null || scanLeftCm != null || scanRightCm != null;

  bool get isObstacleNear =>
      distanceCm != null && distanceCm! <= AppConstants.safeDistanceCm;

  String get scanDisplay {
    if (distanceCm != null) {
      if (distanceCm! >= AppConstants.maxValidDistanceCm) {
        return 'Thoáng';
      }
      return '${distanceCm}cm';
    }
    if (scanLeftCm != null && scanRightCm != null) {
      return 'T:${scanLeftCm}cm | P:${scanRightCm}cm';
    }
    return 'Đầu dò $nozzleAngle°';
  }

  TelemetryData applyPatch(TelemetryPatch patch, {DateTime? timestamp}) {
    return TelemetryData(
      isDanger: patch.isDanger ?? isDanger,
      fireDetected: patch.fireDetected ?? fireDetected,
      smokeDetected: patch.smokeDetected ?? smokeDetected,
      latestAlert: patch.latestAlert ?? latestAlert,
      pumpActive: patch.pumpActive ?? pumpActive,
      buzzerMuted: patch.buzzerMuted ?? buzzerMuted,
      operatingMode: patch.operatingMode ?? operatingMode,
      nozzleAngle: patch.nozzleAngle ?? nozzleAngle,
      flameValue: patch.flameValue ?? flameValue,
      smokeValue: patch.smokeValue ?? smokeValue,
      distanceCm: patch.distanceCm ?? distanceCm,
      scanLeftCm: patch.scanLeftCm ?? scanLeftCm,
      scanRightCm: patch.scanRightCm ?? scanRightCm,
      logLines: patch.logLines ?? logLines,
      lastUpdated: timestamp ?? DateTime.now(),
    );
  }

  TelemetryData copyWith({
    bool? isDanger,
    bool? fireDetected,
    bool? smokeDetected,
    String? latestAlert,
    bool? pumpActive,
    bool? buzzerMuted,
    OperatingMode? operatingMode,
    int? nozzleAngle,
    int? flameValue,
    int? smokeValue,
    int? distanceCm,
    int? scanLeftCm,
    int? scanRightCm,
    List<String>? logLines,
    DateTime? lastUpdated,
  }) {
    return TelemetryData(
      isDanger: isDanger ?? this.isDanger,
      fireDetected: fireDetected ?? this.fireDetected,
      smokeDetected: smokeDetected ?? this.smokeDetected,
      latestAlert: latestAlert ?? this.latestAlert,
      pumpActive: pumpActive ?? this.pumpActive,
      buzzerMuted: buzzerMuted ?? this.buzzerMuted,
      operatingMode: operatingMode ?? this.operatingMode,
      nozzleAngle: nozzleAngle ?? this.nozzleAngle,
      flameValue: flameValue ?? this.flameValue,
      smokeValue: smokeValue ?? this.smokeValue,
      distanceCm: distanceCm ?? this.distanceCm,
      scanLeftCm: scanLeftCm ?? this.scanLeftCm,
      scanRightCm: scanRightCm ?? this.scanRightCm,
      logLines: logLines ?? this.logLines,
      lastUpdated: lastUpdated ?? this.lastUpdated,
    );
  }
}

class TelemetryPatch {
  const TelemetryPatch({
    this.isDanger,
    this.fireDetected,
    this.smokeDetected,
    this.latestAlert,
    this.pumpActive,
    this.buzzerMuted,
    this.operatingMode,
    this.nozzleAngle,
    this.flameValue,
    this.smokeValue,
    this.distanceCm,
    this.scanLeftCm,
    this.scanRightCm,
    this.logLines,
  });

  final bool? isDanger;
  final bool? fireDetected;
  final bool? smokeDetected;
  final String? latestAlert;
  final bool? pumpActive;
  final bool? buzzerMuted;
  final OperatingMode? operatingMode;
  final int? nozzleAngle;
  final int? flameValue;
  final int? smokeValue;
  final int? distanceCm;
  final int? scanLeftCm;
  final int? scanRightCm;
  final List<String>? logLines;
}
