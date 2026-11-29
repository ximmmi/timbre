import '../app_metadata.dart';
import '../models/eq_models.dart';
import '../models/hires_badge_state.dart';
import '../models/speaker_model.dart';
import '../models/speaker_state.dart';

/// Complete zh-CN / en-US bilingual string catalog for Timbre.
class AppStrings {
  const AppStrings._(this.isZh);

  factory AppStrings.of(String languageCode) =>
      languageCode.startsWith('zh') ? zh : en;

  static const AppStrings zh = AppStrings._(true);
  static const AppStrings en = AppStrings._(false);

  final bool isZh;
  String get languageCode => isZh ? 'zh' : 'en';

  String _t(String zhText, String enText) => isZh ? zhText : enText;

  // Brand & Shell
  String get appName => AppMetadata.appName;
  String get appSubtitle => _t(AppMetadata.taglineZh, AppMetadata.taglineEn);
  String get sidebarTitle => _t('我的音箱', 'Speakers');
  String get connectedSpeaker => _t('当前连接', 'Connected');
  String get savedDevices => _t('已知设备', 'Saved Speakers');
  String get discoveredDevices => _t('附近设备', 'Nearby Devices');
  String get demoDevices => _t('离线体验设备', 'Offline Demo Speakers');
  String get scanDevices => _t('扫描设备', 'Scan');
  String get scanning => _t('正在扫描...', 'Scanning...');
  String get stopScan => _t('停止扫描', 'Stop');
  String get noDevicesFound => _t('未发现 Edifier 蓝牙音箱', 'No Edifier BLE speakers found');
  String get noDevicesHint => _t(
        '请确保音箱已通电并处于蓝牙可发现状态，然后点击扫描设备。',
        'Ensure your speaker is powered on and discoverable, then click Scan.',
      );
  String get readyToReconnect => _t('可快速重连', 'Ready to reconnect');
  String get collapseSidebar => _t('收起侧栏', 'Collapse sidebar');
  String get expandSidebar => _t('展开侧栏', 'Expand sidebar');

  // Connection & BLE Actions
  String get releaseBle => _t('释放蓝牙', 'Release BLE');
  String get reconnectBle => _t('重新连接', 'Reconnect');
  String get connect => _t('连接', 'Connect');
  String get disconnect => _t('断开连接', 'Disconnect');
  String get demoMode => _t('演示模式', 'Demo Mode');
  String get exitDemoMode => _t('退出演示', 'Exit Demo');
  String get liveHardwareMode => _t('真实硬件', 'Live Hardware');
  String get refreshState => _t('刷新状态', 'Refresh');

  String connectionStatusLabel(BleConnectionStatus status) => switch (status) {
        BleConnectionStatus.disconnected => _t('未连接', 'Disconnected'),
        BleConnectionStatus.scanning => _t('扫描中', 'Scanning'),
        BleConnectionStatus.connecting => _t('连接中...', 'Connecting...'),
        BleConnectionStatus.connected => _t('已连接', 'Connected'),
        BleConnectionStatus.releasing => _t('正在释放...', 'Releasing...'),
        BleConnectionStatus.reconnecting => _t('重连中...', 'Reconnecting...'),
        BleConnectionStatus.error => _t('连接异常', 'Error'),
      };

  // Hero & Color Variants
  String get firmware => _t('固件版本', 'Firmware');
  String get finishColor => _t('机身配色', 'Finish');
  String get signalStrength => _t('信号强度', 'Signal');
  String get classicBtAddress => _t('经典蓝牙地址', 'Classic BT');

  // Hi-Res Gold Badges (0x68)
  String get hiResWiredTitle => 'Hi-Res AUDIO';
  String get hiResWirelessTitle => 'Hi-Res AUDIO WIRELESS';
  String get hiResStatusActive => _t('已触发', 'Active');
  String get hiResStatusInactive => _t('未触发', 'Inactive');

  String hiResBadgeTitle(HiResBadgeKind kind) =>
      kind == HiResBadgeKind.wired ? hiResWiredTitle : hiResWirelessTitle;

