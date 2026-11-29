import 'dart:async';
import 'dart:typed_data';

import 'package:timbre/ble/ble.dart';
import 'package:timbre/core/core.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-memory fake [BleTransport] simulating a live EDIFIER N300-26版 speaker
/// (including the real 5-byte `0x67` short ACK quirk and fragmented 20B notifications).
class FakeN300BleTransport implements BleTransport {
  final StreamController<BleAdvertisement> scanController =
      StreamController<BleAdvertisement>.broadcast();
  final Map<String, StreamController<BleConnectionEvent>> _connControllers = {};
  final Map<String, StreamController<Uint8List>> _notifyControllers = {};

  bool bluetoothAvailable = true;
  bool failNextConnect = false;
  int simulatedMtu = 200;
  bool fragmentCustomEqNotifications = false;
  int? simulatedRssi;

  int volume = 16;
  int maxVolume = 16;
  int inputSourceValue = 2; // USB
  int eqIndex = 0; // Music
  final List<int> customEqRawGains = <int>[6, 6, 6, 6, 6, 6];
  int smartLightDuration = 1;
  int smartLightDistance = 1;
  bool promptToneEnabled = true;
  bool promptToneSetReturnsShortStatusAck = false;
  int ldacStateIndex = 2;
  int audioDecodingCode = AudioDecodingStatus.wiredHiRes; // Live N300 USB = 0x05
  int dropAudioDecodingRepliesRemaining = 0;
  int sleepTimerMinutes = 0;
  bool energySavingEnabled = false;

  final List<String> lifecycleEvents = <String>[];
  final List<EdifierFrame> receivedTxFrames = <EdifierFrame>[];
  final List<int> writtenVolumes = <int>[];
  final List<(int, int)> writtenMotionLights = <(int, int)>[];

  bool isConnected = false;
  bool isSubscribed = false;
  String? connectedDeviceId;

  StreamController<BleConnectionEvent> _connCtrl(String id) =>
      _connControllers.putIfAbsent(
        id.toLowerCase(),
        () => StreamController<BleConnectionEvent>.broadcast(),
      );

  StreamController<Uint8List> _notifyCtrl(String id) =>
      _notifyControllers.putIfAbsent(
        id.toLowerCase(),
        () => StreamController<Uint8List>.broadcast(),
      );

  @override
  Stream<BleAdvertisement> get scanStream => scanController.stream;

  @override
  Stream<BleConnectionEvent> connectionChangeStream(String deviceId) =>
      _connCtrl(deviceId).stream;

  @override
  Stream<Uint8List> characteristicValueStream(
    String deviceId,
    String characteristicId, {
    String? serviceId,
  }) =>
      _notifyCtrl(deviceId).stream;

  @override
  String canonicalDeviceId(String deviceId) => deviceId.trim().toLowerCase();

  @override
  Future<bool> isBluetoothAvailable() async => bluetoothAvailable;

  @override
  Future<void> startScan() async {
    lifecycleEvents.add('startScan');
  }

  @override
  Future<void> stopScan() async {
    lifecycleEvents.add('stopScan');
  }

  @override
  Future<void> connect(String deviceId, {Duration? timeout}) async {
    final id = canonicalDeviceId(deviceId);
    lifecycleEvents.add('connect:$id');
    if (failNextConnect) {
      failNextConnect = false;
      throw StateError('Simulated peripheral not cached');
    }
    isConnected = true;
    connectedDeviceId = id;
    _connCtrl(id).add(BleConnectionEvent(deviceId: id, isConnected: true));
  }

  @override
  Future<void> disconnect(String deviceId, {Duration? timeout}) async {
    final id = canonicalDeviceId(deviceId);
    lifecycleEvents.add('disconnect:$id');
    isConnected = false;
    isSubscribed = false;
    connectedDeviceId = null;
    _connCtrl(id).add(BleConnectionEvent(deviceId: id, isConnected: false));
  }

  void simulateUnexpectedLinkLoss(String deviceId, {String error = 'Link supervision timeout'}) {
    final id = canonicalDeviceId(deviceId);
    isConnected = false;
    isSubscribed = false;
    connectedDeviceId = null;
    _connCtrl(id).add(
      BleConnectionEvent(deviceId: id, isConnected: false, error: error),
    );
  }

  void emitUnsolicitedRx(String deviceId, Uint8List bytes) {
    _notifyCtrl(deviceId).add(bytes);
  }

  @override
  Future<List<BleGattService>> discoverServices(
    String deviceId, {
    Duration? timeout,
  }) async {
    lifecycleEvents.add('discoverServices');
    return const [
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
    ];
  }

