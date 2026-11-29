import 'package:timbre/core/core.dart';

import 'ble_transport.dart';

/// Resolved GATT control endpoints discovered on a connected Edifier speaker.
class ResolvedEdifierGatt {
  const ResolvedEdifierGatt({
    required this.serviceUuid,
    required this.notifyCharacteristicUuid,
    required this.writeCharacteristicUuid,
    required this.writeWithoutResponse,
    required this.useIndications,
    this.matchedModel,
  });

  final String serviceUuid;
  final String notifyCharacteristicUuid;
  final String writeCharacteristicUuid;
  final bool writeWithoutResponse;
  final bool useIndications;
  final SpeakerModelSpec? matchedModel;
}

/// Recognizes, merges, and classifies Edifier BLE speakers across Windows WinRT
/// and macOS CoreBluetooth advertisements using [CatalogRepository].
class EdifierScanner {
  EdifierScanner({required this.catalog});

  static const String edifierServicePrefix = '4809';
  static const String edifierServiceSuffix = '-1a48-11e9-ab14-d663bd873d93';

  static final RegExp _macRegex = RegExp(
    r'^([0-9a-fA-F]{2}[:-]){5}[0-9a-fA-F]{2}$',
  );

  final CatalogRepository catalog;
  final Map<String, _MergedAdvertisement> _seen = <String, _MergedAdvertisement>{};
  final Map<String, DiscoveredSpeaker> _matched = <String, DiscoveredSpeaker>{};

  /// All recognized Edifier speakers discovered so far, sorted by match quality then RSSI.
  List<DiscoveredSpeaker> get discoveredDevices => discoveredDevicesOrdered();

  /// Returns recognized Edifier speakers with [pinnedDeviceId] (active connected device)
  /// guaranteed at index 0, followed by [secondaryPinnedDeviceId] (last-known/released
  /// device when disconnected), then remaining devices by match quality and RSSI.
  List<DiscoveredSpeaker> discoveredDevicesOrdered({
    String? pinnedDeviceId,
    String? secondaryPinnedDeviceId,
  }) {
    final pinPrimary = pinnedDeviceId?.trim().toLowerCase();
    final pinSecondary = secondaryPinnedDeviceId?.trim().toLowerCase();
    final list = _matched.values.toList(growable: false);
    list.sort((a, b) {
      final aPrimary = pinPrimary != null && a.deviceId == pinPrimary ? 0 : 1;
      final bPrimary = pinPrimary != null && b.deviceId == pinPrimary ? 0 : 1;
      if (aPrimary != bPrimary) return aPrimary.compareTo(bPrimary);

      final aSecondary =
          pinSecondary != null && a.deviceId == pinSecondary ? 0 : 1;
      final bSecondary =
          pinSecondary != null && b.deviceId == pinSecondary ? 0 : 1;
      if (aSecondary != bSecondary) return aSecondary.compareTo(bSecondary);

      final aHasModel = a.matchedModelId != null ? 0 : 1;
      final bHasModel = b.matchedModelId != null ? 0 : 1;
      if (aHasModel != bHasModel) return aHasModel.compareTo(bHasModel);
      final rssiCmp = b.rssi.compareTo(a.rssi);
      if (rssiCmp != 0) return rssiCmp;
      return a.deviceId.compareTo(b.deviceId);
    });
    return List<DiscoveredSpeaker>.unmodifiable(list);
  }

