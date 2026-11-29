import 'dart:async';
import 'dart:math';

import 'catalog/catalog_repository.dart';
import 'models/ble_log_entry.dart';
import 'models/eq_models.dart';
import 'models/hires_badge_state.dart';
import 'models/speaker_model.dart';
import 'models/speaker_state.dart';

/// Core contract implemented by both the live `universal_ble` engine (`lib/ble/`)
/// and the offline [DemoEdifierBleService].
abstract class EdifierBleService {
  /// Whether this service is running simulated offline hardware.
  bool get isDemo;

  Stream<List<DiscoveredSpeaker>> get discoveredDevicesStream;
  List<DiscoveredSpeaker> get discoveredDevices;

  Stream<SpeakerDeviceState> get stateStream;
  SpeakerDeviceState get currentState;

  Stream<BleLogEntry> get logStream;
  List<BleLogEntry> get recentLogs;

  Future<void> initialize();

  Future<void> startScan({Duration timeout = const Duration(seconds: 10)});
  Future<void> stopScan();

  Future<void> connect(DiscoveredSpeaker device);
  Future<void> disconnect();

  /// 1-click "释放蓝牙 / Release BLE": unsubscribes notifications, closes GATT cleanly,
  /// and pauses auto-reconnect so a phone app can immediately take over the speaker.
  Future<void> releaseConnection();

  /// Reconnects to the last active speaker (resuming auto-reconnect if enabled).
  Future<void> reconnect();

  /// Actively queries all readable properties from the connected speaker.
  Future<void> refreshState();

  /// Sets raw hardware volume in `[minVolume, maxVolume]`.
  Future<void> setVolume(int volume);

  Future<void> setMuted(bool muted);
  Future<void> setInputSource(SpeakerInputSource source);
  Future<void> setEqPreset(EqPresetId preset);
  Future<void> setCustomEq(CustomEqProfile profile);

  Future<void> setPromptToneEnabled(bool enabled);
  Future<void> setPromptToneVolume(int volume);

  /// Sets binary touch light switch (only for models where `supportsTouchLight == true`).
  Future<void> setTouchLightEnabled(bool enabled);

  /// Sets Group 3 capacitive motion-sensor touch light (`0x85 [0x03, durationIndex, distanceIndex]`):
  /// - [durationIndex]: `0=5s, 1=10s, 2=20s, 3=AlwaysOn`
  /// - [distanceIndex]: `0=Far, 1=Normal, 2=Near`
  Future<void> setMotionSensorLight({
    required int durationIndex,
    required int distanceIndex,
  });

  /// Sets HD Audio LDAC codec mode (`0x92 [0x0F, stateIndex]`):
  /// `0=Off, 1=44.1/48kHz, 2=96kHz`.
  Future<void> setLdacMode(int stateIndex);

  Future<void> setAutoStandbyEnabled(bool enabled);
  Future<void> setSleepTimerMinutes(int minutes);

  Future<void> enterBluetoothPairing();
  Future<void> disconnectBluetoothAudio();
  Future<void> factoryReset();

  void configureKeepAlive({required bool enabled, required int intervalSeconds});
  void configureAutoReconnect(bool enabled);
  void clearLogs();

  Future<void> dispose();
}

/// Offline realistic Edifier BLE simulator supporting the curated studio lineup in [CatalogRepository].
/// Allows full UI exploration, EQ editing, Scene Presets, and Diagnostics without hardware.
class DemoEdifierBleService implements EdifierBleService {
  DemoEdifierBleService({
    required this._catalog,
    this.simulatedLatency = const Duration(milliseconds: 120),
  });

  final CatalogRepository _catalog;
  final Duration simulatedLatency;
  final Random _random = Random(42);

  final StreamController<List<DiscoveredSpeaker>> _devicesController =
      StreamController<List<DiscoveredSpeaker>>.broadcast();
  final StreamController<SpeakerDeviceState> _stateController =
      StreamController<SpeakerDeviceState>.broadcast();
  final StreamController<BleLogEntry> _logController =
      StreamController<BleLogEntry>.broadcast();

  final List<BleLogEntry> _logs = <BleLogEntry>[];
  List<DiscoveredSpeaker> _devices = const <DiscoveredSpeaker>[];
  SpeakerDeviceState _state = SpeakerDeviceState.disconnected();
  DiscoveredSpeaker? _lastConnectedDevice;

  Timer? _heartbeatTimer;
  bool _keepAliveEnabled = true;
  int _keepAliveIntervalSeconds = 20;
  bool _autoReconnectEnabled = true;
  bool _disposed = false;

