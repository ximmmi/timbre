import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../ble_interface.dart';
import '../cache/image_cache_service.dart';
import '../catalog/catalog_repository.dart';
import '../desktop/startup_service.dart';
import '../desktop/tray_service.dart';
import '../desktop/window_service.dart';
import '../i18n/app_strings.dart';
import '../models/app_settings.dart';
import '../models/ble_log_entry.dart';
import '../models/eq_models.dart';
import '../models/scene_preset.dart';
import '../models/speaker_model.dart';
import '../models/speaker_state.dart';
import '../storage/settings_store.dart';
import '../update/update_service.dart';

/// Factory signature used to instantiate the live `universal_ble` service from `lib/ble/`.
typedef LiveBleServiceFactory = EdifierBleService Function(CatalogRepository catalog);

enum AppNoticeSeverity { info, success, warning, error }

/// Ephemeral UI toast notification emitted by [AppController].
@immutable
class AppNotice {
  const AppNotice({
    required this.message,
    this.severity = AppNoticeSeverity.info,
  });

  final String message;
  final AppNoticeSeverity severity;
}

/// Top-level studio navigation sections.
enum StudioTab { console, eq, settings }

/// Unified application state controller wiring BLE service (Live vs Demo),
/// multi-model speaker catalog, scene presets, image cache, settings, and desktop tray/window.
class AppController extends ChangeNotifier {
  AppController({
    CatalogRepository? catalog,
    ImageCacheService? imageCache,
    SettingsStore? settingsStore,
    DesktopWindowService? windowService,
    DesktopTrayService? trayService,
    DesktopStartupService? startupService,
    UpdateService? updateService,
    LiveBleServiceFactory? liveBleServiceFactory,
    EdifierBleService? demoBleService,
    this.enableDesktopIntegration = true,
  })  : catalog = catalog ?? CatalogRepository(),
        imageCache = imageCache ?? ImageCacheService(),
        _settingsStore = settingsStore ?? SettingsStore(),
        windowService = windowService ?? DesktopWindowService(enabled: enableDesktopIntegration),
        trayService = trayService ?? DesktopTrayService(enabled: enableDesktopIntegration),
        startupService = startupService ?? DesktopStartupService(enabled: enableDesktopIntegration),
        updateService = updateService ?? UpdateService(),
        _liveBleFactory = liveBleServiceFactory,
        _injectedDemoService = demoBleService;

  final CatalogRepository catalog;
  final ImageCacheService imageCache;
  final SettingsStore _settingsStore;
  final DesktopWindowService windowService;
  final DesktopTrayService trayService;
  final DesktopStartupService startupService;
  final UpdateService updateService;
  final LiveBleServiceFactory? _liveBleFactory;
  final EdifierBleService? _injectedDemoService;
  final bool enableDesktopIntegration;

  EdifierBleService? _activeBle;
  StreamSubscription<List<DiscoveredSpeaker>>? _devicesSub;
  StreamSubscription<SpeakerDeviceState>? _stateSub;
  StreamSubscription<BleLogEntry>? _logSub;

  final StreamController<AppNotice> _noticeController =
      StreamController<AppNotice>.broadcast();

  AppSettings _settings = const AppSettings();
  UpdateState _updateState = const UpdateState();
  List<ScenePreset> _scenes = ScenePreset.defaults();
  List<DiscoveredSpeaker> _discoveredDevices = const <DiscoveredSpeaker>[];
  SpeakerDeviceState _deviceState = SpeakerDeviceState.disconnected();
  final List<BleLogEntry> _logs = <BleLogEntry>[];

  StudioTab _activeTab = StudioTab.console;
  String? _activeSceneId;
  bool _isScanning = false;
  bool _initialized = false;
  bool _disposed = false;
  int _imageCacheBytes = 0;

  // --- Public getters ---
  bool get isInitialized => _initialized;
  bool get hasLiveBleImplementation => _liveBleFactory != null;
  bool get isDemoMode => _activeBle?.isDemo ?? _settings.demoModeEnabled;
  AppSettings get settings => _settings;
  UpdateState get updateState => _updateState;
  bool get hasAvailableUpdate => _updateState.showBadge;
  AppStrings get strings => AppStrings.of(_settings.localePreference.languageCode);
  List<ScenePreset> get scenes => List<ScenePreset>.unmodifiable(_scenes);