  /// Inserts or enriches a known/connected Edifier speaker (e.g. from direct auto-connect
  /// without prior scan, GATT service discovery, or live `0xC9`/`0xC8` metadata) so it
  /// stays visible in [discoveredDevices] even when the speaker stops BLE advertising.
  DiscoveredSpeaker upsertKnownDevice(DiscoveredSpeaker device) {
    final canonicalId = device.deviceId.trim().toLowerCase();
    if (canonicalId.isEmpty) return device;

    final incomingClassic = device.classicBtMac?.trim().toUpperCase();
    DiscoveredSpeaker? previous = _matched[canonicalId];

    // Deduplicate stale entry sharing the same Classic BT MAC under an older UUID
    // (common on macOS CoreBluetooth across restarts).
    if (previous == null &&
        incomingClassic != null &&
        incomingClassic.isNotEmpty) {
      String? staleKey;
      for (final entry in _matched.entries) {
        if (entry.key != canonicalId &&
            entry.value.classicBtMac?.toUpperCase() == incomingClassic) {
          staleKey = entry.key;
          previous = entry.value;
          break;
        }
      }
      if (staleKey != null) {
        _matched.remove(staleKey);
        _seen.remove(staleKey);
      }
    }

    final mergedUuids = <String>{
      ...?previous?.serviceUuids.map((u) => u.trim().toLowerCase()),
      ...device.serviceUuids.map((u) => u.trim().toLowerCase()),
    }..removeWhere((u) => u.isEmpty);

    final mergedMfg = <int, List<int>>{
      ...?previous?.manufacturerData,
      ...device.manufacturerData,
    };

    final mergedName = _pickRicherName(
      previous?.advertisedName,
      device.advertisedName,
    );
    final mergedClassic =
        (incomingClassic != null && incomingClassic.isNotEmpty)
            ? incomingClassic
            : (previous?.classicBtMac ??
                CatalogRepository.parseClassicBtMac(mergedMfg));
    final mergedBleMac = device.bleMac ??
        previous?.bleMac ??
        formatMacAddressIfValid(canonicalId);
    final mergedModelId = device.matchedModelId ??
        previous?.matchedModelId ??
        catalog
            .matchAdvertisement(
              advertisedName: mergedName,
              serviceUuids: mergedUuids.toList(growable: false),
              manufacturerData: mergedMfg,
            )
            ?.id;

    final enriched = DiscoveredSpeaker(
      deviceId: canonicalId,
      advertisedName: mergedName,
      rssi: device.rssi != 0 && device.rssi != 127
          ? device.rssi
          : (previous?.rssi ?? -50),
      lastSeenAt: device.lastSeenAt,
      bleMac: mergedBleMac,
      classicBtMac: mergedClassic,
      serviceUuids: List<String>.unmodifiable(mergedUuids),
      manufacturerData: Map<int, List<int>>.unmodifiable(
        mergedMfg.map((k, v) => MapEntry(k, List<int>.unmodifiable(v))),
      ),
      matchedModelId: mergedModelId,
      isDemo: device.isDemo,
    );

    _matched[canonicalId] = enriched;

    // Seed _seen so future advertisements from this speaker merge cleanly without
    // losing richer GATT-resolved metadata (e.g. "EDIFIER N300" vs "EDIFIER BLE").
    final seen = _seen.putIfAbsent(
      canonicalId,
      () => _MergedAdvertisement(deviceId: canonicalId),
    );
    seen.merge(
      BleAdvertisement(
        deviceId: canonicalId,
        name: enriched.advertisedName,
        rssi: enriched.rssi,
        serviceUuids: enriched.serviceUuids,
        manufacturerData: enriched.manufacturerData,
        timestamp: enriched.lastSeenAt,
      ),
    );

    return enriched;
  }

  static String _pickRicherName(String? existing, String? incoming) {
    final a = existing?.trim();
    final b = incoming?.trim();
    if (b == null || b.isEmpty) {
      return (a != null && a.isNotEmpty) ? a : 'EDIFIER BLE';
    }
    if (a == null || a.isEmpty) return b;
    final aGeneric = a.toUpperCase() == 'EDIFIER BLE';
    final bGeneric = b.toUpperCase() == 'EDIFIER BLE';
    if (aGeneric && !bGeneric) return b;
    if (!aGeneric && bGeneric) return a;
    return b.length >= a.length ? b : a;
  }

  /// Clears accumulated sightings (typically invoked when starting a fresh scan).
  void clear() {
    _seen.clear();
    _matched.clear();
  }

  /// Processes one raw BLE advertisement packet, merging incremental ADV_IND and
  /// SCAN_RSP frames for the same peripheral.
  ///
  /// Returns the updated [DiscoveredSpeaker] if the device is recognized as an
  /// Edifier speaker, or `null` for non-Edifier peripherals.
  DiscoveredSpeaker? processAdvertisement(BleAdvertisement adv) {
    final canonicalId = adv.deviceId.trim().toLowerCase();
    if (canonicalId.isEmpty) return null;

    final merged = _seen.putIfAbsent(
      canonicalId,
      () => _MergedAdvertisement(deviceId: canonicalId),
    );
    merged.merge(adv);

    if (!_isEdifierAdvertisement(merged)) {
      return null;
    }

    final classicBtMac = CatalogRepository.parseClassicBtMac(
      merged.manufacturerData,
    );
    final bleMac = formatMacAddressIfValid(canonicalId);
    final model = _matchModel(merged);

    final effectiveName = merged.bestName ??
        (model != null ? 'EDIFIER ${model.shortName}' : 'EDIFIER BLE');

    final speaker = DiscoveredSpeaker(
      deviceId: canonicalId,
      advertisedName: effectiveName,
      rssi: merged.rssi ?? -70,
      lastSeenAt: merged.lastSeenAt,
      bleMac: bleMac,
      classicBtMac: classicBtMac,
      serviceUuids: List<String>.unmodifiable(merged.serviceUuids),
      manufacturerData: Map<int, List<int>>.unmodifiable(
        merged.manufacturerData.map(
          (k, v) => MapEntry(k, List<int>.unmodifiable(v)),
        ),
      ),
      matchedModelId: model?.id,
      isDemo: false,
    );

    // Deduplicate stale entry sharing the same Classic BT MAC under an older UUID.
    if (classicBtMac != null && classicBtMac.isNotEmpty) {
      String? staleKey;
      for (final entry in _matched.entries) {
        if (entry.key != canonicalId &&
            entry.value.classicBtMac?.toUpperCase() == classicBtMac) {
          staleKey = entry.key;
          break;
        }
      }
      if (staleKey != null) {
        _matched.remove(staleKey);
        _seen.remove(staleKey);
      }
    }

    _matched[canonicalId] = speaker;
    return speaker;
  }

