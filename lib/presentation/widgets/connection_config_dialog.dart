import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/network_validator.dart';
import '../../domain/entities/connection_config.dart';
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
  late final TextEditingController _ipController;
  late final TextEditingController _portController;
  late bool _useMockMode;

  @override
  void initState() {
    super.initState();
    final current = ref.read(vehicleControllerProvider).config;
    _ipController = TextEditingController(text: current.ip);
    _portController = TextEditingController(text: '${current.port}');
    _useMockMode = current.useMockMode;
  }

  @override
  void dispose() {
    _ipController.dispose();
    _portController.dispose();
    super.dispose();
  }

  void _applyDefaultSoftAp() {
    setState(() {
      _ipController.text = AppConstants.defaultIp;
      _portController.text = '${AppConstants.defaultPort}';
    });
  }

  Future<void> _submit({required bool connectNow}) async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final parsedPort = NetworkValidator.tryParsePort(_portController.text)!;
    final nextConfig = ConnectionConfig(
      ip: _ipController.text.trim(),
      port: parsedPort,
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
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      title: Row(
        children: [
          const Icon(Icons.wifi_tethering, color: AppColors.waterBlue),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Config',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
          TextButton.icon(
            onPressed: _applyDefaultSoftAp,
            icon: const Icon(Icons.restore, size: 16),
            label: const Text('Mặc định'),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextFormField(
                        controller: _ipController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'IP',
                          hintText: '192.168.4.1',
                          prefixIcon: Icon(Icons.lan_outlined, size: 20),
                        ),
                        validator: NetworkValidator.validateIp,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: _portController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(5),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Port HTTP',
                          hintText: '80',
                        ),
                        validator: NetworkValidator.validatePort,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: SwitchListTile.adaptive(
                    dense: true,
                    value: _useMockMode,
                    activeTrackColor: AppColors.waterBlue,
                    title: const Text(
                      'Giả lập xe',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                    onChanged: (value) {
                      setState(() => _useMockMode = value);
                    },
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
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
          icon: const Icon(Icons.link, size: 18),
          label: const Text('Lưu & Kết nối'),
        ),
      ],
    );
  }
}
