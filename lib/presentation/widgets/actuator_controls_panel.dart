import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../domain/entities/operating_mode.dart';

class ModeSelectorBar extends StatelessWidget {
  const ModeSelectorBar({
    super.key,
    required this.enabled,
    required this.currentMode,
    required this.onModeSelected,
    this.compact = false,
  });

  final bool enabled;
  final OperatingMode currentMode;
  final ValueChanged<OperatingMode> onModeSelected;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: enabled ? 1.0 : 0.45,
      child: IgnorePointer(
        ignoring: !enabled,
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
            children: [
              _buildSegment(
                mode: OperatingMode.manual,
                icon: Icons.gamepad_outlined,
                label: compact ? 'THỦ CÔNG' : 'Thủ công [M]',
                activeColor: AppColors.connectedGreen,
              ),
              const SizedBox(width: 4),
              _buildSegment(
                mode: OperatingMode.auto,
                icon: Icons.smart_toy_outlined,
                label: compact ? 'AUTO' : 'Tự động [A]',
                activeColor: AppColors.waterBlue,
              ),
              const SizedBox(width: 4),
              _buildSegment(
                mode: OperatingMode.standby,
                icon: Icons.shield_outlined,
                label: compact ? 'CANH GÁC' : 'Trực chiến [W]',
                activeColor: AppColors.warningAmber,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSegment({
    required OperatingMode mode,
    required IconData icon,
    required String label,
    required Color activeColor,
  }) {
    final isSelected = currentMode == mode;
    final child = InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => onModeSelected(mode),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 8,
          vertical: compact ? 7 : 8,
        ),
        decoration: BoxDecoration(
          color: isSelected
              ? activeColor.withValues(alpha: 0.22)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? activeColor : Colors.transparent,
            width: 1.2,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: isSelected ? activeColor : AppColors.textSecondary,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: isSelected ? activeColor : AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return compact ? child : Expanded(child: child);
  }
}

class ActuatorControlsPanel extends StatelessWidget {
  const ActuatorControlsPanel({
    super.key,
    required this.canControlManual,
    required this.canEmergencyStop,
    required this.isManualMode,
    required this.pumpActive,
    required this.onTogglePump,
    required this.onEmergencyStop,
    this.buzzerMuted = false,
    this.onToggleBuzzerMute,
    this.verticalLayout = false,
  });

  final bool canControlManual;
  final bool canEmergencyStop;
  final bool isManualMode;
  final bool pumpActive;
  final VoidCallback onTogglePump;
  final VoidCallback onEmergencyStop;
  final bool buzzerMuted;
  final VoidCallback? onToggleBuzzerMute;
  final bool verticalLayout;

  @override
  Widget build(BuildContext context) {
    final pumpButton = _TacticalActionButton(
      enabled: canControlManual,
      active: pumpActive,
      activeColor: pumpActive ? AppColors.sirenOrange : AppColors.waterBlue,
      activeBg: pumpActive ? AppColors.fireRedDark : AppColors.waterBlueDark,
      icon: pumpActive ? Icons.water_drop : Icons.water_drop_outlined,
      label: pumpActive
          ? (!isManualMode ? 'ĐANG PHUN ' : 'ĐANG XỊT NƯỚC')
          : 'XỊT NƯỚC',
      onPressed: onTogglePump,
    );

    final stopButton = _TacticalActionButton(
      enabled: canEmergencyStop,
      active: true,
      activeColor: AppColors.fireRed,
      activeBg: AppColors.fireRedDark,
      icon: Icons.stop_circle_outlined,
      label: !isManualMode ? 'AUTO' : 'DỪNG XE',
      onPressed: onEmergencyStop,
    );

    final muteButton = onToggleBuzzerMute == null
        ? null
        : _TacticalActionButton(
            enabled: canEmergencyStop,
            active: buzzerMuted,
            activeColor: AppColors.warningAmber,
            activeBg: AppColors.warningAmber.withValues(alpha: 0.22),
            icon: buzzerMuted ? Icons.volume_off : Icons.volume_up_outlined,
            label: buzzerMuted ? 'TẮT CÒI' : 'CÒI [Z]',
            onPressed: onToggleBuzzerMute!,
          );

    if (verticalLayout) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(height: 52, child: pumpButton),
          const SizedBox(height: 8),
          if (muteButton != null)
            Row(
              children: [
                Expanded(flex: 3, child: SizedBox(height: 48, child: stopButton)),
                const SizedBox(width: 8),
                Expanded(flex: 2, child: SizedBox(height: 48, child: muteButton)),
              ],
            )
          else
            SizedBox(height: 48, child: stopButton),
        ],
      );
    }

    return Row(
      children: [
        Expanded(flex: 3, child: SizedBox(height: 50, child: pumpButton)),
        const SizedBox(width: 8),
        Expanded(flex: 2, child: SizedBox(height: 50, child: stopButton)),
        if (muteButton != null) ...[
          const SizedBox(width: 8),
          Expanded(flex: 2, child: SizedBox(height: 50, child: muteButton)),
        ],
      ],
    );
  }
}

class _TacticalActionButton extends StatelessWidget {
  const _TacticalActionButton({
    required this.enabled,
    required this.active,
    required this.activeColor,
    required this.activeBg,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final bool enabled;
  final bool active;
  final Color activeColor;
  final Color activeBg;
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: enabled ? 1.0 : 0.42,
      child: IgnorePointer(
        ignoring: !enabled,
        child: Material(
          color: active ? activeBg : AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onPressed,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: active ? activeColor : AppColors.border,
                  width: active ? 1.6 : 1.0,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 19,
                    color: active ? activeColor : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: active ? Colors.white : AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