  /// Determines whether a merged advertisement belongs to an Edifier BLE speaker.
  bool _isEdifierAdvertisement(_MergedAdvertisement adv) {
    // 1. Official Edifier SIG Company Identifier (0x07E0)
    if (adv.manufacturerData.containsKey(SpeakerModelSpec.edifierCompanyId)) {
      return true;
    }

    // 2. Edifier 128-bit GATT service family (4809xxxx-1a48-11e9-ab14-d663bd873d93)
    //    or exact catalog advertised service UUID (e.g. 00009503-0000-1000-8000-00805f9b34fb)
    for (final uuid in adv.serviceUuids) {
      final lower = uuid.toLowerCase();
      if (lower.startsWith(edifierServicePrefix) &&
          lower.endsWith(edifierServiceSuffix)) {
        return true;
      }
      for (final model in catalog.allModels) {
        if (model.matchesServiceUuid(lower)) {
          return true;
        }
      }
    }

    // 3. Advertised BLE name explicitly branded Edifier / 漫步者
    final name = adv.bestName;
    if (name != null && name.isNotEmpty) {
      final upper = name.toUpperCase();
      if (upper.contains('EDIFIER') || name.contains('漫步者')) {
        return true;
      }
    }

    return false;
  }

  SpeakerModelSpec? _matchModel(_MergedAdvertisement adv) {
    // Prefer exact service UUID match across catalog first
    for (final uuid in adv.serviceUuids) {
      for (final model in catalog.allModels) {
        if (model.matchesServiceUuid(uuid)) {
          return model;
        }
      }
    }

    // Try keyword match on advertised name (excluding generic "EDIFIER BLE")
    final name = adv.bestName;
    if (name != null && name.isNotEmpty) {
      final upper = name.toUpperCase();
      if (upper != 'EDIFIER BLE') {
        for (final model in catalog.allModels) {
          for (final kw in model.nameKeywords) {
            if (kw.isNotEmpty && upper.contains(kw.toUpperCase())) {
              return model;
            }
          }
          if (model.shortName.isNotEmpty &&
              upper.contains(model.shortName.toUpperCase())) {
            return model;
          }
        }
      }
    }

    // Delegate to CatalogRepository's standard fallback if 0x07E0 is present
    return catalog.matchAdvertisement(
      advertisedName: adv.bestName,
      serviceUuids: adv.serviceUuids.toList(growable: false),
      manufacturerData: adv.manufacturerData,
    );
  }

