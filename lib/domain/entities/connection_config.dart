import '../../core/constants/app_constants.dart';

class ConnectionConfig {
  const ConnectionConfig({
    this.ip = AppConstants.defaultIp,
    this.port = AppConstants.defaultPort,
    this.useMockMode = false,
  });

  final String ip;
  final int port;
  final bool useMockMode;

  String get endpointDisplay =>
      useMockMode ? 'GIẢ LẬP ($ip:$port)' : '$ip:$port';

  ConnectionConfig copyWith({
    String? ip,
    int? port,
    bool? useMockMode,
  }) {
    return ConnectionConfig(
      ip: ip ?? this.ip,
      port: port ?? this.port,
      useMockMode: useMockMode ?? this.useMockMode,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConnectionConfig &&
          runtimeType == other.runtimeType &&
          ip == other.ip &&
          port == other.port &&
          useMockMode == other.useMockMode;

  @override
  int get hashCode => Object.hash(ip, port, useMockMode);
}
