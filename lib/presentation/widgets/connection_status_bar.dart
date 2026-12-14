import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../domain/entities/connection_state_info.dart';
import '../providers/vehicle_providers.dart';
import 'connection_config_dialog.dart';

class ConnectionStatusBar extends ConsumerWidget {
  const ConnectionStatusBar({
    super.key,
    this.compact = false,
  });

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(vehicleControllerProvider);
    final notifier = ref.read(vehicleControllerProvider.notifier);
    final conn = state.connection;

    final (Color dotColor, Color bgColor, String statusText) =
        switch (conn.status) {
          ConnectionStatus.connected => (
            AppColors.connectedGreen,
            AppColors.connectedGreenDark,
            'CONNECTED',
          ),
          ConnectionStatus.connecting => (
            AppColors.warningAmber,
            AppColors.warningAmberDark,
            'CONNECTING',
          ),
          ConnectionStatus.disconnected => (
            conn.isError ? AppColors.fireRed : AppColors.textMuted,
            conn.isError ? AppColors.fireRedDark : AppColors.surfaceElevated,
            'DISCONNECTED',
          ),
        };

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 380;

        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact || isNarrow ? 8 : 12,
            vertical: compact ? 6 : 8,
          ),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: conn.isError
                  ? AppColors.fireRed.withValues(alpha: 0.7)
                  : AppColors.border,
            ),
          ),
          child: Row(
            children: [
              // Status pill
              Flexible(
                flex: 0,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: isNarrow ? 6 : 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: dotColor.withValues(alpha: 0.6)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (conn.isConnecting)
                        SizedBox(
                          width: 10,
                          height: 10,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: dotColor,
                          ),
                        )
                      else
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: dotColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                      const SizedBox(width: 5),
                      Text(
                        statusText,
                        style: TextStyle(
                          color: dotColor,
                          fontSize: isNarrow ? 10 : 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: isNarrow ? 0.0 : 0.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: isNarrow ? 6 : 10),
              // Endpoint & error/message subtitle
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => ConnectionConfigDialog.show(context),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        state.config.endpointDisplay,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isNarrow ? 12 : 13.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (!compact && conn.message != null)
                        Text(
                          conn.message!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: conn.isError
                                ? AppColors.fireRed
                                : AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Dò & Cấu hình Bluetooth HC-06',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 36, height: 36),
                onPressed: () => ConnectionConfigDialog.show(context),
                icon: const Icon(
                  Icons.bluetooth_searching,
                  size: 19,
                  color: AppColors.waterBlue,
                ),
              ),
              const SizedBox(width: 4),
              SizedBox(
                height: compact ? 34 : 38,
                child: FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(40, 34),
                    padding: EdgeInsets.symmetric(horizontal: isNarrow ? 8 : 12),
                    backgroundColor: conn.isConnected
                        ? AppColors.fireRedDark
                        : AppColors.waterBlue,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: notifier.toggleConnection,
                  child: Text(
                    conn.isConnected
                        ? 'Ngắt'
                        : (conn.isConnecting ? 'Hủy' : 'Kết nối'),
                    style: TextStyle(
                      fontSize: isNarrow ? 11.5 : 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
