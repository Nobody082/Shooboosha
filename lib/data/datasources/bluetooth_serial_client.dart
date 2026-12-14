import 'dart:async';

import 'package:flutter/services.dart';

import '../../domain/entities/bluetooth_device_info.dart';

class BluetoothTransportException implements Exception {
  const BluetoothTransportException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

class BluetoothAdapterState {
  const BluetoothAdapterState({
    required this.isSupported,
    required this.isEnabled,
    this.isDiscovering = false,
    this.connectedAddress,
  });

  final bool isSupported;
  final bool isEnabled;
  final bool isDiscovering;
  final String? connectedAddress;
}

sealed class BluetoothClientEvent {
  const BluetoothClientEvent();
}

final class BluetoothDeviceFoundClientEvent extends BluetoothClientEvent {
  const BluetoothDeviceFoundClientEvent(this.device);

  final BluetoothDeviceInfo device;
}

final class BluetoothScanStateClientEvent extends BluetoothClientEvent {
  const BluetoothScanStateClientEvent(this.isScanning);

  final bool isScanning;
}

final class BluetoothBondStateClientEvent extends BluetoothClientEvent {
  const BluetoothBondStateClientEvent({
    required this.address,
    required this.isBonded,
  });

  final String address;
  final bool isBonded;
}

final class BluetoothDataChunkClientEvent extends BluetoothClientEvent {
  const BluetoothDataChunkClientEvent(this.chunk);

  final String chunk;
}

final class BluetoothDisconnectedClientEvent extends BluetoothClientEvent {
  const BluetoothDisconnectedClientEvent({
    this.reason,
    this.isUnexpected = true,
  });

  final String? reason;
  final bool isUnexpected;
}

abstract interface class BluetoothSerialClient {
  Stream<BluetoothClientEvent> get events;

  Future<BluetoothAdapterState> getState();

  Future<bool> ensurePermissions({required bool forScan});

  Future<bool> requestEnable();

  Future<List<BluetoothDeviceInfo>> getBondedDevices();

  Future<void> startScan();

  Future<void> stopScan();

  Future<BluetoothDeviceInfo> connect(String address);

  Future<void> write(String data);

  Future<void> disconnect();

