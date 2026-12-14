import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/bluetooth_validator.dart';
import '../../domain/entities/bluetooth_device_info.dart';
import '../providers/vehicle_providers.dart';

class ConnectionConfigDialog extends ConsumerStatefulWidget {
  const ConnectionConfigDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const ConnectionConfigDialog(),
    );
  }

  @override
  ConsumerState<ConnectionConfigDialog> createState() =>
      _ConnectionConfigDialogState();
}

class _ConnectionConfigDialogState
    extends ConsumerState<ConnectionConfigDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _macController;
  late bool _useMockMode;

  @override
  void initState() {
    super.initState();
    final current = ref.read(vehicleControllerProvider).config;
    _nameController = TextEditingController(text: current.targetNameDisplay);
    _macController = TextEditingController(text: current.deviceAddress);
    _useMockMode = current.useMockMode;

    if (!_useMockMode) {
      Future<void>.microtask(() {
        if (mounted) {
          unawaited(
            ref.read(bluetoothScannerProvider.notifier).refreshAndScan(),
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _macController.dispose();
    super.dispose();
  }

  void _applyDefaultHc06() {
    setState(() {
      _nameController.text = AppConstants.defaultBluetoothName;
      _macController.text = '';
    });
  }

  void _selectDevice(BluetoothDeviceInfo device) {
    setState(() {
      _nameController.text = device.name.trim().isNotEmpty
          ? device.name.trim()
          : AppConstants.defaultBluetoothName;
      _macController.text = device.address;
    });
  }

  Future<void> _connectToDeviceImmediately(BluetoothDeviceInfo device) async {
    _selectDevice(device);
    await _submit(connectNow: true);
  }

  Future<void> _submit({required bool connectNow}) async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    await ref.read(bluetoothScannerProvider.notifier).stopScan();
    if (!mounted) {
      return;
    }

    final current = ref.read(vehicleControllerProvider).config;
    final normalizedMac =
        BluetoothValidator.tryNormalizeMac(_macController.text) ?? '';
    final nextName = _nameController.text.trim().isEmpty
        ? AppConstants.defaultBluetoothName
        : _nameController.text.trim();

    final nextConfig = current.copyWith(
      deviceName: nextName,
      deviceAddress: normalizedMac,
      useMockMode: _useMockMode,
    );

    final notifier = ref.read(vehicleControllerProvider.notifier);
    final error = await notifier.updateConnectionConfig(
      nextConfig,
      connectImmediately: connectNow,
    );

    if (!mounted) {
      return;
    }
    if (error == null) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scannerState = ref.watch(bluetoothScannerProvider);
    final scannerNotifier = ref.read(bluetoothScannerProvider.notifier);
    final selectedMac =
        BluetoothValidator.tryNormalizeMac(_macController.text) ?? '';

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      titlePadding: const EdgeInsets.fromLTRB(18, 16, 14, 6),
      contentPadding: const EdgeInsets.fromLTRB(18, 6, 18, 10),
      actionsPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      title: Row(
        children: [
          const Icon(Icons.bluetooth_searching, color: AppColors.waterBlue),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Bluetooth HC-06',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
            ),
          ),
          TextButton.icon(
            onPressed: _applyDefaultHc06,
            icon: const Icon(Icons.restore, size: 16),
            label: const Text('Mặc định'),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Scan header & button
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Thiết bị Bluetooth xung quanh',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    SizedBox(
                      height: 32,
                      child: OutlinedButton.icon(
                        onPressed: _useMockMode
                            ? null
                            : () {
                                if (scannerState.isScanning) {
                                  unawaited(scannerNotifier.stopScan());
                                } else {
                                  unawaited(scannerNotifier.refreshAndScan());
                                }
                              },
                        icon: scannerState.isScanning
                            ? const SizedBox(
                                width: 13,
                                height: 13,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.waterBlue,
                                ),
                              )
                            : const Icon(Icons.radar, size: 15),
                        label: Text(
                          scannerState.isScanning ? 'Dừng dò' : 'Dò sóng',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                if (scannerState.statusMessage != null && !_useMockMode) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: scannerState.isError
                          ? AppColors.fireRedDark.withValues(alpha: 0.65)
                          : AppColors.surfaceElevated.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: scannerState.isError
                            ? AppColors.fireRed.withValues(alpha: 0.65)
                            : AppColors.border,
                      ),
                    ),
                    child: Text(
                      scannerState.statusMessage!,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scannerState.isError
                            ? Colors.white
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],

                // Discovered / Paired Bluetooth devices box
                if (!_useMockMode) ...[
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 190),
                    child: Material(
                      color: AppColors.background,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: const BorderSide(color: AppColors.border),
                      ),
                      child: scannerState.devices.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(14),
                              child: Text(
                                scannerState.isScanning
                                    ? 'Đang quét sóng Bluetooth HC-06... Hãy đảm bảo xe đang bật nguồn và chưa nối với điện thoại khác.'
                                    : 'Chưa tìm thấy thiết bị. Bấm "Dò sóng" để quét module HC-06 (PIN ghép đôi mặc định: 1234 hoặc 0000).',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary,
                                  height: 1.35,
                                ),
                              ),
                            )
                          : SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (
                                    var i = 0;
                                    i < scannerState.devices.length;
                                    i++
                                  ) ...[
                                    _BluetoothDeviceTile(
                                      device: scannerState.devices[i],
                                      isSelected:
                                          selectedMac.isNotEmpty &&
                                          selectedMac ==
                                              scannerState.devices[i].address
                                                  .toUpperCase(),
                                      onTap: () =>
                                          _selectDevice(scannerState.devices[i]),
                                      onQuickConnect: () =>
                                          _connectToDeviceImmediately(
                                            scannerState.devices[i],
                                          ),
                                    ),
                                    if (i < scannerState.devices.length - 1)
                                      const Divider(
                                        height: 1,
                                        color: AppColors.border,
                                      ),
                                  ],
                                ],
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                // Target module name & optional MAC address
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: 'Tên module',
                          hintText: 'HC-06',
                          prefixIcon: Icon(Icons.bluetooth, size: 19),
                        ),
                        validator: (val) =>
                            BluetoothValidator.validateDeviceName(
                              val,
                              macAddress: _macController.text,
                            ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: TextFormField(
                        controller: _macController,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: 'Địa chỉ MAC (tùy chọn)',
                          hintText: 'Tự dò theo tên',
                          suffixIcon: _macController.text.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Xóa MAC để tự dò',
                                  icon: const Icon(Icons.clear, size: 17),
                                  onPressed: () {
                                    setState(() => _macController.text = '');
                                  },
                                )
                              : null,
                        ),
                        validator: BluetoothValidator.validateOptionalMac,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Mock mode switch
                Material(
                  color: AppColors.background,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: const BorderSide(color: AppColors.border),
                  ),
                  child: SwitchListTile.adaptive(
                    dense: true,
                    value: _useMockMode,
                    activeTrackColor: AppColors.waterBlue,
                    title: const Text(
                      'Giả lập xe (Mock HC-06)',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                    onChanged: (value) {
                      setState(() => _useMockMode = value);
                      if (value) {
                        unawaited(scannerNotifier.stopScan());
                      } else {
                        unawaited(scannerNotifier.refreshAndScan());
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Hủy'),
        ),
        OutlinedButton(
          onPressed: () => _submit(connectNow: false),
          child: const Text('Lưu'),
        ),
        FilledButton.icon(
          onPressed: () => _submit(connectNow: true),
          icon: const Icon(Icons.bluetooth_connected, size: 18),
          label: const Text('Lưu & Kết nối'),
        ),
      ],
    );
  }
}