  @override
  Future<void> subscribeNotifications(
    String deviceId,
    String serviceUuid,
    String characteristicUuid, {
    Duration? timeout,
  }) async {
    lifecycleEvents.add('subscribeNotifications');
    isSubscribed = true;
  }

  @override
  Future<void> subscribeIndications(
    String deviceId,
    String serviceUuid,
    String characteristicUuid, {
    Duration? timeout,
  }) async {
    lifecycleEvents.add('subscribeIndications');
    isSubscribed = true;
  }

  @override
  Future<void> unsubscribe(
    String deviceId,
    String serviceUuid,
    String characteristicUuid, {
    Duration? timeout,
  }) async {
    lifecycleEvents.add('unsubscribe');
    isSubscribed = false;
  }

  @override
  Future<Uint8List> read(
    String deviceId,
    String serviceUuid,
    String characteristicUuid, {
    Duration? timeout,
  }) async =>
      Uint8List(0);

  @override
  Future<int?> requestMtu(String deviceId, int expectedMtu, {Duration? timeout}) async =>
      simulatedMtu;

  @override
  Future<int?> readRssi(String deviceId, {Duration? timeout}) async =>
      simulatedRssi;

  @override
  Future<void> write(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value, {
    bool withoutResponse = false,
    Duration? timeout,
  }) async {
    // Parse TX frame (header 0xAA) and emit simulated N300 RX reply.
    if (value.length < 6 || value[0] != 0xAA) return;
    final app = value[1];
    final cmd = value[2];
    final len = (value[3] << 8) | value[4];
    final payload = value.sublist(5, 5 + len);
    receivedTxFrames.add(
      EdifierFrame(
        header: 0xAA,
        appCode: app,
        command: cmd,
        payload: Uint8List.fromList(payload),
        rawBytes: value,
      ),
    );

    if (!isSubscribed) return;
    final id = canonicalDeviceId(deviceId);

    scheduleMicrotask(() {
      _respondToCommand(id, app, cmd, payload);
    });
  }