  /// Unified device list for the sidebar.
  /// Guarantees that an actively connected (or connecting) speaker is ALWAYS visible at index 0
  /// even when the hardware stops BLE advertising while GATT-connected, and retains the last-known
  /// live speaker for 1-click reconnect when disconnected.
  List<DiscoveredSpeaker> get discoveredDevices => _buildVisibleDevices();

  /// Semantic alias for [discoveredDevices].
  List<DiscoveredSpeaker> get visibleDevices => _buildVisibleDevices();

  SpeakerDeviceState get deviceState => _deviceState;

  bool isDeviceConnected(DiscoveredSpeaker candidate) {
    if (!_deviceState.isConnected) return false;
    return _sameSpeaker(_deviceState.device, candidate);
  }

  bool isDeviceConnecting(DiscoveredSpeaker candidate) {
    if (_deviceState.connectionStatus != BleConnectionStatus.connecting &&
        _deviceState.connectionStatus != BleConnectionStatus.reconnecting) {
      return false;
    }
    return _sameSpeaker(_deviceState.device, candidate);
  }

  bool _sameSpeaker(DiscoveredSpeaker? a, DiscoveredSpeaker? b) {
    if (a == null || b == null) return false;
    if (a.deviceId.trim().toUpperCase() == b.deviceId.trim().toUpperCase()) {
      return true;
    }
    final macA = a.classicBtMac?.trim().toUpperCase();
    final macB = b.classicBtMac?.trim().toUpperCase();
    if (macA != null && macA.isNotEmpty && macA == macB) {
      return true;
    }
    return false;
  }

  List<DiscoveredSpeaker> _buildVisibleDevices() {
    final result = <DiscoveredSpeaker>[];

    // 1. In Live Mode, synthesize/enrich the active connected/connecting device first if present.
    final activeDev = _deviceState.device;
    final activeLive = !isDemoMode &&
        activeDev != null &&
        !activeDev.isDemo &&
        (_deviceState.isConnected || _deviceState.isBusy);

    if (activeLive) {
      final enriched = activeDev.copyWith(
        advertisedName: (_deviceState.deviceName?.isNotEmpty == true)
            ? _deviceState.deviceName
            : activeDev.advertisedName,
        matchedModelId: _deviceState.model?.id ?? activeDev.matchedModelId,
        classicBtMac: _deviceState.classicBtMac ?? activeDev.classicBtMac,
        rssi: _deviceState.rssi ?? activeDev.rssi,
        lastSeenAt: _deviceState.lastSyncedAt ?? activeDev.lastSeenAt,
      );
      result.add(enriched);
    }

    // 2. Append all discovered devices from the active BLE service, deduplicating against index 0.
    for (final dev in _discoveredDevices) {
      final existingIdx = result.indexWhere((e) => _sameSpeaker(e, dev));
      if (existingIdx >= 0) {
        // Merge fresher scan fields without losing GATT-resolved model/name.
        final existing = result[existingIdx];
        result[existingIdx] = existing.copyWith(
          bleMac: existing.bleMac ?? dev.bleMac,
          classicBtMac: existing.classicBtMac ?? dev.classicBtMac,
          matchedModelId: existing.matchedModelId ?? dev.matchedModelId,
          serviceUuids:
              existing.serviceUuids.isNotEmpty ? existing.serviceUuids : dev.serviceUuids,
          rssi: _deviceState.rssi ?? dev.rssi,
        );
      } else {
        result.add(dev);
      }
    }

    // 3. In Live Mode, retain last-known saved speaker when disconnected so sidebar never flashes empty.
    if (!isDemoMode &&
        _settings.lastDeviceId != null &&
        _settings.lastDeviceId!.isNotEmpty) {
      final saved = DiscoveredSpeaker(
        deviceId: _settings.lastDeviceId!,
        advertisedName: _settings.lastDeviceName ?? 'EDIFIER BLE',
        rssi: _deviceState.rssi ?? -55,
        lastSeenAt: _deviceState.lastSyncedAt ?? DateTime.now(),
        bleMac: _looksLikeMac(_settings.lastDeviceId!) ? _settings.lastDeviceId : null,
        classicBtMac: _settings.lastClassicBtMac,
        matchedModelId: _settings.lastModelId,
      );
      if (!result.any((e) => _sameSpeaker(e, saved))) {
        result.add(saved);
      }
    }

    return List<DiscoveredSpeaker>.unmodifiable(result);
  }

