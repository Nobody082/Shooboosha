enum OperatingMode {
  manual,
  auto,
  standby;

  /// Command character expected by Arduino `xuLyLenh`:
  /// 'M' = Manual, 'A' = Auto (RoverKit), 'W' = Standby (Trực chiến)
  String get protocolCode => switch (this) {
    OperatingMode.manual => 'M',
    OperatingMode.auto => 'A',
    OperatingMode.standby => 'W',
  };

  String get labelVi => switch (this) {
    OperatingMode.manual => 'Thủ công',
    OperatingMode.auto => 'Tự động',
    OperatingMode.standby => 'Trực chiến',
  };

  String get shortLabel => switch (this) {
    OperatingMode.manual => 'MANUAL',
    OperatingMode.auto => 'AUTO',
    OperatingMode.standby => 'TRỰC CHIẾN',
  };

  static OperatingMode? tryParseProtocol(String raw) {
    return switch (raw.trim().toUpperCase()) {
      'M' || 'MANUAL' => OperatingMode.manual,
      'A' || 'AUTO' => OperatingMode.auto,
      'W' || 'STANDBY' => OperatingMode.standby,
      _ => null,
    };
  }
}

enum MoveDirection {
  none,
  forward,
  backward,
  left,
  right;

  String get commandCode => switch (this) {
    MoveDirection.none => 'S',
    MoveDirection.forward => 'F',
    MoveDirection.backward => 'B',
    MoveDirection.left => 'L',
    MoveDirection.right => 'R',
  };

  String get labelVi => switch (this) {
    MoveDirection.none => 'DỪNG [S]',
    MoveDirection.forward => 'TIẾN [F]',
    MoveDirection.backward => 'LÙI [B]',
    MoveDirection.left => 'QUAY TRÁI [L]',
    MoveDirection.right => 'QUAY PHẢI [R]',
  };
}
