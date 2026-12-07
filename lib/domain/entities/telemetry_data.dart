import '../../core/constants/app_constants.dart';
import 'operating_mode.dart';

class TelemetryData {
  const TelemetryData({
    this.isDanger = false,
    this.fireDetected = false,
    this.smokeDetected = false,
    this.latestAlert = 'Chờ kết nối với xe cứu hỏa...',
    this.pumpActive = false,
    this.operatingMode = OperatingMode.manual,
    this.nozzleAngle = AppConstants.defaultNozzleAngle,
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
  final OperatingMode operatingMode;
  final int nozzleAngle;
  final int? scanLeftCm;
  final int? scanRightCm;
  final List<String> logLines;
  final DateTime? lastUpdated;

  bool get hasScanReading => scanLeftCm != null || scanRightCm != null;

  String get scanDisplay {
    if (scanLeftCm != null && scanRightCm != null) {
      return 'T:${scanLeftCm}cm | P:${scanRightCm}cm';
    }
    return 'Tự đo khi Auto';
  }

  TelemetryData applyPatch(TelemetryPatch patch, {DateTime? timestamp}) {
    return TelemetryData(
      isDanger: patch.isDanger ?? isDanger,
      fireDetected: patch.fireDetected ?? fireDetected,
      smokeDetected: patch.smokeDetected ?? smokeDetected,
      latestAlert: patch.latestAlert ?? latestAlert,
      pumpActive: patch.pumpActive ?? pumpActive,
      operatingMode: patch.operatingMode ?? operatingMode,
      nozzleAngle: patch.nozzleAngle ?? nozzleAngle,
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
    OperatingMode? operatingMode,
    int? nozzleAngle,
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
      operatingMode: operatingMode ?? this.operatingMode,
      nozzleAngle: nozzleAngle ?? this.nozzleAngle,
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
    this.operatingMode,
    this.nozzleAngle,
    this.scanLeftCm,
    this.scanRightCm,
    this.logLines,
  });

  final bool? isDanger;
  final bool? fireDetected;
  final bool? smokeDetected;
  final String? latestAlert;
  final bool? pumpActive;
  final OperatingMode? operatingMode;
  final int? nozzleAngle;
  final int? scanLeftCm;
  final int? scanRightCm;
  final List<String>? logLines;
}
