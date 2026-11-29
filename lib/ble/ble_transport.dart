import 'dart:async';
import 'dart:typed_data';

import 'package:universal_ble/universal_ble.dart' hide BleLogLevel;

/// Cross-platform immutable BLE advertisement snapshot.
class BleAdvertisement {
  const BleAdvertisement({
    required this.deviceId,
    this.name,
    this.rssi,
    this.serviceUuids = const <String>[],
    this.manufacturerData = const <int, List<int>>{},
    this.connectable,
    this.timestamp,
  });

  final String deviceId;
  final String? name;
  final int? rssi;
  final List<String> serviceUuids;
  final Map<int, List<int>> manufacturerData;
  final bool? connectable;
  final DateTime? timestamp;
}

/// Cross-platform GATT characteristic descriptor used by the BLE engine.
class BleGattCharacteristic {
  const BleGattCharacteristic({
    required this.uuid,
    this.canRead = false,
    this.canWrite = false,
    this.canWriteWithoutResponse = false,
    this.canNotify = false,
    this.canIndicate = false,
  });

  final String uuid;
  final bool canRead;
  final bool canWrite;
  final bool canWriteWithoutResponse;
  final bool canNotify;
  final bool canIndicate;
}

/// Cross-platform GATT service descriptor used by the BLE engine.
class BleGattService {
  const BleGattService({
    required this.uuid,
    this.characteristics = const <BleGattCharacteristic>[],
  });

  final String uuid;
  final List<BleGattCharacteristic> characteristics;
}

/// Cross-platform connection change event emitted by [BleTransport].
class BleConnectionEvent {
  const BleConnectionEvent({
    required this.deviceId,
    required this.isConnected,
    this.error,
  });

  final String deviceId;
  final bool isConnected;
  final String? error;
}

/// Thin platform-agnostic BLE transport interface wrapping `universal_ble`.
///
/// Decoupling the protocol and state machine from static `UniversalBle` calls
/// enables deterministic unit testing of scan merging, reassembly, keep-alive,
/// reconnect backoff, write coalescing, and clean BLE release without requiring
/// live OS Bluetooth hardware during `flutter test`.
abstract class BleTransport {
  Stream<BleAdvertisement> get scanStream;

  Stream<BleConnectionEvent> connectionChangeStream(String deviceId);

  Stream<Uint8List> characteristicValueStream(
    String deviceId,
    String characteristicId, {
    String? serviceId,
  });

  String canonicalDeviceId(String deviceId);

  Future<bool> isBluetoothAvailable();

  Future<void> startScan();

  Future<void> stopScan();

  Future<void> connect(String deviceId, {Duration? timeout});

  Future<void> disconnect(String deviceId, {Duration? timeout});

  Future<List<BleGattService>> discoverServices(
    String deviceId, {
    Duration? timeout,
  });

  Future<void> subscribeNotifications(
    String deviceId,
    String serviceUuid,
    String characteristicUuid, {
    Duration? timeout,
  });

  Future<void> subscribeIndications(
    String deviceId,
    String serviceUuid,
    String characteristicUuid, {
    Duration? timeout,
  });

  Future<void> unsubscribe(
    String deviceId,
    String serviceUuid,
    String characteristicUuid, {
    Duration? timeout,
  });

  Future<void> write(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value, {
    bool withoutResponse = false,
    Duration? timeout,
  });

  Future<Uint8List> read(
    String deviceId,
    String serviceUuid,
    String characteristicUuid, {
    Duration? timeout,
  });

  /// Queries or requests the connection MTU. Returns `null` if unavailable.
  Future<int?> requestMtu(
    String deviceId,
    int expectedMtu, {
    Duration? timeout,
  });

  /// Reads live RSSI for a connected peripheral when supported (e.g., macOS).
  /// Returns `null` on platforms where connected RSSI is unsupported (Windows).
  Future<int?> readRssi(String deviceId, {Duration? timeout});
}

/// Production [BleTransport] backed by `universal_ble` (Windows WinRT + macOS CoreBluetooth).
class UniversalBleTransport implements BleTransport {
  const UniversalBleTransport();

  @override
  Stream<BleAdvertisement> get scanStream {
    return UniversalBle.scanStream.map((BleDevice device) {
      final mfg = <int, List<int>>{};
      for (final entry in device.manufacturerDataList) {
        mfg[entry.companyId] = List<int>.unmodifiable(entry.payload);
      }
      return BleAdvertisement(
        deviceId: device.deviceId,
        name: device.name,
        rssi: device.rssi,
        serviceUuids: List<String>.unmodifiable(device.services),
        manufacturerData: Map<int, List<int>>.unmodifiable(mfg),
        connectable: device.connectable,
        timestamp: device.timestampDateTime ?? DateTime.now(),
      );
    });
  }