  String hiResTooltip(HiResBadgeItem badge, int? decodingCode) {
    final title = hiResBadgeTitle(badge.kind);
    final status = badge.isActive ? hiResStatusActive : hiResStatusInactive;
    final codeTag = decodingCode != null
        ? ' (0x${decodingCode.toRadixString(16).padLeft(2, '0').toUpperCase()})'
        : '';
    final detail = switch ((badge.kind, badge.isActive)) {
      (HiResBadgeKind.wired, true) => _t(
          '当前有线通道已触发 Hi-Res 高解析音频$codeTag',
          'Wired Hi-Res Audio is active on the current input$codeTag',
        ),
      (HiResBadgeKind.wired, false) => _t(
          '当前有线通道未触发 Hi-Res（请使用高解析 USB / AUX 音频流播放）',
          'Wired Hi-Res not triggered (play a high-res USB / AUX audio stream)',
        ),
      (HiResBadgeKind.wireless, true) => _t(
          '当前蓝牙已触发 LDAC / Hi-Res 高解析无线音频$codeTag',
          'Bluetooth LDAC / Hi-Res Wireless is active$codeTag',
        ),
      (HiResBadgeKind.wireless, false) => _t(
          '当前未触发无线金标（需在蓝牙模式下连接支持 LDAC 的设备并在设置中开启 LDAC）',
          'Wireless Hi-Res inactive (requires Bluetooth mode with LDAC enabled on both speaker and source)',
        ),
    };
    return '$title · $status\n$detail';
  }

  // Audio Controls
  String get inputSource => _t('音源输入', 'Input Source');
  String get volume => _t('主音量', 'Master Volume');
  String get mute => _t('静音', 'Mute');
  String get unmute => _t('取消静音', 'Unmute');
  String get muted => _t('已静音', 'Muted');

  String inputSourceLabel(SpeakerInputSource source) => switch (source) {
        SpeakerInputSource.usb => 'USB',
        SpeakerInputSource.bluetooth => _t('蓝牙', 'Bluetooth'),
        SpeakerInputSource.aux => 'AUX',
        SpeakerInputSource.optical => _t('光纤', 'Optical'),
        SpeakerInputSource.coaxial => _t('同轴', 'Coaxial'),
        SpeakerInputSource.lineIn => _t('线路输入', 'Line In'),
        SpeakerInputSource.hdmi => 'HDMI',
        SpeakerInputSource.wifi => 'Wi-Fi',
      };

  // Scene Presets
  String get scenePresets => _t('一键场景', 'Scene Presets');
  String get newScene => _t('新建场景', 'New Scene');
  String get editScene => _t('编辑场景', 'Edit Scene');
  String get deleteScene => _t('删除场景', 'Delete Scene');
  String get sceneName => _t('场景名称', 'Scene Name');
  String get sceneNamePlaceholder => _t('例如：深夜专注 / 游戏开黑', 'e.g. Late Focus / Gaming');
  String get targetVolume => _t('目标音量', 'Target Volume');
  String get saveScene => _t('保存场景', 'Save Scene');
  String get cancel => _t('取消', 'Cancel');
  String get confirm => _t('确认', 'Confirm');

  // EQ Studio
  String get eqStudio => _t('声学均衡器', 'Acoustic EQ');
  String get eqPresets => _t('音效模式', 'Sound Profiles');
  String get customEqEditor => _t('自定义多段均衡曲线', 'Custom Multi-Band EQ');
  String get resetFlat => _t('归零重置', 'Reset Flat');
  String get gainDb => _t('增益 (dB)', 'Gain (dB)');
  String get qFactor => _t('Q 值', 'Q Factor');
  String get dragNodesHint => _t('拖动频点或滑块微调声学曲线', 'Drag curve nodes or sliders to sculpt sound');

