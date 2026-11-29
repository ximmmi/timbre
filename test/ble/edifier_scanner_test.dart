import 'dart:io';

import 'package:timbre/ble/ble_transport.dart';
import 'package:timbre/ble/edifier_scanner.dart';
import 'package:timbre/core/core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late CatalogRepository catalog;
  late EdifierScanner scanner;

  setUp(() async {
    catalog = CatalogRepository();
    catalog.loadFromJsonString('''
    {
      "models": [
        {
          "id": "n300",
          "nameZh": "漫步者 N300",
          "nameEn": "Edifier N300",
          "shortName": "N300",
          "series": "N Series",
          "advertisedServiceUuids": ["9503", "00009503-0000-1000-8000-00805f9b34fb"],
          "gattServiceUuid": "48099503-1a48-11e9-ab14-d663bd873d93",
          "nameKeywords": ["N300", "EDIFIER N300"]
        },
        {
          "id": "m60",
          "nameZh": "漫步者 M60",
          "nameEn": "Edifier M60",
          "shortName": "M60",
          "series": "M Series",
          "advertisedServiceUuids": ["9504"],
          "gattServiceUuid": "48099504-1a48-11e9-ab14-d663bd873d93",
          "nameKeywords": ["M60", "EDIFIER M60"]
        }
      ]
    }
    ''');
    scanner = EdifierScanner(catalog: catalog);
  });

  group('EdifierScanner advertisement recognition & merging', () {
    test('ignores non-Edifier BLE advertisements', () {
      final result = scanner.processAdvertisement(
        const BleAdvertisement(
          deviceId: 'aa:bb:cc:dd:ee:ff',
          name: 'Apple AirPods',
          rssi: -45,
          manufacturerData: {
            0x004C: [0x01, 0x02, 0x03],
          },
          serviceUuids: ['0000180f-0000-1000-8000-00805f9b34fb'],
        ),
      );

      expect(result, isNull);
      expect(scanner.discoveredDevices, isEmpty);
    });

    test('recognizes real N300 advertisement and extracts Classic BT MAC', () {
      final result = scanner.processAdvertisement(
        const BleAdvertisement(
          deviceId: 'aa:bb:cc:dd:ee:01',
          name: 'EDIFIER BLE',
          rssi: -48,
          serviceUuids: ['00009503-0000-1000-8000-00805f9b34fb'],
          manufacturerData: {
            0x07E0: [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x02, 0x02, 0x00],
          },
        ),
      );

      expect(result, isNotNull);
      expect(result!.matchedModelId, 'n300');
      expect(result.bleMac, 'AA:BB:CC:DD:EE:01');
      expect(result.classicBtMac, 'AA:BB:CC:DD:EE:02');
      expect(result.rssi, -48);
    });

    test('merges incremental ADV_IND and SCAN_RSP packets on Windows/macOS', () {
      // Packet 1 (ADV_IND): has company ID 0x07E0 + 16-bit UUID 0x9504, no name
      final first = scanner.processAdvertisement(
        const BleAdvertisement(
          deviceId: 'E8F1A2B3-1111-2222-3333-444455556666',
          rssi: -62,
          serviceUuids: ['00009504-0000-1000-8000-00805f9b34fb'],
          manufacturerData: {
            0x07E0: [0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x02, 0x00],
          },
        ),
      );
      expect(first, isNotNull);
      expect(first!.matchedModelId, 'm60');
      expect(first.bleMac, isNull); // macOS CoreBluetooth UUID
      expect(first.classicBtMac, '11:22:33:44:55:66');
      expect(first.displayAddress, '11:22:33:44:55:66');

      // Packet 2 (SCAN_RSP): carries name and updated RSSI, empty service list
      final second = scanner.processAdvertisement(
        const BleAdvertisement(
          deviceId: 'e8f1a2b3-1111-2222-3333-444455556666',
          name: 'EDIFIER M60',
          rssi: -51,
        ),
      );
      expect(second, isNotNull);
      expect(second!.advertisedName, 'EDIFIER M60');
      expect(second.matchedModelId, 'm60');
      expect(second.classicBtMac, '11:22:33:44:55:66');
      expect(second.rssi, -51);
      expect(scanner.discoveredDevices.length, 1);
    });

    test('sorts discovered devices by matched model then strongest RSSI', () {
      scanner.processAdvertisement(
        const BleAdvertisement(
          deviceId: '00:00:00:00:00:01',
          name: 'EDIFIER BLE',
          rssi: -70,
          serviceUuids: ['00009504-0000-1000-8000-00805f9b34fb'],
        ),
      );
      scanner.processAdvertisement(
        const BleAdvertisement(
          deviceId: '00:00:00:00:00:02',
          name: 'EDIFIER BLE',
          rssi: -45,
          serviceUuids: ['00009503-0000-1000-8000-00805f9b34fb'],
        ),
      );

      final list = scanner.discoveredDevices;
      expect(list.length, 2);
      expect(list.first.matchedModelId, 'n300');
      expect(list.last.matchedModelId, 'm60');
    });
  });

  group('EdifierScanner GATT endpoint resolution', () {
    test('resolves N300 GATT service, characteristics, and write mode', () {
      final resolved = scanner.resolveGattEndpoints(const [
        BleGattService(
          uuid: '00001800-0000-1000-8000-00805f9b34fb',
          characteristics: [
            BleGattCharacteristic(uuid: '00002a00-0000-1000-8000-00805f9b34fb', canRead: true),
          ],
        ),
        BleGattService(
          uuid: '48099503-1a48-11e9-ab14-d663bd873d93',
          characteristics: [
            BleGattCharacteristic(
              uuid: '48090001-1a48-11e9-ab14-d663bd873d93',
              canRead: true,
              canNotify: true,
            ),
            BleGattCharacteristic(
              uuid: '48090002-1a48-11e9-ab14-d663bd873d93',
              canWrite: true,
              canWriteWithoutResponse: true,
            ),
          ],
        ),
      ]);

      expect(resolved, isNotNull);
      expect(resolved!.matchedModel?.id, 'n300');
      expect(resolved.serviceUuid, '48099503-1a48-11e9-ab14-d663bd873d93');
      expect(resolved.notifyCharacteristicUuid, '48090001-1a48-11e9-ab14-d663bd873d93');
      expect(resolved.writeCharacteristicUuid, '48090002-1a48-11e9-ab14-d663bd873d93');
      expect(resolved.writeWithoutResponse, isFalse);
      expect(resolved.useIndications, isFalse);
    });

    test('selects writeWithoutResponse when characteristic lacks write-with-response', () {
      final resolved = scanner.resolveGattEndpoints(const [
        BleGattService(
          uuid: '48099504-1a48-11e9-ab14-d663bd873d93',
          characteristics: [
            BleGattCharacteristic(
              uuid: '48090001-1a48-11e9-ab14-d663bd873d93',
              canIndicate: true,
            ),
            BleGattCharacteristic(
              uuid: '48090002-1a48-11e9-ab14-d663bd873d93',
              canWriteWithoutResponse: true,
            ),
          ],
        ),
      ]);

      expect(resolved, isNotNull);
      expect(resolved!.matchedModel?.id, 'm60');
      expect(resolved.writeWithoutResponse, isTrue);
      expect(resolved.useIndications, isTrue);
    });

    test('matches live N300-26 (0x9503) and S3000MKII (XOR 0xA5) from bundled 63-speaker catalog', () {
      final file = File('assets/catalog/speakers_catalog.json');
      if (!file.existsSync()) return;

      final fullCatalog = CatalogRepository();
      fullCatalog.loadFromJsonString(file.readAsStringSync());
      expect(fullCatalog.allModels.length, greaterThanOrEqualTo(60));

      final fullScanner = EdifierScanner(catalog: fullCatalog);
      final n300Adv = fullScanner.processAdvertisement(
        const BleAdvertisement(
          deviceId: 'aa:bb:cc:dd:ee:01',
          name: 'EDIFIER BLE',
          rssi: -46,
          serviceUuids: ['00009503-0000-1000-8000-00805f9b34fb'],
          manufacturerData: {
            0x07E0: [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x02, 0x02, 0x00],
          },
        ),
      );

      expect(n300Adv, isNotNull);
      final n300Model = fullCatalog.byId(n300Adv!.matchedModelId);
      expect(n300Model, isNotNull);
      expect(n300Model!.liveHardwareVerified, isTrue);
      expect(n300Model.defaultImageUrl, contains('edifier-provider-oss.edifier.com'));
      expect(n300Model.capabilities.maxVolume, 16);

      final s3000 = fullCatalog.allModels
          .where((m) => m.encryptionMethod == 16)
          .firstOrNull;
      expect(s3000, isNotNull);
      expect(s3000!.shortName.toUpperCase(), contains('S3000'));
    });
  });

  group('EdifierScanner known-device retention & pinning', () {
    test('upsertKnownDevice retains enriched metadata and deduplicates by Classic BT MAC', () {
      scanner.upsertKnownDevice(
        DiscoveredSpeaker(
          deviceId: 'old-macos-uuid',
          advertisedName: 'EDIFIER N300',
          rssi: -52,
          lastSeenAt: DateTime(2026, 11, 29),
          classicBtMac: 'AA:BB:CC:DD:EE:02',
          serviceUuids: const ['48099503-1a48-11e9-ab14-d663bd873d93'],
          matchedModelId: 'n300',
        ),
      );

      // Fresh macOS UUID for same speaker arrives via advertisement
      final refreshed = scanner.processAdvertisement(
        const BleAdvertisement(
          deviceId: 'new-macos-uuid',
          name: 'EDIFIER BLE',
          rssi: -44,
          serviceUuids: ['00009503-0000-1000-8000-00805f9b34fb'],
          manufacturerData: {
            0x07E0: [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x02, 0x02, 0x00],
          },
        ),
      );

      expect(refreshed, isNotNull);
      expect(scanner.discoveredDevices.length, 1);
      expect(scanner.discoveredDevices.first.deviceId, 'new-macos-uuid');
      expect(scanner.discoveredDevices.first.rssi, -44);
    });

    test('discoveredDevicesOrdered pins active connected speaker at index 0 regardless of RSSI', () {
      scanner.processAdvertisement(
        const BleAdvertisement(
          deviceId: '00:00:00:00:00:01',
          name: 'EDIFIER M60',
          rssi: -35,
          serviceUuids: ['00009504-0000-1000-8000-00805f9b34fb'],
        ),
      );
      scanner.upsertKnownDevice(
        DiscoveredSpeaker(
          deviceId: 'aa:bb:cc:dd:ee:01',
          advertisedName: 'EDIFIER N300',
          rssi: -68,
          lastSeenAt: DateTime(2026, 11, 29),
          matchedModelId: 'n300',
        ),
      );

      final ordered = scanner.discoveredDevicesOrdered(
        pinnedDeviceId: 'AA:BB:CC:DD:EE:01',
      );
      expect(ordered.length, 2);
      expect(ordered.first.deviceId, 'aa:bb:cc:dd:ee:01');
      expect(ordered.last.deviceId, '00:00:00:00:00:01');
    });
  });
}
