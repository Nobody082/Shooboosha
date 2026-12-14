import '../../core/utils/bluetooth_validator.dart';

class BluetoothDeviceInfo {
  const BluetoothDeviceInfo({
    required this.address,
    this.name = '',
    this.isBonded = false,
    this.rssi,
  });

  final String name;
  final String address;
  final bool isBonded;
  final int? rssi;

  String get displayName {
    final trimmed = name.trim();
    return trimmed.isEmpty ? 'Thiết bị không tên' : trimmed;
  }

  bool get isHc06Candidate => BluetoothValidator.isHc06CandidateName(name);

  BluetoothDeviceInfo copyWith({
    String? name,
    String? address,
    bool? isBonded,
    int? rssi,
  }) {
    return BluetoothDeviceInfo(
      name: name ?? this.name,
      address: address ?? this.address,
      isBonded: isBonded ?? this.isBonded,
      rssi: rssi ?? this.rssi,
    );
  }

  /// Merges newer scan metadata (keeping non-empty name and latest RSSI/bond state).
  BluetoothDeviceInfo mergeWith(BluetoothDeviceInfo newer) {
    final resolvedName = newer.name.trim().isNotEmpty ? newer.name : name;
    return BluetoothDeviceInfo(
      address: newer.address.isNotEmpty ? newer.address : address,
      name: resolvedName,
      isBonded: newer.isBonded || isBonded,
      rssi: newer.rssi ?? rssi,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BluetoothDeviceInfo &&
          runtimeType == other.runtimeType &&
          address.toUpperCase() == other.address.toUpperCase() &&
          name == other.name &&
          isBonded == other.isBonded &&
          rssi == other.rssi;

  @override
  int get hashCode =>
      Object.hash(address.toUpperCase(), name, isBonded, rssi);
}
