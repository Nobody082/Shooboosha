import '../../core/constants/app_constants.dart';

class ConnectionConfig {
  const ConnectionConfig({
    this.deviceName = AppConstants.defaultBluetoothName,
    this.deviceAddress = '',
    this.useMockMode = false,
    this.ip = AppConstants.defaultIp,
    this.port = AppConstants.defaultPort,
  });

  final String deviceName;
  final String deviceAddress;
  final bool useMockMode;

  // Retained for legacy HTTP transport compatibility
  final String ip;
  final int port;

  bool get hasDeviceAddress => deviceAddress.trim().isNotEmpty;

  String get targetNameDisplay {
    final trimmed = deviceName.trim();
    return trimmed.isEmpty ? AppConstants.defaultBluetoothName : trimmed;
  }

  String get endpointDisplay {
    final label = targetNameDisplay;
    final addr = deviceAddress.trim();
    if (useMockMode) {
      return addr.isEmpty ? 'GIẢ LẬP ($label)' : 'GIẢ LẬP ($label • $addr)';
    }
    return addr.isEmpty ? '$label (Tự dò BT)' : '$label ($addr)';
  }

  ConnectionConfig copyWith({
    String? deviceName,
    String? deviceAddress,
    bool? useMockMode,
    String? ip,
    int? port,
  }) {
    return ConnectionConfig(
      deviceName: deviceName ?? this.deviceName,
      deviceAddress: deviceAddress ?? this.deviceAddress,
      useMockMode: useMockMode ?? this.useMockMode,
      ip: ip ?? this.ip,
      port: port ?? this.port,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConnectionConfig &&
          runtimeType == other.runtimeType &&
          deviceName == other.deviceName &&
          deviceAddress == other.deviceAddress &&
          useMockMode == other.useMockMode &&
          ip == other.ip &&
          port == other.port;

  @override
  int get hashCode =>
      Object.hash(deviceName, deviceAddress, useMockMode, ip, port);
}
