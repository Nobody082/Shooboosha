import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../domain/entities/operating_mode.dart';

class FireAlertBanner extends StatefulWidget {
  const FireAlertBanner({
    super.key,
    required this.isDanger,
    required this.latestAlert,
    required this.isConnected,
    required this.mode,
    this.compact = false,
  });

  final bool isDanger;
  final String latestAlert;
  final bool isConnected;
  final OperatingMode mode;
  final bool compact;

  @override
  State<FireAlertBanner> createState() => _FireAlertBannerState();
}

class _FireAlertBannerState extends State<FireAlertBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    );
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant FireAlertBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isDanger != widget.isDanger ||
        oldWidget.isConnected != widget.isConnected) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    if (widget.isConnected && widget.isDanger) {
      _pulseController.repeat(reverse: true);
    } else {
      _pulseController.stop();
      _pulseController.value = 0;
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeAlert = widget.isConnected && widget.isDanger;

    if (!activeAlert) {
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: 12,
          vertical: widget.compact ? 6 : 8,
        ),
        decoration: BoxDecoration(
          color: widget.isConnected
              ? AppColors.connectedGreenDark.withValues(alpha: 0.65)
              : AppColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: widget.isConnected
                ? AppColors.connectedGreen.withValues(alpha: 0.55)
                : AppColors.border,
          ),
        ),
        child: Row(
          children: [
            Icon(
              widget.isConnected
                  ? Icons.verified_user_outlined
                  : Icons.sensors_off,
              size: 18,
              color: widget.isConnected
                  ? AppColors.connectedGreen
                  : AppColors.textMuted,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.isConnected
                    ? widget.latestAlert
                    : 'Chưa kết nối',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: widget.isConnected
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return AnimatedBuilder(
      animation: _pulseController,
      builder: (context, _) {
        final glow = 0.72 + (_pulseController.value * 0.28);
        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: 12,
            vertical: widget.compact ? 7 : 10,
          ),
          decoration: BoxDecoration(
            color: AppColors.fireRed.withValues(alpha: glow),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white, width: 1.4),
            boxShadow: [
              BoxShadow(
                color: AppColors.fireRed.withValues(alpha: 0.45 * glow),
                blurRadius: 12,
              ),
            ],
          ),
          child: Row(
            children: [
              const Icon(
                Icons.local_fire_department,
                color: Colors.white,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'CẢNH BÁO PHÁT HIỆN LỬA / KHÓI!',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.4,
                      ),
                    ),
                    Text(
                      widget.latestAlert,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