  String eqPresetLabel(EqPresetId preset) => switch (preset) {
        EqPresetId.music => _t('音乐', 'Music'),
        EqPresetId.monitor => _t('监听', 'Monitor'),
        EqPresetId.movie => _t('电影', 'Movie'),
        EqPresetId.game => _t('游戏', 'Game'),
        EqPresetId.vocal => _t('人声', 'Vocal'),
        EqPresetId.dynamicMode => _t('动态', 'Dynamic'),
        EqPresetId.classic => _t('经典', 'Classic'),
        EqPresetId.custom => _t('自定义', 'Custom'),
      };

  String eqPresetDescription(EqPresetId preset) => switch (preset) {
        EqPresetId.music => _t('均衡耐听，宽阔声场', 'Balanced and spacious'),
        EqPresetId.monitor => _t('平直还原，精准解析', 'Flat reference response'),
        EqPresetId.movie => _t('澎湃低频，沉浸临场', 'Deep cinematic impact'),
        EqPresetId.game => _t('听声辨位，瞬态清晰', 'Crisp spatial cues'),
        EqPresetId.vocal => _t('清晰通透，人声靠前', 'Forward vocal clarity'),
        EqPresetId.dynamicMode => _t('富有律动，低频强化', 'Punchy dynamic contour'),
        EqPresetId.classic => _t('温和细腻，经典调音', 'Warm classic voicing'),
        EqPresetId.custom => _t('个性化多段 EQ 曲线', 'Personalized EQ curve'),
      };

  // Tabs & Drawers
  String get tabConsole => _t('主控制台', 'Console');
  String get tabEq => _t('EQ 调音', 'EQ Studio');
  String get tabSettings => _t('硬件与设置', 'Settings');

  // Hardware Settings
  String get hardwareSettings => _t('硬件设置', 'Hardware Settings');
  String get promptTone => _t('提示音开关', 'Prompt Tone');
  String get promptToneDesc => _t('切换音源或蓝牙连接时播放语音/提示音', 'Play prompt tones on source or Bluetooth changes');
  String get promptToneVolume => _t('提示音量', 'Prompt Volume');
  String get motionSensorLight => _t('触控感应灯光', 'Touch Motion Light');
  String get motionSensorLightDesc => _t('手部靠近音箱顶部触控区时自动点亮背光', 'Automatically illuminates touch panel when hand approaches');
  String get motionLightDuration => _t('感应亮灯时长', 'Wake Duration');
  String motionLightDurationOption(int index) => switch (index) {
        0 => _t('5 秒', '5s'),
        1 => _t('10 秒', '10s'),
        2 => _t('20 秒', '20s'),
        3 => _t('常亮', 'Always On'),
        _ => _t('10 秒', '10s'),
      };
  String get motionLightDistance => _t('感应距离', 'Sensing Distance');
  String motionLightDistanceOption(int index) => switch (index) {
        0 => _t('远', 'Far'),
        1 => _t('适中', 'Normal'),
        2 => _t('近', 'Near'),
        _ => _t('适中', 'Normal'),
      };
  String get motionLightDistanceHint => _t(
        '距离越远越易受环境干扰自动亮起；选择「近」可缩短感应距离',
        'Farther range may wake from ambient movement; choose Near to minimize accidental triggers',
      );
  String get ldacTitle => _t('LDAC 高清蓝牙解码', 'LDAC Hi-Res Audio');
  String get ldacDesc => _t(
        '蓝牙连接时开启高码率音频传输（修改后音箱将自动重启蓝牙）',
        'High-bitrate Bluetooth audio (changing LDAC reboots speaker Bluetooth)',
      );
  String ldacOption(int index) => switch (index) {
        0 => _t('关闭', 'Off'),
        1 => '44.1 / 48 kHz',
        2 => '96 kHz',
        _ => _t('关闭', 'Off'),
      };
  String get ldacConfirmTitle => _t('确认切换 LDAC 设置？', 'Change LDAC Setting?');
  String get ldacConfirmBody => _t(
        '保存 LDAC 设置后，音箱蓝牙将自动重启并短暂断开连接。是否继续？',
        'Saving LDAC settings will reboot the speaker Bluetooth module and briefly disconnect. Continue?',
      );
  String get touchLight => _t('触控灯光开关', 'Touch Panel Light');
  String get touchLightDesc => _t('控制音箱顶部触控面板背光指示', 'Control top capacitive touch panel backlight');
  String get autoStandby => _t('智能待机节能', 'Auto Standby');
  String get autoStandbyDesc => _t('无音频信号一段时间后自动进入低功耗待机', 'Enter low-power standby when idle');
  String get sleepTimer => _t('定时休眠', 'Sleep Timer');
  String get sleepTimerOff => _t('关闭', 'Off');
  String sleepTimerMinutes(int min) => _t('$min 分钟', '$min min');
  String get bluetoothActions => _t('蓝牙音频连接', 'Bluetooth Audio');
  String get enterBtPairing => _t('进入蓝牙配对', 'Enter Pairing Mode');
  String get disconnectBtAudio => _t('断开当前蓝牙设备', 'Disconnect BT Audio');
  String get dangerZone => _t('高级维护', 'Maintenance');
  String get factoryReset => _t('恢复出厂设置', 'Factory Reset');
  String get factoryResetTitle => _t('确认恢复出厂设置？', 'Confirm Factory Reset?');
  String get factoryResetBody => _t(
        '该操作将重置音箱音量、EQ 曲线与蓝牙配对记录。请再次确认是否继续。',
        'This resets speaker volume, EQ, and Bluetooth pairing records. Please confirm twice to proceed.',
      );
  String get factoryResetConfirmCheck => _t('我已了解此操作将清除音箱设置', 'I understand this clears speaker settings');

