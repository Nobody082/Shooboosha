import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../domain/entities/operating_mode.dart';

class VirtualJoystick extends StatefulWidget {
  const VirtualJoystick({
    super.key,
    required this.enabled,
    required this.disabledReason,
    required this.activeDirection,
    required this.onChanged,
    required this.onRelease,
  });

  final bool enabled;
  final String disabledReason;
  final MoveDirection activeDirection;
  final void Function(double normalizedX, double normalizedY) onChanged;
  final VoidCallback onRelease;

  @override
  State<VirtualJoystick> createState() => _VirtualJoystickState();
}

class _VirtualJoystickState extends State<VirtualJoystick> {
  Offset _knobOffset = Offset.zero;
  bool _isDragging = false;

  @override
  void didUpdateWidget(covariant VirtualJoystick oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled && !widget.enabled && _isDragging) {
      _knobOffset = Offset.zero;
      _isDragging = false;
    }
  }

  @override
  void dispose() {
    if (_isDragging) {
      widget.onRelease();
    }
    super.dispose();
  }

  void _updateFromLocalPosition(Offset localPosition, double radius) {
    if (!widget.enabled) {
      return;
    }

    final center = Offset(radius, radius);
    final maxTravel = radius * 0.68;
    final rawDelta = localPosition - center;
    final distance = rawDelta.distance;

    final clampedDelta = distance > maxTravel
        ? Offset.fromDirection(rawDelta.direction, maxTravel)
        : rawDelta;

    setState(() {
      _isDragging = true;
      _knobOffset = clampedDelta;
    });

    final normX = (clampedDelta.dx / maxTravel).clamp(-1.0, 1.0);
    final normY = (-clampedDelta.dy / maxTravel).clamp(-1.0, 1.0);
    widget.onChanged(normX, normY);
  }

  void _handleRelease() {
    if (!_isDragging && _knobOffset == Offset.zero) {
      return;
    }
    setState(() {
      _isDragging = false;
      _knobOffset = Offset.zero;
    });
    widget.onRelease();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final shortest = math.min(constraints.maxWidth, constraints.maxHeight);
        final showReadout = constraints.maxHeight >= 160;
        final availableDiameter = showReadout
            ? math.min(constraints.maxWidth, constraints.maxHeight - 38)
            : shortest;
        final diameter = math.min(
          shortest,
          availableDiameter.clamp(96.0, 224.0),
        );
        final radius = diameter / 2;

        final isMoving = widget.activeDirection != MoveDirection.none;

        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: diameter,
              height: diameter,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 180),
                    opacity: widget.enabled ? 1.0 : 0.38,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: widget.enabled
                          ? (details) => _updateFromLocalPosition(
                              details.localPosition,
                              radius,
                            )
                          : null,
                      onPanUpdate: widget.enabled
                          ? (details) => _updateFromLocalPosition(
                              details.localPosition,
                              radius,
                            )
                          : null,
                      onPanEnd: widget.enabled ? (_) => _handleRelease() : null,
                      onPanCancel: widget.enabled ? _handleRelease : null,
                      child: CustomPaint(
                        size: Size.square(diameter),
                        painter: _JoystickPainter(
                          knobOffset: widget.enabled
                              ? _knobOffset
                              : Offset.zero,
                          isDragging: _isDragging && widget.enabled,
                        ),
                      ),
                    ),
                  ),
                  if (!widget.enabled)
                    IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.background.withValues(alpha: 0.86),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Text(
                          widget.disabledReason,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (showReadout) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: isMoving
                      ? AppColors.waterBlueDark
                      : AppColors.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: isMoving ? AppColors.waterBlue : AppColors.border,
                  ),
                ),

              ),
            ],
          ],
        );
      },
    );
  }
}

class _JoystickPainter extends CustomPainter {
  const _JoystickPainter({
    required this.knobOffset,
    required this.isDragging,
  });

  final Offset knobOffset;
  final bool isDragging;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = size.width / 2 - 2;
    final knobRadius = outerRadius * 0.28;

    final basePaint = Paint()
      ..color = AppColors.surface
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, outerRadius, basePaint);

    final ringPaint = Paint()
      ..color = isDragging ? AppColors.waterBlue : AppColors.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = isDragging ? 2.2 : 1.5;
    canvas.drawCircle(center, outerRadius, ringPaint);

    // Diagonal sector dividers showing F / B / L / R zones
    final guidePaint = Paint()
      ..color = AppColors.border.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawCircle(center, outerRadius * 0.28, guidePaint);
    final diag = outerRadius * 0.707;
    canvas.drawLine(
      Offset(center.dx - diag, center.dy - diag),
      Offset(center.dx + diag, center.dy + diag),
      guidePaint,
    );
    canvas.drawLine(
      Offset(center.dx - diag, center.dy + diag),
      Offset(center.dx + diag, center.dy - diag),
      guidePaint,
    );

    final knobCenter = center + knobOffset;

    if (knobOffset.distance > 2) {
      final vectorPaint = Paint()
        ..color = AppColors.waterBlue.withValues(alpha: 0.7)
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(center, knobCenter, vectorPaint);
    }

    if (isDragging) {
      final glowPaint = Paint()
        ..color = AppColors.waterBlue.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
      canvas.drawCircle(knobCenter, knobRadius + 4, glowPaint);
    }

    final puckPaint = Paint()
      ..color = isDragging ? AppColors.waterBlue : AppColors.surfaceElevated
      ..style = PaintingStyle.fill;
    canvas.drawCircle(knobCenter, knobRadius, puckPaint);

    final puckBorderPaint = Paint()
      ..color = AppColors.textPrimary.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawCircle(knobCenter, knobRadius, puckBorderPaint);
  }

  @override
  bool shouldRepaint(covariant _JoystickPainter oldDelegate) {
    return oldDelegate.knobOffset != knobOffset ||
        oldDelegate.isDragging != isDragging;
  }
}
