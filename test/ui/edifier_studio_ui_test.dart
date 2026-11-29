import 'dart:convert';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timbre/app/timbre_app.dart';
import 'package:timbre/core/core.dart';
import 'package:timbre/ui/edifier_studio_shell.dart';

class _OfflineStubHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(const Stream<List<int>>.empty(), 404);
  }
}

class _JsonStubHttpClient extends http.BaseClient {
  _JsonStubHttpClient(this.body);

  final String body;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final bytes = utf8.encode(body);
    return http.StreamedResponse(
      Stream<List<int>>.value(bytes),
      200,
      contentLength: bytes.length,
      headers: const {'content-type': 'application/json'},
    );
  }
}

Future<AppController> _createDemoController(
  WidgetTester tester, {
  UpdateService? updateService,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final catalog = CatalogRepository();
  await tester.runAsync(catalog.load);
  final imageCache = ImageCacheService(client: _OfflineStubHttpClient());
  final demo = DemoEdifierBleService(
    catalog: catalog,
    simulatedLatency: Duration.zero,
  );
  final controller = AppController(
    catalog: catalog,
    imageCache: imageCache,
    updateService: updateService ?? UpdateService(client: _OfflineStubHttpClient()),
    demoBleService: demo,
    enableDesktopIntegration: false,
  );
  await controller.initialize();
  controller.setKeepAliveEnabled(false);
  return controller;
}

Future<void> _pumpStudioApp(
  WidgetTester tester,
  AppController controller, {
  Size surfaceSize = const Size(1120, 740),
}) async {
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    TimbreApp(
      controller: controller,
      shellBuilder: (_, c) => EdifierStudioShell(controller: c),
    ),
  );
  // Advance past entrance animations (do not use pumpAndSettle because live status dot pulses).
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  testWidgets('Renders Dark and Light themes cleanly at 1120x740 and 920x640', (tester) async {
    final controller = await _createDemoController(tester);
    addTearDown(controller.dispose);

    await _pumpStudioApp(tester, controller, surfaceSize: const Size(1120, 740));

    expect(find.byKey(const Key('hero_speaker_stage')), findsOneWidget);
    expect(find.byKey(const Key('volume_deck')), findsOneWidget);
    expect(find.byKey(const Key('input_source_switcher')), findsOneWidget);
    expect(find.byKey(const Key('scene_presets_strip')), findsOneWidget);
    expect(controller.settings.themePreference, AppThemePreference.dark);

    // Brand is Timbre with synthetic demo MAC address
    expect(find.text('Timbre'), findsWidgets);
    expect(find.text('Edifier Studio'), findsNothing);
    expect(find.textContaining('AA:BB:CC:DD:'), findsWidgets);

    // Verify no duplicate Demo Mode or Scan buttons exist
    expect(find.byKey(const Key('demo_mode_toggle')), findsOneWidget);
    expect(find.byKey(const Key('sidebar_scan_button')), findsOneWidget);

    // Connected speaker is always listed in sidebar (never empty state)
    expect(find.text('未发现 Edifier 蓝牙音箱'), findsNothing);

    // Toggle to Light theme and hover an EQ profile tile (verifying smooth non-black hover)
    await tester.tap(find.byKey(const Key('theme_toggle_button')));
    await tester.pump(const Duration(milliseconds: 260));
    expect(controller.settings.themePreference, AppThemePreference.light);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    final eqTile = find.byKey(const Key('console_eq_monitor'));
    await gesture.moveTo(tester.getCenter(eqTile));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump(const Duration(milliseconds: 160));
    expect(tester.takeException(), isNull);

    // Resize to minimum desktop window dimensions (920x640) — assert zero overflow
    tester.view.physicalSize = const Size(920, 640);
    await tester.pump(const Duration(milliseconds: 260));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Switches zh-CN and en-US localization instantly', (tester) async {
    final controller = await _createDemoController(tester);
    addTearDown(controller.dispose);

    await _pumpStudioApp(tester, controller);

    // Default Simplified Chinese
    expect(find.text('主控制台'), findsOneWidget);
    expect(find.text('释放蓝牙'), findsOneWidget);
    expect(find.text('一键场景'), findsOneWidget);

    // Toggle to English
    await tester.tap(find.byKey(const Key('locale_toggle_button')));
    await tester.pump(const Duration(milliseconds: 260));

    expect(controller.settings.localePreference, AppLocalePreference.enUs);
    expect(find.text('Console'), findsOneWidget);
    expect(find.text('Release BLE'), findsOneWidget);
    expect(find.text('Scene Presets'), findsOneWidget);
  });

  testWidgets('Demo Mode controls: volume, mute, input source, colorway, sidebar & Release BLE', (tester) async {
    final controller = await _createDemoController(tester);
    addTearDown(controller.dispose);

    await _pumpStudioApp(tester, controller);

    // Volume step +1 and mute toggle
    final initialVol = controller.deviceState.volume;
    await tester.tap(find.byKey(const Key('volume_step_plus1')));
    await tester.pump(const Duration(milliseconds: 180));
    expect(controller.deviceState.volume, initialVol + 1);

    await tester.tap(find.byKey(const Key('mute_toggle_button')));
    await tester.pump(const Duration(milliseconds: 180));
    expect(controller.deviceState.isMuted, isTrue);

    await tester.tap(find.byKey(const Key('mute_toggle_button')));
    await tester.pump(const Duration(milliseconds: 180));
    expect(controller.deviceState.isMuted, isFalse);

    // Switch Input Source to Bluetooth -> verify N300 hides Enter Pairing & Touch Light pills
    await tester.tap(find.byKey(const Key('input_source_bluetooth')));
    await tester.pump(const Duration(milliseconds: 240));
    expect(controller.deviceState.inputSource, SpeakerInputSource.bluetooth);
    expect(find.byKey(const Key('quick_touch_light_toggle')), findsNothing);
    expect(find.byKey(const Key('quick_bt_pair_button')), findsNothing);
    expect(find.byKey(const Key('quick_bt_disconnect_button')), findsOneWidget);

    // Hardware Colorway finish selector only renders when distinct finish photos exist
    final model = controller.activeModel!;
    if (model.hasDistinctColorImages) {
      final secondVariant = model.colorVariants[1];
      await tester.tap(find.byKey(Key('color_swatch_${secondVariant.id}')));
      await tester.pump(const Duration(milliseconds: 240));
      expect(controller.activeColorVariant?.id, secondVariant.id);
    } else {
      expect(find.text('机身配色'), findsNothing);
      if (model.colorVariants.isNotEmpty) {
        expect(
          find.byKey(Key('color_swatch_${model.colorVariants.first.id}')),
          findsNothing,
        );
      }
    }

    // Collapse & expand left sidebar without overflow
    await tester.tap(find.byKey(const Key('sidebar_toggle_button')));
    await tester.pump(const Duration(milliseconds: 260));
    expect(controller.settings.sidebarCollapsed, isTrue);
    await tester.tap(find.byKey(const Key('sidebar_toggle_button')));
    await tester.pump(const Duration(milliseconds: 260));
    expect(controller.settings.sidebarCollapsed, isFalse);

    // 1-Click Release BLE -> disconnected + Reconnect restores connection
    await tester.tap(find.byKey(const Key('release_ble_button')));
    await tester.pump(const Duration(milliseconds: 260));
    expect(controller.deviceState.isConnected, isFalse);
    expect(find.byKey(const Key('reconnect_ble_button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('reconnect_ble_button')));
    await tester.pump(const Duration(milliseconds: 260));
    expect(controller.deviceState.isConnected, isTrue);
  });

  testWidgets('Applies built-in Scene Preset and creates a custom Scene via ShadDialog', (tester) async {
    final controller = await _createDemoController(tester);
    addTearDown(controller.dispose);

    await _pumpStudioApp(tester, controller);

    // Apply Cinema built-in scene
    final cinemaChip = find.byKey(const Key('scene_chip_scene_cinema'));
    await tester.ensureVisible(cinemaChip);
    await tester.tap(cinemaChip);
    await tester.pump(const Duration(milliseconds: 240));

    expect(controller.activeSceneId, 'scene_cinema');
    expect(controller.deviceState.eqPreset, EqPresetId.movie);

    // Create a new custom scene via ShadDialog
    final beforeCount = controller.scenes.length;
    final newSceneBtn = find.byKey(const Key('new_scene_button'));
    await tester.ensureVisible(newSceneBtn);
    await tester.tap(newSceneBtn);
    await tester.pump(const Duration(milliseconds: 280));

    expect(find.byKey(const Key('scene_name_input')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('scene_name_input')), '深夜听歌');
    await tester.pump(const Duration(milliseconds: 120));

    await tester.tap(find.byKey(const Key('save_scene_confirm_button')));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));

    expect(controller.scenes.length, beforeCount + 1);
    expect(find.text('深夜听歌'), findsOneWidget);
  });

  testWidgets('Custom EQ Curve Studio interaction and Reset Flat', (tester) async {
    final controller = await _createDemoController(tester);
    addTearDown(controller.dispose);

    await _pumpStudioApp(tester, controller);

    // Switch to EQ Studio tab
    await tester.tap(find.byKey(const Key('nav_tab_eq')));
    await tester.pump(const Duration(milliseconds: 280));

    expect(find.byKey(const Key('eq_studio_view')), findsOneWidget);
    expect(find.byKey(const Key('eq_curve_editor')), findsOneWidget);

    // Select Monitor preset
    await tester.tap(find.byKey(const Key('eq_preset_card_monitor')));
    await tester.pump(const Duration(milliseconds: 260));
    expect(controller.deviceState.eqPreset, EqPresetId.monitor);

    // Switch to Music preset, then tap EQ canvas so custom curve seeds from preset gains
    await tester.tap(find.byKey(const Key('eq_preset_card_music')));
    await tester.pump(const Duration(milliseconds: 260));
    expect(controller.deviceState.eqPreset, EqPresetId.music);

    // Tap near the top-left of the EQ curve canvas to boost low-band gain -> switches to Custom
    final canvasFinder = find.byKey(const Key('eq_curve_canvas'));
    final rect = tester.getRect(canvasFinder);
    await tester.tapAt(Offset(rect.left + 60, rect.top + 35));
    await tester.pump(const Duration(milliseconds: 200));

    expect(controller.deviceState.eqPreset, EqPresetId.custom);
    expect(controller.deviceState.customEq.isFlat, isFalse);
    // Every seeded & dragged band must be quantized to exact 0.5 dB hardware steps
    for (final band in controller.deviceState.customEq.bands) {
      final doubled = band.gainDb * 2;
      expect((doubled - doubled.round()).abs(), lessThan(1e-6));
    }

    // Reset Flat brings all bands back to 0.0 dB
    await tester.tap(find.byKey(const Key('eq_reset_flat_button')));
    await tester.pump(const Duration(milliseconds: 260));
    expect(controller.deviceState.customEq.isFlat, isTrue);
  });

  testWidgets('Settings view: capability controls, Factory Reset double-confirmation, and BLE logs', (tester) async {
    final controller = await _createDemoController(tester);
    addTearDown(controller.dispose);

    await _pumpStudioApp(tester, controller);

    // Switch to Settings tab
    await tester.tap(find.byKey(const Key('nav_tab_settings')));
    await tester.pump(const Duration(milliseconds: 280));

    expect(find.byKey(const Key('settings_view')), findsOneWidget);
    expect(find.byKey(const Key('ble_log_panel')), findsOneWidget);
    expect(controller.logs, isNotEmpty);

    // Verify N300 strictly hides unsupported hardware controls
    expect(find.byKey(const Key('setting_touch_light_switch')), findsNothing);
    expect(find.byKey(const Key('setting_auto_standby_switch')), findsNothing);
    expect(find.byKey(const Key('bt_enter_pairing_button')), findsNothing);
    expect(find.text('定时休眠'), findsNothing);
    expect(find.text('提示音量'), findsNothing);

    // Verify N300 exposes genuine hardware controls: Prompt Tone, Motion Light, LDAC, BT Disconnect
    expect(find.byKey(const Key('setting_prompt_tone_switch')), findsOneWidget);
    expect(find.byKey(const Key('setting_motion_sensor_light')), findsOneWidget);
    expect(find.byKey(const Key('setting_ldac_mode')), findsOneWidget);
    expect(find.byKey(const Key('bt_disconnect_audio_button')), findsOneWidget);

    // Test Motion Sensor Light discrete Wake Duration (20s -> idx 2) & Sensing Distance (Near -> idx 2)
    final durChip = find.byKey(const Key('motion_light_duration_2'));
    await tester.ensureVisible(durChip);
    await tester.tap(durChip);
    await tester.pump(const Duration(milliseconds: 180));
    expect(controller.deviceState.motionLightDurationIndex, 2);

    final distChip = find.byKey(const Key('motion_light_distance_2'));
    await tester.ensureVisible(distChip);
    await tester.tap(distChip);
    await tester.pump(const Duration(milliseconds: 180));
    expect(controller.deviceState.motionLightDistanceIndex, 2);

    // Test LDAC mode switch opens BT-reboot confirmation dialog before applying
    final targetLdac = (controller.deviceState.ldacModeIndex ?? 0) == 2 ? 1 : 2;
    final ldacTargetChip = find.byKey(Key('ldac_mode_$targetLdac'));
    await tester.ensureVisible(ldacTargetChip);
    await tester.tap(ldacTargetChip);
    await tester.pump(const Duration(milliseconds: 260));
    expect(find.byKey(const Key('ldac_confirm_button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ldac_confirm_button')));
    await tester.pump(const Duration(milliseconds: 260));
    expect(controller.deviceState.ldacModeIndex, targetLdac);

    // Clear BLE logs
    final clearBtn = find.byKey(const Key('clear_ble_logs_button'));
    await tester.ensureVisible(clearBtn);
    await tester.tap(clearBtn);
    await tester.pump(const Duration(milliseconds: 160));
    expect(controller.logs, isEmpty);

    // Open double-confirmation Factory Reset dialog
    final resetBtn = find.byKey(const Key('factory_reset_button'));
    await tester.ensureVisible(resetBtn);
    await tester.tap(resetBtn);
    await tester.pump(const Duration(milliseconds: 280));

    expect(find.byKey(const Key('factory_reset_checkbox')), findsOneWidget);
    // Tap checkbox to enable confirm button, then confirm
    final checkbox = find.byKey(const Key('factory_reset_checkbox'));
    await tester.tap(checkbox);
    await tester.pump(const Duration(milliseconds: 180));
    expect(
      tester.widget<ShadCheckbox>(checkbox).value,
      isTrue,
      reason: 'Checkbox must become checked before confirming factory reset',
    );
    await tester.tap(find.byKey(const Key('factory_reset_final_confirm')));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));

    // Demo factory reset emits a log entry and resets EQ to music
    expect(controller.deviceState.eqPreset, EqPresetId.music);
    expect(controller.logs, isNotEmpty);
  });

  testWidgets('Multi-image colorway swatches render & settings slider commits once on drag end', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final customModel = SpeakerModelSpec(
      id: 'test_multi',
      nameZh: '漫步者 测试双色版',
      nameEn: 'Edifier Test Multi',
      shortName: 'TestMulti',
      series: 'Studio Series',
      colorVariants: const [
        SpeakerColorVariant(
          id: 'white',
          nameZh: '丝绸白',
          nameEn: 'Silk White',
          hexColor: '#F4F4F5',
          imageUrl: 'https://example.invalid/white.png',
        ),
        SpeakerColorVariant(
          id: 'black',
          nameZh: '缎面黑',
          nameEn: 'Satin Black',
          hexColor: '#18181B',
          imageUrl: 'https://example.invalid/black.png',
        ),
      ],
      capabilities: const SpeakerCapabilities(
        supportsPromptTone: true,
        supportsPromptToneVolume: true,
        supportsMotionSensorLight: false,
      ),
    );
    final catalog = CatalogRepository();
    catalog.loadFromJsonString(jsonEncode([customModel.toJson()]));

    var promptVolumeWrites = 0;
    final demo = _CountingDemoBleService(
      catalog: catalog,
      onPromptVolumeWrite: () => promptVolumeWrites++,
    );
    final controller = AppController(
      catalog: catalog,
      imageCache: ImageCacheService(client: _OfflineStubHttpClient()),
      updateService: UpdateService(client: _OfflineStubHttpClient()),
      demoBleService: demo,
      enableDesktopIntegration: false,
    );
    await controller.initialize();
    controller.setKeepAliveEnabled(false);
    addTearDown(controller.dispose);

    await _pumpStudioApp(tester, controller);

    // Distinct colorway photos -> swatches MUST appear and switch cleanly
    expect(find.byKey(const Key('color_swatch_white')), findsOneWidget);
    expect(find.byKey(const Key('color_swatch_black')), findsOneWidget);
    await tester.tap(find.byKey(const Key('color_swatch_black')));
    await tester.pump(const Duration(milliseconds: 220));
    expect(controller.activeColorVariant?.id, 'black');

    // Switch to Settings tab and drag Prompt Tone Volume slider smoothly -> only 1 BLE write on release!
    await tester.tap(find.byKey(const Key('nav_tab_settings')));
    await tester.pump(const Duration(milliseconds: 280));
    final sliderFinder = find.byKey(const Key('setting_prompt_tone_volume_slider'));
    expect(sliderFinder, findsOneWidget);

    final sliderRect = tester.getRect(find.descendant(of: sliderFinder, matching: find.byType(ShadSlider)));
    final drag = await tester.startGesture(Offset(sliderRect.left + sliderRect.width * 0.6, sliderRect.center.dy));
    await tester.pump(const Duration(milliseconds: 30));
    for (final frac in const [0.55, 0.50, 0.45, 0.40, 0.35, 0.30, 0.25]) {
      await drag.moveTo(Offset(sliderRect.left + sliderRect.width * frac, sliderRect.center.dy));
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(promptVolumeWrites, 0, reason: 'Slider must not spam BLE writes mid-drag');
    await drag.up();
    await tester.pump(const Duration(milliseconds: 120));
    expect(promptVolumeWrites, 1, reason: 'Slider must commit exactly once on release');
  });

  testWidgets('Hi-Res Gold/Gray badge renders accurately across USB, BT LDAC ON/OFF, Dark/Light & disconnect', (tester) async {
    final controller = await _createDemoController(tester);
    addTearDown(controller.dispose);

    await _pumpStudioApp(tester, controller);

    // 1. N300 starts in USB mode -> Wired Hi-Res Gold active (`0x05`)
    expect(find.byKey(const Key('hires_badge_strip')), findsOneWidget);
    final wiredGoldFinder = find.byKey(const Key('hires_badge_wired_active'));
    expect(wiredGoldFinder, findsOneWidget);
    final wiredImg = tester.widget<Image>(
      find.descendant(of: wiredGoldFinder, matching: find.byType(Image)),
    );
    expect(
      (wiredImg.image as AssetImage).assetName,
      'assets/icons/hires/icon_audio_hi_res_line_on.png',
    );

    // 2. Switch to Bluetooth (Demo defaults LDAC ON -> Wireless Hi-Res Gold `0x04`)
    await tester.tap(find.byKey(const Key('input_source_bluetooth')));
    await tester.pump(const Duration(milliseconds: 280));
    final wirelessGoldFinder = find.byKey(const Key('hires_badge_wireless_active'));
    expect(wirelessGoldFinder, findsOneWidget);
    final wirelessDarkImg = tester.widget<Image>(
      find.descendant(of: wirelessGoldFinder, matching: find.byType(Image)),
    );
    expect(
      (wirelessDarkImg.image as AssetImage).assetName,
      'assets/icons/hires/icon_audio_hi_res_on_white.png',
    );

    // 3. Toggle to Light theme -> Wireless Gold switches to dark-label asset (`_on_black.png`)
    await tester.tap(find.byKey(const Key('theme_toggle_button')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final wirelessLightImg = tester.widget<Image>(
      find.descendant(of: wirelessGoldFinder, matching: find.byType(Image)),
    );
    expect(
      (wirelessLightImg.image as AssetImage).assetName,
      'assets/icons/hires/icon_audio_hi_res_on_black.png',
    );

    // 4. Turn LDAC OFF -> Wireless badge transitions to Gray Inactive (`0x00`, `_off_black.png`)
    await controller.setLdacMode(0);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final wirelessGrayFinder = find.byKey(const Key('hires_badge_wireless_inactive'));
    expect(wirelessGrayFinder, findsOneWidget);
    final wirelessGrayImg = tester.widget<Image>(
      find.descendant(of: wirelessGrayFinder, matching: find.byType(Image)),
    );
    expect(
      (wirelessGrayImg.image as AssetImage).assetName,
      'assets/icons/hires/icon_audio_hi_res_off_black.png',
    );

    // 5. Disconnected -> Hi-Res badge strip hides completely
    await tester.tap(find.byKey(const Key('release_ble_button')));
    await tester.pump(const Duration(milliseconds: 260));
    expect(find.byKey(const Key('hires_badge_strip')), findsNothing);
  });

  testWidgets('About Timbre panel, GitHub auto-update check, badge dot, and UpdateDialog', (tester) async {
    final mockReleaseJson = jsonEncode({
      'tag_name': 'v1.1.0',
      'name': 'Timbre v1.1.0',
      'body': '- Added studio EQ curve export\n- Improved Bluetooth reconnect stability',
      'html_url': 'https://github.com/ximmmi/timbre/releases/tag/v1.1.0',
      'assets': [
        {
          'name': 'timbre-1.1.0-windows-x64.zip',
          'browser_download_url':
              'https://github.com/ximmmi/timbre/releases/download/v1.1.0/timbre-1.1.0-windows-x64.zip',
          'size': 24 * 1024 * 1024,
        },
        {
          'name': 'timbre-1.1.0-macos.zip',
          'browser_download_url':
              'https://github.com/ximmmi/timbre/releases/download/v1.1.0/timbre-1.1.0-macos.zip',
          'size': 28 * 1024 * 1024,
        },
      ],
    });

    final controller = await _createDemoController(
      tester,
      updateService: UpdateService(
        client: _JsonStubHttpClient(mockReleaseJson),
        currentVersion: '1.0.0',
      ),
    );
    addTearDown(controller.dispose);

    await _pumpStudioApp(tester, controller);

    // Switch to Settings tab and scroll to About Timbre panel
    await tester.tap(find.byKey(const Key('nav_tab_settings')));
    await tester.pump(const Duration(milliseconds: 280));

    final aboutPanel = find.byKey(const Key('about_timbre_panel'));
    await tester.ensureVisible(aboutPanel);
    expect(aboutPanel, findsOneWidget);
    expect(find.text('Ming'), findsOneWidget);
    expect(find.text('MIT License'), findsOneWidget);
    expect(find.byKey(const Key('about_github_button')), findsOneWidget);
    expect(find.byKey(const Key('about_issues_button')), findsOneWidget);

    // Expand collapsible Legal & Disclaimers note
    final legalToggle = find.byKey(const Key('about_legal_toggle'));
    await tester.ensureVisible(legalToggle);
    await tester.tap(legalToggle);
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.byKey(const Key('about_legal_body')), findsOneWidget);

    // Trigger manual Check for Updates -> shows Settings badge dot, View Update button & opens UpdateDialog
    final checkBtn = find.byKey(const Key('check_updates_button'));
    await tester.ensureVisible(checkBtn);
    await tester.tap(checkBtn);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }

    expect(find.byKey(const Key('nav_settings_update_dot')), findsOneWidget);
    expect(find.byKey(const Key('update_dialog')), findsOneWidget);
    expect(find.text('v1.0.0 → v1.1.0'), findsOneWidget);
    expect(find.byKey(const Key('update_download_button')), findsOneWidget);
    expect(find.byKey(const Key('update_open_releases_button')), findsOneWidget);

    // Closing dialog dismisses badge dot cleanly while keeping View Update button accessible
    await tester.tap(find.byKey(const Key('update_close_button')));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(find.byKey(const Key('update_dialog')), findsNothing);
    expect(find.byKey(const Key('nav_settings_update_dot')), findsNothing);
    expect(find.byKey(const Key('view_update_button')), findsOneWidget);
  });
}

class _CountingDemoBleService extends DemoEdifierBleService {
  _CountingDemoBleService({
    required super.catalog,
    required this.onPromptVolumeWrite,
  }) : super(simulatedLatency: Duration.zero);

  final VoidCallback onPromptVolumeWrite;

  @override
  Future<void> setPromptToneVolume(int volume) {
    onPromptVolumeWrite();
    return super.setPromptToneVolume(volume);
  }
}
