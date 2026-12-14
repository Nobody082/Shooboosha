import '../constants/app_constants.dart';

class BluetoothValidator {
  BluetoothValidator._();

  static final RegExp _separatedMacRegex = RegExp(
    r'^([0-9A-Fa-f]{2}[:-]){5}([0-9A-Fa-f]{2})$',
  );
  static final RegExp _compactMacRegex = RegExp(r'^[0-9A-Fa-f]{12}$');

  /// Normalizes a Bluetooth MAC address to uppercase `XX:XX:XX:XX:XX:XX`,
  /// or returns `''` if [input] is empty/whitespace.
  /// Returns `null` if [input] is non-empty and not a valid 48-bit MAC.
  static String? tryNormalizeMac(String? input) {
    final trimmed = (input ?? '').trim();
    if (trimmed.isEmpty) {
      return '';
    }
    if (_separatedMacRegex.hasMatch(trimmed)) {
      return trimmed.replaceAll('-', ':').toUpperCase();
    }
    if (_compactMacRegex.hasMatch(trimmed)) {
      final upper = trimmed.toUpperCase();
      final parts = <String>[
        for (var i = 0; i < 12; i += 2) upper.substring(i, i + 2),
      ];
      return parts.join(':');
    }
    return null;
  }

  /// Validates an optional MAC field: empty means "auto-discover by device name (HC-06)".
  static String? validateOptionalMac(String? input) {
    if ((input ?? '').trim().isEmpty) {
      return null;
    }
    if (tryNormalizeMac(input) == null) {
      return 'Địa chỉ MAC không hợp lệ (VD: 98:D3:31:FD:4A:12)';
    }
    return null;
  }

  static String? validateDeviceName(String? input, {String? macAddress}) {
    final hasName = (input ?? '').trim().isNotEmpty;
    final hasMac = (macAddress ?? '').trim().isNotEmpty;
    if (!hasName && !hasMac) {
      return 'Nhập tên module (VD: ${AppConstants.defaultBluetoothName}) hoặc chọn thiết bị';
    }
    return null;
  }

  /// Returns `true` if [deviceName] looks like an HC-06 / HC-05 / FireBot module.
  static bool isHc06CandidateName(String? deviceName) {
    final normalized = _compactAlphaNum(deviceName);
    if (normalized.isEmpty) {
      return false;
    }
    return normalized.contains('HC06') ||
        normalized.contains('HC05') ||
        normalized.contains('ROBOTCUUHOA') ||
        normalized.contains('SHOOBOOSHA') ||
        normalized.contains('FIREBOT');
  }

  /// Checks whether a discovered/paired device matches the configured target name
  /// (defaulting to HC-06 matching when target is `HC-06` or empty).
  static bool matchesTargetDevice(String? candidateName, String? targetName) {
    final candidateRaw = (candidateName ?? '').trim();
    if (candidateRaw.isEmpty) {
      return false;
    }
    final targetRaw = (targetName ?? '').trim();
    if (targetRaw.isEmpty ||
        _compactAlphaNum(targetRaw) ==
            _compactAlphaNum(AppConstants.defaultBluetoothName)) {
      return isHc06CandidateName(candidateRaw);
    }
    final candidateUpper = candidateRaw.toUpperCase();
    final targetUpper = targetRaw.toUpperCase();
    return candidateUpper == targetUpper ||
        candidateUpper.contains(targetUpper) ||
        _compactAlphaNum(candidateRaw) == _compactAlphaNum(targetRaw);
  }

  static String _compactAlphaNum(String? value) {
    if (value == null) {
      return '';
    }
    return value.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  }
}