  static bool _looksLikeMac(String value) =>
      RegExp(r'^([0-9A-Fa-f]{2}[:\-]){5}[0-9A-Fa-f]{2}$').hasMatch(value.trim());
  List<BleLogEntry> get logs => List<BleLogEntry>.unmodifiable(_logs);
  StudioTab get activeTab => _activeTab;
  String? get activeSceneId => _activeSceneId;
  bool get isScanning => _isScanning || _deviceState.connectionStatus == BleConnectionStatus.scanning;
  int get imageCacheBytes => _imageCacheBytes;
  Stream<AppNotice> get noticeStream => _noticeController.stream;

  /// Active model shown on the main studio stage (connected speaker -> saved last model -> catalog flagship N300).
  SpeakerModelSpec? get activeModel {
    if (_deviceState.model != null) return _deviceState.model;
    final last = catalog.byId(_settings.lastModelId);
    if (last != null) return last;
    return catalog.byId('n300') ?? (catalog.allModels.isNotEmpty ? catalog.allModels.first : null);
  }

  /// Active colorway selected by the user for [activeModel].
  SpeakerColorVariant? get activeColorVariant {
    final model = activeModel;
    if (model == null) return null;
    final savedColorId = _settings.selectedColorByModel[model.id];
    return model.variantById(savedColorId);
  }

  /// Initializes catalog, preferences, desktop window/tray, and active BLE service.
  Future<void> initialize({List<String> launchArgs = const <String>[]}) async {
    if (_initialized) return;

    await catalog.load();
    _settings = await _settingsStore.loadSettings();
    _scenes = await _settingsStore.loadScenes();

    // If no live BLE factory has been plugged in yet, or `--demo` was passed, start in Demo Mode.
    final startInDemo = launchArgs.contains('--demo') ||
        _settings.demoModeEnabled ||
        _liveBleFactory == null;
    if (startInDemo != _settings.demoModeEnabled) {
      _settings = _settings.copyWith(demoModeEnabled: startInDemo);
    }

    final launchedMinimized =
        launchArgs.contains('--minimized') || _settings.startMinimizedToTray;

    if (enableDesktopIntegration) {
      windowService.onWindowResizedCommitted = (Size size) {
        _updateSettings(
          _settings.copyWith(windowWidth: size.width, windowHeight: size.height),
        );
      };
      windowService.onMaximizedChanged = (_) => _safeNotify();

      await windowService.initialize(
        initialSize: Size(_settings.windowWidth, _settings.windowHeight),
        startMinimized: launchedMinimized,
        closeToTray: _settings.closeToTray,
      );

      startupService.configure(startMinimized: _settings.startMinimizedToTray);
      if (startupService.isSupported) {
        final actualStartup = await startupService.isEnabled();
        if (actualStartup != _settings.launchAtStartup) {
          _settings = _settings.copyWith(launchAtStartup: actualStartup);
        }
      }

      await trayService.initialize(
        callbacks: TrayCallbacks(
          onShowOrToggleWindow: windowService.showAndFocus,
          onSelectInputSource: setInputSource,
          onToggleMute: toggleMute,
          onReleaseBle: releaseBleConnection,
          onReconnectBle: reconnectSpeaker,
          onQuitApp: quitApp,
        ),
        strings: strings,
        state: _deviceState,
      );
    }

    await _activateBleService(demo: startInDemo, autoConnect: true);
    if (enableDesktopIntegration) {
      unawaited(_refreshCacheSize());
      final variants = activeModel?.colorVariants ?? const <SpeakerColorVariant>[];
      unawaited(imageCache.prefetchUrls(variants.map((v) => v.imageUrl)));
      if (_settings.autoCheckUpdates) {
        unawaited(checkForUpdates(silent: true));
      }
    }

    _initialized = true;
    _safeNotify();
  }

