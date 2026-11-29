import 'package:flutter/material.dart';

/// Theme selection persisted across restarts.
enum AppThemePreference {
  dark('dark'),
  light('light'),
  system('system');

  const AppThemePreference(this.code);

  final String code;

  ThemeMode get themeMode => switch (this) {
        AppThemePreference.dark => ThemeMode.dark,
        AppThemePreference.light => ThemeMode.light,
        AppThemePreference.system => ThemeMode.system,
      };

  static AppThemePreference fromCode(String? code) {
    return switch (code) {
      'light' => AppThemePreference.light,
      'system' => AppThemePreference.system,
      _ => AppThemePreference.dark,
    };
  }
}

/// Language selection persisted across restarts.
enum AppLocalePreference {
  zhCn('zh_CN', Locale('zh', 'CN')),
  enUs('en_US', Locale('en', 'US'));

  const AppLocalePreference(this.code, this.locale);

  final String code;
  final Locale locale;

  String get languageCode => locale.languageCode;

  static AppLocalePreference fromCode(String? code) {
    return code == 'en_US' || code == 'en'
        ? AppLocalePreference.enUs
        : AppLocalePreference.zhCn;
  }
}

/// Persisted application & BLE preferences.
@immutable
class AppSettings {
  const AppSettings({
    this.themePreference = AppThemePreference.dark,
    this.localePreference = AppLocalePreference.zhCn,
    this.lastDeviceId,
    this.lastClassicBtMac,
    this.lastModelId,
    this.lastDeviceName,
    this.selectedColorByModel = const <String, String>{},
    this.keepAliveEnabled = true,
    this.keepAliveIntervalSeconds = 20,
    this.autoReconnect = true,
    this.autoConnectLastDevice = true,
    this.launchAtStartup = false,
    this.startMinimizedToTray = false,
    this.closeToTray = true,
    this.autoCheckUpdates = true,
    this.demoModeEnabled = false,
    this.windowWidth = 1120.0,
    this.windowHeight = 740.0,
    this.sidebarCollapsed = false,
  });

  final AppThemePreference themePreference;
  final AppLocalePreference localePreference;
  final String? lastDeviceId;
  final String? lastClassicBtMac;
  final String? lastModelId;
  final String? lastDeviceName;
  final Map<String, String> selectedColorByModel;
  final bool keepAliveEnabled;
  final int keepAliveIntervalSeconds;
  final bool autoReconnect;
  final bool autoConnectLastDevice;
  final bool launchAtStartup;
  final bool startMinimizedToTray;
  final bool closeToTray;
  final bool autoCheckUpdates;
  final bool demoModeEnabled;
  final double windowWidth;
  final double windowHeight;
  final bool sidebarCollapsed;

  AppSettings copyWith({
    AppThemePreference? themePreference,
    AppLocalePreference? localePreference,
    String? lastDeviceId,
    String? lastClassicBtMac,
    bool clearLastDevice = false,
    String? lastModelId,
    String? lastDeviceName,
    Map<String, String>? selectedColorByModel,
    bool? keepAliveEnabled,
    int? keepAliveIntervalSeconds,
    bool? autoReconnect,
    bool? autoConnectLastDevice,
    bool? launchAtStartup,
    bool? startMinimizedToTray,
    bool? closeToTray,
    bool? autoCheckUpdates,
    bool? demoModeEnabled,
    double? windowWidth,
    double? windowHeight,
    bool? sidebarCollapsed,
  }) {
    return AppSettings(
      themePreference: themePreference ?? this.themePreference,
      localePreference: localePreference ?? this.localePreference,
      lastDeviceId: clearLastDevice ? null : (lastDeviceId ?? this.lastDeviceId),
      lastClassicBtMac: clearLastDevice ? null : (lastClassicBtMac ?? this.lastClassicBtMac),
      lastModelId: clearLastDevice ? null : (lastModelId ?? this.lastModelId),
      lastDeviceName: clearLastDevice ? null : (lastDeviceName ?? this.lastDeviceName),
      selectedColorByModel: selectedColorByModel ?? this.selectedColorByModel,
      keepAliveEnabled: keepAliveEnabled ?? this.keepAliveEnabled,
      keepAliveIntervalSeconds:
          (keepAliveIntervalSeconds ?? this.keepAliveIntervalSeconds).clamp(5, 120),
      autoReconnect: autoReconnect ?? this.autoReconnect,
      autoConnectLastDevice: autoConnectLastDevice ?? this.autoConnectLastDevice,
      launchAtStartup: launchAtStartup ?? this.launchAtStartup,
      startMinimizedToTray: startMinimizedToTray ?? this.startMinimizedToTray,
      closeToTray: closeToTray ?? this.closeToTray,
      autoCheckUpdates: autoCheckUpdates ?? this.autoCheckUpdates,
      demoModeEnabled: demoModeEnabled ?? this.demoModeEnabled,
      windowWidth: (windowWidth ?? this.windowWidth).clamp(920.0, 3840.0),
      windowHeight: (windowHeight ?? this.windowHeight).clamp(640.0, 2160.0),
      sidebarCollapsed: sidebarCollapsed ?? this.sidebarCollapsed,
    );
  }

