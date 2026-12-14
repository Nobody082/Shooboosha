import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/entities/telemetry_data.dart';

class TelemetryPanel extends StatelessWidget {
  const TelemetryPanel({
    super.key,
    required this.telemetry,
    required this.isConnected,
    this.compact = false,
  });

  final TelemetryData telemetry;
  final bool isConnected;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final (IconData sensorIcon, Color sensorColor, String sensorValue) =
        _resolveFireSmokeVisual();

    final distValue = !isConnected
        ? '--'
        : (telemetry.hasScanReading
              ? telemetry.scanDisplay
              : 'Đầu dò ${telemetry.nozzleAngle}°');

    final distColor = !isConnected
        ? AppColors.textSecondary
        : (telemetry.isObstacleNear
              ? AppColors.warningAmber
              : AppColors.textPrimary);

    final pumpColor = isConnected && telemetry.pumpActive
        ? AppColors.waterBlue
        : AppColors.textSecondary;

    final tilesRow = Row(
      children: [
        Expanded(
          child: _MetricTile(
            compact: compact,
            icon: sensorIcon,
            iconColor: sensorColor,
            label: 'Trạng thái',
            value: sensorValue,
            valueColor: sensorColor,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _MetricTile(
            compact: compact,
            icon: Icons.radar,
            iconColor: isConnected
                ? (telemetry.isObstacleNear
                      ? AppColors.warningAmber
                      : AppColors.autoCyan)
                : AppColors.textSecondary,
            label: 'Khoảng cách',
            value: distValue,
            valueColor: distColor,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _MetricTile(
            compact: compact,
            icon: telemetry.pumpActive
                ? Icons.water_drop
                : Icons.water_drop_outlined,
            iconColor: pumpColor,
            label: 'Bơm',
            value: !isConnected
                ? '--'
                : (telemetry.pumpActive ? 'Bật' : 'Tắt'),
            valueColor: pumpColor,
          ),
        ),
      ],
    );

    if (!isConnected || !telemetry.hasLiveSensors) {
      return tilesRow;
    }

    final flameDanger =
        telemetry.flameValue != null &&
        telemetry.flameValue! < AppConstants.flameThreshold;
    final smokeDanger =
        telemetry.smokeValue != null &&
        telemetry.smokeValue! > AppConstants.smokeThreshold;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        tilesRow,
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 10,
            vertical: compact ? 4 : 5,
          ),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _SensorReadoutChip(
                label: 'Lửa',
                value: telemetry.flameValue?.toString() ?? '--',
                highlightColor: flameDanger ? AppColors.fireRed : null,
              ),
              _SensorReadoutChip(
                label: 'Khói',
                value: telemetry.smokeValue?.toString() ?? '--',
                highlightColor: smokeDanger ? AppColors.warningAmber : null,
              ),
              _SensorReadoutChip(
                label: 'Còi',
                value: telemetry.buzzerMuted ? 'Tắt' : 'Bật',
                highlightColor: telemetry.buzzerMuted
                    ? AppColors.textMuted
                    : AppColors.connectedGreen,
              ),
            ],
          ),
        ),
      ],
    );
  }

  (IconData, Color, String) _resolveFireSmokeVisual() {
    if (!isConnected) {
      return (Icons.sensors_off, AppColors.textSecondary, '--');
    }
    if (telemetry.fireDetected && telemetry.smokeDetected) {
      return (Icons.local_fire_department, AppColors.fireRed, 'LỬA + KHÓI!');
    }
    if (telemetry.fireDetected) {
      return (Icons.local_fire_department, AppColors.fireRed, 'CÓ LỬA!');
    }
    if (telemetry.smokeDetected) {
      return (Icons.cloud_outlined, AppColors.warningAmber, 'CÓ KHÓI!');
    }
    return (Icons.check_circle_outline, AppColors.connectedGreen, 'AN TOÀN');
  }
}

class ArduinoLogCard extends StatelessWidget {
  const ArduinoLogCard({
    super.key,
    required this.logLines,
    required this.isConnected,
    this.maxHeight = 76,
  });

  final List<String> logLines;
  final bool isConnected;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final text = !isConnected
        ? 'Chờ dữ liệu Serial từ Arduino Uno (HC-06)...'
        : (logLines.isEmpty
              ? 'Đã kết nối Bluetooth HC-06. Chờ bản tin mới từ Arduino...'
              : logLines.reversed.take(4).toList().reversed.join('\n'));

    return Container(
      height: maxHeight,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF070A0F),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: SingleChildScrollView(
        reverse: true,
        child: Text(
          text,
          style: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 11,
            height: 1.35,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.compact,
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final bool compact;
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 6 : 8,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: iconColor),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 12 : 13,
              fontWeight: FontWeight.w800,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _SensorReadoutChip extends StatelessWidget {
  const _SensorReadoutChip({
    required this.label,
    required this.value,
    this.highlightColor,
  });

  final String label;
  final String value;
  final Color? highlightColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label: ',
          style: const TextStyle(
            fontSize: 11,
            color: AppColors.textSecondary,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: highlightColor ?? AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