class _BluetoothDeviceTile extends StatelessWidget {
  const _BluetoothDeviceTile({
    required this.device,
    required this.isSelected,
    required this.onTap,
    required this.onQuickConnect,
  });

  final BluetoothDeviceInfo device;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onQuickConnect;

  @override
  Widget build(BuildContext context) {
    final isCandidate = device.isHc06Candidate;
    final accent = isSelected
        ? AppColors.connectedGreen
        : (isCandidate ? AppColors.waterBlue : AppColors.textSecondary);

    return InkWell(
      onTap: onTap,
      child: Container(
        color: isSelected
            ? AppColors.connectedGreenDark.withValues(alpha: 0.45)
            : (isCandidate
                  ? AppColors.waterBlueDark.withValues(alpha: 0.25)
                  : Colors.transparent),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            Icon(
              device.isBonded
                  ? Icons.bluetooth_connected
                  : Icons.bluetooth_audio,
              size: 19,
              color: accent,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 3,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        device.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: isSelected || isCandidate
                              ? Colors.white
                              : AppColors.textPrimary,
                        ),
                      ),
                      if (isCandidate)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.waterBlue.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: AppColors.waterBlue),
                          ),
                          child: const Text(
                            'XE HC-06',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.waterBlue,
                            ),
                          ),
                        ),
                      if (device.isBonded)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'Đã ghép',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    device.rssi != null
                        ? '${device.address} • ${device.rssi} dBm'
                        : device.address,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(52, 30),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              ),
              onPressed: onQuickConnect,
              child: const Text(
                'Chọn & Nối',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