  // Desktop & BLE Preferences
  String get desktopPreferences => _t('桌面与连接偏好', 'Desktop & BLE Preferences');
  String get keepAliveTitle => _t('后台保活心跳', 'Keep-Alive Heartbeat');
  String get keepAliveDesc => _t('定时发送轻量只读查询，防止 USB 模式下 BLE 休眠断开', 'Periodic read-only poll to keep BLE awake in USB mode');
  String get keepAliveInterval => _t('心跳间隔', 'Heartbeat Interval');
  String secondsShort(int sec) => _t('$sec 秒', '${sec}s');
  String get autoReconnect => _t('断线自动重连', 'Auto-Reconnect');
  String get autoReconnectDesc => _t('连接意外中断时自动尝试重新连接', 'Automatically reconnect after unexpected drop');
  String get autoConnectLast => _t('启动时自动连接上次设备', 'Auto-Connect Last Device');
  String get launchAtStartup => _t('开机自启动', 'Launch at Login');
  String get startMinimized => _t('启动时静默最小化到托盘', 'Start Minimized to Tray');
  String get closeToTray => _t('关闭窗口时最小化到托盘', 'Minimize to Tray on Close');
  String get imageCache => _t('产品图片本地缓存', 'Product Image Cache');
  String get clearImageCache => _t('清理缓存', 'Clear Cache');

  // Theme & Language
  String get theme => _t('主题外观', 'Appearance');
  String get themeDark => _t('深色', 'Dark');
  String get themeLight => _t('浅色', 'Light');
  String get themeSystem => _t('跟随系统', 'System');
  String get language => _t('界面语言', 'Language');
  String get langZh => '简体中文';
  String get langEn => 'English';

  // Diagnostics & Logs
  String get bleDiagnostics => _t('BLE 连接与报文日志', 'BLE Connection & Packet Log');
  String get clearLogs => _t('清空日志', 'Clear');
  String get noLogsYet => _t('暂无 BLE 通信记录', 'No BLE activity recorded yet');

  // System Tray
  String get trayShowWindow => _t('显示 Timbre', 'Show Timbre');
  String get trayHideWindow => _t('隐藏到托盘', 'Hide to Tray');
  String get trayQuickInput => _t('快速切换音源', 'Input Source');
  String get trayToggleMute => _t('静音 / 取消静音', 'Toggle Mute');
  String get trayReleaseBle => _t('释放蓝牙连接', 'Release BLE');
  String get trayReconnect => _t('重新连接音箱', 'Reconnect Speaker');
  String get trayQuit => _t('退出 Timbre', 'Quit Timbre');

