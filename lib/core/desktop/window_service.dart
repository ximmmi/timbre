import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:window_manager/window_manager.dart';

import '../app_metadata.dart';

/// Cross-platform Windows & macOS desktop window lifecycle manager.
class DesktopWindowService with WindowListener {
  DesktopWindowService({this.enabled = true});

  static const Size minWindowSize = Size(920, 640);
  static const Size defaultWindowSize = Size(1120, 740);

  final bool enabled;
  bool _initialized = false;
  bool _isMaximized = false;
  bool _closeToTray = true;
  Timer? _resizeDebounce;

  VoidCallback? onCloseRequested;
  ValueChanged<Size>? onWindowResizedCommitted;
  ValueChanged<bool>? onMaximizedChanged;

  bool get isSupported =>
      enabled && !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  bool get isMacOs => !kIsWeb && Platform.isMacOS;
  bool get isWindows => !kIsWeb && Platform.isWindows;
  bool get isMaximized => _isMaximized;

  Future<void> initialize({
    required Size initialSize,
    required bool startMinimized,
    required bool closeToTray,
  }) async {
    _closeToTray = closeToTray;
    if (!isSupported || _initialized) return;
    try {
      await windowManager.ensureInitialized();
      windowManager.addListener(this);
      await windowManager.setPreventClose(closeToTray);

      final safeSize = Size(
        initialSize.width.clamp(minWindowSize.width, 3840.0),
        initialSize.height.clamp(minWindowSize.height, 2160.0),
      );

      final options = WindowOptions(
        size: safeSize,
        minimumSize: minWindowSize,
        center: true,
        backgroundColor: Colors.transparent,
        skipTaskbar: false,
        title: AppMetadata.appName,
        titleBarStyle: TitleBarStyle.hidden,
        windowButtonVisibility: isMacOs,
      );

      await windowManager.waitUntilReadyToShow(options, () async {
        if (startMinimized) {
          await windowManager.hide();
        } else {
          await windowManager.show();
          await windowManager.focus();
        }
        _isMaximized = await windowManager.isMaximized();
      });
      _initialized = true;
    } catch (e) {
      debugPrint('DesktopWindowService.initialize skipped: $e');
    }
  }

  Future<void> setCloseToTray(bool closeToTray) async {
    _closeToTray = closeToTray;
    if (!isSupported || !_initialized) return;
    try {
      await windowManager.setPreventClose(closeToTray);
    } catch (_) {}
  }

  Future<void> showAndFocus() async {
    if (!isSupported || !_initialized) return;
    try {
      if (await windowManager.isMinimized()) {
        await windowManager.restore();
      }
      await windowManager.show();
      await windowManager.focus();
    } catch (_) {}
  }

  Future<void> hideToTray() async {
    if (!isSupported || !_initialized) return;
    try {
      await windowManager.hide();
    } catch (_) {}
  }

  Future<void> toggleVisibility() async {
    if (!isSupported || !_initialized) return;
    try {
      final visible = await windowManager.isVisible();
      final minimized = await windowManager.isMinimized();
      if (visible && !minimized) {
        await hideToTray();
      } else {
        await showAndFocus();
      }
    } catch (_) {}
  }

  Future<void> minimize() async {
    if (!isSupported || !_initialized) return;
    try {
      await windowManager.minimize();
    } catch (_) {}
  }

  Future<void> toggleMaximize() async {
    if (!isSupported || !_initialized) return;
    try {
      if (await windowManager.isMaximized()) {
        await windowManager.unmaximize();
      } else {
        await windowManager.maximize();
      }
    } catch (_) {}
  }

  Future<void> requestClose() async {
    if (!isSupported || !_initialized) return;
    if (_closeToTray) {
      await hideToTray();
    } else {
      await forceQuitWindow();
    }
  }

  Future<void> forceQuitWindow() async {
    if (!isSupported || !_initialized) return;
    try {
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    } catch (_) {}
  }

  @override
  Future<void> onWindowClose() async {
    if (_closeToTray) {
      await hideToTray();
      onCloseRequested?.call();
    } else {
      await forceQuitWindow();
    }
  }

  @override
  void onWindowMaximize() {
    _isMaximized = true;
    onMaximizedChanged?.call(true);
  }

  @override
  void onWindowUnmaximize() {
    _isMaximized = false;
    onMaximizedChanged?.call(false);
  }

  @override
  void onWindowResized() {
    if (!isSupported || !_initialized || _isMaximized) return;
    _resizeDebounce?.cancel();
    _resizeDebounce = Timer(const Duration(milliseconds: 450), () async {
      try {
        if (await windowManager.isMaximized()) return;
        final size = await windowManager.getSize();
        onWindowResizedCommitted?.call(size);
      } catch (_) {}
    });
  }

  void dispose() {
    _resizeDebounce?.cancel();
    if (_initialized) {
      windowManager.removeListener(this);
    }
  }
}