  Future<void> _activateBleService({
    required bool demo,
    required bool autoConnect,
  }) async {
    await _detachBleService();

    final EdifierBleService service;
    if (demo || _liveBleFactory == null) {
      service = _injectedDemoService ?? DemoEdifierBleService(catalog: catalog);
    } else {
      service = _liveBleFactory(catalog);
    }

    _activeBle = service;
    service.configureKeepAlive(
      enabled: _settings.keepAliveEnabled,
      intervalSeconds: _settings.keepAliveIntervalSeconds,
    );
    service.configureAutoReconnect(_settings.autoReconnect);

    _devicesSub = service.discoveredDevicesStream.listen((devices) {
      _discoveredDevices = devices;
      _safeNotify();
    });

    _stateSub = service.stateStream.listen((state) {
      _deviceState = state;
      if (state.isConnected && state.device != null && !state.device!.isDemo) {
        _updateSettings(
          _settings.copyWith(
            lastDeviceId: state.device!.deviceId,
            lastClassicBtMac: state.classicBtMac ?? state.device!.classicBtMac,
            lastModelId: state.model?.id ?? state.device!.matchedModelId,
            lastDeviceName: state.deviceName ?? state.device!.advertisedName,
          ),
        );
      }
      _syncTray();
      _safeNotify();
    });

    _logSub = service.logStream.listen((entry) {
      _logs.add(entry);
      if (_logs.length > 300) {
        _logs.removeRange(0, _logs.length - 300);
      }
      _safeNotify();
    });

    await service.initialize();
    _discoveredDevices = service.discoveredDevices;
    _deviceState = service.currentState;
    _logs
      ..clear()
      ..addAll(service.recentLogs);
    _syncTray();
    _safeNotify();

    if (autoConnect) {
      if (service.isDemo && _discoveredDevices.isNotEmpty) {
        final preferred = _discoveredDevices.firstWhere(
          (d) => d.matchedModelId == (_settings.lastModelId ?? 'n300'),
          orElse: () => _discoveredDevices.first,
        );
        await connectDevice(preferred);
      } else if (!service.isDemo && _settings.autoConnectLastDevice) {
        if (_settings.lastDeviceId != null && _settings.lastDeviceId!.isNotEmpty) {
          final saved = DiscoveredSpeaker(
            deviceId: _settings.lastDeviceId!,
            classicBtMac: _settings.lastClassicBtMac,
            advertisedName: _settings.lastDeviceName ?? 'EDIFIER BLE',
            rssi: -50,
            lastSeenAt: DateTime.now(),
            matchedModelId: _settings.lastModelId,
          );
          unawaited(connectDevice(saved).catchError((_) {}));
        } else {
          unawaited(startScan());
        }
      }
    }
  }

  Future<void> _detachBleService({bool disposeInjected = false}) async {
    final devicesSub = _devicesSub;
    final stateSub = _stateSub;
    final logSub = _logSub;
    final previous = _activeBle;
    _devicesSub = null;
    _stateSub = null;
    _logSub = null;
    _activeBle = null;

    if (previous != null && (disposeInjected || !identical(previous, _injectedDemoService))) {
      await previous.dispose();
    }
    await devicesSub?.cancel();
    await stateSub?.cancel();
    await logSub?.cancel();
  }

  // --- Navigation & Layout ---
  void setActiveTab(StudioTab tab) {
    if (_activeTab == tab) return;
    _activeTab = tab;
    _safeNotify();
  }

  void toggleSidebarCollapsed() {
    _updateSettings(_settings.copyWith(sidebarCollapsed: !_settings.sidebarCollapsed));
  }

  // --- Mode, Theme & Locale ---
  Future<void> setDemoMode(bool enabled) async {
    if (!enabled && _liveBleFactory == null) {
      _emitNotice(strings.noticeDemoEnabled, severity: AppNoticeSeverity.warning);
      return;
    }
    if (enabled == isDemoMode) return;
    _updateSettings(_settings.copyWith(demoModeEnabled: enabled));
    await _activateBleService(demo: enabled, autoConnect: true);
    _emitNotice(
      enabled ? strings.noticeDemoEnabled : strings.noticeLiveEnabled,
      severity: AppNoticeSeverity.info,
    );
  }

  void setThemePreference(AppThemePreference pref) {
    if (_settings.themePreference == pref) return;
    _updateSettings(_settings.copyWith(themePreference: pref));
  }

  void cycleThemePreference() {
    final next = switch (_settings.themePreference) {
      AppThemePreference.dark => AppThemePreference.light,
      AppThemePreference.light => AppThemePreference.system,
      AppThemePreference.system => AppThemePreference.dark,
    };
    setThemePreference(next);
  }

  void setLocalePreference(AppLocalePreference pref) {
    if (_settings.localePreference == pref) return;
    _updateSettings(_settings.copyWith(localePreference: pref));
    _syncTray();
  }

  void toggleLocale() {
    final next = _settings.localePreference == AppLocalePreference.zhCn
        ? AppLocalePreference.enUs
        : AppLocalePreference.zhCn;
    setLocalePreference(next);
  }

