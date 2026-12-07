enum ConnectionStatus {
  disconnected,
  connecting,
  connected;

  String get labelVi => switch (this) {
    ConnectionStatus.disconnected => 'Ngắt kết nối',
    ConnectionStatus.connecting => 'Đang kết nối...',
    ConnectionStatus.connected => 'Đã kết nối',
  };

  String get badgeLabel => switch (this) {
    ConnectionStatus.disconnected => 'DISCONNECTED',
    ConnectionStatus.connecting => 'CONNECTING',
    ConnectionStatus.connected => 'CONNECTED',
  };
}

class ConnectionStateInfo {
  const ConnectionStateInfo({
    this.status = ConnectionStatus.disconnected,
    this.message,
    this.isError = false,
  });

  final ConnectionStatus status;
  final String? message;
  final bool isError;

  bool get isConnected => status == ConnectionStatus.connected;
  bool get isConnecting => status == ConnectionStatus.connecting;
  bool get isDisconnected => status == ConnectionStatus.disconnected;

  ConnectionStateInfo copyWith({
    ConnectionStatus? status,
    String? message,
    bool clearMessage = false,
    bool? isError,
  }) {
    return ConnectionStateInfo(
      status: status ?? this.status,
      message: clearMessage ? null : (message ?? this.message),
      isError: isError ?? this.isError,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConnectionStateInfo &&
          runtimeType == other.runtimeType &&
          status == other.status &&
          message == other.message &&
          isError == other.isError;

  @override
  int get hashCode => Object.hash(status, message, isError);
}
