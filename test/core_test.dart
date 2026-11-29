import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timbre/core/core.dart';

class _EmptyScanLiveBleStub implements EdifierBleService {
  _EmptyScanLiveBleStub(this.catalog);

  final CatalogRepository catalog;
  final _devices = StreamController<List<DiscoveredSpeaker>>.broadcast();
  final _states = StreamController<SpeakerDeviceState>.broadcast();
  final _logs = StreamController<BleLogEntry>.broadcast();
  SpeakerDeviceState _state = SpeakerDeviceState.disconnected();

  @override
  bool get isDemo => false;
  @override
  Stream<List<DiscoveredSpeaker>> get discoveredDevicesStream => _devices.stream;
  @override
  List<DiscoveredSpeaker> get discoveredDevices => const <DiscoveredSpeaker>[];
  @override
  Stream<SpeakerDeviceState> get stateStream => _states.stream;
  @override
  SpeakerDeviceState get currentState => _state;
  @override
  Stream<BleLogEntry> get logStream => _logs.stream;
  @override
  List<BleLogEntry> get recentLogs => const <BleLogEntry>[];

  @override
  Future<void> initialize() async {}
  @override
  Future<void> startScan({Duration timeout = const Duration(seconds: 10)}) async {
    _devices.add(const <DiscoveredSpeaker>[]);
  }
  @override
  Future<void> stopScan() async {}
  @override
  Future<void> connect(DiscoveredSpeaker device) async {
    final model = catalog.byId(device.matchedModelId ?? 'n300');
    _state = SpeakerDeviceState(
      connectionStatus: BleConnectionStatus.connected,
      device: device.copyWith(matchedModelId: model?.id),
      model: model,
      deviceName: 'EDIFIER N300',
      classicBtMac: 'AA:BB:CC:DD:FF:01',
      firmwareVersion: '1.0.0',
      rssi: -48,
      lastSyncedAt: DateTime.now(),
    );
    _states.add(_state);
  }
  @override
  Future<void> disconnect() async {
    _state = SpeakerDeviceState.disconnected();
    _states.add(_state);
  }
  @override
  Future<void> releaseConnection() async => disconnect();
  @override
  Future<void> reconnect() async {}
  @override
  Future<void> refreshState() async {}
  @override
  Future<void> setVolume(int volume) async {}
  @override
  Future<void> setMuted(bool muted) async {}
  @override
  Future<void> setInputSource(SpeakerInputSource source) async {}
  @override
  Future<void> setEqPreset(EqPresetId preset) async {}
  @override
  Future<void> setCustomEq(CustomEqProfile profile) async {}
  @override
  Future<void> setPromptToneEnabled(bool enabled) async {}
  @override
  Future<void> setPromptToneVolume(int volume) async {}
  @override
  Future<void> setTouchLightEnabled(bool enabled) async {}
  @override
  Future<void> setMotionSensorLight({
    required int durationIndex,
    required int distanceIndex,
  }) async {}
  @override
  Future<void> setLdacMode(int stateIndex) async {}
  @override
  Future<void> setAutoStandbyEnabled(bool enabled) async {}
  @override
  Future<void> setSleepTimerMinutes(int minutes) async {}
  @override
  Future<void> enterBluetoothPairing() async {}
  @override
  Future<void> disconnectBluetoothAudio() async {}
  @override
  Future<void> factoryReset() async {}
  @override
  void configureKeepAlive({required bool enabled, required int intervalSeconds}) {}
  @override
  void configureAutoReconnect(bool enabled) {}
  @override
  void clearLogs() {}
  @override
  Future<void> dispose() async {
    await _devices.close();
    await _states.close();
    await _logs.close();
  }
}