  @override
  Stream<BleConnectionEvent> connectionChangeStream(String deviceId) {
    return UniversalBle.connectionChangeStream(deviceId).map(
      (BleConnectionChange change) => BleConnectionEvent(
        deviceId: change.deviceId,
        isConnected: change.isConnected,
        error: change.error ?? change.errorCode?.name,
      ),
    );
  }

  @override
  Stream<Uint8List> characteristicValueStream(
    String deviceId,
    String characteristicId, {
    String? serviceId,
  }) {
    return UniversalBle.characteristicValueStream(
      deviceId,
      characteristicId,
      serviceId: serviceId,
    );
  }

  @override
  String canonicalDeviceId(String deviceId) {
    try {
      return UniversalBle.canonicalDeviceId(deviceId);
    } catch (_) {
      return deviceId.trim().toLowerCase();
    }
  }

  @override
  Future<bool> isBluetoothAvailable() async {
    try {
      final state = await UniversalBle.getBluetoothAvailabilityState();
      return state == AvailabilityState.poweredOn;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> startScan() async {
    await UniversalBle.startScan(skipDuplicates: false);
  }

  @override
  Future<void> stopScan() async {
    await UniversalBle.stopScan();
  }

  @override
  Future<void> connect(String deviceId, {Duration? timeout}) async {
    await UniversalBle.connect(
      deviceId,
      timeout: timeout ?? const Duration(seconds: 15),
    );
  }

  @override
  Future<void> disconnect(String deviceId, {Duration? timeout}) async {
    await UniversalBle.disconnect(
      deviceId,
      timeout: timeout ?? const Duration(seconds: 10),
    );
  }

  @override
  Future<List<BleGattService>> discoverServices(
    String deviceId, {
    Duration? timeout,
  }) async {
    final services = await UniversalBle.discoverServices(
      deviceId,
      timeout: timeout ?? const Duration(seconds: 15),
    );
    return services
        .map(
          (BleService s) => BleGattService(
            uuid: s.uuid.toLowerCase(),
            characteristics: s.characteristics
                .map(
                  (BleCharacteristic c) => BleGattCharacteristic(
                    uuid: c.uuid.toLowerCase(),
                    canRead: c.properties.contains(CharacteristicProperty.read),
                    canWrite: c.properties.contains(CharacteristicProperty.write),
                    canWriteWithoutResponse: c.properties.contains(
                      CharacteristicProperty.writeWithoutResponse,
                    ),
                    canNotify: c.properties.contains(CharacteristicProperty.notify),
                    canIndicate: c.properties.contains(CharacteristicProperty.indicate),
                  ),
                )
                .toList(growable: false),
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<void> subscribeNotifications(
    String deviceId,
    String serviceUuid,
    String characteristicUuid, {
    Duration? timeout,
  }) async {
    await UniversalBle.subscribeNotifications(
      deviceId,
      serviceUuid,
      characteristicUuid,
      timeout: timeout ?? const Duration(seconds: 10),
    );
  }

  @override
  Future<void> subscribeIndications(
    String deviceId,
    String serviceUuid,
    String characteristicUuid, {
    Duration? timeout,
  }) async {
    await UniversalBle.subscribeIndications(
      deviceId,
      serviceUuid,
      characteristicUuid,
      timeout: timeout ?? const Duration(seconds: 10),
    );
  }

  @override
  Future<void> unsubscribe(
    String deviceId,
    String serviceUuid,
    String characteristicUuid, {
    Duration? timeout,
  }) async {
    await UniversalBle.unsubscribe(
      deviceId,
      serviceUuid,
      characteristicUuid,
      timeout: timeout ?? const Duration(seconds: 5),
    );
  }

  @override
  Future<void> write(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value, {
    bool withoutResponse = false,
    Duration? timeout,
  }) async {
    await UniversalBle.write(
      deviceId,
      serviceUuid,
      characteristicUuid,
      value,
      withoutResponse: withoutResponse,
      timeout: timeout ?? const Duration(seconds: 5),
    );
  }

  @override
  Future<Uint8List> read(
    String deviceId,
    String serviceUuid,
    String characteristicUuid, {
    Duration? timeout,
  }) async {
    return UniversalBle.read(
      deviceId,
      serviceUuid,
      characteristicUuid,
      timeout: timeout ?? const Duration(seconds: 5),
    );
  }

  @override
  Future<int?> requestMtu(
    String deviceId,
    int expectedMtu, {
    Duration? timeout,
  }) async {
    try {
      return await UniversalBle.requestMtu(
        deviceId,
        expectedMtu,
        timeout: timeout ?? const Duration(seconds: 5),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<int?> readRssi(String deviceId, {Duration? timeout}) async {
    try {
      return await UniversalBle.readRssi(
        deviceId,
        timeout: timeout ?? const Duration(seconds: 3),
      );
    } catch (_) {
      // Expected on Windows WinRT where readRssi throws kNotImplemented.
      return null;
    }
  }
}
