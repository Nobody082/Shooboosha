class NetworkValidator {
  NetworkValidator._();

  static final RegExp _octetRegex = RegExp(r'^\d{1,3}$');

  /// Validates a strict dotted-quad IPv4 address (e.g. 192.168.4.1).
  /// Returns a Vietnamese error message if invalid, or null if valid.
  static String? validateIp(String? rawInput) {
    final value = rawInput?.trim() ?? '';
    if (value.isEmpty) {
      return 'Vui lòng nhập địa chỉ IP của ESP-01';
    }

    final parts = value.split('.');
    if (parts.length != 4) {
      return 'Địa chỉ IPv4 phải gồm 4 cụm số (ví dụ: 192.168.4.1)';
    }

    for (final part in parts) {
      if (!_octetRegex.hasMatch(part)) {
        return 'Mỗi cụm IP chỉ được chứa chữ số từ 0 đến 255';
      }
      // Disallow leading zeros like "01" to avoid octal ambiguity
      if (part.length > 1 && part.startsWith('0')) {
        return 'Cụm số IP "$part" không được có số 0 đứng đầu';
      }
      final parsed = int.tryParse(part);
      if (parsed == null || parsed < 0 || parsed > 255) {
        return 'Giá trị "$part" vượt ngoài khoảng hợp lệ (0..255)';
      }
    }

    return null;
  }

  static bool isValidIp(String input) => validateIp(input) == null;

  /// Validates a TCP port number in range 1..65535.
  /// Returns a Vietnamese error message if invalid, or null if valid.
  static String? validatePort(String? rawInput) {
    final value = rawInput?.trim() ?? '';
    if (value.isEmpty) {
      return 'Vui lòng nhập cổng (Port)';
    }

    if (!RegExp(r'^\d+$').hasMatch(value)) {
      return 'Port phải là số nguyên dương';
    }

    final port = int.tryParse(value);
    if (port == null || port < 1 || port > 65535) {
      return 'Port phải nằm trong khoảng 1..65535';
    }

    return null;
  }

  static int? tryParsePort(String? rawInput) {
    if (validatePort(rawInput) != null) {
      return null;
    }
    return int.parse(rawInput!.trim());
  }
}