void main() {
  group('CatalogRepository', () {
    test('loads full 63-speaker catalog and matches N300/M60/MR3 advertisements', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final repo = CatalogRepository();
      await repo.load();

      expect(repo.allModels.length, 63);
      final n300 = repo.byId('n300');
      expect(n300, isNotNull);
      expect(n300!.capabilities.maxVolume, 16);
      expect(n300.capabilities.customEqBandCount, 6);
      expect(n300.capabilities.customEqMinDb, -3.0);
      expect(n300.capabilities.customEqMaxDb, 3.0);
      expect(n300.capabilities.supportsPromptTone, isTrue);
      expect(n300.capabilities.supportsPromptToneVolume, isFalse);
      expect(n300.capabilities.supportsMotionSensorLight, isTrue);
      expect(n300.capabilities.supportsTouchLight, isFalse);
      expect(n300.capabilities.supportsAutoStandby, isFalse);
      expect(n300.capabilities.supportsSleepTimer, isFalse);
      expect(n300.capabilities.supportsDisconnectBluetoothAudio, isTrue);
      expect(n300.capabilities.supportsEnterBluetoothPairing, isFalse);
      expect(n300.capabilities.supportsLdac, isTrue);
      expect(n300.capabilities.supportsHiResBadge, isTrue);
      expect(n300.capabilities.supportsLineHiResStatic, isFalse);
      expect(n300.capabilities.hiResDynamicByC68, isTrue);
      expect(n300.inputHiResMeta[SpeakerInputSource.usb], (hiRes: true, lineHiRes: true));
      expect(n300.inputHiResMeta[SpeakerInputSource.bluetooth], (hiRes: true, lineHiRes: false));
      expect(n300.capabilities.supportsFactoryReset, isTrue);
      expect(n300.hasDistinctColorImages, isFalse);
      expect(n300.localizedSeries('zh'), 'N 系列');
      expect(n300.localizedSeries('en'), 'N Series');
      expect(n300.localizedTagline('zh'), isNot(contains('实时验证')));
      expect(n300.localizedTagline('en'), isNot(contains('Verified')));
      expect(n300.defaultImageUrl, startsWith('https://'));
      expect(repo.byId('m60')?.id, 'n300');
      expect(repo.byId('mr3')?.id, 'mr3bt');
      expect(repo.byId('mr3')?.localizedSeries('zh'), 'MR 监听系列');
      expect(repo.byProductId(607)?.id, 'n300');
      expect(repo.featuredDemoModels.length, 6);

      final matchedBy16Bit = repo.matchAdvertisement(
        advertisedName: 'EDIFIER BLE',
        serviceUuids: const ['00009503-0000-1000-8000-00805f9b34fb'],
      );
      expect(matchedBy16Bit?.id, 'n300');

      final matchedByGatt = repo.matchAdvertisement(
        serviceUuids: const ['48099503-1a48-11e9-ab14-d663bd873d93'],
      );
      expect(matchedByGatt?.id, 'n300');

      final matchedGen1 = repo.matchAdvertisement(
        serviceUuids: const ['48097e01-1a48-11e9-ab14-d663bd873d93'],
      );
      expect(matchedGen1?.id, 'n300_gen1');

      final classicMac = CatalogRepository.parseClassicBtMac(const {
        0x07E0: [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x02, 0x02, 0x00],
      });
      expect(classicMac, 'AA:BB:CC:DD:EE:02');
    });
  });

  group('AppController & DemoEdifierBleService', () {
    test('applies scenes, uses privacy-clean Demo MACs, and handles Hi-Res & Release BLE', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final tempDir = await Directory.systemTemp.createTemp('timbre_img_cache_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final catalog = CatalogRepository();
      final controller = AppController(
        catalog: catalog,
        imageCache: ImageCacheService(cacheDirectory: tempDir),
        demoBleService: DemoEdifierBleService(
          catalog: catalog,
          simulatedLatency: Duration.zero,
        ),
        enableDesktopIntegration: false,
      );
      await controller.initialize();

      expect(controller.isDemoMode, isTrue);
      expect(controller.deviceState.isConnected, isTrue);
      expect(controller.activeModel?.id, 'n300');
      expect(controller.deviceState.device?.bleMac, startsWith('AA:BB:CC:DD:EE:'));
      expect(controller.deviceState.classicBtMac, startsWith('AA:BB:CC:DD:FF:'));

      // Apply Cinema scene (62% of 16 -> raw 10)
      final cinema = controller.scenes.firstWhere((s) => s.id == 'scene_cinema');
      await controller.applyScene(cinema);
      expect(controller.deviceState.inputSource, SpeakerInputSource.usb);
      expect(controller.deviceState.eqPreset, EqPresetId.movie);
      expect(
        controller.deviceState.volume,
        cinema.resolveRawVolume(controller.deviceState.maxVolume),
      );
      expect(controller.activeSceneId, cinema.id);

      // Save custom scene
      const customScene = ScenePreset(
        id: 'scene_focus_custom',
        nameZh: '深度写作',
        nameEn: 'Deep Focus',
        iconName: 'sparkles',
        inputSource: SpeakerInputSource.usb,
        eqPreset: EqPresetId.monitor,
        volumePercent: 28,
      );
      await controller.saveScene(customScene);
      expect(controller.scenes.any((s) => s.id == 'scene_focus_custom'), isTrue);

      // Select color finish
      controller.selectColorVariant('n300', 'autumn_wood');
      expect(controller.activeColorVariant?.id, 'autumn_wood');

      // Toggle locale & theme
      expect(controller.strings.appName, 'Timbre');
      expect(controller.strings.isZh, isTrue);
      controller.toggleLocale();
      expect(controller.strings.isZh, isFalse);
      controller.setThemePreference(AppThemePreference.light);
      expect(controller.settings.themePreference, AppThemePreference.light);

      // Motion light & LDAC controls
      await controller.setMotionLightDuration(2);
      expect(controller.deviceState.motionLightDurationIndex, 2);
      await controller.setMotionLightDistance(2);
      expect(controller.deviceState.motionLightDistanceIndex, 2);
      await controller.setLdacMode(1);
      expect(controller.deviceState.ldacModeIndex, 1);

      // Hi-Res Gold & Gray state machine in Demo Mode
      await controller.setInputSource(SpeakerInputSource.usb);
      expect(controller.deviceState.audioDecodingCode, AudioDecodingStatus.wiredHiRes);
      expect(controller.deviceState.hiResBadges, const [
        HiResBadgeItem(kind: HiResBadgeKind.wired, isActive: true),
      ]);
      expect(
        controller.deviceState.hiResBadges.first.assetPath(isDarkSurface: true),
        'assets/icons/hires/icon_audio_hi_res_line_on.png',
      );

      await controller.setInputSource(SpeakerInputSource.bluetooth);
      expect(controller.deviceState.audioDecodingCode, AudioDecodingStatus.wirelessHiRes);
      expect(controller.deviceState.hiResBadges, const [
        HiResBadgeItem(kind: HiResBadgeKind.wireless, isActive: true),
      ]);
      expect(
        controller.deviceState.hiResBadges.first.assetPath(isDarkSurface: false),
        'assets/icons/hires/icon_audio_hi_res_on_black.png',
      );

      await controller.setLdacMode(0);
      expect(controller.deviceState.audioDecodingCode, AudioDecodingStatus.inactive);
      expect(controller.deviceState.hiResBadges, const [
        HiResBadgeItem(kind: HiResBadgeKind.wireless, isActive: false),
      ]);
      expect(
        controller.deviceState.hiResBadges.first.assetPath(isDarkSurface: true),
        'assets/icons/hires/icon_audio_hi_res_off_white.png',
      );

      await controller.releaseBleConnection();
      expect(controller.deviceState.hiResBadges, isEmpty);
      expect(controller.deviceState.isConnected, isFalse);
      await controller.reconnectSpeaker();
      expect(controller.deviceState.isConnected, isTrue);

      controller.dispose();
    });

    test('Live mode keeps connected and saved speakers visible even when scan list is empty', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final catalog = CatalogRepository();
      final controller = AppController(
        catalog: catalog,
        liveBleServiceFactory: _EmptyScanLiveBleStub.new,
        enableDesktopIntegration: false,
      );
      await controller.initialize();

      expect(controller.isDemoMode, isFalse);

      final liveN300 = DiscoveredSpeaker(
        deviceId: 'AA:BB:CC:DD:EE:01',
        advertisedName: 'EDIFIER BLE',
        rssi: -50,
        lastSeenAt: DateTime.now(),
        bleMac: 'AA:BB:CC:DD:EE:01',
        classicBtMac: 'AA:BB:CC:DD:FF:01',
        matchedModelId: 'n300',
      );
      await controller.connectDevice(liveN300);

      expect(controller.visibleDevices, hasLength(1));
      expect(controller.visibleDevices.first.deviceId, 'AA:BB:CC:DD:EE:01');
      expect(controller.visibleDevices.first.advertisedName, 'EDIFIER N300');
      expect(controller.visibleDevices.first.matchedModelId, 'n300');
      expect(controller.isDeviceConnected(controller.visibleDevices.first), isTrue);

      await controller.releaseBleConnection();
      expect(controller.deviceState.isConnected, isFalse);
      expect(controller.visibleDevices, hasLength(1));
      expect(controller.visibleDevices.first.deviceId, 'AA:BB:CC:DD:EE:01');
      expect(controller.isDeviceConnected(controller.visibleDevices.first), isFalse);

      expect(StudioTypography.sansFamily, 'Inter');
      expect(StudioTypography.sansFallback, const ['NotoSansSC']);
      expect(StudioTypography.monoFamily, 'JetBrainsMono');

      controller.dispose();
    });
  });

  group('UpdateService & GitHub Releases Auto-Update', () {
    test('compares SemVer versions accurately including v-prefix and pre-releases', () {
      expect(UpdateService.compareSemVer('v1.0.1', '1.0.0'), greaterThan(0));
      expect(UpdateService.compareSemVer('1.2.0', '1.1.9'), greaterThan(0));
      expect(UpdateService.compareSemVer('2.0.0', '1.9.9'), greaterThan(0));
      expect(UpdateService.compareSemVer('v1.0.0', '1.0.0+1'), 0);
      expect(UpdateService.compareSemVer('1.0.0-beta.1', '1.0.0'), lessThan(0));
      expect(UpdateService.compareSemVer('1.0.0', '1.0.0-rc.1'), greaterThan(0));
      expect(UpdateService.compareSemVer('0.9.5', '1.0.0'), lessThan(0));
    });

    test('selects matching Windows setup.exe and macOS dmg release assets with zip fallback', () {
      const assets = <ReleaseAssetInfo>[
        ReleaseAssetInfo(
          name: 'timbre-v1.1.0-windows-x64.zip',
          downloadUrl: 'https://github.com/ximmmi/timbre/releases/download/v1.1.0/timbre-v1.1.0-windows-x64.zip',
          sizeBytes: 24000000,
        ),
        ReleaseAssetInfo(
          name: 'timbre-v1.1.0-windows-x64-setup.exe',
          downloadUrl: 'https://github.com/ximmmi/timbre/releases/download/v1.1.0/timbre-v1.1.0-windows-x64-setup.exe',
          sizeBytes: 18500000,
        ),
        ReleaseAssetInfo(
          name: 'timbre-v1.1.0-macos.zip',
          downloadUrl: 'https://github.com/ximmmi/timbre/releases/download/v1.1.0/timbre-v1.1.0-macos.zip',
          sizeBytes: 28000000,
        ),
        ReleaseAssetInfo(
          name: 'timbre-v1.1.0-macos.dmg',
          downloadUrl: 'https://github.com/ximmmi/timbre/releases/download/v1.1.0/timbre-v1.1.0-macos.dmg',
          sizeBytes: 26000000,
        ),
      ];

      final win = UpdateService.selectAssetForPlatform(
        assets,
        isWindowsOverride: true,
        isMacOsOverride: false,
      );
      expect(win?.name, 'timbre-v1.1.0-windows-x64-setup.exe');

      final mac = UpdateService.selectAssetForPlatform(
        assets,
        isWindowsOverride: false,
        isMacOsOverride: true,
      );
      expect(mac?.name, 'timbre-v1.1.0-macos.dmg');

      // Fallback to .zip when installer assets are absent
      final zipOnly = assets.where((a) => a.name.endsWith('.zip')).toList(growable: false);
      expect(
        UpdateService.selectAssetForPlatform(zipOnly, isWindowsOverride: true, isMacOsOverride: false)?.name,
        'timbre-v1.1.0-windows-x64.zip',
      );
      expect(
        UpdateService.selectAssetForPlatform(zipOnly, isWindowsOverride: false, isMacOsOverride: true)?.name,
        'timbre-v1.1.0-macos.zip',
      );
    });

    test('parses GitHub /releases/latest JSON, handles 404 & errors, and downloads with progress', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final tempDir = await Directory.systemTemp.createTemp('timbre_update_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      // 1. HTTP 404 (no releases published yet) -> cleanly upToDate
      final notFoundClient = MockClient((_) async => http.Response('Not Found', 404));
      final notFoundSvc = UpdateService(client: notFoundClient, currentVersion: '1.0.0');
      final r404 = await notFoundSvc.checkLatestRelease();
      expect(r404.isSuccess, isTrue);
      expect(r404.hasUpdate, isFalse);

      // 2. HTTP 500 -> clean failure without throwing
      final errClient = MockClient((_) async => http.Response('Server Error', 500));
      final errSvc = UpdateService(client: errClient, currentVersion: '1.0.0');
      final r500 = await errSvc.checkLatestRelease();
      expect(r500.isSuccess, isFalse);
      expect(r500.errorMessage, contains('500'));

      // 3. HTTP 200 with v1.1.0 release + streaming download
      final fakePayload = List<int>.filled(4096, 0x5A);
      final releasePayload = jsonEncode({
        'tag_name': 'v1.1.0',
        'name': 'Timbre v1.1.0',
        'body': '## Highlights\n- Faster BLE sync\n- New speaker profiles',
        'html_url': 'https://github.com/ximmmi/timbre/releases/tag/v1.1.0',
        'published_at': '2026-12-01T10:00:00Z',
        'assets': [
          {
            'name': 'timbre-v1.1.0-windows-x64-setup.exe',
            'browser_download_url':
                'https://github.com/ximmmi/timbre/releases/download/v1.1.0/timbre-v1.1.0-windows-x64-setup.exe',
            'size': fakePayload.length,
            'content_type': 'application/vnd.microsoft.portable-executable',
          },
          {
            'name': 'timbre-v1.1.0-macos.dmg',
            'browser_download_url':
                'https://github.com/ximmmi/timbre/releases/download/v1.1.0/timbre-v1.1.0-macos.dmg',
            'size': fakePayload.length,
            'content_type': 'application/x-apple-diskimage',
          },
        ],
      });

      final okClient = MockClient.streaming((request, _) async {
        if (request.url.path.endsWith('/releases/latest')) {
          return http.StreamedResponse(
            Stream<List<int>>.value(utf8.encode(releasePayload)),
            200,
          );
        }
        return http.StreamedResponse(
          Stream<List<int>>.fromIterable([
            fakePayload.sublist(0, 2048),
            fakePayload.sublist(2048),
          ]),
          200,
          contentLength: fakePayload.length,
        );
      });

      final controller = AppController(
        catalog: CatalogRepository(),
        updateService: UpdateService(
          client: okClient,
          currentVersion: '1.0.0',
          downloadDirectory: tempDir,
        ),
        enableDesktopIntegration: false,
      );
      await controller.initialize();

      await controller.checkForUpdates();
      expect(controller.updateState.phase, UpdatePhase.available);
      expect(controller.updateState.hasUpdate, isTrue);
      expect(controller.hasAvailableUpdate, isTrue);
      expect(controller.updateState.latestRelease?.tagName, 'v1.1.0');
      expect(controller.updateState.latestRelease?.recommendedAsset, isNotNull);

      await controller.downloadUpdate();
      expect(controller.updateState.phase, UpdatePhase.downloaded);
      expect(controller.updateState.downloadProgress, 1.0);
      expect(controller.updateState.downloadedFilePath, isNotNull);
      expect(await File(controller.updateState.downloadedFilePath!).length(), fakePayload.length);

      controller.dismissUpdate();
      expect(controller.hasAvailableUpdate, isFalse);

      // Reject non-HTTPS URLs cleanly
      expect(await UpdateService.openExternalUrl('http://example.com'), isFalse);
      expect(await UpdateService.openExternalUrl('file:///C:/Windows/win.ini'), isFalse);
      expect(await UpdateService.openExternalUrl('javascript:alert(1)'), isFalse);

      controller.dispose();
    });

    test('cancelDownload resolves downloadAsset promptly to null and deletes .part file', () async {
      final tempDir = await Directory.systemTemp.createTemp('timbre_cancel_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final chunkStream = StreamController<List<int>>();
      final firstChunkDelivered = Completer<void>();
      final slowClient = MockClient.streaming((request, _) async {
        return http.StreamedResponse(
          chunkStream.stream,
          200,
          contentLength: 8192,
        );
      });

      final service = UpdateService(
        client: slowClient,
        downloadDirectory: tempDir,
      );
      const asset = ReleaseAssetInfo(
        name: 'timbre-v1.2.0-windows-x64.zip',
        downloadUrl: 'https://github.com/ximmmi/timbre/releases/download/v1.2.0/timbre-v1.2.0-windows-x64.zip',
        sizeBytes: 8192,
      );

      final downloadFuture = service.downloadAsset(
        asset,
        onProgress: (received, _) {
          if (received > 0 && !firstChunkDelivered.isCompleted) {
            firstChunkDelivered.complete();
          }
        },
      );

      chunkStream.add(List<int>.filled(1024, 0xAB));
      await firstChunkDelivered.future.timeout(const Duration(seconds: 2));

      await service.cancelDownload();
      final result = await downloadFuture.timeout(const Duration(seconds: 2));
      expect(result, isNull);

      final leftover = tempDir.listSync();
      expect(leftover, isEmpty);

      await chunkStream.close();
      service.dispose();
    });
  });
}
