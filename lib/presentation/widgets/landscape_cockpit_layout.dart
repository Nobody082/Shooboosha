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

class LandscapeCockpitLayout extends ConsumerWidget {
  const LandscapeCockpitLayout({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(vehicleControllerProvider);
    final notifier = ref.read(vehicleControllerProvider.notifier);

    final disabledJoystickReason = !state.isConnected
        ? 'Chưa kết nối xe'
        : (state.telemetry.operatingMode == OperatingMode.auto
              ? 'Đang chạy Tự động [A]'
              : 'Đang Trực chiến [W]');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        children: [
          // Top compact HUD bar: Connection + 3-Mode Switch (M / A / W)
          Row(
            children: [
              const Expanded(child: ConnectionStatusBar(compact: true)),
              const SizedBox(width: 8),
              Flexible(
                flex: 0,
                child: ModeSelectorBar(
                  compact: true,
                  enabled: state.canSwitchMode,
                  currentMode: state.telemetry.operatingMode,
                  onModeSelected: notifier.setOperatingMode,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // 3-Column Gamepad Cockpit
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Left Thumb Zone: 2D Virtual Joystick -> F / B / L / R / S
                Expanded(
                  flex: 33,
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
                const SizedBox(width: 10),
                // Center Zone: Fire/Smoke Alert + Telemetry + Live Arduino Serial Log
                Expanded(
                  flex: 35,
                  child: Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          FireAlertBanner(
                            compact: true,
                            isDanger: state.telemetry.isDanger,
                            latestAlert: state.telemetry.latestAlert,
                            isConnected: state.isConnected,
                            mode: state.telemetry.operatingMode,
                          ),
                          const SizedBox(height: 8),
                          TelemetryPanel(
                            compact: true,
                            telemetry: state.telemetry,
                            isConnected: state.isConnected,
                          ),
                          const SizedBox(height: 8),
                          ArduinoLogCard(
                            logLines: state.telemetry.logLines,
                            isConnected: state.isConnected,
                            maxHeight: 82,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                // Right Thumb Zone: Nozzle Servo [V] + Pump [P] + Emergency Stop [S]
                Expanded(
                  flex: 32,
                  child: Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          NozzleControlCard(
                            compact: true,
                            enabled: state.canControlManualActuators,
                            angleDegrees: state.targetNozzleAngle,
                            onChanged: (deg) => notifier.setNozzleAngle(deg),
                            onChangeEnd: (deg) =>
                                notifier.setNozzleAngle(deg, immediate: true),
                          ),
                          const SizedBox(height: 8),
                          ActuatorControlsPanel(
                            verticalLayout: true,
                            canControlManual: state.canControlManualActuators,
                            canEmergencyStop: state.canEmergencyStop,
                            isManualMode: state.isManualMode,
                            pumpActive: state.telemetry.pumpActive,
                            onTogglePump: notifier.togglePump,
                            onEmergencyStop: notifier.emergencyStop,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
