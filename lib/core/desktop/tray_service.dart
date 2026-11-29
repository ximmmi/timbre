import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:tray_manager/tray_manager.dart';

import '../app_metadata.dart';
import '../i18n/app_strings.dart';
import '../models/speaker_model.dart';
import '../models/speaker_state.dart';

/// Callbacks triggered from Windows system tray / macOS menu bar interactions.
class TrayCallbacks {
  const TrayCallbacks({
    required this.onShowOrToggleWindow,
    required this.onSelectInputSource,
    required this.onToggleMute,
    required this.onReleaseBle,
    required this.onReconnectBle,
    required this.onQuitApp,
  });

  final Future<void> Function() onShowOrToggleWindow;
  final Future<void> Function(SpeakerInputSource source) onSelectInputSource;
  final Future<void> Function() onToggleMute;
  final Future<void> Function() onReleaseBle;
  final Future<void> Function() onReconnectBle;
  final Future<void> Function() onQuitApp;
}

/// Manages the persistent Windows notification tray icon and macOS status bar menu.
class DesktopTrayService with TrayListener {
  DesktopTrayService({this.enabled = true});

  static const String _windowsIconAsset = 'assets/icons/tray_icon.ico';
  static const String _macosIconAsset = 'assets/icons/tray_icon.png';

  final bool enabled;
  bool _initialized = false;
  TrayCallbacks? _callbacks;

  bool get isSupported =>
      enabled && !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  Future<void> initialize({
    required TrayCallbacks callbacks,
    required AppStrings strings,
    required SpeakerDeviceState state,
  }) async {
    _callbacks = callbacks;
    if (!isSupported || _initialized) return;
    try {
      trayManager.addListener(this);
      final isMac = Platform.isMacOS;
      final iconPath = Platform.isWindows ? _windowsIconAsset : _macosIconAsset;
      await trayManager.setIcon(
        iconPath,
        isTemplate: isMac,
        iconSize: 18,
      );
      if (!Platform.isLinux) {
        await trayManager.setToolTip(AppMetadata.appName);
      }
      _initialized = true;
      await syncMenu(strings: strings, state: state);
    } catch (e) {
      debugPrint('DesktopTrayService.initialize skipped: $e');
    }
  }

  Future<void> syncMenu({
    required AppStrings strings,
    required SpeakerDeviceState state,
  }) async {
    if (!isSupported || !_initialized) return;
    try {
      final modelName = state.model?.localizedName(strings.languageCode) ?? strings.appName;
      final statusLabel = strings.connectionStatusLabel(state.connectionStatus);
      final inputs = state.model?.supportedInputs ??
          const <SpeakerInputSource>[
            SpeakerInputSource.usb,
            SpeakerInputSource.bluetooth,
            SpeakerInputSource.aux,
          ];

      final headerLabel = state.isConnected
          ? '$modelName · $statusLabel (${state.volumePercent}%)'
          : '$modelName · $statusLabel';

      final items = <MenuItem>[
        MenuItem(
          key: 'status_header',
          label: headerLabel,
          disabled: true,
        ),
        MenuItem.separator(),
        MenuItem(
          key: 'show_window',
          label: strings.trayShowWindow,
        ),
        MenuItem.separator(),
        MenuItem.submenu(
          key: 'quick_input',
          label: strings.trayQuickInput,
          disabled: !state.isConnected,
          submenu: Menu(
            items: inputs
                .map(
                  (source) => MenuItem.checkbox(
                    key: 'input:${source.code}',
                    label: strings.inputSourceLabel(source),
                    checked: state.isConnected && state.inputSource == source,
                    disabled: !state.isConnected,
                  ),
                )
                .toList(growable: false),
          ),
        ),
        MenuItem.checkbox(
          key: 'toggle_mute',
          label: strings.trayToggleMute,
          checked: state.isConnected && state.isMuted,
          disabled: !state.isConnected,
        ),
        MenuItem.separator(),
        if (state.isConnected)
          MenuItem(
            key: 'release_ble',
            label: strings.trayReleaseBle,
          )
        else
          MenuItem(
            key: 'reconnect_ble',
            label: strings.trayReconnect,
            disabled: state.device == null,
          ),
        MenuItem.separator(),
        MenuItem(
          key: 'quit_app',
          label: strings.trayQuit,
        ),
      ];

      await trayManager.setContextMenu(Menu(items: items));
      if (!Platform.isLinux) {
        await trayManager.setToolTip(headerLabel);
      }
    } catch (e) {
      debugPrint('DesktopTrayService.syncMenu error: $e');
    }
  }

  @override
  void onTrayIconMouseDown() {
    if (Platform.isWindows) {
      _callbacks?.onShowOrToggleWindow();
    } else {
      trayManager.popUpContextMenu();
    }
  }

  @override
  void onTrayIconRightMouseDown() {
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    final cb = _callbacks;
    if (cb == null) return;
    final key = menuItem.key ?? '';
    if (key == 'show_window') {
      cb.onShowOrToggleWindow();
    } else if (key.startsWith('input:')) {
      final code = key.substring('input:'.length);
      cb.onSelectInputSource(SpeakerInputSource.fromCode(code));
    } else if (key == 'toggle_mute') {
      cb.onToggleMute();
    } else if (key == 'release_ble') {
      cb.onReleaseBle();
    } else if (key == 'reconnect_ble') {
      cb.onReconnectBle();
    } else if (key == 'quit_app') {
      cb.onQuitApp();
    }
  }

  Future<void> dispose() async {
    if (_initialized) {
      trayManager.removeListener(this);
      try {
        await trayManager.destroy();
      } catch (_) {}
      _initialized = false;
    }
  }
}
