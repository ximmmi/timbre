import 'dart:async';
import 'dart:typed_data';

import 'package:timbre/core/core.dart';

import 'ble_transport.dart';
import 'edifier_scanner.dart';
import 'protocol/edifier_commands.dart';
import 'protocol/edifier_frame.dart';
import 'write_coalescer.dart';

/// Production cross-platform Edifier BLE service powered by `universal_ble`
/// (Windows WinRT + macOS CoreBluetooth).
///
/// Supports:
/// - Multi-model discovery & runtime capability gating via `0xD8` + [CatalogRepository]
/// - Serialized command queue with request/response correlation & MTU chunking
/// - Live-verified N300-26版 `0x67` 5-byte short-ACK quirk handling & 400 ms stream guard
/// - Smooth write coalescing for volume & custom multi-band EQ sliders
/// - Toggleable read-only Keep-Alive Heartbeat (prevents N300 USB-mode BLE idle sleep)
/// - Exponential-backoff auto-reconnect on unexpected link loss
/// - Clean 1-click "Release Bluetooth" (`releaseConnection`) so the phone app can take over
class UniversalBleEdifierService implements EdifierBleService {
  UniversalBleEdifierService({
    required CatalogRepository catalog,
    BleTransport? transport,
    this.commandTimeout = const Duration(milliseconds: 900),
    this.optionalProbeTimeout = const Duration(milliseconds: 450),
    this.interCommandGap = const Duration(milliseconds: 25),
    this.releaseSettleDelay = const Duration(milliseconds: 150),
    Duration volumeCoalesceInterval = const Duration(milliseconds: 65),
    Duration eqCoalesceInterval = const Duration(milliseconds: 90),
    Duration motionLightCoalesceInterval = const Duration(milliseconds: 150),
    Duration promptToneVolumeCoalesceInterval = const Duration(milliseconds: 100),
    this.audioDecodingRetryInterval = const Duration(seconds: 1),
    this.audioDecodingMaxRetries = 5,
    this.reconnectBackoffDelays = const <Duration>[
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 15),
      Duration(seconds: 30),
    ],
  })  : _catalog = catalog,
        _transport = transport ?? const UniversalBleTransport(),
        _scanner = EdifierScanner(catalog: catalog) {
    _volumeCoalescer = WriteCoalescer<int>(
      minInterval: volumeCoalesceInterval,
      onSend: _transmitVolume,
    );
    _customEqCoalescer = WriteCoalescer<CustomEqProfile>(
      minInterval: eqCoalesceInterval,
      onSend: _transmitCustomEq,
    );
    _motionLightCoalescer = WriteCoalescer<(int, int)>(
      minInterval: motionLightCoalesceInterval,
      onSend: _transmitMotionSensorLight,
    );
    _promptToneVolumeCoalescer = WriteCoalescer<int>(
      minInterval: promptToneVolumeCoalesceInterval,
      onSend: _transmitPromptToneVolume,
    );
  }

  final CatalogRepository _catalog;
  final BleTransport _transport;
  final EdifierScanner _scanner;

  final Duration commandTimeout;
  final Duration optionalProbeTimeout;
  final Duration interCommandGap;
  final Duration releaseSettleDelay;
  final Duration audioDecodingRetryInterval;
  final int audioDecodingMaxRetries;
  final List<Duration> reconnectBackoffDelays;

  late final WriteCoalescer<int> _volumeCoalescer;
  late final WriteCoalescer<CustomEqProfile> _customEqCoalescer;
  late final WriteCoalescer<(int, int)> _motionLightCoalescer;
  late final WriteCoalescer<int> _promptToneVolumeCoalescer;

  final StreamController<List<DiscoveredSpeaker>> _devicesController =
      StreamController<List<DiscoveredSpeaker>>.broadcast();
  final StreamController<SpeakerDeviceState> _stateController =
      StreamController<SpeakerDeviceState>.broadcast();
  final StreamController<BleLogEntry> _logController =
      StreamController<BleLogEntry>.broadcast();

  final List<BleLogEntry> _logs = <BleLogEntry>[];
  SpeakerDeviceState _state = SpeakerDeviceState.disconnected();

  StreamSubscription<BleAdvertisement>? _scanSub;
  StreamSubscription<BleConnectionEvent>? _connectionSub;
  StreamSubscription<Uint8List>? _notifySub;

  Timer? _scanTimeoutTimer;
  Completer<void>? _scanCompleter;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;
  Timer? _audioDecodingRetryTimer;
  int _audioDecodingRetriesRemaining = 0;
  bool _audioDecodingReceived = false;

  DiscoveredSpeaker? _activeDevice;
  DiscoveredSpeaker? _lastConnectedDevice;
  ResolvedEdifierGatt? _gatt;
  int _negotiatedMtu = 23;

  EdifierProtocolVersion _protocolVersion = EdifierProtocolVersion.v2;
  int _encryptionMethod = EdifierFrameCodec.encryptionNone;
  final EdifierFrameReassembler _reassembler = EdifierFrameReassembler();

  // Dynamic runtime protocol metadata discovered from the connected speaker
  D8Capabilities? _d8Caps;
  int _inputSourceGroupIndex = 0x0F; // Default N300 / M60 Group 15
  int _eqGroupIndex = 19; // Default N300 / M60 Group 19
  CustomEqResponse? _customEqMeta;
  SmartLightResponse? _smartLightMeta;
  PromptToneResponse? _promptToneMeta;
  HdAudioCodecResponse? _hdAudioMeta;
  AudioChannelResponse? _audioChannelMeta;

  int? _volumeBeforeMute;
  int? _lastTransmittedVolume;
  int? _lastTransmittedPromptToneLevel;
  EqPresetId? _confirmedEqPreset;
  CustomEqProfile? _lastTransmittedCustomEq;

  // Command serialization and pending response matching
  Future<void> _txQueue = Future<void>.value();
  _PendingResponse? _pendingResponse;

  // Lifecycle & reconnect flags
  bool _initialized = false;
  bool _isScanning = false;
  bool _keepAliveEnabled = true;
  int _keepAliveIntervalSeconds = 20;
  bool _autoReconnectEnabled = true;
  bool _releasedByUser = false;
  bool _intentionalDisconnect = false;
  bool _heartbeatInFlight = false;
  int _reconnectAttempts = 0;
  bool _disposed = false;

  @override
  bool get isDemo => false;

  /// True when the user explicitly clicked "Release Bluetooth" and auto-reconnect is paused.
  bool get isReleasedByUser => _releasedByUser;

  /// Negotiated ATT MTU on the current connection (200 on live Windows WinRT + N300).
  int get negotiatedMtu => _negotiatedMtu;

  /// Live capability bitmap decoded from `0xD8`, if received.
  D8Capabilities? get liveCapabilities => _d8Caps;

  @override
  Stream<List<DiscoveredSpeaker>> get discoveredDevicesStream =>
      _devicesController.stream;

  @override
  List<DiscoveredSpeaker> get discoveredDevices =>
      _buildDiscoveredDevicesSnapshot();

  @override
  Stream<SpeakerDeviceState> get stateStream => _stateController.stream;

  @override
  SpeakerDeviceState get currentState => _state;

  @override
  Stream<BleLogEntry> get logStream => _logController.stream;

  @override
  List<BleLogEntry> get recentLogs => List<BleLogEntry>.unmodifiable(_logs);

  @override
  Future<void> initialize() async {
    if (_initialized || _disposed) return;
    await _catalog.load();

    _scanSub = _transport.scanStream.listen(
      _onAdvertisementReceived,
      onError: (Object error) {
        _emitLog(BleLogLevel.warn, 'BLE scan stream error: $error');
      },
    );

    final available = await _transport.isBluetoothAvailable();
    _emitLog(
      available ? BleLogLevel.info : BleLogLevel.warn,
      available
          ? 'Live BLE engine initialized (Bluetooth adapter powered ON)'
          : 'Live BLE engine initialized (Bluetooth adapter unavailable or OFF)',
    );
    _initialized = true;
  }

  List<DiscoveredSpeaker> _buildDiscoveredDevicesSnapshot() {
    final primaryPin = _activeDevice != null
        ? _canonicalId(_activeDevice!.deviceId)
        : null;
    final secondaryPin = _lastConnectedDevice != null
        ? _canonicalId(_lastConnectedDevice!.deviceId)
        : null;
    return _scanner.discoveredDevicesOrdered(
      pinnedDeviceId: primaryPin,
      secondaryPinnedDeviceId: secondaryPin,
    );
  }

  void _emitDiscoveredDevices() {
    if (!_disposed && !_devicesController.isClosed) {
      _devicesController.add(_buildDiscoveredDevicesSnapshot());
    }
  }

  /// Synthesizes or enriches a known/active [DiscoveredSpeaker] in [_scanner]
  /// so connected or recently released speakers remain visible at the top of
  /// [discoveredDevices] even when the speaker stops BLE advertising.
  DiscoveredSpeaker? _syncKnownDevice({
    DiscoveredSpeaker? base,
    String? advertisedName,
    String? classicBtMac,
    String? matchedModelId,
    String? serviceUuid,
    int? rssi,
    bool updateActive = false,
    bool updateLastKnown = true,
    bool emit = true,
  }) {
    final source = base ?? _activeDevice ?? _lastConnectedDevice;
    if (source == null) return null;

    final canonicalId = _canonicalId(source.deviceId);
    final mergedUuids = <String>{
      ...source.serviceUuids,
      if (serviceUuid != null && serviceUuid.isNotEmpty) serviceUuid.toLowerCase(),
    }.toList(growable: false);

    final candidate = source.copyWith(
      deviceId: canonicalId,
      advertisedName: (advertisedName != null && advertisedName.trim().isNotEmpty)
          ? advertisedName.trim()
          : source.advertisedName,
      classicBtMac: classicBtMac ?? source.classicBtMac ?? _state.classicBtMac,
      matchedModelId:
          matchedModelId ?? source.matchedModelId ?? _state.model?.id,
      serviceUuids: mergedUuids,
      rssi: rssi ?? _state.rssi ?? source.rssi,
      lastSeenAt: DateTime.now(),
    );

    final enriched = _scanner.upsertKnownDevice(candidate);
    if (updateActive ||
        (_activeDevice != null &&
            _canonicalId(_activeDevice!.deviceId) == canonicalId)) {
      _activeDevice = enriched;
    }
    if (updateLastKnown) {
      _lastConnectedDevice = enriched;
    }
    if (emit) {
      _emitDiscoveredDevices();
    }
    return enriched;
  }

  void _onAdvertisementReceived(BleAdvertisement adv) {
    if (_disposed) return;
    final previousCount = _scanner.discoveredDevices.length;
    final matched = _scanner.processAdvertisement(adv);
    if (matched == null) return;

    final updated = _buildDiscoveredDevicesSnapshot();
    if (updated.length > previousCount) {
      final modelName = _catalog.byId(matched.matchedModelId)?.shortName ?? 'Edifier BLE';
      _emitLog(
        BleLogLevel.info,
        'Discovered $modelName · ${matched.advertisedName} (${matched.displayAddress})',
        rssi: matched.rssi,
      );
    }

    if (!_devicesController.isClosed) {
      _devicesController.add(updated);
    }

    // Keep live RSSI refreshed if the currently connected speaker is observed advertising
    if (_activeDevice != null &&
        _canonicalId(_activeDevice!.deviceId) == _canonicalId(matched.deviceId) &&
        _state.isConnected) {
      _activeDevice = matched;
      _lastConnectedDevice = matched;
      _emitState(_state.copyWith(device: matched, rssi: matched.rssi));
    }
  }

  @override
  Future<void> startScan({Duration timeout = const Duration(seconds: 10)}) async {
    if (_disposed) return;
    if (!_initialized) await initialize();

    final available = await _transport.isBluetoothAvailable();
    if (!available) {
      const msg = 'Bluetooth adapter is off or unavailable';
      _emitLog(BleLogLevel.error, msg);
      if (!_state.isConnected) {
        _emitState(
          _state.copyWith(
            connectionStatus: BleConnectionStatus.error,
            errorMessage: msg,
          ),
        );
      }
      return;
    }

    _scanTimeoutTimer?.cancel();
    _isScanning = true;
    // Never drop active or recently connected speaker during a fresh scan.
    _syncKnownDevice(emit: true);
    _emitLog(BleLogLevel.info, 'Scanning for Edifier BLE speakers (${timeout.inSeconds}s)...');

    if (!_state.isConnected) {
      _emitState(
        _state.copyWith(
          connectionStatus: BleConnectionStatus.scanning,
          clearError: true,
        ),
      );
    }

    try {
      await _transport.startScan();
    } catch (e) {
      _isScanning = false;
      _emitLog(BleLogLevel.error, 'Failed to start BLE scan: $e');
      if (!_state.isConnected) {
        _emitState(
          _state.copyWith(
            connectionStatus: BleConnectionStatus.error,
            errorMessage: 'BLE scan failed: $e',
          ),
        );
      }
      return;
    }

    final completer = Completer<void>();
    _scanCompleter = completer;
    _scanTimeoutTimer = Timer(timeout, () async {
      await stopScan();
    });

    await completer.future;
  }

  @override
  Future<void> stopScan() async {
    _scanTimeoutTimer?.cancel();
    _scanTimeoutTimer = null;
    final pendingScan = _scanCompleter;
    _scanCompleter = null;
    if (!_isScanning) {
      if (pendingScan != null && !pendingScan.isCompleted) {
        pendingScan.complete();
      }
      return;
    }
    _isScanning = false;

    try {
      await _transport.stopScan();
    } catch (e) {
      _emitLog(BleLogLevel.warn, 'Stop scan warning: $e');
    }

    _emitDiscoveredDevices();
    _emitLog(
      BleLogLevel.info,
      'Scan finished (${discoveredDevices.length} Edifier speaker(s) found)',
    );

    if (!_state.isConnected && _state.connectionStatus == BleConnectionStatus.scanning) {
      _emitState(_state.copyWith(connectionStatus: BleConnectionStatus.disconnected));
    }

    if (pendingScan != null && !pendingScan.isCompleted) {
      pendingScan.complete();
    }
  }

  @override
  Future<void> connect(DiscoveredSpeaker device) async {
    if (_disposed) return;
    if (!_initialized) await initialize();

    // User explicitly requested a connection -> resume auto-reconnect if configured.
    _releasedByUser = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    if (_isScanning) {
      await stopScan();
    }

    // Tear down any previous connection cleanly before opening a new one.
    if (_activeDevice != null) {
      await _teardownCurrentLink(
        intentional: true,
        emitDisconnectedState: false,
      );
    }

    var targetDevice = _syncKnownDevice(
          base: device,
          updateActive: false,
          updateLastKnown: true,
          emit: true,
        ) ??
        device;
    final hintedModel = _catalog.byId(targetDevice.matchedModelId);

    _emitLog(
      BleLogLevel.info,
      'Connecting to ${hintedModel?.shortName ?? targetDevice.advertisedName} '
      '(${targetDevice.displayAddress})...',
      rssi: targetDevice.rssi,
    );
    _emitState(
      _state.copyWith(
        connectionStatus: BleConnectionStatus.connecting,
        device: targetDevice,
        model: hintedModel ?? _state.model,
        rssi: targetDevice.rssi,
        clearAudioDecodingCode: true,
        clearError: true,
      ),
    );

    var canonicalId = _canonicalId(targetDevice.deviceId);
    try {
      targetDevice = await _connectWithScanFallback(targetDevice);
      canonicalId = _canonicalId(targetDevice.deviceId);
      targetDevice = _syncKnownDevice(
            base: targetDevice,
            updateActive: true,
            updateLastKnown: true,
            emit: true,
          ) ??
          targetDevice;
    } catch (e) {
      _emitLog(BleLogLevel.error, 'Connection failed: $e');
      _emitState(
        _state.copyWith(
          connectionStatus: BleConnectionStatus.error,
          errorMessage: 'Connection failed: $e',
        ),
      );
      rethrow;
    }

    _activeDevice = targetDevice;
    _intentionalDisconnect = false;

    // Watch OS connection changes for unexpected disconnects.
    await _connectionSub?.cancel();
    _connectionSub = _transport
        .connectionChangeStream(canonicalId)
        .listen(_onConnectionChange);

    try {
      final services = await _transport.discoverServices(
        canonicalId,
        timeout: const Duration(seconds: 15),
      );

      final resolvedGatt = _scanner.resolveGattEndpoints(
        services,
        hintedModel: hintedModel,
      );
      if (resolvedGatt == null) {
        throw StateError(
          'Edifier GATT control service (4809xxxx-1a48-11e9-ab14-d663bd873d93) '
          'not found on ${targetDevice.displayAddress}',
        );
      }

      _gatt = resolvedGatt;
      final matchedModel = resolvedGatt.matchedModel ?? hintedModel;
      _configureProtocolFromModel(matchedModel);

      targetDevice = _syncKnownDevice(
            base: targetDevice,
            matchedModelId: matchedModel?.id,
            serviceUuid: resolvedGatt.serviceUuid,
            updateActive: true,
            updateLastKnown: true,
            emit: true,
          ) ??
          targetDevice;

      // Query negotiated ATT MTU (Windows WinRT auto-negotiates 200 on N300).
      final mtu = await _transport.requestMtu(canonicalId, 247);
      _negotiatedMtu = (mtu != null && mtu >= 23) ? mtu : 23;

      _emitLog(
        BleLogLevel.info,
        'GATT ready · svc ${resolvedGatt.serviceUuid.substring(0, 8)} · '
        'MTU $_negotiatedMtu · '
        '${resolvedGatt.writeWithoutResponse ? 'WriteNoRsp' : 'WriteWithRsp'}',
      );

      // Attach RX notification listener BEFORE writing CCCD so the first frame is never missed.
      _reassembler.reset();
      await _notifySub?.cancel();
      _notifySub = _transport
          .characteristicValueStream(
            canonicalId,
            resolvedGatt.notifyCharacteristicUuid,
            serviceId: resolvedGatt.serviceUuid,
          )
          .listen(
            _onRawNotificationChunk,
            onError: (Object err) {
              _emitLog(BleLogLevel.warn, 'Notification stream error: $err');
            },
          );

      if (resolvedGatt.useIndications) {
        await _transport.subscribeIndications(
          canonicalId,
          resolvedGatt.serviceUuid,
          resolvedGatt.notifyCharacteristicUuid,
        );
      } else {
        await _transport.subscribeNotifications(
          canonicalId,
          resolvedGatt.serviceUuid,
          resolvedGatt.notifyCharacteristicUuid,
        );
      }

      _reconnectAttempts = 0;
      final now = DateTime.now();
      _emitState(
        _state.copyWith(
          connectionStatus: BleConnectionStatus.connected,
          device: targetDevice,
          model: matchedModel ?? _state.model,
          classicBtMac: targetDevice.classicBtMac ?? _state.classicBtMac,
          rssi: targetDevice.rssi,
          lastSyncedAt: now,
          lastHeartbeatAt: now,
          clearError: true,
        ),
      );

      await _performInitialSync();
      _restartHeartbeatTimer();
    } catch (e) {
      _emitLog(BleLogLevel.error, 'GATT initialization failed: $e');
      await _teardownCurrentLink(intentional: true, emitDisconnectedState: false);
      _emitState(
        _state.copyWith(
          connectionStatus: BleConnectionStatus.error,
          errorMessage: 'GATT setup failed: $e',
        ),
      );
      rethrow;
    }
  }

  Future<DiscoveredSpeaker> _connectWithScanFallback(
    DiscoveredSpeaker device,
  ) async {
    final canonicalId = _canonicalId(device.deviceId);
    try {
      await _transport.connect(canonicalId, timeout: const Duration(seconds: 12));
      return device;
    } catch (firstError) {
      _emitLog(
        BleLogLevel.warn,
        'Direct connect failed ($firstError); running brief discovery scan fallback...',
      );
      try {
        await startScan(timeout: const Duration(seconds: 4));
      } catch (_) {}

      final refreshed = _findMatchingDiscoveredDevice(device) ?? device;
      final retryId = _canonicalId(refreshed.deviceId);
      await _transport.connect(retryId, timeout: const Duration(seconds: 15));
      return refreshed;
    }
  }

  DiscoveredSpeaker? _findMatchingDiscoveredDevice(DiscoveredSpeaker target) {
    final targetId = _canonicalId(target.deviceId);
    final targetClassic = target.classicBtMac?.toUpperCase();
    for (final candidate in _scanner.discoveredDevices) {
      if (_canonicalId(candidate.deviceId) == targetId) return candidate;
      if (targetClassic != null &&
          candidate.classicBtMac?.toUpperCase() == targetClassic) {
        return candidate;
      }
    }
    if (target.matchedModelId != null) {
      for (final candidate in _scanner.discoveredDevices) {
        if (candidate.matchedModelId == target.matchedModelId) {
          return candidate;
        }
      }
    }
    return null;
  }

  void _configureProtocolFromModel(SpeakerModelSpec? model) {
    final versionNum = model?.protocolVersion ?? 2;
    final encMethod = model?.encryptionMethod ?? EdifierFrameCodec.encryptionNone;

    _protocolVersion = versionNum == 1
        ? EdifierProtocolVersion.v1
        : EdifierProtocolVersion.v2;
    _encryptionMethod = encMethod;
    if (model != null) {
      if (model.inputSourceGroupIndex > 0) {
        _inputSourceGroupIndex = model.inputSourceGroupIndex;
      }
      if (model.eqGroupIndex > 0) {
        _eqGroupIndex = model.eqGroupIndex;
      }
    }

    _reassembler
      ..version = _protocolVersion
      ..encryptionMethod = _encryptionMethod
      ..reset();
  }

  @override
  Future<void> disconnect() async {
    if (_disposed) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final preserved = _syncKnownDevice(
      advertisedName: _state.deviceName,
      classicBtMac: _state.classicBtMac,
      matchedModelId: _state.model?.id,
      serviceUuid: _gatt?.serviceUuid,
      rssi: _state.rssi,
      updateActive: false,
      updateLastKnown: true,
      emit: false,
    );
    await _teardownCurrentLink(intentional: true, emitDisconnectedState: true);
    if (preserved != null) {
      _syncKnownDevice(
        base: preserved,
        updateActive: false,
        updateLastKnown: true,
        emit: true,
      );
    }
  }

  @override
  Future<void> releaseConnection() async {
    if (_disposed) return;
    _releasedByUser = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _cancelAudioDecodingRetry();
    _audioDecodingReceived = false;
    _volumeCoalescer.cancel();
    _customEqCoalescer.cancel();
    _motionLightCoalescer.cancel();
    _promptToneVolumeCoalescer.cancel();

    _emitState(_state.copyWith(connectionStatus: BleConnectionStatus.releasing));
    _emitLog(
      BleLogLevel.info,
      'Releasing BLE GATT link so phone Edifier Connect can reconnect immediately...',
    );

    // Preserve enriched last-known speaker snapshot before releasing link so the
    // sidebar keeps the speaker ready for 1-click reconnect instead of going empty.
    final preserved = _syncKnownDevice(
      advertisedName: _state.deviceName,
      classicBtMac: _state.classicBtMac,
      matchedModelId: _state.model?.id,
      serviceUuid: _gatt?.serviceUuid,
      rssi: _state.rssi,
      updateActive: false,
      updateLastKnown: true,
      emit: false,
    );

    await _teardownCurrentLink(
      intentional: true,
      emitDisconnectedState: false,
      settleBeforeDisconnect: true,
    );

    if (preserved != null) {
      _syncKnownDevice(
        base: preserved,
        updateActive: false,
        updateLastKnown: true,
        emit: true,
      );
    }

    _emitLog(
      BleLogLevel.info,
      'BLE link released cleanly (auto-reconnect paused). Speaker is now advertising.',
    );
    _emitState(
      _state.copyWith(
        connectionStatus: BleConnectionStatus.disconnected,
        device: preserved ?? _state.device,
        clearAudioDecodingCode: true,
        clearError: true,
      ),
    );
  }

  @override
  Future<void> reconnect() async {
    if (_disposed) return;
    final target = _lastConnectedDevice ??
        (_scanner.discoveredDevices.isNotEmpty
            ? _scanner.discoveredDevices.first
            : null);
    if (target == null) {
      _emitLog(BleLogLevel.warn, 'No previous speaker to reconnect; starting scan...');
      await startScan();
      return;
    }

    _releasedByUser = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _emitState(_state.copyWith(connectionStatus: BleConnectionStatus.reconnecting));
    await connect(target);
  }

  Future<void> _teardownCurrentLink({
    required bool intentional,
    required bool emitDisconnectedState,
    bool settleBeforeDisconnect = false,
  }) async {
    _intentionalDisconnect = intentional;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _cancelAudioDecodingRetry();
    _audioDecodingReceived = false;
    _volumeCoalescer.cancel();
    _customEqCoalescer.cancel();
    _motionLightCoalescer.cancel();
    _promptToneVolumeCoalescer.cancel();
    _cancelPendingResponse(StateError('BLE link closed'));

    final device = _activeDevice;
    final gatt = _gatt;
    _activeDevice = null;
    _gatt = null;
    _d8Caps = null;
    _smartLightMeta = null;
    _promptToneMeta = null;
    _hdAudioMeta = null;
    _lastTransmittedVolume = null;
    _lastTransmittedPromptToneLevel = null;
    _reassembler.reset();

    await _notifySub?.cancel();
    _notifySub = null;
    await _connectionSub?.cancel();
    _connectionSub = null;

    if (device != null) {
      final canonicalId = _canonicalId(device.deviceId);
      if (gatt != null) {
        try {
          await _transport.unsubscribe(
            canonicalId,
            gatt.serviceUuid,
            gatt.notifyCharacteristicUuid,
            timeout: const Duration(seconds: 2),
          );
        } catch (e) {
          _emitLog(BleLogLevel.warn, 'CCCD unsubscribe skipped/failed: $e');
        }
        if (settleBeforeDisconnect && releaseSettleDelay > Duration.zero) {
          await Future<void>.delayed(releaseSettleDelay);
        }
      }

      try {
        await _transport.disconnect(
          canonicalId,
          timeout: const Duration(seconds: 5),
        );
      } catch (e) {
        _emitLog(BleLogLevel.warn, 'BLE disconnect warning: $e');
      }

      if (emitDisconnectedState) {
        _emitLog(
          BleLogLevel.info,
          'Disconnected from ${_state.model?.shortName ?? device.advertisedName}',
        );
      }
    }

    if (emitDisconnectedState && !_disposed) {
      _emitState(
        _state.copyWith(
          connectionStatus: BleConnectionStatus.disconnected,
          clearAudioDecodingCode: true,
          clearError: true,
        ),
      );
    }
  }

  void _onConnectionChange(BleConnectionEvent event) {
    if (_disposed) return;
    if (event.isConnected) return;
    if (_intentionalDisconnect) return;

    final device = _activeDevice;
    if (device == null) return;
    if (_canonicalId(device.deviceId) != _canonicalId(event.deviceId)) return;

    _emitLog(
      BleLogLevel.warn,
      'Unexpected BLE disconnect${event.error != null ? ' (${event.error})' : ''}',
    );

    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _cancelAudioDecodingRetry();
    _audioDecodingReceived = false;
    _volumeCoalescer.cancel();
    _customEqCoalescer.cancel();
    _motionLightCoalescer.cancel();
    _promptToneVolumeCoalescer.cancel();
    _cancelPendingResponse(StateError('BLE connection lost'));
    _activeDevice = null;
    _gatt = null;
    _d8Caps = null;
    _smartLightMeta = null;
    _promptToneMeta = null;
    _hdAudioMeta = null;
    _lastTransmittedVolume = null;
    _lastTransmittedPromptToneLevel = null;
    _reassembler.reset();
    unawaited(_notifySub?.cancel());
    _notifySub = null;
    unawaited(_connectionSub?.cancel());
    _connectionSub = null;

    if (_autoReconnectEnabled && !_releasedByUser && _lastConnectedDevice != null) {
      _emitState(_state.copyWith(clearAudioDecodingCode: true));
      _scheduleAutoReconnect();
    } else {
      _emitState(
        _state.copyWith(
          connectionStatus: BleConnectionStatus.disconnected,
          clearAudioDecodingCode: true,
          errorMessage: event.error,
        ),
      );
    }
  }

  void _scheduleAutoReconnect() {
    if (_disposed || _releasedByUser || !_autoReconnectEnabled) return;
    final target = _lastConnectedDevice;
    if (target == null) return;

    final idx = _reconnectAttempts.clamp(0, reconnectBackoffDelays.length - 1);
    final delay = reconnectBackoffDelays[idx];
    _reconnectAttempts++;

    _emitLog(
      BleLogLevel.info,
      'Auto-reconnect attempt #$_reconnectAttempts scheduled in ${delay.inSeconds}s...',
    );
    _emitState(_state.copyWith(connectionStatus: BleConnectionStatus.reconnecting));

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () async {
      if (_disposed || _releasedByUser || !_autoReconnectEnabled) return;
      if (_state.isConnected) return;
      try {
        await connect(target);
      } catch (_) {
        if (!_disposed && !_releasedByUser && _autoReconnectEnabled && !_state.isConnected) {
          _scheduleAutoReconnect();
        }
      }
    });
  }

  // =========================================================================
  // Startup Sync, State Refresh & Keep-Alive Heartbeat
  // =========================================================================

  Future<void> _performInitialSync() async {
    if (!_state.isConnected) return;

    // 1. Capabilities bitmap (0xD8) — drives EQ group & dynamic capability gating
    await _sendCommand(
      EdifierCommands.queryCapabilities(
        version: _protocolVersion,
        encryptionMethod: _encryptionMethod,
      ),
      description: 'Query capabilities (0xD8)',
      timeout: commandTimeout,
    );

    // 2. Identity metadata
    if (_d8Caps == null || _d8Caps!.supportsBtNameQuery) {
      await _sendCommand(
        EdifierCommands.queryBtName(
          version: _protocolVersion,
          encryptionMethod: _encryptionMethod,
        ),
        description: 'Query device name (0xC9)',
        timeout: optionalProbeTimeout,
      );
    }
    if (_d8Caps == null || _d8Caps!.supportsFirmwareQuery) {
      await _sendCommand(
        EdifierCommands.queryFirmwareVersion(
          version: _protocolVersion,
          encryptionMethod: _encryptionMethod,
        ),
        description: 'Query firmware version (0xC6)',
        timeout: optionalProbeTimeout,
      );
    }
    await _sendCommand(
      EdifierCommands.queryClassicMac(
        version: _protocolVersion,
        encryptionMethod: _encryptionMethod,
      ),
      description: 'Query Classic BT MAC (0xC8)',
      timeout: optionalProbeTimeout,
    );

    // 3. Core audio controls: Volume, Input Source, EQ Preset, Custom EQ
    await _refreshCoreControls();

    // 4. Capability-gated extended settings (includes 0x68 Hi-Res audio decoding with retry)
    await _refreshExtendedSettings(startAudioDecodingRetry: true);

    // 5. Opportunistic RSSI query (macOS CoreBluetooth; gracefully null on Windows)
    await _pollConnectedRssi();
  }

  Future<void> _refreshCoreControls() async {
    if (!_state.isConnected) return;

    if (_d8Caps == null || _d8Caps!.supportsVolume) {
      await _sendCommand(
        EdifierCommands.queryVolume(
          version: _protocolVersion,
          encryptionMethod: _encryptionMethod,
        ),
        description: 'Query volume (0x66)',
        timeout: commandTimeout,
      );
    }

    if (_d8Caps == null || _d8Caps!.supportsInputSource) {
      await _sendCommand(
        EdifierCommands.queryInputSource(
          version: _protocolVersion,
          encryptionMethod: _encryptionMethod,
        ),
        description: 'Query input source (0x61)',
        timeout: commandTimeout,
      );
    }

    await _sendCommand(
      EdifierCommands.queryEqPreset(
        version: _protocolVersion,
        encryptionMethod: _encryptionMethod,
      ),
      description: 'Query EQ preset (0xD5)',
      timeout: commandTimeout,
    );

    final supportedEq =
        EdifierCommands.eqPresetGroups[_eqGroupIndex] ?? const <EqPresetId>[];
    if (supportedEq.isEmpty || supportedEq.contains(EqPresetId.custom)) {
      await _sendCommand(
        EdifierCommands.queryCustomEq(
          version: _protocolVersion,
          encryptionMethod: _encryptionMethod,
        ),
        description: 'Query custom EQ (0x43)',
        timeout: optionalProbeTimeout,
      );
    }
  }

  bool get _shouldQueryAudioDecoding {
    if (_d8Caps == null) return true;
    if (_d8Caps!.supportsHiRes || _d8Caps!.supportsLineHiRes) return true;
    final model = _state.model;
    if (model == null) return false;
    if (model.capabilities.supportsHiResBadge ||
        model.capabilities.supportsLineHiResStatic) {
      return true;
    }
    return model.inputHiResMeta[_state.inputSource]?.hiRes ?? false;
  }

  void _cancelAudioDecodingRetry() {
    _audioDecodingRetryTimer?.cancel();
    _audioDecodingRetryTimer = null;
    _audioDecodingRetriesRemaining = 0;
  }

  Future<void> _queryAudioDecoding({
    bool resetCache = false,
    bool startRetryIfSilent = false,
  }) async {
    if (!_state.isConnected || _disposed || !_shouldQueryAudioDecoding) return;

    if (resetCache) {
      _audioDecodingReceived = false;
      _cancelAudioDecodingRetry();
      if (_state.audioDecodingCode != null) {
        _emitState(_state.copyWith(clearAudioDecodingCode: true));
      }
    }

    final rx = await _sendCommand(
      EdifierCommands.queryAudioDecoding(
        version: _protocolVersion,
        encryptionMethod: _encryptionMethod,
      ),
      description: 'Query audio decoding / Hi-Res status (0x68)',
      timeout: optionalProbeTimeout,
    );

    if (rx == null &&
        startRetryIfSilent &&
        !_audioDecodingReceived &&
        _state.isConnected &&
        !_disposed &&
        audioDecodingMaxRetries > 0) {
      _startAudioDecodingRetry();
    }
  }

  void _startAudioDecodingRetry() {
    _cancelAudioDecodingRetry();
    if (!_state.isConnected || _disposed || _audioDecodingReceived) return;
    _audioDecodingRetriesRemaining = audioDecodingMaxRetries;
    _scheduleNextAudioDecodingRetry();
  }

  void _scheduleNextAudioDecodingRetry() {
    if (_disposed ||
        !_state.isConnected ||
        _audioDecodingReceived ||
        _audioDecodingRetriesRemaining <= 0) {
      _cancelAudioDecodingRetry();
      return;
    }
    _audioDecodingRetryTimer?.cancel();
    _audioDecodingRetryTimer = Timer(audioDecodingRetryInterval, () async {
      if (_disposed || !_state.isConnected || _audioDecodingReceived) {
        _cancelAudioDecodingRetry();
        return;
      }
      _audioDecodingRetriesRemaining--;
      final rx = await _sendCommand(
        EdifierCommands.queryAudioDecoding(
          version: _protocolVersion,
          encryptionMethod: _encryptionMethod,
        ),
        description: 'Retry audio decoding / Hi-Res status (0x68)',
        timeout: optionalProbeTimeout,
      );
      if (rx == null &&
          !_audioDecodingReceived &&
          _state.isConnected &&
          !_disposed &&
          _audioDecodingRetriesRemaining > 0) {
        _scheduleNextAudioDecodingRetry();
      } else {
        _cancelAudioDecodingRetry();
      }
    });
  }

  Future<void> _refreshExtendedSettings({
    bool startAudioDecodingRetry = false,
  }) async {
    if (!_state.isConnected) return;

    if (_shouldQueryAudioDecoding) {
      await _queryAudioDecoding(startRetryIfSilent: startAudioDecodingRetry);
    }

    if (_d8Caps == null || _d8Caps!.supportsSmartLight) {
      await _sendCommand(
        EdifierCommands.querySmartLight(
          version: _protocolVersion,
          encryptionMethod: _encryptionMethod,
        ),
        description: 'Query smart light (0x84)',
        timeout: optionalProbeTimeout,
      );
    }

    if (_d8Caps == null || _d8Caps!.supportsPromptTone) {
      await _sendCommand(
        EdifierCommands.queryPromptTone(
          version: _protocolVersion,
          encryptionMethod: _encryptionMethod,
        ),
        description: 'Query prompt tone (0x86)',
        timeout: optionalProbeTimeout,
      );
    } else if (_d8Caps!.supportsLegacyPromptTone) {
      await _sendCommand(
        EdifierCommands.queryLegacyPromptTone(
          version: _protocolVersion,
          encryptionMethod: _encryptionMethod,
        ),
        description: 'Query legacy prompt tone (0xF9)',
        timeout: optionalProbeTimeout,
      );
    }

    if (_d8Caps?.supportsPromptToneVolume == true) {
      await _sendCommand(
        EdifierCommands.queryPromptToneVolume(
          version: _protocolVersion,
          encryptionMethod: _encryptionMethod,
        ),
        description: 'Query prompt tone volume (0x05)',
        timeout: optionalProbeTimeout,
      );
    }

    if (_d8Caps == null || _d8Caps!.supportsHdAudioCodec) {
      await _sendCommand(
        EdifierCommands.queryHdAudioCodec(
          version: _protocolVersion,
          encryptionMethod: _encryptionMethod,
        ),
        description: 'Query HD audio codec / LDAC (0x91)',
        timeout: optionalProbeTimeout,
      );
    }

    if (_d8Caps?.supportsSleepTimerUi == true) {
      await _sendCommand(
        EdifierCommands.querySleepTimer(
          version: _protocolVersion,
          encryptionMethod: _encryptionMethod,
        ),
        description: 'Query sleep timer (0xD3)',
        timeout: optionalProbeTimeout,
      );
    }

    if (_d8Caps?.supportsNoAudioAutoOff == true) {
      await _sendCommand(
        EdifierCommands.queryNoAudioAutoOff(
          version: _protocolVersion,
          encryptionMethod: _encryptionMethod,
        ),
        description: 'Query no-audio auto power-off (0xD7)',
        timeout: optionalProbeTimeout,
      );
    } else if (_d8Caps?.supportsEnergySaving == true) {
      await _sendCommand(
        EdifierCommands.queryEnergySaving(
          version: _protocolVersion,
          encryptionMethod: _encryptionMethod,
        ),
        description: 'Query energy saving mode (0xB1)',
        timeout: optionalProbeTimeout,
      );
    }

    if (_d8Caps == null || _d8Caps!.supportsDisconnectA2dp) {
      await _sendCommand(
        EdifierCommands.queryA2dpState(
          version: _protocolVersion,
          encryptionMethod: _encryptionMethod,
        ),
        description: 'Query A2DP state (0xC3)',
        timeout: optionalProbeTimeout,
      );
    }

    if (_d8Caps?.supportsAudioChannel == true) {
      await _sendCommand(
        EdifierCommands.queryAudioChannel(
          version: _protocolVersion,
          encryptionMethod: _encryptionMethod,
        ),
        description: 'Query audio channel (0xBB)',
        timeout: optionalProbeTimeout,
      );
    }
  }

  @override
  Future<void> refreshState() async {
    if (!_state.isConnected || _disposed) return;
    await _refreshCoreControls();
    await _refreshExtendedSettings();
    await _pollConnectedRssi();
  }

  Future<void> _sendHeartbeat() async {
    if (!_state.isConnected || _disposed || _heartbeatInFlight) return;
    _heartbeatInFlight = true;
    try {
      final frame = EdifierCommands.queryVolume(
        version: _protocolVersion,
        encryptionMethod: _encryptionMethod,
      );
      final rx = await _sendCommand(
        frame,
        description: 'Keep-alive heartbeat (0x66)',
        logLevel: BleLogLevel.heartbeat,
        timeout: commandTimeout,
      );
      final rssi = await _pollConnectedRssi();
      final now = DateTime.now();
      if (rx != null) {
        _emitState(_state.copyWith(lastHeartbeatAt: now, rssi: rssi ?? _state.rssi));
      }
    } catch (e) {
      _emitLog(BleLogLevel.warn, 'Keep-alive heartbeat error: $e');
    } finally {
      _heartbeatInFlight = false;
    }
  }

  Future<int?> _pollConnectedRssi() async {
    final device = _activeDevice;
    if (device == null || !_state.isConnected) return null;
    final rssi = await _transport.readRssi(_canonicalId(device.deviceId));
    if (rssi != null && _state.isConnected) {
      final updatedDevice = _syncKnownDevice(
        rssi: rssi,
        updateActive: true,
        updateLastKnown: true,
        emit: true,
      );
      _emitState(_state.copyWith(device: updatedDevice ?? _state.device, rssi: rssi));
    }
    return rssi;
  }

  // =========================================================================
  // Control Commands (Capability-Gated & Coalesced)
  // =========================================================================

  @override
  Future<void> setVolume(int volume) async {
    if (!_state.isConnected) return;
    final clamped = volume.clamp(0, _state.maxVolume);
    if (clamped > 0) {
      _volumeBeforeMute = clamped;
    }
    // Optimistic state update for responsive UI dragging
    _emitState(
      _state.copyWith(
        volume: clamped,
        isMuted: clamped == 0 ? _state.isMuted : false,
      ),
    );
    await _volumeCoalescer.add(clamped);
  }

  Future<void> _transmitVolume(int clampedVolume) async {
    if (!_state.isConnected) return;
    if (_lastTransmittedVolume == clampedVolume) return;
    final frame = EdifierCommands.setVolume(
      clampedVolume,
      maxVolume: _state.maxVolume,
      version: _protocolVersion,
      encryptionMethod: _encryptionMethod,
    );
    final rx = await _sendCommand(
      frame,
      description: 'Set volume -> $clampedVolume/${_state.maxVolume} (0x67)',
      timeout: commandTimeout,
    );
    if (rx != null) {
      _lastTransmittedVolume = clampedVolume;
    }
  }

  @override
  Future<void> setMuted(bool muted) async {
    if (!_state.isConnected) return;
    // Live-verified: Edifier speakers have no dedicated hardware mute command;
    // software mute sends 0x67 [0] and restores _volumeBeforeMute on unmute.
    if (muted) {
      if (_state.volume > 0) {
        _volumeBeforeMute = _state.volume;
      }
      _emitState(_state.copyWith(volume: 0, isMuted: true));
      await _volumeCoalescer.add(0);
    } else {
      final restored = (_volumeBeforeMute != null && _volumeBeforeMute! > 0)
          ? _volumeBeforeMute!.clamp(1, _state.maxVolume)
          : (_state.maxVolume * 0.25).round().clamp(1, _state.maxVolume);
      _emitState(_state.copyWith(volume: restored, isMuted: false));
      await _volumeCoalescer.add(restored);
    }
  }

  @override
  Future<void> setInputSource(SpeakerInputSource source) async {
    if (!_state.isConnected) return;
    if (_d8Caps != null && !_d8Caps!.supportsInputSource) {
      _emitLog(BleLogLevel.warn, 'Input source switching unsupported by speaker');
      return;
    }
    final frame = EdifierCommands.setInputSource(
      groupIndex: _inputSourceGroupIndex,
      source: source,
      version: _protocolVersion,
      encryptionMethod: _encryptionMethod,
    );
    final rx = await _sendCommand(
      frame,
      description: 'Set input source -> ${source.code.toUpperCase()} (0x62)',
      timeout: commandTimeout,
    );
    if (rx != null) {
      _audioDecodingReceived = false;
      _cancelAudioDecodingRetry();
      _emitState(
        _state.copyWith(
          inputSource: source,
          clearAudioDecodingCode: true,
          lastSyncedAt: DateTime.now(),
        ),
      );
      // Immediately refresh 0x68 Audio Decoding so Hi-Res badge reflects the new input.
      await _queryAudioDecoding(startRetryIfSilent: true);
    }
  }

  @override
  Future<void> setEqPreset(EqPresetId preset) async {
    if (!_state.isConnected) return;
    final frame = EdifierCommands.setEqPreset(
      eqGroupIndex: _eqGroupIndex,
      preset: preset,
      version: _protocolVersion,
      encryptionMethod: _encryptionMethod,
    );
    final rx = await _sendCommand(
      frame,
      description: 'Set EQ preset -> ${preset.code} (0xC4)',
      timeout: commandTimeout,
    );
    if (rx != null) {
      _confirmedEqPreset = preset;
      _emitState(_state.copyWith(eqPreset: preset, lastSyncedAt: DateTime.now()));
    }
  }

  @override
  Future<void> setCustomEq(CustomEqProfile profile) async {
    if (!_state.isConnected) return;
    _emitState(
      _state.copyWith(
        eqPreset: EqPresetId.custom,
        customEq: profile,
      ),
    );
    await _customEqCoalescer.add(profile);
  }

  Future<void> _transmitCustomEq(CustomEqProfile profile) async {
    if (!_state.isConnected) return;

    // Ensure speaker hardware is in Custom/DIY EQ mode if not already confirmed
    if (_confirmedEqPreset != EqPresetId.custom) {
      await setEqPreset(EqPresetId.custom);
    }

    final meta = _customEqMeta;
    final groupIndex = meta?.groupIndex ?? 2;
    final minDb = meta?.minGainDb ?? -3.0;
    final maxDb = meta?.maxGainDb ?? 3.0;
    final stepDb = meta?.stepDb ?? 0.5;
    final prev = _lastTransmittedCustomEq;

    // Determine which bands changed to avoid sending redundant frames on drag
    final changedBands = <EqBand>[];
    for (var i = 0; i < profile.bands.length; i++) {
      final band = profile.bands[i];
      final oldBand =
          (prev != null && i < prev.bands.length) ? prev.bands[i] : null;
      if (oldBand == null ||
          (band.gainDb - oldBand.gainDb).abs() >= 0.05 ||
          (band.frequencyHz - oldBand.frequencyHz).abs() >= 1.0 ||
          (band.qFactor - oldBand.qFactor).abs() >= 0.05) {
        changedBands.add(band);
      }
    }

    if (changedBands.isEmpty) return;

    for (final band in changedBands) {
      final filterMode =
          (meta != null && band.index < meta.filterModes.length)
              ? meta.filterModes[band.index]
              : 0;
      final frame = EdifierCommands.setCustomEqBand(
        band: band,
        groupIndex: groupIndex,
        minGainDb: minDb,
        maxGainDb: maxDb,
        stepDb: stepDb,
        filterMode: filterMode,
        eqSlotIndex: meta?.eqSlotIndex,
        version: _protocolVersion,
        encryptionMethod: _encryptionMethod,
      );
      await _sendCommand(
        frame,
        description:
            'Set custom EQ band ${band.index} (${band.frequencyLabel}Hz) -> '
            '${band.gainDb.toStringAsFixed(1)} dB (0x44)',
        timeout: commandTimeout,
      );
    }

    _lastTransmittedCustomEq = profile;
    _emitState(_state.copyWith(lastSyncedAt: DateTime.now()));
  }

  @override
  Future<void> setPromptToneEnabled(bool enabled) async {
    if (!_state.isConnected) return;
    if (_d8Caps == null || _d8Caps!.supportsPromptTone) {
      final groupIndex = _promptToneMeta?.groupIndex ?? 2;
      final frame = EdifierCommands.setPromptTone(
        groupIndex: groupIndex,
        enabled: enabled,
        version: _protocolVersion,
        encryptionMethod: _encryptionMethod,
      );
      final rx = await _sendCommand(
        frame,
        description: 'Set prompt tone -> ${enabled ? 'ON' : 'OFF'} (0x87)',
        timeout: commandTimeout,
      );
      if (rx != null) {
        final rejected = rx.payload.length == 1 && rx.payload[0] == 0x00;
        if (!rejected) {
          _emitState(_state.copyWith(promptToneEnabled: enabled));
        }
        // Mirror Edifier Connect TipBeepAc: if 0x87 replied with a 1-byte status
        // ACK instead of full [group, enabled] echo, re-query 0x86 to confirm.
        if (rx.payload.length < 2) {
          await _sendCommand(
            EdifierCommands.queryPromptTone(
              version: _protocolVersion,
              encryptionMethod: _encryptionMethod,
            ),
            description: 'Confirm prompt tone (0x86)',
            timeout: optionalProbeTimeout,
          );
        }
      }
    } else if (_d8Caps!.supportsLegacyPromptTone) {
      final frame = EdifierCommands.setLegacyPromptTone(
        enabled,
        version: _protocolVersion,
        encryptionMethod: _encryptionMethod,
      );
      final rx = await _sendCommand(
        frame,
        description: 'Set legacy prompt tone -> ${enabled ? 'ON' : 'OFF'} (0xFA)',
        timeout: commandTimeout,
      );
      if (rx != null) {
        _emitState(_state.copyWith(promptToneEnabled: enabled));
      }
    }
  }

  @override
  Future<void> setPromptToneVolume(int volume) async {
    if (!_state.isConnected) return;
    if (_d8Caps != null && !_d8Caps!.supportsPromptToneVolume) {
      _emitLog(BleLogLevel.warn, 'Prompt tone volume unsupported by speaker');
      return;
    }
    final clamped = volume.clamp(0, 100);
    _emitState(_state.copyWith(promptToneVolume: clamped));
    await _promptToneVolumeCoalescer.add(clamped);
  }

  Future<void> _transmitPromptToneVolume(int clamped) async {
    if (!_state.isConnected) return;
    final level = ((clamped / 100.0) * 15.0).round().clamp(0, 15);
    if (_lastTransmittedPromptToneLevel == level) return;
    final frame = EdifierCommands.setPromptToneVolumePercent(
      clamped,
      version: _protocolVersion,
      encryptionMethod: _encryptionMethod,
    );
    final rx = await _sendCommand(
      frame,
      description: 'Set prompt tone volume -> $clamped% (lvl $level, 0x06)',
      timeout: commandTimeout,
    );
    if (rx != null) {
      _lastTransmittedPromptToneLevel = level;
    }
  }

  @override
  Future<void> setTouchLightEnabled(bool enabled) async {
    if (!_state.isConnected) return;
    if (_d8Caps != null && !_d8Caps!.supportsSmartLight) {
      _emitLog(BleLogLevel.warn, 'Smart light unsupported by speaker');
      return;
    }

    final meta = _smartLightMeta;
    final groupIndex = meta?.groupIndex ?? 0x03;

    if (groupIndex == 0x03) {
      // N300 Group 3 MotionSensorLightOption has NO binary On/Off switch;
      // callers must use setMotionSensorLight(durationIndex, distanceIndex).
      _emitLog(
        BleLogLevel.warn,
        'Group 3 motion-sensor panel has no binary power switch; use setMotionSensorLight',
      );
      return;
    }

    final frame = EdifierCommands.setSmartLight(
      groupIndex: groupIndex,
      param1: enabled ? 1 : 0,
      version: _protocolVersion,
      encryptionMethod: _encryptionMethod,
    );
    final rx = await _sendCommand(
      frame,
      description: 'Set smart light -> ${enabled ? 'ON' : 'OFF'} (0x85)',
      timeout: commandTimeout,
    );
    if (rx != null) {
      _emitState(_state.copyWith(touchLightEnabled: enabled));
    }
  }

  /// Sets N300/M60 Group 3 motion-sensor capacitive touch panel parameters (`0x85`):
  /// - [durationIndex]: `0=5s, 1=10s, 2=20s, 3=AlwaysOn`
  /// - [distanceIndex]: `0=Far, 1=Normal, 2=Near`
  ///
  /// Deduplicated against current hardware state and coalesced so rapid taps
  /// can never flood `0x85` or trigger repetitive speaker LED flashes.
  @override
  Future<void> setMotionSensorLight({
    required int durationIndex,
    required int distanceIndex,
  }) async {
    if (!_state.isConnected) return;
    if (_d8Caps != null && !_d8Caps!.supportsSmartLight) {
      _emitLog(BleLogLevel.warn, 'Motion sensor light unsupported by speaker');
      return;
    }
    final dur = durationIndex.clamp(0, 3);
    final dist = distanceIndex.clamp(0, 2);

    if (_smartLightMeta?.groupIndex == 0x03 &&
        _smartLightMeta?.motionDurationIndex == dur &&
        _smartLightMeta?.motionDistanceIndex == dist &&
        _state.motionLightDurationIndex == dur &&
        _state.motionLightDistanceIndex == dist) {
      return;
    }

    _emitState(
      _state.copyWith(
        motionLightDurationIndex: dur,
        motionLightDistanceIndex: dist,
      ),
    );
    await _motionLightCoalescer.add((dur, dist));
  }

  Future<void> _transmitMotionSensorLight((int, int) target) async {
    if (!_state.isConnected) return;
    final (dur, dist) = target;
    if (_smartLightMeta?.groupIndex == 0x03 &&
        _smartLightMeta?.motionDurationIndex == dur &&
        _smartLightMeta?.motionDistanceIndex == dist) {
      return;
    }

    final frame = EdifierCommands.setSmartLight(
      groupIndex: 0x03,
      param1: dur,
      param2: dist,
      version: _protocolVersion,
      encryptionMethod: _encryptionMethod,
    );
    final rx = await _sendCommand(
      frame,
      description: 'Set motion sensor light dur=$dur dist=$dist (0x85)',
      timeout: commandTimeout,
    );
    if (rx != null) {
      final rejected = rx.payload.length == 1 && rx.payload[0] == 0x00;
      if (rejected) {
        await _sendCommand(
          EdifierCommands.querySmartLight(
            version: _protocolVersion,
            encryptionMethod: _encryptionMethod,
          ),
          description: 'Re-sync motion sensor light after NACK (0x84)',
          timeout: optionalProbeTimeout,
        );
      } else {
        final parsed = EdifierCommands.parseSmartLight(
          rx.payload.length >= 3 ? rx.payload : <int>[0x03, dur, dist],
        );
        if (parsed != null) {
          _applySmartLight(parsed);
        }
      }
    }
  }

  /// Sets HD Audio Codec / LDAC sample rate (`0x92`, Group 15: `0=Off, 1=48kHz, 2=96kHz`).
  @override
  Future<void> setLdacMode(int stateIndex) async {
    if (!_state.isConnected) return;
    if (_d8Caps != null && !_d8Caps!.supportsHdAudioCodec) {
      _emitLog(BleLogLevel.warn, 'LDAC / HD Audio codec unsupported by speaker');
      return;
    }
    final clamped = stateIndex.clamp(0, 2);
    if (_state.ldacModeIndex == clamped && _hdAudioMeta?.stateIndex == clamped) {
      return;
    }
    final group = _hdAudioMeta?.groupIndex ?? 0x0F;
    final frame = EdifierCommands.setHdAudioCodec(
      groupIndex: group,
      stateIndex: clamped,
      version: _protocolVersion,
      encryptionMethod: _encryptionMethod,
    );
    final rx = await _sendCommand(
      frame,
      description: 'Set HD audio codec / LDAC -> $clamped (0x92)',
      timeout: commandTimeout,
    );
    if (rx != null) {
      final rejected = rx.payload.length == 1 && rx.payload[0] == 0x00;
      if (!rejected) {
        final hd = EdifierCommands.parseHdAudioCodec(
          rx.payload.length >= 2 ? rx.payload : <int>[group, clamped],
        );
        if (hd != null) {
          _hdAudioMeta = hd;
          _emitState(
            _state.copyWith(
              ldacModeIndex: hd.stateIndex,
              lastSyncedAt: DateTime.now(),
              rawExtra: _withRawExtra(<String, dynamic>{
                'ldacGroupIndex': hd.groupIndex,
                'ldacStateIndex': hd.stateIndex,
                'ldacLabel': hd.label,
              }),
            ),
          );
        }
        await _queryAudioDecoding();
      }
    }
  }

  @override
  Future<void> setAutoStandbyEnabled(bool enabled) async {
    if (!_state.isConnected) return;
    if (_d8Caps != null &&
        !_d8Caps!.supportsNoAudioAutoOff &&
        !_d8Caps!.supportsEnergySaving) {
      _emitLog(BleLogLevel.warn, 'Auto standby / energy saving unsupported by speaker');
      return;
    }
    if (_d8Caps?.supportsNoAudioAutoOff == true) {
      final frame = EdifierCommands.setNoAudioAutoOff(
        enabled,
        version: _protocolVersion,
        encryptionMethod: _encryptionMethod,
      );
      final rx = await _sendCommand(
        frame,
        description: 'Set no-audio auto power-off -> ${enabled ? 'ON' : 'OFF'} (0xD6)',
        timeout: commandTimeout,
      );
      if (rx != null) {
        _emitState(_state.copyWith(autoStandbyEnabled: enabled));
      }
    } else {
      final frame = EdifierCommands.setEnergySaving(
        enabled,
        version: _protocolVersion,
        encryptionMethod: _encryptionMethod,
      );
      final rx = await _sendCommand(
        frame,
        description: 'Set energy saving -> ${enabled ? 'ON' : 'OFF'} (0xB2)',
        timeout: commandTimeout,
      );
      if (rx != null) {
        _emitState(_state.copyWith(autoStandbyEnabled: enabled));
      }
    }
  }

  @override
  Future<void> setSleepTimerMinutes(int minutes) async {
    if (!_state.isConnected) return;
    if (_d8Caps != null && !_d8Caps!.supportsSleepTimerUi) {
      _emitLog(BleLogLevel.warn, 'Sleep timer unsupported by speaker');
      return;
    }
    final clamped = minutes.clamp(0, 1440);
    final frame = EdifierCommands.setSleepTimerMinutes(
      clamped,
      version: _protocolVersion,
      encryptionMethod: _encryptionMethod,
    );
    final rx = await _sendCommand(
      frame,
      description: clamped <= 0
          ? 'Cancel sleep timer (0xD2)'
          : 'Set sleep timer -> ${clamped}m (0xD1)',
      timeout: commandTimeout,
    );
    if (rx != null) {
      _emitState(_state.copyWith(sleepTimerMinutes: clamped));
    }
  }

  @override
  Future<void> enterBluetoothPairing() async {
    if (!_state.isConnected) return;
    if (_d8Caps != null && !_d8Caps!.supportsEnterPairing) {
      _emitLog(BleLogLevel.warn, 'Enter Bluetooth pairing (0xCF) unsupported by speaker');
      return;
    }
    final frame = EdifierCommands.enterBluetoothPairing(
      version: _protocolVersion,
      encryptionMethod: _encryptionMethod,
    );
    await _sendCommand(
      frame,
      description: 'Enter Bluetooth pairing mode (0xCF)',
      timeout: commandTimeout,
    );
  }

  @override
  Future<void> disconnectBluetoothAudio() async {
    if (!_state.isConnected) return;
    if (_d8Caps != null && !_d8Caps!.supportsDisconnectA2dp) {
      _emitLog(BleLogLevel.warn, 'Disconnect A2DP audio (0xCD) unsupported by speaker');
      return;
    }
    final frame = EdifierCommands.disconnectBluetoothAudio(
      version: _protocolVersion,
      encryptionMethod: _encryptionMethod,
    );
    await _sendCommand(
      frame,
      description: 'Disconnect active A2DP audio host (0xCD)',
      timeout: commandTimeout,
    );
  }

  @override
  Future<void> factoryReset() async {
    if (!_state.isConnected) return;
    if (_d8Caps != null && !_d8Caps!.supportsFactoryReset) {
      _emitLog(BleLogLevel.warn, 'Factory reset unsupported by speaker');
      return;
    }
    final frame = EdifierCommands.factoryReset(
      version: _protocolVersion,
      encryptionMethod: _encryptionMethod,
    );
    _emitLog(BleLogLevel.warn, 'Sending explicit user-confirmed factory reset (0x07)');
    await _sendCommand(
      frame,
      description: 'Factory reset (0x07)',
      timeout: commandTimeout,
    );
  }

  @override
  void configureKeepAlive({required bool enabled, required int intervalSeconds}) {
    _keepAliveEnabled = enabled;
    _keepAliveIntervalSeconds = intervalSeconds.clamp(5, 120);
    _restartHeartbeatTimer();
  }

  @override
  void configureAutoReconnect(bool enabled) {
    _autoReconnectEnabled = enabled;
    if (!enabled) {
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
    }
    _emitLog(
      BleLogLevel.info,
      'Auto-reconnect -> ${_autoReconnectEnabled ? 'ON' : 'OFF'}',
    );
  }

  @override
  void clearLogs() {
    _logs.clear();
  }

  void _restartHeartbeatTimer() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    if (!_keepAliveEnabled || !_state.isConnected || _disposed) return;
    _heartbeatTimer = Timer.periodic(
      Duration(seconds: _keepAliveIntervalSeconds),
      (_) => unawaited(_sendHeartbeat()),
    );
  }

  // =========================================================================
  // Low-Level Serialized TX & Frame Dispatch / Reassembly
  // =========================================================================

  Future<EdifierFrame?> _sendCommand(
    EdifierFrame frame, {
    required String description,
    BleLogLevel logLevel = BleLogLevel.tx,
    Duration? timeout,
  }) {
    final completer = Completer<EdifierFrame?>();

    _txQueue = _txQueue.then((_) async {
      if (_disposed || !_state.isConnected || _activeDevice == null || _gatt == null) {
        if (!completer.isCompleted) completer.complete(null);
        return;
      }

      final deviceId = _canonicalId(_activeDevice!.deviceId);
      final gatt = _gatt!;
      final effectiveTimeout = timeout ?? commandTimeout;

      final responseCompleter = Completer<EdifierFrame>();
      _pendingResponse = _PendingResponse(
        command: frame.command,
        appCode: frame.appCode,
        completer: responseCompleter,
      );

      _emitLog(logLevel, description, hexPayload: frame.hexString);

      try {
        final chunks = EdifierFrameCodec.chunkForMtu(
          frame.rawBytes,
          mtu: _negotiatedMtu,
        );
        for (final chunk in chunks) {
          await _transport.write(
            deviceId,
            gatt.serviceUuid,
            gatt.writeCharacteristicUuid,
            chunk,
            withoutResponse: gatt.writeWithoutResponse,
            timeout: const Duration(seconds: 4),
          );
        }

        final reply = await responseCompleter.future.timeout(effectiveTimeout);
        if (!completer.isCompleted) completer.complete(reply);
      } on TimeoutException {
        if (_pendingResponse?.completer == responseCompleter) {
          _pendingResponse = null;
        }
        if (!completer.isCompleted) completer.complete(null);
      } catch (e) {
        if (_pendingResponse?.completer == responseCompleter) {
          _pendingResponse = null;
        }
        _emitLog(BleLogLevel.warn, '$description write error: $e');
        if (!completer.isCompleted) completer.complete(null);
      }

      if (interCommandGap > Duration.zero && !_disposed) {
        await Future<void>.delayed(interCommandGap);
      }
    });

    return completer.future;
  }

  void _onRawNotificationChunk(Uint8List chunk) {
    if (_disposed || chunk.isEmpty) return;
    final frames = _reassembler.addChunk(chunk);
    for (final frame in frames) {
      _handleIncomingFrame(frame);
    }
  }

  void _handleIncomingFrame(EdifierFrame frame) {
    _emitLog(
      BleLogLevel.rx,
      'RX 0x${frame.command.toRadixString(16).toUpperCase().padLeft(2, '0')}'
      '${frame.isShortAck ? ' (short-ACK)' : ' (${frame.payload.length}B)'}',
      hexPayload: frame.hexString,
    );

    _applyParsedFrameToState(frame);

    final pending = _pendingResponse;
    if (pending != null &&
        pending.command == frame.command &&
        (_protocolVersion == EdifierProtocolVersion.v1 ||
            pending.appCode == frame.appCode)) {
      _pendingResponse = null;
      if (!pending.completer.isCompleted) {
        pending.completer.complete(frame);
      }
    }
  }

  void _applyParsedFrameToState(EdifierFrame frame) {
    final now = DateTime.now();
    if (frame.appCode == EdifierFrameCodec.appCodeExtended) {
      return;
    }

    switch (frame.command) {
      case EdifierCmd.capabilitiesQuery:
        final caps = EdifierCommands.parseCapabilities(frame.payload);
        _d8Caps = caps;
        if (caps.eqGroupIndex > 0) {
          _eqGroupIndex = caps.eqGroupIndex;
        }
        _mergeLiveCapabilitiesIntoModel(caps);
        _emitState(
          _state.copyWith(
            lastSyncedAt: now,
            rawExtra: _withRawExtra(<String, dynamic>{
              'd8Hex': EdifierFrameCodec.toHex(caps.rawBytes),
              'eqGroupIndex': caps.eqGroupIndex,
              'supportsHiRes': caps.supportsHiRes,
              'supportsLineHiRes': caps.supportsLineHiRes,
              'supportsLdac': caps.supportsHdAudioCodec,
            }),
          ),
        );

      case EdifierCmd.firmwareVersionQuery:
        final fw = EdifierCommands.parseFirmwareVersion(frame.payload);
        if (fw != null) {
          _emitState(_state.copyWith(firmwareVersion: 'v$fw', lastSyncedAt: now));
        }

      case EdifierCmd.classicMacQuery:
        final mac = EdifierCommands.parseClassicMac(frame.payload);
        if (mac != null) {
          final updatedDevice = _syncKnownDevice(
            classicBtMac: mac,
            updateActive: true,
            updateLastKnown: true,
            emit: true,
          );
          _emitState(
            _state.copyWith(
              device: updatedDevice ?? _state.device,
              classicBtMac: mac,
              lastSyncedAt: now,
            ),
          );
        }

      case EdifierCmd.btNameQuery:
        final name = EdifierCommands.parseBtName(frame.payload);
        if (name != null && name.isNotEmpty) {
          final updatedDevice = _syncKnownDevice(
            advertisedName: name,
            updateActive: true,
            updateLastKnown: true,
            emit: true,
          );
          _emitState(
            _state.copyWith(
              device: updatedDevice ?? _state.device,
              deviceName: name,
              lastSyncedAt: now,
            ),
          );
        }

      case EdifierCmd.volumeQuery:
        final vol = EdifierCommands.parseVolume(frame.payload);
        if (vol != null) {
          _lastTransmittedVolume = vol.currentVolume;
          if (vol.currentVolume > 0) {
            _volumeBeforeMute = vol.currentVolume;
          }
          _updateModelMaxVolume(vol.maxVolume);
          _emitState(
            _state.copyWith(
              maxVolume: vol.maxVolume,
              volume: vol.currentVolume,
              isMuted: vol.currentVolume == 0,
              lastSyncedAt: now,
            ),
          );
        }

      case EdifierCmd.inputSourceQuery:
        final input = EdifierCommands.parseInputSource(frame.payload);
        if (input != null) {
          final isUnsolicited = _pendingResponse == null ||
              _pendingResponse!.command != EdifierCmd.inputSourceQuery;
          final sourceChanged = _state.inputSource != input.source;
          _inputSourceGroupIndex = input.groupIndex;
          _updateModelSupportedInputs(input.supportedSources);
          if (isUnsolicited && sourceChanged) {
            _audioDecodingReceived = false;
            _cancelAudioDecodingRetry();
          }
          _emitState(
            _state.copyWith(
              inputSource: input.source,
              clearAudioDecodingCode: isUnsolicited && sourceChanged,
              lastSyncedAt: now,
              rawExtra: _withRawExtra(<String, dynamic>{
                'inputSourceGroupIndex': input.groupIndex,
              }),
            ),
          );
          if (isUnsolicited && sourceChanged) {
            unawaited(_queryAudioDecoding(startRetryIfSilent: true));
          }
        }

      case EdifierCmd.audioDecodingQuery:
        final decoding = EdifierCommands.parseAudioDecoding(frame.payload);
        if (decoding != null) {
          _audioDecodingReceived = true;
          _cancelAudioDecodingRetry();
          _emitState(
            _state.copyWith(
              audioDecodingCode: decoding.code,
              lastSyncedAt: now,
              rawExtra: _withRawExtra(<String, dynamic>{
                'audioDecodingCode': decoding.code,
                'audioDecodingLabel': decoding.label,
                'wirelessHiResActive': decoding.isWirelessHiResActive,
                'wiredHiResActive': decoding.isWiredHiResActive,
              }),
            ),
          );
        }

      case EdifierCmd.eqPresetQuery:
        final eq = EdifierCommands.parseEqPreset(
          frame.payload,
          eqGroupIndex: _eqGroupIndex,
        );
        if (eq != null) {
          _confirmedEqPreset = eq.preset;
          _updateModelSupportedEqPresets(eq.supportedPresets);
          _emitState(
            _state.copyWith(
              eqPreset: eq.preset,
              lastSyncedAt: now,
            ),
          );
        }

      case EdifierCmd.customEqQuery:
        final custom = EdifierCommands.parseCustomEq(frame.payload);
        if (custom != null) {
          _customEqMeta = custom;
          _lastTransmittedCustomEq = custom.profile;
          _updateModelCustomEqSpec(custom);
          _emitState(
            _state.copyWith(
              customEq: custom.profile,
              lastSyncedAt: now,
              rawExtra: _withRawExtra(<String, dynamic>{
                'customEqGroupIndex': custom.groupIndex,
                'customEqStepDb': custom.stepDb,
              }),
            ),
          );
        }

      case EdifierCmd.smartLightQuery:
      case EdifierCmd.smartLightSet:
        final light = EdifierCommands.parseSmartLight(frame.payload);
        if (light != null) {
          _applySmartLight(light);
        }

      case EdifierCmd.promptToneQuery:
      case EdifierCmd.promptToneSet:
        final pt = EdifierCommands.parsePromptTone(frame.payload);
        if (pt != null) {
          _promptToneMeta = pt;
          _emitState(
            _state.copyWith(
              promptToneEnabled: pt.enabled,
              lastSyncedAt: now,
            ),
          );
        }

      case EdifierCmd.legacyPromptToneQuery:
        final enabled = EdifierCommands.parseBoolFlag(frame.payload);
        if (enabled != null) {
          _emitState(_state.copyWith(promptToneEnabled: enabled, lastSyncedAt: now));
        }

      case EdifierCmd.promptToneVolumeQuery:
        final pct = EdifierCommands.parsePromptToneVolumePercent(frame.payload);
        if (pct != null) {
          _emitState(_state.copyWith(promptToneVolume: pct, lastSyncedAt: now));
        }

      case EdifierCmd.hdAudioCodecQuery:
      case EdifierCmd.hdAudioCodecSet:
        final hd = EdifierCommands.parseHdAudioCodec(frame.payload);
        if (hd != null) {
          _hdAudioMeta = hd;
          _emitState(
            _state.copyWith(
              ldacModeIndex: hd.stateIndex,
              lastSyncedAt: now,
              rawExtra: _withRawExtra(<String, dynamic>{
                'ldacGroupIndex': hd.groupIndex,
                'ldacStateIndex': hd.stateIndex,
                'ldacLabel': hd.label,
              }),
            ),
          );
        }

      case EdifierCmd.sleepTimerQuery:
        final mins = EdifierCommands.parseSleepTimerMinutes(frame.payload);
        if (mins != null) {
          _emitState(_state.copyWith(sleepTimerMinutes: mins, lastSyncedAt: now));
        }

      case EdifierCmd.energySavingQuery:
      case EdifierCmd.noAudioAutoOffQuery:
        final enabled = EdifierCommands.parseBoolFlag(frame.payload);
        if (enabled != null) {
          _emitState(_state.copyWith(autoStandbyEnabled: enabled, lastSyncedAt: now));
        }

      case EdifierCmd.a2dpStateQuery:
        if (frame.payload.isNotEmpty) {
          final rawA2dp = frame.payload[0] & 0xFF;
          final nextBtConnected = rawA2dp > 0 && rawA2dp != 0x03;
          final isUnsolicited = _pendingResponse == null ||
              _pendingResponse!.command != EdifierCmd.a2dpStateQuery;
          final btStateChanged = _state.btConnected != nextBtConnected;
          // 0 typically indicates idle/disconnected; non-zero indicates active/connected state
          _emitState(
            _state.copyWith(
              btConnected: nextBtConnected,
              lastSyncedAt: now,
              rawExtra: _withRawExtra(<String, dynamic>{'a2dpState': rawA2dp}),
            ),
          );
          if (isUnsolicited && btStateChanged) {
            unawaited(_queryAudioDecoding());
          }
        }

      case EdifierCmd.audioChannelQuery:
        final ch = EdifierCommands.parseAudioChannel(frame.payload);
        if (ch != null) {
          _audioChannelMeta = ch;
          _emitState(
            _state.copyWith(
              lastSyncedAt: now,
              rawExtra: _withRawExtra(<String, dynamic>{
                'audioChannelGroup': _audioChannelMeta!.groupIndex,
                'audioChannelIndex': _audioChannelMeta!.channelIndex,
              }),
            ),
          );
        }
    }
  }

  void _applySmartLight(SmartLightResponse light) {
    _smartLightMeta = light;
    final model = _state.model;
    final updatedModel = model != null
        ? _copyModelWith(
            model,
            capabilities: model.capabilities.copyWith(
              supportsMotionSensorLight: light.isMotionSensor,
              supportsTouchLight: !light.isMotionSensor,
            ),
          )
        : null;
    _emitState(
      _state.copyWith(
        model: updatedModel ?? _state.model,
        touchLightEnabled: light.isMotionSensor ? _state.touchLightEnabled : light.enabled,
        motionLightDurationIndex:
            light.motionDurationIndex ?? _state.motionLightDurationIndex,
        motionLightDistanceIndex:
            light.motionDistanceIndex ?? _state.motionLightDistanceIndex,
        lastSyncedAt: DateTime.now(),
        rawExtra: _withRawExtra(<String, dynamic>{
          'smartLightGroup': light.groupIndex,
          if (light.motionDurationIndex != null)
            'smartLightDurationIndex': light.motionDurationIndex,
          if (light.motionDistanceIndex != null)
            'smartLightDistanceIndex': light.motionDistanceIndex,
        }),
      ),
    );
  }

  void _mergeLiveCapabilitiesIntoModel(D8Capabilities caps) {
    final model = _state.model;
    if (model == null) return;
    final eqPresets = EdifierCommands.eqPresetGroups[caps.eqGroupIndex] ??
        model.supportedEqPresets;
    final isMotionGroup = _smartLightMeta != null
        ? _smartLightMeta!.isMotionSensor
        : model.capabilities.supportsMotionSensorLight;
    final nextCaps = model.capabilities.copyWith(
      supportsVolumeControl: caps.supportsVolume,
      supportsPromptTone: caps.supportsPromptTone || caps.supportsLegacyPromptTone,
      supportsPromptToneVolume: caps.supportsPromptToneVolume,
      supportsMotionSensorLight: caps.supportsSmartLight && isMotionGroup,
      supportsTouchLight: caps.supportsSmartLight && !isMotionGroup,
      supportsAmbientLight: caps.supportsAmbientLight,
      supportsAutoStandby: caps.supportsNoAudioAutoOff || caps.supportsEnergySaving,
      supportsEnergySaving: caps.supportsEnergySaving,
      supportsSleepTimer: caps.supportsSleepTimerUi,
      supportsDisconnectBluetoothAudio: caps.supportsDisconnectA2dp,
      supportsEnterBluetoothPairing: caps.supportsEnterPairing,
      supportsLdac: caps.supportsHdAudioCodec,
      supportsHiResBadge: caps.supportsHiRes,
      supportsLineHiResStatic: caps.supportsLineHiRes,
      hiResDynamicByC68:
          _inputSourceGroupIndex >= 15 || model.capabilities.hiResDynamicByC68,
      supportsPowerOnVolumeMemory: caps.supportsPowerOnVolMemory,
      supportsFactoryReset: caps.supportsFactoryReset,
      supportsFirmwareRead: caps.supportsFirmwareQuery,
      supportsCustomEq: eqPresets.contains(EqPresetId.custom),
    );
    _emitState(
      _state.copyWith(
        model: _copyModelWith(
          model,
          gattServiceUuid: _gatt?.serviceUuid ?? model.gattServiceUuid,
          notifyCharacteristicUuid:
              _gatt?.notifyCharacteristicUuid ?? model.notifyCharacteristicUuid,
          writeCharacteristicUuid:
              _gatt?.writeCharacteristicUuid ?? model.writeCharacteristicUuid,
          supportedEqPresets: eqPresets,
          eqGroupIndex: caps.eqGroupIndex > 0 ? caps.eqGroupIndex : model.eqGroupIndex,
          capabilities: nextCaps,
        ),
      ),
    );
  }

  void _updateModelMaxVolume(int maxVolume) {
    final model = _state.model;
    if (model == null || model.capabilities.maxVolume == maxVolume) return;
    _emitState(
      _state.copyWith(
        model: _copyModelWith(
          model,
          capabilities: model.capabilities.copyWith(maxVolume: maxVolume),
        ),
      ),
    );
  }

  void _updateModelSupportedInputs(List<SpeakerInputSource> inputs) {
    final model = _state.model;
    if (model == null || inputs.isEmpty) return;
    _emitState(
      _state.copyWith(
        model: _copyModelWith(
          model,
          supportedInputs: inputs,
          inputSourceGroupIndex: _inputSourceGroupIndex,
          capabilities: model.capabilities.copyWith(
            hiResDynamicByC68: _inputSourceGroupIndex >= 15,
          ),
        ),
      ),
    );
  }

  void _updateModelSupportedEqPresets(List<EqPresetId> presets) {
    final model = _state.model;
    if (model == null || presets.isEmpty) return;
    _emitState(
      _state.copyWith(
        model: _copyModelWith(
          model,
          supportedEqPresets: presets,
          eqGroupIndex: _eqGroupIndex,
        ),
      ),
    );
  }

  void _updateModelCustomEqSpec(CustomEqResponse custom) {
    final model = _state.model;
    if (model == null) return;
    final freqs = custom.profile.bands
        .map((b) => b.frequencyHz)
        .toList(growable: false);
    _emitState(
      _state.copyWith(
        model: _copyModelWith(
          model,
          customEqGroupIndex: custom.groupIndex,
          capabilities: model.capabilities.copyWith(
            supportsCustomEq: true,
            customEqBandCount: custom.profile.bands.length,
            customEqMinDb: custom.minGainDb,
            customEqMaxDb: custom.maxGainDb,
            customEqFrequencies: freqs,
            supportsParametricQ: custom.profile.isParametric,
          ),
        ),
      ),
    );
  }

  SpeakerModelSpec _copyModelWith(
    SpeakerModelSpec model, {
    String? gattServiceUuid,
    String? notifyCharacteristicUuid,
    String? writeCharacteristicUuid,
    List<SpeakerInputSource>? supportedInputs,
    List<EqPresetId>? supportedEqPresets,
    int? inputSourceGroupIndex,
    int? eqGroupIndex,
    int? customEqGroupIndex,
    SpeakerCapabilities? capabilities,
  }) {
    return SpeakerModelSpec(
      id: model.id,
      nameZh: model.nameZh,
      nameEn: model.nameEn,
      shortName: model.shortName,
      series: model.series,
      seriesZh: model.seriesZh,
      taglineZh: model.taglineZh,
      taglineEn: model.taglineEn,
      advertisedServiceUuids: model.advertisedServiceUuids,
      gattServiceUuid: gattServiceUuid ?? model.gattServiceUuid,
      notifyCharacteristicUuid:
          notifyCharacteristicUuid ?? model.notifyCharacteristicUuid,
      writeCharacteristicUuid:
          writeCharacteristicUuid ?? model.writeCharacteristicUuid,
      nameKeywords: model.nameKeywords,
      aliases: model.aliases,
      productIds: model.productIds,
      supportedInputs: supportedInputs ?? model.supportedInputs,
      supportedEqPresets: supportedEqPresets ?? model.supportedEqPresets,
      colorVariants: model.colorVariants,
      capabilities: capabilities ?? model.capabilities,
      protocolVersion: model.protocolVersion,
      encryptionMethod: model.encryptionMethod,
      inputSourceGroupIndex: inputSourceGroupIndex ?? model.inputSourceGroupIndex,
      inputProtocolValues: model.inputProtocolValues,
      inputHiResMeta: model.inputHiResMeta,
      eqGroupIndex: eqGroupIndex ?? model.eqGroupIndex,
      eqProtocolValues: model.eqProtocolValues,
      customEqGroupIndex: customEqGroupIndex ?? model.customEqGroupIndex,
      liveHardwareVerified: model.liveHardwareVerified,
      defaultImageUrl: model.defaultImageUrl,
    );
  }

  Map<String, dynamic> _withRawExtra(Map<String, dynamic> additions) {
    return Map<String, dynamic>.unmodifiable(<String, dynamic>{
      ..._state.rawExtra,
      ...additions,
    });
  }

  void _cancelPendingResponse(Object error) {
    final pending = _pendingResponse;
    _pendingResponse = null;
    if (pending != null && !pending.completer.isCompleted) {
      pending.completer.completeError(error);
    }
  }

  String _canonicalId(String deviceId) => _transport.canonicalDeviceId(deviceId);

  void _emitState(SpeakerDeviceState next) {
    _state = next;
    if (!_disposed && !_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  void _emitLog(
    BleLogLevel level,
    String message, {
    String? hexPayload,
    int? rssi,
  }) {
    final entry = BleLogEntry(
      timestamp: DateTime.now(),
      level: level,
      message: message,
      hexPayload: hexPayload,
      rssi: rssi,
    );
    _logs.add(entry);
    if (_logs.length > 300) {
      _logs.removeRange(0, _logs.length - 300);
    }
    if (!_disposed && !_logController.isClosed) {
      _logController.add(entry);
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _scanTimeoutTimer?.cancel();
    _heartbeatTimer?.cancel();
    _reconnectTimer?.cancel();
    _cancelAudioDecodingRetry();
    _volumeCoalescer.dispose();
    _customEqCoalescer.dispose();
    _motionLightCoalescer.dispose();
    _promptToneVolumeCoalescer.dispose();
    if (_isScanning) {
      await stopScan();
    }
    await _teardownCurrentLink(intentional: true, emitDisconnectedState: false);
    await _scanSub?.cancel();
    _scanSub = null;
    if (!_devicesController.isClosed) await _devicesController.close();
    if (!_stateController.isClosed) await _stateController.close();
    if (!_logController.isClosed) await _logController.close();
  }
}

class _PendingResponse {
  const _PendingResponse({
    required this.command,
    required this.appCode,
    required this.completer,
  });

  final int command;
  final int appCode;
  final Completer<EdifierFrame> completer;
}