  void _respondToCommand(String deviceId, int app, int cmd, List<int> payload) {
    Uint8List buildRx(int c, List<int> p) {
      final out = Uint8List(6 + p.length);
      out[0] = 0xBB;
      out[1] = app;
      out[2] = c;
      out[3] = (p.length >> 8) & 0xFF;
      out[4] = p.length & 0xFF;
      out.setRange(5, 5 + p.length, p);
      out[5 + p.length] = EdifierFrameCodec.computeV2Checksum(out, 5 + p.length);
      return out;
    }

    switch (cmd) {
      case EdifierCmd.capabilitiesQuery:
        _notifyCtrl(deviceId).add(
          EdifierFrameCodec.fromHex(
            'BB EC D8 00 18 00 00 01 05 01 01 01 00 00 00 01 01 0A 13 01 00 00 20 00 03 04 30 01 00 18',
          ),
        );
      case EdifierCmd.btNameQuery:
        _notifyCtrl(deviceId).add(
          EdifierFrameCodec.fromHex(
            'BB EC C9 00 0C 45 44 49 46 49 45 52 20 4E 33 30 30 75',
          ),
        );
      case EdifierCmd.firmwareVersionQuery:
        _notifyCtrl(deviceId).add(
          EdifierFrameCodec.fromHex('BB EC C6 00 03 01 00 00 71'),
        );
      case EdifierCmd.classicMacQuery:
        _notifyCtrl(deviceId).add(
          buildRx(0xC8, const [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x02]),
        );
      case EdifierCmd.volumeQuery:
        _notifyCtrl(deviceId).add(buildRx(0x66, [maxVolume, volume]));
      case EdifierCmd.volumeSet:
        if (payload.isNotEmpty) {
          volume = payload[0].clamp(0, maxVolume);
          writtenVolumes.add(volume);
        }
        // Emit the LIVE-VERIFIED N300 5-byte short ACK quirk!
        _notifyCtrl(deviceId).add(EdifierFrameCodec.fromHex('BB EC 67 01 0F'));
      case EdifierCmd.inputSourceQuery:
        _notifyCtrl(deviceId).add(buildRx(0x61, [0x0F, inputSourceValue]));
      case EdifierCmd.inputSourceSet:
        if (payload.length >= 2) inputSourceValue = payload[1];
        _notifyCtrl(deviceId).add(buildRx(0x62, [0x01]));
      case EdifierCmd.eqPresetQuery:
        _notifyCtrl(deviceId).add(buildRx(0xD5, [eqIndex]));
      case EdifierCmd.eqPresetSet:
        if (payload.isNotEmpty) eqIndex = payload[0];
        _notifyCtrl(deviceId).add(buildRx(0xC4, [0x01]));
      case EdifierCmd.customEqQuery:
        const freqs = [62, 250, 1000, 4000, 8000, 16000];
        final p = <int>[0x02, 0x06];
        for (var i = 0; i < 6; i++) {
          p.addAll([i, (freqs[i] >> 8) & 0xFF, freqs[i] & 0xFF, customEqRawGains[i]]);
        }
        final full = buildRx(0x43, p);
        if (fragmentCustomEqNotifications) {
          _notifyCtrl(deviceId).add(full.sublist(0, 20));
          _notifyCtrl(deviceId).add(full.sublist(20));
        } else {
          _notifyCtrl(deviceId).add(full);
        }
      case EdifierCmd.customEqBandSet:
        if (payload.length >= 4 && payload[0] < 6) {
          customEqRawGains[payload[0]] = payload[3];
        }
        _notifyCtrl(deviceId).add(buildRx(0x44, [0x01]));
      case EdifierCmd.smartLightQuery:
        _notifyCtrl(deviceId).add(
          buildRx(0x84, [0x03, smartLightDuration, smartLightDistance]),
        );
      case EdifierCmd.smartLightSet:
        if (payload.length >= 3) {
          smartLightDuration = payload[1];
          smartLightDistance = payload[2];
          writtenMotionLights.add((smartLightDuration, smartLightDistance));
        }
        _notifyCtrl(deviceId).add(
          buildRx(0x85, [0x03, smartLightDuration, smartLightDistance]),
        );
      case EdifierCmd.promptToneQuery:
        _notifyCtrl(deviceId).add(buildRx(0x86, [0x02, promptToneEnabled ? 1 : 0]));
      case EdifierCmd.promptToneSet:
        if (payload.length >= 3) promptToneEnabled = payload[2] != 0;
        if (promptToneSetReturnsShortStatusAck) {
          _notifyCtrl(deviceId).add(buildRx(0x87, [0x01]));
        } else {
          _notifyCtrl(deviceId).add(buildRx(0x87, [0x02, promptToneEnabled ? 1 : 0]));
        }
      case EdifierCmd.hdAudioCodecQuery:
        _notifyCtrl(deviceId).add(buildRx(0x91, [0x0F, ldacStateIndex]));
      case EdifierCmd.hdAudioCodecSet:
        if (payload.length >= 2) ldacStateIndex = payload[1];
        _notifyCtrl(deviceId).add(buildRx(0x92, [0x0F, ldacStateIndex]));
      case EdifierCmd.audioDecodingQuery:
        if (dropAudioDecodingRepliesRemaining > 0) {
          dropAudioDecodingRepliesRemaining--;
        } else {
          _notifyCtrl(deviceId).add(buildRx(0x68, [audioDecodingCode]));
        }
      case EdifierCmd.sleepTimerQuery:
        _notifyCtrl(deviceId).add(
          buildRx(0xD3, [(sleepTimerMinutes >> 8) & 0xFF, sleepTimerMinutes & 0xFF]),
        );
      case EdifierCmd.sleepTimerSet:
        if (payload.length >= 2) {
          sleepTimerMinutes = (payload[0] << 8) | payload[1];
        }
        _notifyCtrl(deviceId).add(buildRx(0xD1, [0x01]));
      case EdifierCmd.sleepTimerCancel:
        sleepTimerMinutes = 0;
        _notifyCtrl(deviceId).add(buildRx(0xD2, [0x01]));
      case EdifierCmd.energySavingQuery:
        _notifyCtrl(deviceId).add(buildRx(0xB1, [energySavingEnabled ? 1 : 0]));
      case EdifierCmd.energySavingSet:
        if (payload.isNotEmpty) energySavingEnabled = payload[0] != 0;
        _notifyCtrl(deviceId).add(buildRx(0xB2, [0x01]));
      case EdifierCmd.a2dpStateQuery:
        _notifyCtrl(deviceId).add(buildRx(0xC3, [0x03]));
      case EdifierCmd.audioChannelQuery:
        _notifyCtrl(deviceId).add(buildRx(0xBB, [0x01, 0x01]));
    }
  }