  @override
  bool get isDemo => true;

  @override
  Stream<List<DiscoveredSpeaker>> get discoveredDevicesStream => _devicesController.stream;

  @override
  List<DiscoveredSpeaker> get discoveredDevices => _devices;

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
    await _catalog.load();
    _populateDemoDevices();
    _emitLog(
      BleLogLevel.info,
      'Demo BLE controller initialized (${_devices.length} virtual speakers ready)',
    );
  }

  void _populateDemoDevices() {
    final now = DateTime.now();
    final models = _catalog.featuredDemoModels;
    _devices = List<DiscoveredSpeaker>.generate(
      models.length,
      (index) {
        final model = models[index];
        final tail = (0x01 + index).toRadixString(16).padLeft(2, '0').toUpperCase();
        final mac = 'AA:BB:CC:DD:EE:$tail';
        final classicMac = 'AA:BB:CC:DD:FF:$tail';
        return DiscoveredSpeaker(
          deviceId: 'demo:${model.id}',
          advertisedName: 'EDIFIER ${model.shortName} (Demo)',
          rssi: -46 - index * 5,
          lastSeenAt: now,
          bleMac: mac,
          classicBtMac: classicMac,
          serviceUuids: model.advertisedServiceUuids,
          manufacturerData: {
            SpeakerModelSpec.edifierCompanyId: [
              0xAA,
              0xBB,
              0xCC,
              0xDD,
              0xFF,
              0x01 + index,
              0x02,
              0x00,
            ],
          },
          matchedModelId: model.id,
          isDemo: true,
        );
      },
      growable: false,
    );
    if (!_disposed) {
      _devicesController.add(_devices);
    }
  }

  @override
  Future<void> startScan({Duration timeout = const Duration(seconds: 10)}) async {
    _emitLog(BleLogLevel.info, 'Scanning for virtual Edifier BLE speakers...');
    if (!_state.isConnected) {
      _emitState(_state.copyWith(connectionStatus: BleConnectionStatus.scanning, clearError: true));
    }
    await _delay();
    _populateDemoDevices();
    _emitLog(BleLogLevel.info, 'Discovered ${_devices.length} demo speakers');
    if (!_state.isConnected) {
      _emitState(_state.copyWith(connectionStatus: BleConnectionStatus.disconnected));
    }
  }

  @override
  Future<void> stopScan() async {
    if (_state.connectionStatus == BleConnectionStatus.scanning) {
      _emitState(_state.copyWith(connectionStatus: BleConnectionStatus.disconnected));
    }
  }

  @override
  Future<void> connect(DiscoveredSpeaker device) async {
    _heartbeatTimer?.cancel();
    _lastConnectedDevice = device;
    final model = _catalog.byId(device.matchedModelId) ?? _catalog.allModels.first;
    _emitLog(BleLogLevel.info, 'Connecting to ${model.shortName} (${device.displayAddress})...');
    _emitState(
      _state.copyWith(
        connectionStatus: BleConnectionStatus.connecting,
        device: device,
        model: model,
        clearError: true,
      ),
    );
    await _delay();

    final caps = model.capabilities;
    final customEq = CustomEqProfile.flat(
      bandCount: caps.customEqBandCount,
      minGainDb: caps.customEqMinDb,
      maxGainDb: caps.customEqMaxDb,
      isParametric: caps.supportsParametricQ,
      frequencies: caps.customEqFrequencies,
    );

    final now = DateTime.now();
    final initialVol = (caps.maxVolume * 0.44).round().clamp(1, caps.maxVolume);
    _emitLog(
      BleLogLevel.tx,
      'Query device status & firmware (V2)',
      hexPayload: 'AA EC C6 00 00 5C',
    );
    _emitLog(
      BleLogLevel.rx,
      'Connected · ${model.shortName} FW 1.0.0 · USB · Vol $initialVol/${caps.maxVolume}',
      hexPayload: 'BB EC 66 00 02 10 07 24',
      rssi: device.rssi,
    );

    final initialSource = model.supportedInputs.contains(SpeakerInputSource.usb)
        ? SpeakerInputSource.usb
        : model.supportedInputs.first;
    final initialLdac = caps.supportsLdac ? 2 : null;
    final initialDecoding = _computeDemoDecodingCode(
      model: model,
      inputSource: initialSource,
      ldacModeIndex: initialLdac,
    );

    _emitState(
      SpeakerDeviceState(
        connectionStatus: BleConnectionStatus.connected,
        device: device,
        model: model,
        volume: initialVol,
        maxVolume: caps.maxVolume,
        isMuted: false,
        inputSource: initialSource,
        eqPreset: model.supportedEqPresets.first,
        customEq: customEq,
        firmwareVersion: '1.0.0',
        deviceName: 'EDIFIER ${model.shortName}',
        classicBtMac: device.classicBtMac,
        btConnected: false,
        promptToneEnabled: caps.supportsPromptTone ? true : null,
        promptToneVolume: caps.supportsPromptToneVolume ? 60 : null,
        touchLightEnabled: caps.supportsTouchLight ? true : null,
        motionLightDurationIndex: caps.supportsMotionSensorLight ? 1 : null,
        motionLightDistanceIndex: caps.supportsMotionSensorLight ? 1 : null,
        autoStandbyEnabled: caps.supportsAutoStandby ? true : null,
        sleepTimerMinutes: caps.supportsSleepTimer ? 0 : null,
        ldacModeIndex: initialLdac,
        audioDecodingCode: initialDecoding,
        powerOnVolumeMemory: caps.supportsPowerOnVolumeMemory ? true : null,
        rssi: device.rssi,
        lastSyncedAt: now,
        lastHeartbeatAt: now,
      ),
    );
    if (caps.supportsHiResBadge && initialDecoding != null) {
      final hexCode = initialDecoding.toRadixString(16).padLeft(2, '0').toUpperCase();
      _emitLog(
        BleLogLevel.rx,
        'Audio decoding (0x68) -> 0x$hexCode',
        hexPayload: 'BB EC 68 00 01 $hexCode',
      );
    }
    _restartHeartbeatTimer();
  }

  @override
  Future<void> disconnect() async {
    _heartbeatTimer?.cancel();
    _emitLog(BleLogLevel.info, 'Disconnected from ${_state.model?.shortName ?? 'speaker'}');
    _emitState(
      SpeakerDeviceState.disconnected().copyWith(
        device: _lastConnectedDevice,
        model: _state.model,
      ),
    );
  }

  @override
  Future<void> releaseConnection() async {
    _heartbeatTimer?.cancel();
    _emitState(_state.copyWith(connectionStatus: BleConnectionStatus.releasing));
    _emitLog(BleLogLevel.info, 'Releasing BLE GATT link so phone Edifier Connect can reconnect...');
    await _delay();
    _emitLog(BleLogLevel.info, 'BLE released cleanly. Speaker is now advertising.');
    _emitState(
      _state.copyWith(
        connectionStatus: BleConnectionStatus.disconnected,
        clearError: true,
      ),
    );
  }

  @override
  Future<void> reconnect() async {
    final target = _lastConnectedDevice ?? (_devices.isNotEmpty ? _devices.first : null);
    if (target == null) return;
    _emitState(_state.copyWith(connectionStatus: BleConnectionStatus.reconnecting));
    await connect(target);
  }

  @override
  Future<void> refreshState() async {
    if (!_state.isConnected) return;
    final jitter = _random.nextInt(5) - 2;
    final nextRssi = ((_state.rssi ?? -48) + jitter).clamp(-85, -35);
    final now = DateTime.now();
    _emitLog(
      BleLogLevel.heartbeat,
      'State refreshed (RSSI $nextRssi dBm)',
      hexPayload: 'AA EC 66 00 00 FC',
      rssi: nextRssi,
    );
    _emitState(_state.copyWith(rssi: nextRssi, lastSyncedAt: now, lastHeartbeatAt: now));
  }

  @override
  Future<void> setVolume(int volume) async {
    if (!_state.isConnected) return;
    final clamped = volume.clamp(0, _state.maxVolume);
    final hexVol = clamped.toRadixString(16).padLeft(2, '0').toUpperCase();
    _emitLog(
      BleLogLevel.tx,
      'Set volume -> $clamped/${_state.maxVolume}',
      hexPayload: 'AA EC 67 00 01 $hexVol',
    );
    _emitState(_state.copyWith(volume: clamped, isMuted: clamped == 0 ? _state.isMuted : false));
  }

  @override
  Future<void> setMuted(bool muted) async {
    if (!_state.isConnected) return;
    _emitLog(
      BleLogLevel.tx,
      muted ? 'Mute audio (software vol=0)' : 'Unmute audio',
      hexPayload: 'AA EC 67 00 01 ${muted ? '00' : '07'}',
    );
    _emitState(_state.copyWith(isMuted: muted));
  }

  @override
  Future<void> setInputSource(SpeakerInputSource source) async {
    if (!_state.isConnected) return;
    final val = _state.model?.inputProtocolValues[source] ?? 2;
    _emitLog(
      BleLogLevel.tx,
      'Switch input -> ${source.code.toUpperCase()}',
      hexPayload: 'AA EC 62 00 02 0F 0$val',
    );
    final nextCode = _computeDemoDecodingCode(
      model: _state.model,
      inputSource: source,
      ldacModeIndex: _state.ldacModeIndex,
    );
    _emitState(
      _state.copyWith(
        inputSource: source,
        audioDecodingCode: nextCode,
        clearAudioDecodingCode: nextCode == null,
        lastSyncedAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<void> setEqPreset(EqPresetId preset) async {
    if (!_state.isConnected) return;
    final val = _state.model?.eqProtocolValues[preset] ?? 0;
    _emitLog(
      BleLogLevel.tx,
      'Set EQ preset -> ${preset.code}',
      hexPayload: 'AA EC C4 00 01 0$val',
    );
    _emitState(_state.copyWith(eqPreset: preset, lastSyncedAt: DateTime.now()));
  }

  @override
  Future<void> setCustomEq(CustomEqProfile profile) async {
    if (!_state.isConnected) return;
    final summary = profile.bands.map((b) => b.gainDb.toStringAsFixed(1)).join(', ');
    _emitLog(BleLogLevel.tx, 'Update custom EQ [$summary dB]', hexPayload: 'AA EC 44 00 05 ...');
    _emitState(
      _state.copyWith(eqPreset: EqPresetId.custom, customEq: profile, lastSyncedAt: DateTime.now()),
    );
  }

  @override
  Future<void> setPromptToneEnabled(bool enabled) async {
    if (!_state.isConnected) return;
    _emitLog(
      BleLogLevel.tx,
      'Prompt tone -> ${enabled ? 'ON' : 'OFF'}',
      hexPayload: 'AA EC 87 00 03 02 01 ${enabled ? '01' : '00'}',
    );
    _emitState(_state.copyWith(promptToneEnabled: enabled));
  }

  @override
  Future<void> setPromptToneVolume(int volume) async {
    if (!_state.isConnected) return;
    final clamped = volume.clamp(0, 100);
    _emitLog(BleLogLevel.tx, 'Prompt tone volume -> $clamped%');
    _emitState(_state.copyWith(promptToneVolume: clamped));
  }

  @override
  Future<void> setTouchLightEnabled(bool enabled) async {
    if (!_state.isConnected) return;
    _emitLog(BleLogLevel.tx, 'Touch light switch -> ${enabled ? 'ON' : 'OFF'}');
    _emitState(_state.copyWith(touchLightEnabled: enabled));
  }

  @override
  Future<void> setMotionSensorLight({
    required int durationIndex,
    required int distanceIndex,
  }) async {
    if (!_state.isConnected) return;
    final dur = durationIndex.clamp(0, 3);
    final dist = distanceIndex.clamp(0, 2);
    if (_state.motionLightDurationIndex == dur && _state.motionLightDistanceIndex == dist) {
      return;
    }
    _emitLog(
      BleLogLevel.tx,
      'Motion sensor light -> dur=$dur, dist=$dist (0x85)',
      hexPayload: 'AA EC 85 00 03 03 0$dur 0$dist',
    );
    _emitState(
      _state.copyWith(
        motionLightDurationIndex: dur,
        motionLightDistanceIndex: dist,
        lastSyncedAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<void> setLdacMode(int stateIndex) async {
    if (!_state.isConnected) return;
    final mode = stateIndex.clamp(0, 2);
    if (_state.ldacModeIndex == mode) return;
    _emitLog(
      BleLogLevel.tx,
      'Set LDAC mode -> $mode (0x92)',
      hexPayload: 'AA EC 92 00 02 0F 0$mode',
    );
    final nextCode = _computeDemoDecodingCode(
      model: _state.model,
      inputSource: _state.inputSource,
      ldacModeIndex: mode,
    );
    _emitState(
      _state.copyWith(
        ldacModeIndex: mode,
        audioDecodingCode: nextCode,
        clearAudioDecodingCode: nextCode == null,
        lastSyncedAt: DateTime.now(),
      ),
    );
  }

  /// Realistic Demo Mode `0x68` audio decoding simulation:
  /// - Wired USB/AUX -> `0x05` (Wired Hi-Res Gold ON)
  /// - Bluetooth + LDAC ON (`1`/`2`) -> `0x04` (Wireless Hi-Res Gold ON)
  /// - Bluetooth + LDAC OFF (`0`) -> `0x00` (Wireless Hi-Res Gray OFF)
  int? _computeDemoDecodingCode({
    required SpeakerModelSpec? model,
    required SpeakerInputSource inputSource,
    required int? ldacModeIndex,
  }) {
    if (model == null) return null;
    final caps = model.capabilities;
    if (!caps.supportsHiResBadge && !caps.supportsLineHiResStatic) return null;
    if (inputSource == SpeakerInputSource.bluetooth) {
      return (ldacModeIndex ?? 0) > 0
          ? AudioDecodingStatus.wirelessHiRes
          : AudioDecodingStatus.inactive;
    }
    return AudioDecodingStatus.wiredHiRes;
  }

  @override
  Future<void> setAutoStandbyEnabled(bool enabled) async {
    if (!_state.isConnected) return;
    _emitLog(BleLogLevel.tx, 'Auto-standby -> ${enabled ? 'ON' : 'OFF'}');
    _emitState(_state.copyWith(autoStandbyEnabled: enabled));
  }

  @override
  Future<void> setSleepTimerMinutes(int minutes) async {
    if (!_state.isConnected) return;
    final clamped = minutes.clamp(0, 180);
    _emitLog(BleLogLevel.tx, 'Sleep timer -> ${clamped == 0 ? 'OFF' : '${clamped}m'}');
    _emitState(_state.copyWith(sleepTimerMinutes: clamped));
  }

  @override
  Future<void> enterBluetoothPairing() async {
    if (!_state.isConnected) return;
    _emitLog(BleLogLevel.tx, 'Bluetooth pairing mode triggered (Demo)');
    _emitState(_state.copyWith(inputSource: SpeakerInputSource.bluetooth, btConnected: false));
  }

  @override
  Future<void> disconnectBluetoothAudio() async {
    if (!_state.isConnected) return;
    _emitLog(BleLogLevel.tx, 'Disconnect active BT audio source (0xCD Demo)');
    _emitState(_state.copyWith(btConnected: false));
  }

  @override
  Future<void> factoryReset() async {
    if (!_state.isConnected) return;
    _emitLog(BleLogLevel.warn, 'Factory reset executed (Demo only — safe simulation)');
    final caps = _state.model?.capabilities;
    _emitState(
      _state.copyWith(
        volume: (_state.maxVolume * 0.35).round(),
        isMuted: false,
        eqPreset: EqPresetId.music,
        customEq: _state.customEq.resetFlat(),
        promptToneEnabled: caps?.supportsPromptTone == true ? true : null,
        motionLightDurationIndex: caps?.supportsMotionSensorLight == true ? 1 : null,
        motionLightDistanceIndex: caps?.supportsMotionSensorLight == true ? 1 : null,
      ),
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
    _emitLog(BleLogLevel.info, 'Auto-reconnect -> ${_autoReconnectEnabled ? 'ON' : 'OFF'}');
  }

  @override
  void clearLogs() {
    _logs.clear();
  }

  void _restartHeartbeatTimer() {
    _heartbeatTimer?.cancel();
    if (!_keepAliveEnabled || !_state.isConnected || _disposed) return;
    _heartbeatTimer = Timer.periodic(
      Duration(seconds: _keepAliveIntervalSeconds),
      (_) => refreshState(),
    );
  }

  Future<void> _delay() async {
    if (simulatedLatency > Duration.zero) {
      await Future<void>.delayed(simulatedLatency);
    }
  }

  void _emitState(SpeakerDeviceState next) {
    _state = next;
    if (!_disposed) {
      _stateController.add(next);
    }
  }

  void _emitLog(BleLogLevel level, String message, {String? hexPayload, int? rssi}) {
    final entry = BleLogEntry(
      timestamp: DateTime.now(),
      level: level,
      message: message,
      hexPayload: hexPayload,
      rssi: rssi,
    );
    _logs.add(entry);
    if (_logs.length > 250) {
      _logs.removeRange(0, _logs.length - 250);
    }
    if (!_disposed) {
      _logController.add(entry);
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    if (!_devicesController.isClosed) {
      await _devicesController.close();
    }
    if (!_stateController.isClosed) {
      await _stateController.close();
    }
    if (!_logController.isClosed) {
      await _logController.close();
    }
  }
}