  Future<void> dispose();
}

class MethodChannelBluetoothSerialClient implements BluetoothSerialClient {
  MethodChannelBluetoothSerialClient({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _methodChannel =
           methodChannel ??
           const MethodChannel('com.midterm.shooboosha/bluetooth'),
       _eventChannel =
           eventChannel ??
           const EventChannel('com.midterm.shooboosha/bluetooth_events');

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  final StreamController<BluetoothClientEvent> _eventController =
      StreamController<BluetoothClientEvent>.broadcast();

  StreamSubscription<dynamic>? _nativeEventSub;
  bool _disposed = false;

  @override
  Stream<BluetoothClientEvent> get events {
    _ensureNativeSubscription();
    return _eventController.stream;
  }

  void _ensureNativeSubscription() {
    if (_nativeEventSub != null || _disposed) {
      return;
    }
    try {
      _nativeEventSub = _eventChannel.receiveBroadcastStream().listen(
        _handleRawEvent,
        onError: (_) {},
      );
    } on MissingPluginException {
      // Ignored in non-Android host environments
    }
  }

  void _handleRawEvent(dynamic raw) {
    if (_disposed || _eventController.isClosed || raw is! Map) {
      return;
    }
    final type = raw['type']?.toString() ?? '';
    switch (type) {
      case 'deviceFound':
        final address = (raw['address']?.toString() ?? '').trim().toUpperCase();
        if (address.isEmpty) {
          return;
        }
        final rssiVal = raw['rssi'];
        _eventController.add(
          BluetoothDeviceFoundClientEvent(
            BluetoothDeviceInfo(
              name: raw['name']?.toString() ?? '',
              address: address,
              isBonded: raw['isBonded'] == true,
              rssi: rssiVal is int ? rssiVal : null,
            ),
          ),
        );

      case 'scanState':
        _eventController.add(
          BluetoothScanStateClientEvent(raw['isScanning'] == true),
        );

      case 'bondState':
        final address = (raw['address']?.toString() ?? '').trim().toUpperCase();
        if (address.isNotEmpty) {
          _eventController.add(
            BluetoothBondStateClientEvent(
              address: address,
              isBonded: raw['isBonded'] == true,
            ),
          );
        }

      case 'data':
        final chunk = raw['chunk']?.toString() ?? '';
        if (chunk.isNotEmpty) {
          _eventController.add(BluetoothDataChunkClientEvent(chunk));
        }

      case 'disconnected':
        _eventController.add(
          BluetoothDisconnectedClientEvent(
            reason: raw['reason']?.toString(),
            isUnexpected: raw['isUnexpected'] != false,
          ),
        );
    }
  }

  @override
  Future<BluetoothAdapterState> getState() async {
    try {
      final raw = await _methodChannel.invokeMapMethod<String, dynamic>(
        'getState',
      );
      if (raw == null) {
        return const BluetoothAdapterState(
          isSupported: false,
          isEnabled: false,
        );
      }
      return BluetoothAdapterState(
        isSupported: raw['isSupported'] == true,
        isEnabled: raw['isEnabled'] == true,
        isDiscovering: raw['isDiscovering'] == true,
        connectedAddress: raw['connectedAddress']?.toString(),
      );
    } on MissingPluginException {
      return const BluetoothAdapterState(isSupported: false, isEnabled: false);
    } on PlatformException catch (e) {
      throw BluetoothTransportException(
        e.message ?? 'Không thể kiểm tra trạng thái Bluetooth',
        code: e.code,
      );
    }
  }

  @override
  Future<bool> ensurePermissions({required bool forScan}) async {
    try {
      final granted = await _methodChannel.invokeMethod<bool>(
        'ensurePermissions',
        <String, dynamic>{'forScan': forScan},
      );
      return granted ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      throw BluetoothTransportException(
        e.message ?? 'Không thể xin quyền Bluetooth',
        code: e.code,
      );
    }
  }

  @override
  Future<bool> requestEnable() async {
    try {
      final enabled = await _methodChannel.invokeMethod<bool>('requestEnable');
      return enabled ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      throw BluetoothTransportException(
        e.message ?? 'Không thể bật Bluetooth',
        code: e.code,
      );
    }
  }

  @override
  Future<List<BluetoothDeviceInfo>> getBondedDevices() async {
    try {
      final rawList = await _methodChannel.invokeListMethod<dynamic>(
        'getBondedDevices',
      );
      if (rawList == null) {
        return const <BluetoothDeviceInfo>[];
      }
      final result = <BluetoothDeviceInfo>[];
      for (final item in rawList) {
        if (item is Map) {
          final address = (item['address']?.toString() ?? '')
              .trim()
              .toUpperCase();
          if (address.isNotEmpty) {
            result.add(
              BluetoothDeviceInfo(
                name: item['name']?.toString() ?? '',
                address: address,
                isBonded: item['isBonded'] != false,
                rssi: item['rssi'] is int ? item['rssi'] as int : null,
              ),
            );
          }
        }
      }
      return result;
    } on MissingPluginException {
      return const <BluetoothDeviceInfo>[];
    } on PlatformException catch (e) {
      throw BluetoothTransportException(
        e.message ?? 'Không thể đọc danh sách thiết bị Bluetooth đã ghép đôi',
        code: e.code,
      );
    }
  }

  @override
  Future<void> startScan() async {
    _ensureNativeSubscription();
    try {
      await _methodChannel.invokeMethod<dynamic>('startScan');
    } on MissingPluginException {
      throw const BluetoothTransportException(
        'Tính năng dò sóng Bluetooth Classic (HC-06) chỉ hoạt động trên thiết bị Android thực tế.',
        code: 'UNSUPPORTED',
      );
    } on PlatformException catch (e) {
      throw BluetoothTransportException(
        e.message ?? 'Không thể bắt đầu dò sóng Bluetooth',
        code: e.code,
      );
    }
  }

  @override
  Future<void> stopScan() async {
    try {
      await _methodChannel.invokeMethod<void>('stopScan');
    } on MissingPluginException {
      // Ignored
    } on PlatformException {
      // Ignored
    }
  }

  @override
  Future<BluetoothDeviceInfo> connect(String address) async {
    _ensureNativeSubscription();
    try {
      final raw = await _methodChannel.invokeMapMethod<String, dynamic>(
        'connect',
        <String, dynamic>{'address': address.trim().toUpperCase()},
      );
      return BluetoothDeviceInfo(
        name: raw?['name']?.toString() ?? 'HC-06',
        address: (raw?['address']?.toString() ?? address).trim().toUpperCase(),
        isBonded: raw?['isBonded'] != false,
      );
    } on MissingPluginException {
      throw const BluetoothTransportException(
        'Kết nối Bluetooth Classic SPP (HC-06) yêu cầu chạy trên thiết bị Android (hoặc bật chế độ Giả lập xe).',
        code: 'UNSUPPORTED',
      );
    } on PlatformException catch (e) {
      throw BluetoothTransportException(
        e.message ?? 'Không thể kết nối Bluetooth tới $address',
        code: e.code,
      );
    }
  }

  @override
  Future<void> write(String data) async {
    try {
      await _methodChannel.invokeMethod<void>('write', <String, dynamic>{
        'data': data,
      });
    } on MissingPluginException {
      throw const BluetoothTransportException(
        'Kênh truyền Bluetooth không khả dụng',
        code: 'UNSUPPORTED',
      );
    } on PlatformException catch (e) {
      throw BluetoothTransportException(
        e.message ?? 'Lỗi gửi lệnh qua Bluetooth HC-06',
        code: e.code,
      );
    }
  }

  @override
  Future<void> disconnect() async {
    try {
      await _methodChannel.invokeMethod<void>('disconnect');
    } on MissingPluginException {
      // Ignored
    } on PlatformException {
      // Ignored
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    await _nativeEventSub?.cancel();
    _nativeEventSub = null;
    await _eventController.close();
  }
}