  Map<String, dynamic> toJson() => {
        'themePreference': themePreference.code,
        'localePreference': localePreference.code,
        if (lastDeviceId != null) 'lastDeviceId': lastDeviceId,
        if (lastClassicBtMac != null) 'lastClassicBtMac': lastClassicBtMac,
        if (lastModelId != null) 'lastModelId': lastModelId,
        if (lastDeviceName != null) 'lastDeviceName': lastDeviceName,
        'selectedColorByModel': selectedColorByModel,
        'keepAliveEnabled': keepAliveEnabled,
        'keepAliveIntervalSeconds': keepAliveIntervalSeconds,
        'autoReconnect': autoReconnect,
        'autoConnectLastDevice': autoConnectLastDevice,
        'launchAtStartup': launchAtStartup,
        'startMinimizedToTray': startMinimizedToTray,
        'closeToTray': closeToTray,
        'autoCheckUpdates': autoCheckUpdates,
        'demoModeEnabled': demoModeEnabled,
        'windowWidth': windowWidth,
        'windowHeight': windowHeight,
        'sidebarCollapsed': sidebarCollapsed,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final rawColors = json['selectedColorByModel'];
    final colorMap = <String, String>{};
    if (rawColors is Map) {
      for (final entry in rawColors.entries) {
        colorMap[entry.key.toString()] = entry.value.toString();
      }
    }
    return AppSettings(
      themePreference: AppThemePreference.fromCode(json['themePreference'] as String?),
      localePreference: AppLocalePreference.fromCode(json['localePreference'] as String?),
      lastDeviceId: json['lastDeviceId'] as String?,
      lastClassicBtMac: json['lastClassicBtMac'] as String?,
      lastModelId: json['lastModelId'] as String?,
      lastDeviceName: json['lastDeviceName'] as String?,
      selectedColorByModel: Map<String, String>.unmodifiable(colorMap),
      keepAliveEnabled: json['keepAliveEnabled'] as bool? ?? true,
      keepAliveIntervalSeconds:
          ((json['keepAliveIntervalSeconds'] as num?)?.toInt() ?? 20).clamp(5, 120),
      autoReconnect: json['autoReconnect'] as bool? ?? true,
      autoConnectLastDevice: json['autoConnectLastDevice'] as bool? ?? true,
      launchAtStartup: json['launchAtStartup'] as bool? ?? false,
      startMinimizedToTray: json['startMinimizedToTray'] as bool? ?? false,
      closeToTray: json['closeToTray'] as bool? ?? true,
      autoCheckUpdates: json['autoCheckUpdates'] as bool? ?? true,
      demoModeEnabled: json['demoModeEnabled'] as bool? ?? false,
      windowWidth: ((json['windowWidth'] as num?)?.toDouble() ?? 1120.0).clamp(920.0, 3840.0),
      windowHeight: ((json['windowHeight'] as num?)?.toDouble() ?? 740.0).clamp(640.0, 2160.0),
      sidebarCollapsed: json['sidebarCollapsed'] as bool? ?? false,
    );
  }
}
