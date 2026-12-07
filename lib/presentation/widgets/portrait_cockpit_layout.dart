import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/entities/operating_mode.dart';
import '../providers/vehicle_providers.dart';
import 'actuator_controls_panel.dart';
import 'connection_status_bar.dart';
import 'fire_alert_banner.dart';
import 'sliders_panel.dart';
import 'telemetry_panel.dart';
import 'virtual_joystick.dart';

class PortraitCockpitLayout extends ConsumerWidget {
  const PortraitCockpitLayout({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(vehicleControllerProvider);
    final notifier = ref.read(vehicleControllerProvider.notifier);

    final disabledJoystickReason = !state.isConnected
        ? 'Disconnect'
        : (state.telemetry.operatingMode == OperatingMode.auto
              ? 'Auto'
              : '');

    return LayoutBuilder(
      builder: (context, constraints) {
        final isShortPortrait = constraints.maxHeight < 740;

        final topControls = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ConnectionStatusBar(),
            const SizedBox(height: 8),
            FireAlertBanner(
              isDanger: state.telemetry.isDanger,
              latestAlert: state.telemetry.latestAlert,
              isConnected: state.isConnected,
              mode: state.telemetry.operatingMode,
            ),
            const SizedBox(height: 8),
            TelemetryPanel(
              telemetry: state.telemetry,
              isConnected: state.isConnected,
            ),
            const SizedBox(height: 8),
            ModeSelectorBar(
              enabled: state.canSwitchMode,
              currentMode: state.telemetry.operatingMode,
              onModeSelected: notifier.setOperatingMode,
            ),
            const SizedBox(height: 8),
            NozzleControlCard(
              enabled: state.canControlManualActuators,
              angleDegrees: state.targetNozzleAngle,
              onChanged: (deg) => notifier.setNozzleAngle(deg),
              onChangeEnd: (deg) =>
                  notifier.setNozzleAngle(deg, immediate: true),
            ),
            const SizedBox(height: 8),
            ActuatorControlsPanel(
              canControlManual: state.canControlManualActuators,
              canEmergencyStop: state.canEmergencyStop,
              isManualMode: state.isManualMode,
              pumpActive: state.telemetry.pumpActive,
              onTogglePump: notifier.togglePump,
              onEmergencyStop: notifier.emergencyStop,
            ),
            const SizedBox(height: 8),
            ArduinoLogCard(
              logLines: state.telemetry.logLines,
              isConnected: state.isConnected,
              maxHeight: 68,
            ),
          ],
        );

        if (isShortPortrait) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                topControls,
                const SizedBox(height: 12),
                SizedBox(
                  height: 210,
                  child: Center(
                    child: VirtualJoystick(
                      enabled: state.canControlManualActuators,
                      disabledReason: disabledJoystickReason,
                      activeDirection: state.activeDirection,
                      onChanged: notifier.updateJoystick,
                      onRelease: notifier.releaseJoystick,
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              topControls,
              const SizedBox(height: 8),
              Expanded(
                child: Center(
                  child: VirtualJoystick(
                    enabled: state.canControlManualActuators,
                    disabledReason: disabledJoystickReason,
                    activeDirection: state.activeDirection,
                    onChanged: notifier.updateJoystick,
                    onRelease: notifier.releaseJoystick,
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