  /// Inspects discovered GATT services on a connected speaker to resolve:
  /// - the exact [SpeakerModelSpec] (matching `4809xxxx-...` against the catalog)
  /// - the active control service UUID
  /// - the notify/indicate and write characteristic UUIDs and write mode.
  ResolvedEdifierGatt? resolveGattEndpoints(
    List<BleGattService> services, {
    SpeakerModelSpec? hintedModel,
  }) {
    BleGattService? selectedService;
    SpeakerModelSpec? matchedModel = hintedModel;

    // 1. Look for a service matching an exact catalog model GATT UUID or 4809xxxx family
    for (final service in services) {
      final lower = service.uuid.toLowerCase();
      for (final model in catalog.allModels) {
        if (model.matchesServiceUuid(lower)) {
          selectedService = service;
          matchedModel = model;
          break;
        }
      }
      if (selectedService != null) break;
    }

    // 2. Fallback: any 4809xxxx-1a48-11e9-ab14-d663bd873d93 service (future/unlisted models)
    if (selectedService == null) {
      for (final service in services) {
        final lower = service.uuid.toLowerCase();
        if (lower.startsWith(edifierServicePrefix) &&
            lower.endsWith(edifierServiceSuffix)) {
          selectedService = service;
          break;
        }
      }
    }

    // 3. Fallback: service containing the standard Edifier notify/write characteristics
    if (selectedService == null) {
      final expectedNotify =
          (hintedModel?.notifyCharacteristicUuid ?? SpeakerModelSpec.defaultNotifyCharUuid)
              .toLowerCase();
      final expectedWrite =
          (hintedModel?.writeCharacteristicUuid ?? SpeakerModelSpec.defaultWriteCharUuid)
              .toLowerCase();
      for (final service in services) {
        final hasNotify = service.characteristics.any(
          (c) => c.uuid.toLowerCase() == expectedNotify,
        );
        final hasWrite = service.characteristics.any(
          (c) => c.uuid.toLowerCase() == expectedWrite,
        );
        if (hasNotify && hasWrite) {
          selectedService = service;
          break;
        }
      }
    }

    if (selectedService == null) {
      return null;
    }

    final expectedNotify =
        (matchedModel?.notifyCharacteristicUuid ?? SpeakerModelSpec.defaultNotifyCharUuid)
            .toLowerCase();
    final expectedWrite =
        (matchedModel?.writeCharacteristicUuid ?? SpeakerModelSpec.defaultWriteCharUuid)
            .toLowerCase();

    BleGattCharacteristic? notifyChar;
    BleGattCharacteristic? writeChar;

    for (final c in selectedService.characteristics) {
      final lower = c.uuid.toLowerCase();
      if (lower == expectedNotify) {
        notifyChar = c;
      }
      if (lower == expectedWrite) {
        writeChar = c;
      }
    }

    // Fallback to capability-based selection if a variant uses different UUIDs
    notifyChar ??= selectedService.characteristics
        .where((c) => c.canNotify || c.canIndicate)
        .firstOrNull;
    writeChar ??= selectedService.characteristics
        .where((c) => c.canWrite || c.canWriteWithoutResponse)
        .firstOrNull;

    if (notifyChar == null || writeChar == null) {
      return null;
    }

    // Prefer write-with-response when supported; fall back to write-without-response
    // only when the characteristic does not advertise write-with-response so Windows
    // WinRT never rejects writes with kCharacteristicDoesNotSupportWrite*.
    final writeWithoutResponse =
        !writeChar.canWrite && writeChar.canWriteWithoutResponse;
    final useIndications = !notifyChar.canNotify && notifyChar.canIndicate;

    return ResolvedEdifierGatt(
      serviceUuid: selectedService.uuid.toLowerCase(),
      notifyCharacteristicUuid: notifyChar.uuid.toLowerCase(),
      writeCharacteristicUuid: writeChar.uuid.toLowerCase(),
      writeWithoutResponse: writeWithoutResponse,
      useIndications: useIndications,
      matchedModel: matchedModel,
    );
  }

  /// Extracts a normalized `AA:BB:CC:DD:EE:FF` MAC string when [value] is a valid
  /// 6-byte Bluetooth address (Windows/Android), or `null` for macOS UUID device IDs.
  static String? formatMacAddressIfValid(String value) {
    final trimmed = value.trim();
    if (!_macRegex.hasMatch(trimmed)) return null;
    return trimmed.replaceAll('-', ':').toUpperCase();
  }
}

class _MergedAdvertisement {
  _MergedAdvertisement({required this.deviceId}) : lastSeenAt = DateTime.now();

  final String deviceId;
  String? bestName;
  int? rssi;
  DateTime lastSeenAt;
  final Set<String> serviceUuids = <String>{};
  final Map<int, List<int>> manufacturerData = <int, List<int>>{};

  void merge(BleAdvertisement adv) {
    lastSeenAt = adv.timestamp ?? DateTime.now();
    if (adv.rssi != null && adv.rssi != 0 && adv.rssi != 127) {
      rssi = adv.rssi;
    }

    final incomingName = adv.name?.trim();
    if (incomingName != null && incomingName.isNotEmpty) {
      if (bestName == null || bestName!.isEmpty) {
        bestName = incomingName;
      } else if (bestName!.toUpperCase() == 'EDIFIER BLE' &&
          incomingName.toUpperCase() != 'EDIFIER BLE') {
        bestName = incomingName;
      } else if (incomingName.length > bestName!.length) {
        bestName = incomingName;
      }
    }

    for (final uuid in adv.serviceUuids) {
      final clean = uuid.trim().toLowerCase();
      if (clean.isNotEmpty) {
        serviceUuids.add(clean);
      }
    }

    for (final entry in adv.manufacturerData.entries) {
      manufacturerData[entry.key] = List<int>.from(entry.value);
    }
  }
}