  // About & GitHub Updates
  String get aboutTitle => _t('关于 Timbre', 'About Timbre');
  String get aboutAuthorLabel => _t('作者', 'Author');
  String get aboutLicenseLabel => _t('开源协议', 'License');
  String get aboutRepoButton => 'GitHub';
  String get aboutIssuesButton => _t('问题反馈', 'Issues');
  String get aboutReleasesButton => _t('前往 Releases 页面', 'Open Releases');
  String get aboutLegalTitle => _t('声明与许可', 'Legal & Disclaimers');
  String get aboutLegalBody => _t(AppMetadata.disclaimerZh, AppMetadata.disclaimerEn);

  String get updatesTitle => _t('软件更新', 'Software Updates');
  String get autoCheckUpdates => _t('启动时自动检查更新', 'Auto-Check Updates on Launch');
  String get autoCheckUpdatesDesc => _t(
        '后台静默查询 GitHub Releases 新版本',
        'Silently check GitHub Releases for new versions on startup',
      );
  String get checkForUpdates => _t('检查更新', 'Check for Updates');
  String get checkingUpdates => _t('正在检查更新...', 'Checking for updates...');
  String get upToDate => _t('已是最新版本', 'Up to date');
  String updateAvailableLabel(String versionTag) =>
      _t('发现新版本 $versionTag', 'Update available: $versionTag');
  String get viewUpdate => _t('查看更新', 'View Update');
  String get updateDialogTitle => _t('发现新版本', 'Update Available');
  String get releaseNotesTitle => _t('更新日志', 'Release Notes');
  String get noReleaseNotes => _t('暂无更新说明，可前往 Releases 页面查看详情。', 'No release notes provided.');
  String get downloadAndInstall => _t('下载并更新', 'Download & Install');
  String get applyUpdateNow => _t('立即重启并更新', 'Restart & Install');
  String get downloadingUpdate => _t('正在下载更新包...', 'Downloading update...');
  String get applyingUpdate => _t('正在应用更新...', 'Applying update...');
  String get cancelDownload => _t('取消下载', 'Cancel');
  String get updateCheckFailed => _t('检查更新失败，请检查网络连接', 'Update check failed. Check your connection.');
  String get updateDownloadFailed => _t('下载更新失败，请稍后重试或前往 Releases 手动下载', 'Download failed. Retry or download from Releases.');
  String get updateNoPlatformAsset => _t('当前平台暂无直连安装包，请前往 Releases 页面下载', 'No direct package for this OS. Open Releases page.');

  // Toast Notices
  String get noticeBleReleased =>
      _t('已释放蓝牙连接，现在可用手机 App 控制音箱', 'BLE released — you can now connect from your phone app');
  String noticeSceneApplied(String sceneName) =>
      _t('已应用场景「$sceneName」', 'Applied scene "$sceneName"');
  String get noticeCacheCleared => _t('产品图片缓存已清理', 'Image cache cleared');
  String get noticeDemoEnabled => _t('已切换至离线演示模式', 'Switched to Offline Demo Mode');
  String get noticeLiveEnabled => _t('已切换至真实硬件 BLE 模式', 'Switched to Live Hardware BLE Mode');
  String get noticeFactoryResetDone => _t('已发送恢复出厂设置指令', 'Factory reset command sent');
  String get noticeStartupToggleFailed =>
      _t('更新开机自启动设置失败，请检查系统权限', 'Failed to update launch-at-login setting');
  String get noticeAlreadyUpToDate => _t('当前已是最新版本', 'You are already on the latest version');
  String noticeUpdateFound(String tag) => _t('发现新版本 $tag，可前往设置下载更新', 'New version $tag available in Settings');
  String get noticeUpdateOpenedMac => _t('已打开更新安装包，请按提示完成安装', 'Update package opened — follow prompts to install');
}
