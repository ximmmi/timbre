import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:launch_at_startup/launch_at_startup.dart';

import '../app_metadata.dart';

/// Cross-platform Windows Registry / macOS Login Item wrapper around `launch_at_startup`.
class DesktopStartupService {
  DesktopStartupService({this.enabled = true});

  final bool enabled;

  bool get isSupported =>
      enabled && !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  void configure({required bool startMinimized}) {
    if (!isSupported) return;
    try {
      launchAtStartup.setup(
        appName: AppMetadata.appName,
        appPath: Platform.resolvedExecutable,
        args: startMinimized ? const <String>['--minimized'] : const <String>[],
      );
    } catch (e) {
      debugPrint('DesktopStartupService.configure skipped: $e');
    }
  }

  Future<bool> isEnabled() async {
    if (!isSupported) return false;
    try {
      return await launchAtStartup.isEnabled();
    } catch (_) {
      return false;
    }
  }

  Future<bool> setEnabled({
    required bool launchOnLogin,
    required bool startMinimized,
  }) async {
    if (!isSupported) return false;
    try {
      configure(startMinimized: startMinimized);
      if (launchOnLogin) {
        return await launchAtStartup.enable();
      } else {
        return await launchAtStartup.disable();
      }
    } catch (e) {
      debugPrint('DesktopStartupService.setEnabled error: $e');
      return false;
    }
  }
}