  void selectColorVariant(String modelId, String variantId) {
    final nextMap = Map<String, String>.from(_settings.selectedColorByModel);
    nextMap[modelId] = variantId;
    _updateSettings(_settings.copyWith(selectedColorByModel: Map.unmodifiable(nextMap)));
  }

  // --- BLE Device Control ---
  Future<void> startScan({Duration timeout = const Duration(seconds: 10)}) async {
    final ble = _activeBle;
    if (ble == null) return;
    _isScanning = true;
    _safeNotify();
    try {
      await ble.startScan(timeout: timeout);
    } finally {
      _isScanning = false;
      _safeNotify();
    }
  }

  Future<void> stopScan() async {
    final ble = _activeBle;
    if (ble == null) return;
    _isScanning = false;
    await ble.stopScan();
    _safeNotify();
  }

  Future<void> connectDevice(DiscoveredSpeaker device) async {
    final ble = _activeBle;
    if (ble == null) return;
    _activeSceneId = null;
    await ble.connect(device);
    _syncStateFromActiveBle();
    if (enableDesktopIntegration) {
      final variants = activeModel?.colorVariants ?? const <SpeakerColorVariant>[];
      unawaited(imageCache.prefetchUrls(variants.map((v) => v.imageUrl)));
    }
  }

  Future<void> disconnectSpeaker() async {
    await _activeBle?.disconnect();
    _syncStateFromActiveBle();
  }

  Future<void> releaseBleConnection() async {
    final ble = _activeBle;
    if (ble == null) return;
    await ble.releaseConnection();
    _syncStateFromActiveBle();
    _emitNotice(strings.noticeBleReleased, severity: AppNoticeSeverity.success);
  }

  Future<void> reconnectSpeaker() async {
    await _activeBle?.reconnect();
    _syncStateFromActiveBle();
  }

  Future<void> refreshSpeakerState() async {
    await _activeBle?.refreshState();
    _syncStateFromActiveBle();
  }

  Future<void> setVolume(int rawVolume) async {
    _activeSceneId = null;
    await _activeBle?.setVolume(rawVolume);
    _syncStateFromActiveBle();
  }

  Future<void> stepVolume(int delta) async {
    final next = (_deviceState.volume + delta).clamp(0, _deviceState.maxVolume);
    await setVolume(next);
  }

  Future<void> setMuted(bool muted) async {
    await _activeBle?.setMuted(muted);
    _syncStateFromActiveBle();
  }

  Future<void> toggleMute() async {
    await setMuted(!_deviceState.isMuted);
  }

  Future<void> setInputSource(SpeakerInputSource source) async {
    _activeSceneId = null;
    await _activeBle?.setInputSource(source);
    _syncStateFromActiveBle();
  }

  Future<void> setEqPreset(EqPresetId preset) async {
    _activeSceneId = null;
    await _activeBle?.setEqPreset(preset);
    _syncStateFromActiveBle();
  }

  Future<void> setCustomEq(CustomEqProfile profile) async {
    _activeSceneId = null;
    await _activeBle?.setCustomEq(profile);
    _syncStateFromActiveBle();
  }

  Future<void> resetCustomEqFlat() async {
    await setCustomEq(_deviceState.customEq.resetFlat());
  }

  Future<void> setPromptToneEnabled(bool enabled) async {
    await _activeBle?.setPromptToneEnabled(enabled);
    _syncStateFromActiveBle();
  }

  Future<void> setPromptToneVolume(int volume) async {
    await _activeBle?.setPromptToneVolume(volume);
    _syncStateFromActiveBle();
  }

  Future<void> setTouchLightEnabled(bool enabled) async {
    await _activeBle?.setTouchLightEnabled(enabled);
    _syncStateFromActiveBle();
  }

  Future<void> setMotionSensorLight({
    required int durationIndex,
    required int distanceIndex,
  }) async {
    final dur = durationIndex.clamp(0, 3);
    final dist = distanceIndex.clamp(0, 2);
    if (_deviceState.motionLightDurationIndex == dur &&
        _deviceState.motionLightDistanceIndex == dist) {
      return;
    }
    await _activeBle?.setMotionSensorLight(
      durationIndex: dur,
      distanceIndex: dist,
    );
    _syncStateFromActiveBle();
  }