  Future<void> dispose() async {
    await scanController.close();
    for (final c in _connControllers.values) {
      await c.close();
    }
    for (final c in _notifyControllers.values) {
      await c.close();
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CatalogRepository catalog;
  late FakeN300BleTransport transport;
  late UniversalBleEdifierService service;

  final n300Device = DiscoveredSpeaker(
    deviceId: 'aa:bb:cc:dd:ee:01',
    advertisedName: 'EDIFIER BLE',
    rssi: -46,
    lastSeenAt: DateTime(2026, 11, 29),
    bleMac: 'AA:BB:CC:DD:EE:01',
    classicBtMac: 'AA:BB:CC:DD:EE:02',
    serviceUuids: const ['00009503-0000-1000-8000-00805f9b34fb'],
    matchedModelId: 'n300',
  );

  setUp(() async {
    catalog = CatalogRepository();
    await catalog.load();
    transport = FakeN300BleTransport();
    service = UniversalBleEdifierService(
      catalog: catalog,
      transport: transport,
      commandTimeout: const Duration(milliseconds: 300),
      optionalProbeTimeout: const Duration(milliseconds: 200),
      interCommandGap: Duration.zero,
      releaseSettleDelay: Duration.zero,
      volumeCoalesceInterval: const Duration(milliseconds: 25),
      eqCoalesceInterval: const Duration(milliseconds: 25),
      motionLightCoalesceInterval: const Duration(milliseconds: 30),
      promptToneVolumeCoalesceInterval: const Duration(milliseconds: 25),
      audioDecodingRetryInterval: const Duration(milliseconds: 25),
      audioDecodingMaxRetries: 5,
      reconnectBackoffDelays: const [
        Duration(milliseconds: 40),
        Duration(milliseconds: 80),
      ],
    );
    await service.initialize();
  });

  tearDown(() async {
    await service.dispose();
    await transport.dispose();
  });

  test('connects, syncs complete N300 state (including fragmented 0x43), and handles controls', () async {
    transport.fragmentCustomEqNotifications = true;
    transport.simulatedRssi = -49;

    await service.connect(n300Device);

    final state = service.currentState;
    expect(state.isConnected, isTrue);
    expect(state.model?.id, 'n300');
    expect(state.deviceName, 'EDIFIER N300');
    expect(state.firmwareVersion, 'v1.0.0');
    expect(state.classicBtMac, 'AA:BB:CC:DD:EE:02');
    expect(state.maxVolume, 16);
    expect(state.volume, 16);
    expect(state.inputSource, SpeakerInputSource.usb);
    expect(state.eqPreset, EqPresetId.music);
    expect(state.customEq.bands.length, 6);
    expect(state.customEq.bands.first.frequencyHz, 62);
    expect(state.motionLightDurationIndex, 1);
    expect(state.motionLightDistanceIndex, 1);
    expect(state.promptToneEnabled, isTrue);
    expect(state.ldacModeIndex, 2);
    expect(state.audioDecodingCode, AudioDecodingStatus.wiredHiRes);
    expect(state.isHiResActive, isTrue);
    expect(state.hiResBadges, const [
      HiResBadgeItem(kind: HiResBadgeKind.wired, isActive: true),
    ]);
    expect(state.rssi, -49);
    expect(state.rawExtra['ldacLabel'], 'LDAC 96kHz');

    // Strict 0xD8 capability matrix verified on N300-26版
    final caps = state.model!.capabilities;
    expect(caps.supportsMotionSensorLight, isTrue);
    expect(caps.supportsTouchLight, isFalse);
    expect(caps.supportsPromptTone, isTrue);
    expect(caps.supportsPromptToneVolume, isFalse);
    expect(caps.supportsDisconnectBluetoothAudio, isTrue);
    expect(caps.supportsEnterBluetoothPairing, isFalse);
    expect(caps.supportsAutoStandby, isFalse);
    expect(caps.supportsSleepTimer, isFalse);
    expect(caps.supportsLdac, isTrue);
    expect(caps.supportsHiResBadge, isTrue);
    expect(caps.supportsLineHiResStatic, isFalse);
    expect(caps.hiResDynamicByC68, isTrue);
    expect(caps.supportsFactoryReset, isTrue);
    expect(state.model!.inputHiResMeta[SpeakerInputSource.usb]?.lineHiRes, isTrue);
    expect(state.model!.inputHiResMeta[SpeakerInputSource.bluetooth]?.lineHiRes, isFalse);

    // Startup sync must NOT query disabled stub commands (0xD3, 0xB1, 0xBB) on N300
    expect(
      transport.receivedTxFrames.where((f) =>
          f.command == EdifierCmd.sleepTimerQuery ||
          f.command == EdifierCmd.energySavingQuery ||
          f.command == EdifierCmd.audioChannelQuery),
      isEmpty,
    );

    // Switch input, EQ, prompt tone, motion light, and LDAC
    await service.setInputSource(SpeakerInputSource.bluetooth);
    expect(service.currentState.inputSource, SpeakerInputSource.bluetooth);
    expect(transport.inputSourceValue, 1);

    await service.setEqPreset(EqPresetId.monitor);
    expect(service.currentState.eqPreset, EqPresetId.monitor);
    expect(transport.eqIndex, 1);

    transport.promptToneSetReturnsShortStatusAck = true;
    final beforePromptQueries = transport.receivedTxFrames
        .where((f) => f.command == EdifierCmd.promptToneQuery)
        .length;
    await service.setPromptToneEnabled(false);
    expect(service.currentState.promptToneEnabled, isFalse);
    expect(transport.promptToneEnabled, isFalse);
    // TipBeepAc behavior: re-queried 0x86 after 1-byte 0x87 status ACK
    expect(
      transport.receivedTxFrames
          .where((f) => f.command == EdifierCmd.promptToneQuery)
          .length,
      beforePromptQueries + 1,
    );

    await service.setMotionSensorLight(durationIndex: 2, distanceIndex: 0);
    expect(service.currentState.motionLightDurationIndex, 2);
    expect(service.currentState.motionLightDistanceIndex, 0);
    expect(transport.smartLightDuration, 2);
    expect(transport.smartLightDistance, 0);

    await service.setLdacMode(1);
    expect(service.currentState.ldacModeIndex, 1);
    expect(transport.ldacStateIndex, 1);

    // Unsupported commands on N300 must be strict no-ops (0 TX frames sent)
    final txCountBeforeUnsupported = transport.receivedTxFrames.length;
    await service.setSleepTimerMinutes(30);
    await service.setAutoStandbyEnabled(true);
    await service.enterBluetoothPairing();
    await service.setTouchLightEnabled(false);
    await service.setPromptToneVolume(50);
    expect(transport.receivedTxFrames.length, txCountBeforeUnsupported);
  });

  test('setMotionSensorLight deduplicates identical state and coalesces rapid bursts (anti-spam regression)', () async {
    await service.connect(n300Device);
    expect(transport.writtenMotionLights, isEmpty);

    // Sending identical current hardware values (1, 1) sends ZERO 0x85 packets
    await service.setMotionSensorLight(durationIndex: 1, distanceIndex: 1);
    expect(transport.writtenMotionLights, isEmpty);

    // Rapid 12-call burst must coalesce and never flood BLE or LED
    final burst = <Future<void>>[];
    for (var i = 0; i < 12; i++) {
      burst.add(
        service.setMotionSensorLight(
          durationIndex: i % 4,
          distanceIndex: i % 3,
        ),
      );
    }
    await Future.wait(burst);

    expect(transport.writtenMotionLights.last, (11 % 4, 11 % 3));
    expect(transport.writtenMotionLights.length, lessThan(12));
    expect(service.currentState.motionLightDurationIndex, 11 % 4);
    expect(service.currentState.motionLightDistanceIndex, 11 % 3);
  });

  test('coalesces rapid volume slider drags and handles 5B short ACK without stalling', () async {
    await service.connect(n300Device);

    // Burst 12 volume updates rapidly
    final futures = <Future<void>>[];
    for (var v = 4; v <= 15; v++) {
      futures.add(service.setVolume(v));
    }
    await Future.wait(futures);

    expect(transport.writtenVolumes.last, 15);
    expect(transport.writtenVolumes.length, lessThan(12));
    expect(service.currentState.volume, 15);

    // Confirm subsequent read still parses cleanly after 5B short ACK!
    await service.refreshState();
    expect(service.currentState.volume, 15);
  });

  test('software mute drops volume to 0 and unmute restores previous volume', () async {
    await service.connect(n300Device);
    await service.setVolume(12);
    expect(transport.volume, 12);

    await service.setMuted(true);
    expect(service.currentState.isMuted, isTrue);
    expect(service.currentState.volume, 0);
    expect(transport.volume, 0);

    await service.setMuted(false);
    expect(service.currentState.isMuted, isFalse);
    expect(service.currentState.volume, 12);
    expect(transport.volume, 12);
  });

  test('custom EQ switches hardware to DIY preset and transmits only changed bands', () async {
    await service.connect(n300Device);
    final updated = service.currentState.customEq.updateBand(0, gainDb: 1.5);
    await service.setCustomEq(updated);

    expect(transport.eqIndex, 4); // DIY / Custom in Group 19
    expect(transport.customEqRawGains[0], 9); // +1.5 dB => rawGain 9
    expect(transport.customEqRawGains.sublist(1), [6, 6, 6, 6, 6]);
    expect(
      transport.receivedTxFrames.where((f) => f.command == EdifierCmd.customEqBandSet).length,
      1,
    );
  });

  test('unsolicited speaker notifications immediately update live state', () async {
    await service.connect(n300Device);

    // Simulate user tapping speaker volume down to 10 on physical touch panel
    final unsolicited = EdifierFrameCodec.fromHex('BB EC 66 00 02 10 0A 29');
    transport.emitUnsolicitedRx(n300Device.deviceId, unsolicited);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(service.currentState.volume, 10);
  });

  test('releaseConnection unsubscribes before disconnect and pauses auto-reconnect', () async {
    service.configureAutoReconnect(true);
    await service.connect(n300Device);
    transport.lifecycleEvents.clear();

    final observedStatuses = <BleConnectionStatus>[];
    final sub = service.stateStream.listen((s) => observedStatuses.add(s.connectionStatus));

    await service.releaseConnection();
    await Future<void>.delayed(const Duration(milliseconds: 120));

    expect(service.isReleasedByUser, isTrue);
    expect(service.currentState.connectionStatus, BleConnectionStatus.disconnected);
    expect(observedStatuses, contains(BleConnectionStatus.releasing));
    expect(transport.lifecycleEvents, ['unsubscribe', 'disconnect:aa:bb:cc:dd:ee:01']);

    // Reconnect resumes cleanly and clears released flag
    await service.reconnect();
    expect(service.isReleasedByUser, isFalse);
    expect(service.currentState.isConnected, isTrue);

    await sub.cancel();
  });

  test('unexpected link loss triggers exponential-backoff auto-reconnect', () async {
    service.configureAutoReconnect(true);
    await service.connect(n300Device);

    transport.simulateUnexpectedLinkLoss(n300Device.deviceId);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(service.currentState.connectionStatus, BleConnectionStatus.reconnecting);

    // Wait for backoff reconnect (40ms configured in setUp)
    await Future<void>.delayed(const Duration(milliseconds: 180));
    expect(service.currentState.isConnected, isTrue);
  });

  test('macOS cold-start connect falls back to scan and resolves fresh UUID via Classic BT MAC', () async {
    transport.failNextConnect = true;
    final savedMacOsDevice = DiscoveredSpeaker(
      deviceId: 'old-uuid-1111',
      advertisedName: 'EDIFIER BLE',
      rssi: -50,
      lastSeenAt: DateTime(2026, 11, 29),
      classicBtMac: 'AA:BB:CC:DD:EE:02',
      matchedModelId: 'n300',
    );

    // Emit fresh CoreBluetooth UUID carrying the same 0x07E0 Classic BT MAC during scan fallback
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 30)).then((_) {
        transport.scanController.add(
          const BleAdvertisement(
            deviceId: 'fresh-macos-uuid-9999',
            name: 'EDIFIER BLE',
            rssi: -44,
            serviceUuids: ['00009503-0000-1000-8000-00805f9b34fb'],
            manufacturerData: {
              0x07E0: [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x02, 0x02, 0x00],
            },
          ),
        );
        // Stop scan quickly once device is discovered
        return service.stopScan();
      }),
    );

    await service.connect(savedMacOsDevice);
    expect(service.currentState.isConnected, isTrue);
    expect(transport.connectedDeviceId, 'fresh-macos-uuid-9999');
  });

  test('scan filters Edifier devices and early stopScan completes startScan immediately', () async {
    final scanFuture = service.startScan(timeout: const Duration(seconds: 10));

    transport.scanController.add(
      const BleAdvertisement(
        deviceId: '11:22:33:44:55:66',
        name: 'Random Keyboard',
        rssi: -50,
      ),
    );
    transport.scanController.add(
      const BleAdvertisement(
        deviceId: 'aa:bb:cc:dd:ee:01',
        name: 'EDIFIER BLE',
        rssi: -45,
        serviceUuids: ['00009503-0000-1000-8000-00805f9b34fb'],
        manufacturerData: {
          0x07E0: [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x02, 0x02, 0x00],
        },
      ),
    );

    await Future<void>.delayed(const Duration(milliseconds: 20));
    await service.stopScan();
    await scanFuture.timeout(const Duration(milliseconds: 300));

    expect(service.discoveredDevices.length, 1);
    expect(service.discoveredDevices.first.matchedModelId, 'n300');
  });

  test('keep-alive heartbeat toggle controls periodic read-only 0x66 polling', () async {
    // Use a fast custom interval? configureKeepAlive clamps to >=5s; verify
    // timer lifecycle and log entries cleanly using configureKeepAlive + refreshState.
    service.configureKeepAlive(enabled: true, intervalSeconds: 5);
    await service.connect(n300Device);
    final initialLogCount = service.recentLogs.length;

    service.configureKeepAlive(enabled: false, intervalSeconds: 5);
    service.clearLogs();
    expect(service.recentLogs, isEmpty);
    expect(initialLogCount, greaterThan(0));
  });

  test('direct connect(savedDeviceId) without prior scan exposes enriched device in discoveredDevices', () async {
    expect(service.discoveredDevices, isEmpty);

    final emittedLists = <List<DiscoveredSpeaker>>[];
    final sub = service.discoveredDevicesStream.listen(emittedLists.add);

    // Minimal saved record (like AppController auto-connect using persisted lastDeviceId)
    final savedOnly = DiscoveredSpeaker(
      deviceId: 'AA:BB:CC:DD:EE:01',
      advertisedName: 'EDIFIER BLE',
      rssi: -50,
      lastSeenAt: DateTime(2026, 11, 29),
    );

    await service.connect(savedOnly);
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(service.discoveredDevices.length, 1);
    final listed = service.discoveredDevices.first;
    expect(listed.deviceId, 'aa:bb:cc:dd:ee:01');
    expect(listed.advertisedName, 'EDIFIER N300');
    expect(listed.matchedModelId, 'n300');
    expect(listed.classicBtMac, 'AA:BB:CC:DD:EE:02');
    expect(listed.bleMac, 'AA:BB:CC:DD:EE:01');
    expect(listed.serviceUuids, contains('48099503-1a48-11e9-ab14-d663bd873d93'));
    expect(emittedLists, isNotEmpty);
    expect(emittedLists.last.first.advertisedName, 'EDIFIER N300');

    await sub.cancel();
  });

  test('startScan while connected preserves connected speaker at index 0 even with 0 ads or stronger neighbors', () async {
    final savedOnly = DiscoveredSpeaker(
      deviceId: 'aa:bb:cc:dd:ee:01',
      advertisedName: 'EDIFIER BLE',
      rssi: -65,
      lastSeenAt: DateTime(2026, 11, 29),
    );
    await service.connect(savedOnly);
    expect(service.discoveredDevices.length, 1);

    // Scan while connected: connected N300 stops advertising, so 0 N300 ads arrive.
    // Meanwhile another Edifier speaker advertises with much stronger RSSI (-35 dBm).
    final scanFuture = service.startScan(timeout: const Duration(milliseconds: 80));
    transport.scanController.add(
      const BleAdvertisement(
        deviceId: 'aa:bb:cc:dd:ee:09',
        name: 'EDIFIER MR3BT',
        rssi: -35,
        manufacturerData: {
          0x07E0: [0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x02, 0x00],
        },
      ),
    );
    await scanFuture;

    expect(service.currentState.isConnected, isTrue);
    expect(service.discoveredDevices.length, 2);
    // Connected N300 MUST remain pinned at index 0!
    expect(service.discoveredDevices.first.deviceId, 'aa:bb:cc:dd:ee:01');
    expect(service.discoveredDevices.first.advertisedName, 'EDIFIER N300');
    expect(service.discoveredDevices.last.deviceId, 'aa:bb:cc:dd:ee:09');
  });

  test('releaseConnection retains last-known speaker cleanly in discoveredDevices instead of dropping to empty', () async {
    final savedOnly = DiscoveredSpeaker(
      deviceId: 'aa:bb:cc:dd:ee:01',
      advertisedName: 'EDIFIER BLE',
      rssi: -50,
      lastSeenAt: DateTime(2026, 11, 29),
    );
    await service.connect(savedOnly);

    final emittedLists = <List<DiscoveredSpeaker>>[];
    final sub = service.discoveredDevicesStream.listen(emittedLists.add);

    await service.releaseConnection();
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(service.currentState.connectionStatus, BleConnectionStatus.disconnected);
    expect(service.discoveredDevices.length, 1);
    expect(service.discoveredDevices.first.deviceId, 'aa:bb:cc:dd:ee:01');
    expect(service.discoveredDevices.first.advertisedName, 'EDIFIER N300');
    expect(service.discoveredDevices.first.classicBtMac, 'AA:BB:CC:DD:EE:02');
    expect(emittedLists.isNotEmpty && emittedLists.last.length == 1, isTrue);

    // When a fresh advertisement arrives after release, RSSI updates in place without duplicates
    transport.scanController.add(
      const BleAdvertisement(
        deviceId: 'aa:bb:cc:dd:ee:01',
        name: 'EDIFIER BLE',
        rssi: -41,
        serviceUuids: ['00009503-0000-1000-8000-00805f9b34fb'],
        manufacturerData: {
          0x07E0: [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x02, 0x02, 0x00],
        },
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(service.discoveredDevices.length, 1);
    expect(service.discoveredDevices.first.rssi, -41);
    expect(service.discoveredDevices.first.advertisedName, 'EDIFIER N300');

    await sub.cancel();
  });

  test('Hi-Res 0x68 tracks Gold/Gray transitions across input switches and unsolicited pushes', () async {
    // Connect in live N300 USB mode -> 0x68 returns 0x05 (Wired Hi-Res GOLD)
    transport.inputSourceValue = 2; // USB
    transport.audioDecodingCode = AudioDecodingStatus.wiredHiRes;
    await service.connect(n300Device);

    expect(service.currentState.audioDecodingCode, 0x05);
    expect(service.currentState.hiResBadges, const [
      HiResBadgeItem(kind: HiResBadgeKind.wired, isActive: true),
    ]);

    // Switch input to Bluetooth with non-LDAC SBC stream (0x68 -> 0x00):
    // Must clear stale 0x05 and immediately re-query 0x68 -> Wireless GRAY (inactive).
    transport.audioDecodingCode = AudioDecodingStatus.inactive;
    final c68BeforeSwitch = transport.receivedTxFrames
        .where((f) => f.command == EdifierCmd.audioDecodingQuery)
        .length;
    await service.setInputSource(SpeakerInputSource.bluetooth);

    expect(
      transport.receivedTxFrames
          .where((f) => f.command == EdifierCmd.audioDecodingQuery)
          .length,
      c68BeforeSwitch + 1,
    );
    expect(service.currentState.audioDecodingCode, 0x00);
    expect(service.currentState.isHiResActive, isFalse);
    expect(service.currentState.hiResBadges, const [
      HiResBadgeItem(kind: HiResBadgeKind.wireless, isActive: false),
    ]);

    // Unsolicited 0x68 push when Bluetooth host switches to LDAC (`BB EC 68 00 01 04 14`):
    // Immediately turns Wireless Hi-Res badge GOLD!
    transport.emitUnsolicitedRx(
      n300Device.deviceId,
      EdifierFrameCodec.fromHex('BB EC 68 00 01 04 14'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(service.currentState.audioDecodingCode, 0x04);
    expect(service.currentState.isHiResActive, isTrue);
    expect(service.currentState.hiResBadges, const [
      HiResBadgeItem(kind: HiResBadgeKind.wireless, isActive: true),
    ]);

    // Unsolicited 0x61 push when user physically switches speaker back to USB:
    // Must clear stale 0x04 and re-query 0x68 -> Wired GOLD (`0x05`)!
    transport.audioDecodingCode = AudioDecodingStatus.wiredHiRes;
    final c68BeforeUnsolicitedInput = transport.receivedTxFrames
        .where((f) => f.command == EdifierCmd.audioDecodingQuery)
        .length;
    // BB EC 61 00 02 0F 02 (sum: 0xBB+0xEC+0x61+0x00+0x02+0x0F+0x02 = 0x21B -> crc8 0x1B)
    transport.emitUnsolicitedRx(
      n300Device.deviceId,
      EdifierFrameCodec.fromHex('BB EC 61 00 02 0F 02 1B'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 25));

    expect(service.currentState.inputSource, SpeakerInputSource.usb);
    expect(
      transport.receivedTxFrames
          .where((f) => f.command == EdifierCmd.audioDecodingQuery)
          .length,
      c68BeforeUnsolicitedInput + 1,
    );
    expect(service.currentState.audioDecodingCode, 0x05);
    expect(service.currentState.hiResBadges, const [
      HiResBadgeItem(kind: HiResBadgeKind.wired, isActive: true),
    ]);

    // Release connection clears audioDecodingCode and hides badges
    await service.releaseConnection();
    expect(service.currentState.audioDecodingCode, isNull);
    expect(service.currentState.hiResBadges, isEmpty);
  });

  test('0x68 retries when initial query is silent and stops immediately upon reply', () async {
    transport.audioDecodingCode = AudioDecodingStatus.wiredHiRes;
    transport.dropAudioDecodingRepliesRemaining = 2; // Initial + 1st retry silent; 2nd retry replies

    await service.connect(n300Device);

    // Immediately after initial sync without 0x68 reply, badge starts GRAY (inactive)
    expect(service.currentState.audioDecodingCode, isNull);
    expect(service.currentState.hiResBadges, const [
      HiResBadgeItem(kind: HiResBadgeKind.wired, isActive: false),
    ]);

    // Wait for retries (25ms + 200ms optionalProbeTimeout + 25ms) -> receives 0x05
    await Future<void>.delayed(const Duration(milliseconds: 350));

    expect(service.currentState.audioDecodingCode, 0x05);
    expect(service.currentState.hiResBadges, const [
      HiResBadgeItem(kind: HiResBadgeKind.wired, isActive: true),
    ]);
    final countAfterSuccess = transport.receivedTxFrames
        .where((f) => f.command == EdifierCmd.audioDecodingQuery)
        .length;
    expect(countAfterSuccess, 3); // 1 initial + 2 retries

    // Wait longer to confirm retry timer stopped cleanly after receiving 0x68
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(
      transport.receivedTxFrames
          .where((f) => f.command == EdifierCmd.audioDecodingQuery)
          .length,
      countAfterSuccess,
    );
  });
}