  Future<void> setMotionLightDuration(int durationIndex) async {
    await setMotionSensorLight(
      durationIndex: durationIndex,
      distanceIndex: _deviceState.motionLightDistanceIndex ?? 1,
    );
  }

  Future<void> setMotionLightDistance(int distanceIndex) async {
    await setMotionSensorLight(
      durationIndex: _deviceState.motionLightDurationIndex ?? 1,
      distanceIndex: distanceIndex,
    );
  }

  Future<void> setLdacMode(int stateIndex) async {
    final mode = stateIndex.clamp(0, 2);
    if (_deviceState.ldacModeIndex == mode) return;
    await _activeBle?.setLdacMode(mode);
    _syncStateFromActiveBle();
  }

  Future<void> setAutoStandbyEnabled(bool enabled) async {
    await _activeBle?.setAutoStandbyEnabled(enabled);
    _syncStateFromActiveBle();
  }

  Future<void> setSleepTimerMinutes(int minutes) async {
    await _activeBle?.setSleepTimerMinutes(minutes);
    _syncStateFromActiveBle();
  }

  Future<void> enterBluetoothPairing() async {
    await _activeBle?.enterBluetoothPairing();
    _syncStateFromActiveBle();
  }

  Future<void> disconnectBluetoothAudio() async {
    await _activeBle?.disconnectBluetoothAudio();
    _syncStateFromActiveBle();
  }

  Future<void> factoryResetSpeaker() async {
    await _activeBle?.factoryReset();
    _syncStateFromActiveBle();
    _emitNotice(strings.noticeFactoryResetDone, severity: AppNoticeSeverity.warning);
  }

  // --- Scene Presets ---
  Future<void> applyScene(ScenePreset scene) async {
    final ble = _activeBle;
    if (ble == null || !_deviceState.isConnected) return;

    final model = activeModel;
    final supportedInputs = model?.supportedInputs ?? const <SpeakerInputSource>[];
    if (supportedInputs.isEmpty || supportedInputs.contains(scene.inputSource)) {
      await ble.setInputSource(scene.inputSource);
    }

    final supportedEq = model?.supportedEqPresets ?? const <EqPresetId>[];
    if (supportedEq.isEmpty || supportedEq.contains(scene.eqPreset)) {
      await ble.setEqPreset(scene.eqPreset);
    }

    final targetRawVolume = scene.resolveRawVolume(_deviceState.maxVolume);
    await ble.setVolume(targetRawVolume);

    if (scene.touchLightEnabled != null &&
        (model?.capabilities.supportsTouchLight ?? false)) {
      await ble.setTouchLightEnabled(scene.touchLightEnabled!);
    }

    _syncStateFromActiveBle();
    _activeSceneId = scene.id;
    _emitNotice(
      strings.noticeSceneApplied(scene.localizedName(strings.languageCode)),
      severity: AppNoticeSeverity.success,
    );
    _safeNotify();
  }

  Future<void> saveScene(ScenePreset scene) async {
    final idx = _scenes.indexWhere((s) => s.id == scene.id);
    final updated = List<ScenePreset>.from(_scenes);
    if (idx >= 0) {
      updated[idx] = scene;
    } else {
      updated.add(scene);
    }
    _scenes = updated;
    await _settingsStore.saveScenes(_scenes);
    _safeNotify();
  }

  Future<void> deleteScene(String sceneId) async {
    _scenes = _scenes.where((s) => s.id != sceneId || s.isBuiltIn).toList(growable: false);
    if (_activeSceneId == sceneId) {
      _activeSceneId = null;
    }
    await _settingsStore.saveScenes(_scenes);
    _safeNotify();
  }

  // --- Desktop & BLE Preferences ---
  void setKeepAliveEnabled(bool enabled) {
    _updateSettings(_settings.copyWith(keepAliveEnabled: enabled));
    _activeBle?.configureKeepAlive(
      enabled: enabled,
      intervalSeconds: _settings.keepAliveIntervalSeconds,
    );
  }

  void setKeepAliveIntervalSeconds(int seconds) {
    final clamped = seconds.clamp(5, 120);
    _updateSettings(_settings.copyWith(keepAliveIntervalSeconds: clamped));
    _activeBle?.configureKeepAlive(
      enabled: _settings.keepAliveEnabled,
      intervalSeconds: clamped,
    );
  }

  void setAutoReconnect(bool enabled) {
    _updateSettings(_settings.copyWith(autoReconnect: enabled));
    _activeBle?.configureAutoReconnect(enabled);
  }

  void setAutoConnectLastDevice(bool enabled) {
    _updateSettings(_settings.copyWith(autoConnectLastDevice: enabled));
  }

  Future<bool> setLaunchAtStartup(bool enabled) async {
    if (!startupService.isSupported) {
      _updateSettings(_settings.copyWith(launchAtStartup: enabled));
      return true;
    }
    final ok = await startupService.setEnabled(
      launchOnLogin: enabled,
      startMinimized: _settings.startMinimizedToTray,
    );
    if (!ok) {
      final actual = await startupService.isEnabled();
      _updateSettings(_settings.copyWith(launchAtStartup: actual));
      _emitNotice(
        strings.noticeStartupToggleFailed,
        severity: AppNoticeSeverity.error,
      );
      return false;
    }
    _updateSettings(_settings.copyWith(launchAtStartup: enabled));
    return true;
  }

  Future<void> setStartMinimizedToTray(bool enabled) async {
    _updateSettings(_settings.copyWith(startMinimizedToTray: enabled));
    if (_settings.launchAtStartup) {
      await startupService.setEnabled(
        launchOnLogin: true,
        startMinimized: enabled,
      );
    }
  }

  Future<void> setCloseToTray(bool enabled) async {
    _updateSettings(_settings.copyWith(closeToTray: enabled));
    await windowService.setCloseToTray(enabled);
  }

  void setAutoCheckUpdates(bool enabled) {
    _updateSettings(_settings.copyWith(autoCheckUpdates: enabled));
  }

  // --- GitHub Releases Auto-Update & External Links ---
  Future<void> checkForUpdates({bool silent = false}) async {
    if (_updateState.phase == UpdatePhase.checking ||
        _updateState.phase == UpdatePhase.downloading ||
        _updateState.phase == UpdatePhase.applying) {
      return;
    }
    _updateState = _updateState.copyWith(
      phase: UpdatePhase.checking,
      clearError: true,
    );
    _safeNotify();

    final result = await updateService.checkLatestRelease();
    if (_disposed) return;

    final now = DateTime.now();
    if (!result.isSuccess) {
      _updateState = _updateState.copyWith(
        phase: silent ? UpdatePhase.idle : UpdatePhase.error,
        errorMessage: silent ? null : (result.errorMessage ?? strings.updateCheckFailed),
        clearError: silent,
        checkedAt: now,
      );
      if (!silent) {
        _emitNotice(strings.updateCheckFailed, severity: AppNoticeSeverity.warning);
      }
      _safeNotify();
      return;
    }

    if (result.hasUpdate && result.release != null) {
      _updateState = _updateState.copyWith(
        phase: UpdatePhase.available,
        latestRelease: result.release,
        downloadProgress: 0.0,
        receivedBytes: 0,
        totalBytes: result.release!.recommendedAsset?.sizeBytes ?? 0,
        clearDownloadedFile: true,
        clearError: true,
        checkedAt: now,
      );
      if (!silent) {
        _emitNotice(
          strings.noticeUpdateFound(result.release!.tagName),
          severity: AppNoticeSeverity.info,
        );
      }
    } else {
      _updateState = _updateState.copyWith(
        phase: UpdatePhase.upToDate,
        latestRelease: result.release,
        clearError: true,
        checkedAt: now,
      );
      if (!silent) {
        _emitNotice(strings.noticeAlreadyUpToDate, severity: AppNoticeSeverity.success);
      }
    }
    _safeNotify();
  }

  Future<void> downloadUpdate() async {
    final release = _updateState.latestRelease;
    final asset = release?.recommendedAsset;
    if (release == null || asset == null) {
      _emitNotice(strings.updateNoPlatformAsset, severity: AppNoticeSeverity.warning);
      return;
    }
    if (_updateState.phase == UpdatePhase.downloading ||
        _updateState.phase == UpdatePhase.applying) {
      return;
    }

    _updateState = _updateState.copyWith(
      phase: UpdatePhase.downloading,
      downloadProgress: 0.0,
      receivedBytes: 0,
      totalBytes: asset.sizeBytes,
      clearDownloadedFile: true,
      clearError: true,
    );
    _safeNotify();

    try {
      final path = await updateService.downloadAsset(
        asset,
        onProgress: (received, total) {
          if (_disposed) return;
          final ratio = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
          _updateState = _updateState.copyWith(
            phase: UpdatePhase.downloading,
            downloadProgress: ratio,
            receivedBytes: received,
            totalBytes: total,
          );
          _safeNotify();
        },
      );
      if (_disposed) return;
      if (path == null) {
        // Cancelled cleanly by user.
        _updateState = _updateState.copyWith(
          phase: UpdatePhase.available,
          downloadProgress: 0.0,
          receivedBytes: 0,
          clearDownloadedFile: true,
        );
      } else {
        _updateState = _updateState.copyWith(
          phase: UpdatePhase.downloaded,
          downloadProgress: 1.0,
          downloadedFilePath: path,
          clearError: true,
        );
      }
    } catch (e) {
      if (_disposed) return;
      _updateState = _updateState.copyWith(
        phase: UpdatePhase.error,
        errorMessage: e.toString(),
      );
      _emitNotice(strings.updateDownloadFailed, severity: AppNoticeSeverity.error);
    }
    _safeNotify();
  }

  Future<void> cancelUpdateDownload() async {
    await updateService.cancelDownload();
    if (_disposed) return;
    _updateState = _updateState.copyWith(
      phase: _updateState.hasUpdate ? UpdatePhase.available : UpdatePhase.idle,
      downloadProgress: 0.0,
      receivedBytes: 0,
      clearDownloadedFile: true,
      clearError: true,
    );
    _safeNotify();
  }

  Future<bool> applyDownloadedUpdate() async {
    final filePath = _updateState.downloadedFilePath;
    if (filePath == null || filePath.isEmpty) return false;

    _updateState = _updateState.copyWith(
      phase: UpdatePhase.applying,
      clearError: true,
    );
    _safeNotify();

    try {
      final ok = await updateService.applyDownloadedUpdate(
        filePath: filePath,
        onBeforeExit: quitApp,
      );
      if (!ok && !_disposed) {
        _updateState = _updateState.copyWith(
          phase: UpdatePhase.error,
          errorMessage: strings.updateDownloadFailed,
        );
        _safeNotify();
      } else if (ok && !_disposed && windowService.isMacOs) {
        _emitNotice(strings.noticeUpdateOpenedMac, severity: AppNoticeSeverity.success);
        _updateState = _updateState.copyWith(phase: UpdatePhase.downloaded);
        _safeNotify();
      }
      return ok;
    } catch (e) {
      if (!_disposed) {
        _updateState = _updateState.copyWith(
          phase: UpdatePhase.error,
          errorMessage: e.toString(),
        );
        _safeNotify();
      }
      return false;
    }
  }

  void dismissUpdate() {
    final tag = _updateState.latestRelease?.tagName;
    if (tag == null) return;
    _updateState = _updateState.copyWith(dismissedTag: tag);
    _safeNotify();
  }

  Future<bool> openExternalUrl(String url) => UpdateService.openExternalUrl(url);

  Future<void> clearImageCache() async {
    await imageCache.clearCache();
    await _refreshCacheSize();
    _emitNotice(strings.noticeCacheCleared, severity: AppNoticeSeverity.info);
  }

  void clearBleLogs() {
    _activeBle?.clearLogs();
    _logs.clear();
    _safeNotify();
  }

  Future<void> quitApp() async {
    try {
      await _activeBle?.disconnect();
    } catch (_) {}
    await trayService.dispose();
    await windowService.forceQuitWindow();
  }

  Future<void> _refreshCacheSize() async {
    _imageCacheBytes = await imageCache.getCacheSizeBytes();
    _safeNotify();
  }

  void _updateSettings(AppSettings next) {
    _settings = next;
    unawaited(_settingsStore.saveSettings(next));
    _safeNotify();
  }

  void _syncTray() {
    if (!enableDesktopIntegration) return;
    unawaited(trayService.syncMenu(strings: strings, state: _deviceState));
  }

  void _emitNotice(String message, {AppNoticeSeverity severity = AppNoticeSeverity.info}) {
    if (!_disposed) {
      _noticeController.add(AppNotice(message: message, severity: severity));
    }
  }

  void _syncStateFromActiveBle() {
    final ble = _activeBle;
    if (ble == null) return;
    _deviceState = ble.currentState;
    _syncTray();
    _safeNotify();
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_detachBleService(disposeInjected: true));
    windowService.dispose();
    unawaited(trayService.dispose());
    imageCache.dispose();
    updateService.dispose();
    unawaited(_noticeController.close());
    super.dispose();
  }
}
