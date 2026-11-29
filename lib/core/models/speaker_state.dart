import 'package:flutter/foundation.dart';

import 'eq_models.dart';
import 'hires_badge_state.dart';
import 'speaker_model.dart';

/// Connection lifecycle state for an Edifier BLE speaker link.
enum BleConnectionStatus {
  disconnected,
  scanning,
  connecting,
  connected,
  releasing,
  reconnecting,
  error,
}

/// A discovered or saved Edifier BLE speaker device.
@immutable
class DiscoveredSpeaker {
  const DiscoveredSpeaker({
    required this.deviceId,
    required this.advertisedName,
    required this.rssi,
    required this.lastSeenAt,
    this.bleMac,
    this.classicBtMac,
    this.serviceUuids = const <String>[],
    this.manufacturerData = const <int, List<int>>{},
    this.matchedModelId,
    this.isDemo = false,
  });

  /// Platform BLE identifier (MAC address on Windows/Android, CoreBluetooth UUID on macOS).
  final String deviceId;
  final String advertisedName;
  final int rssi;
  final DateTime lastSeenAt;
  final String? bleMac;
  final String? classicBtMac;
  final List<String> serviceUuids;
  final Map<int, List<int>> manufacturerData;
  final String? matchedModelId;
  final bool isDemo;

  String get displayAddress => bleMac ?? classicBtMac ?? deviceId;

  DiscoveredSpeaker copyWith({
    String? deviceId,
    String? advertisedName,
    int? rssi,
    DateTime? lastSeenAt,
    String? bleMac,
    String? classicBtMac,
    List<String>? serviceUuids,
    Map<int, List<int>>? manufacturerData,
    String? matchedModelId,
    bool? isDemo,
  }) {
    return DiscoveredSpeaker(
      deviceId: deviceId ?? this.deviceId,
      advertisedName: advertisedName ?? this.advertisedName,
      rssi: rssi ?? this.rssi,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      bleMac: bleMac ?? this.bleMac,
      classicBtMac: classicBtMac ?? this.classicBtMac,
      serviceUuids: serviceUuids ?? this.serviceUuids,
      manufacturerData: manufacturerData ?? this.manufacturerData,
      matchedModelId: matchedModelId ?? this.matchedModelId,
      isDemo: isDemo ?? this.isDemo,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is DiscoveredSpeaker &&
            other.deviceId == deviceId &&
            other.advertisedName == advertisedName &&
            other.rssi == rssi &&
            other.bleMac == bleMac &&
            other.classicBtMac == classicBtMac &&
            other.matchedModelId == matchedModelId &&
            other.isDemo == isDemo;
  }

  @override
  int get hashCode => Object.hash(
        deviceId,
        advertisedName,
        rssi,
        bleMac,
        classicBtMac,
        matchedModelId,
        isDemo,
      );
}

/// Live synchronized hardware state of the active Edifier speaker.
@immutable
class SpeakerDeviceState {
  const SpeakerDeviceState({
    required this.connectionStatus,
    this.device,
    this.model,
    this.volume = 7,
    this.maxVolume = 16,
    this.isMuted = false,
    this.inputSource = SpeakerInputSource.usb,
    this.eqPreset = EqPresetId.music,
    this.customEq = const CustomEqProfile(bands: _defaultFlatBands),
    this.firmwareVersion,
    this.deviceName,
    this.classicBtMac,
    this.btConnected,
    this.promptToneEnabled,
    this.promptToneVolume,
    this.touchLightEnabled,
    this.motionLightDurationIndex,
    this.motionLightDistanceIndex,
    this.autoStandbyEnabled,
    this.sleepTimerMinutes,
    this.ldacModeIndex,
    this.audioDecodingCode,
    this.powerOnVolumeMemory,
    this.rssi,
    this.lastSyncedAt,
    this.lastHeartbeatAt,
    this.errorMessage,
    this.rawExtra = const <String, dynamic>{},
  });

  static const List<EqBand> _defaultFlatBands = [
    EqBand(index: 0, frequencyHz: 62, gainDb: 0, minGainDb: -3, maxGainDb: 3),
    EqBand(index: 1, frequencyHz: 250, gainDb: 0, minGainDb: -3, maxGainDb: 3),
    EqBand(index: 2, frequencyHz: 1000, gainDb: 0, minGainDb: -3, maxGainDb: 3),
    EqBand(index: 3, frequencyHz: 4000, gainDb: 0, minGainDb: -3, maxGainDb: 3),
    EqBand(index: 4, frequencyHz: 8000, gainDb: 0, minGainDb: -3, maxGainDb: 3),
    EqBand(index: 5, frequencyHz: 16000, gainDb: 0, minGainDb: -3, maxGainDb: 3),
  ];

  factory SpeakerDeviceState.disconnected({String? errorMessage}) {
    return SpeakerDeviceState(
      connectionStatus: errorMessage != null
          ? BleConnectionStatus.error
          : BleConnectionStatus.disconnected,
      errorMessage: errorMessage,
    );
  }

  final BleConnectionStatus connectionStatus;
  final DiscoveredSpeaker? device;
  final SpeakerModelSpec? model;
  final int volume;
  final int maxVolume;
  final bool isMuted;
  final SpeakerInputSource inputSource;
  final EqPresetId eqPreset;
  final CustomEqProfile customEq;
  final String? firmwareVersion;
  final String? deviceName;
  final String? classicBtMac;
  final bool? btConnected;
  final bool? promptToneEnabled;
  final int? promptToneVolume;

  /// Binary touch panel power switch (only for speakers with a genuine On/Off switch).
  final bool? touchLightEnabled;

  /// N300 Group 3 motion-sensor light wake duration (`0=5s, 1=10s, 2=20s, 3=AlwaysOn`).
  final int? motionLightDurationIndex;

  /// N300 Group 3 motion-sensor proximity distance (`0=Far, 1=Normal, 2=Near`).
  final int? motionLightDistanceIndex;

  final bool? autoStandbyEnabled;
  final int? sleepTimerMinutes;

  /// LDAC Hi-Res codec mode (`0=Off, 1=44.1/48kHz, 2=96kHz`, protocol cmd `0x91`/`0x92`).
  final int? ldacModeIndex;

  /// Live audio decoding / Hi-Res status byte reported by `0x68` (`0x00=Off, 0x04=Wireless, 0x05=Wired, 0x0D=Both`).
  final int? audioDecodingCode;

  final bool? powerOnVolumeMemory;
  final int? rssi;
  final DateTime? lastSyncedAt;
  final DateTime? lastHeartbeatAt;
  final String? errorMessage;
  final Map<String, dynamic> rawExtra;

  // Aliases kept for backwards readability
  int? get smartLightDurationLevel => motionLightDurationIndex;
  int? get smartLightDistanceLevel => motionLightDistanceIndex;
  int? get ldacMode => ldacModeIndex;

  /// Resolved visible Hi-Res certification badge(s) and their Gold/Gray active states.
  List<HiResBadgeItem> get hiResBadges => AudioDecodingStatus.resolveBadges(state: this);

  /// True if any visible Hi-Res badge is currently Gold active.
  bool get isHiResActive => hiResBadges.any((b) => b.isActive);

  bool get isConnected => connectionStatus == BleConnectionStatus.connected;

  bool get isBusy =>
      connectionStatus == BleConnectionStatus.connecting ||
      connectionStatus == BleConnectionStatus.releasing ||
      connectionStatus == BleConnectionStatus.reconnecting;

  double get volumeFraction =>
      maxVolume > 0 ? (volume / maxVolume).clamp(0.0, 1.0) : 0.0;

  int get volumePercent => (volumeFraction * 100).round();

  SpeakerDeviceState copyWith({
    BleConnectionStatus? connectionStatus,
    DiscoveredSpeaker? device,
    bool clearDevice = false,
    SpeakerModelSpec? model,
    bool clearModel = false,
    int? volume,
    int? maxVolume,
    bool? isMuted,
    SpeakerInputSource? inputSource,
    EqPresetId? eqPreset,
    CustomEqProfile? customEq,
    String? firmwareVersion,
    String? deviceName,
    String? classicBtMac,
    bool? btConnected,
    bool? promptToneEnabled,
    int? promptToneVolume,
    bool? touchLightEnabled,
    int? motionLightDurationIndex,
    int? motionLightDistanceIndex,
    int? smartLightDurationLevel,
    int? smartLightDistanceLevel,
    bool? autoStandbyEnabled,
    int? sleepTimerMinutes,
    int? ldacModeIndex,
    int? ldacMode,
    int? audioDecodingCode,
    bool clearAudioDecodingCode = false,
    bool? powerOnVolumeMemory,
    int? rssi,
    DateTime? lastSyncedAt,
    DateTime? lastHeartbeatAt,
    String? errorMessage,
    bool clearError = false,
    Map<String, dynamic>? rawExtra,
  }) {
    final nextMax = maxVolume ?? this.maxVolume;
    final nextVol = (volume ?? this.volume).clamp(0, nextMax);
    return SpeakerDeviceState(
      connectionStatus: connectionStatus ?? this.connectionStatus,
      device: clearDevice ? null : (device ?? this.device),
      model: clearModel ? null : (model ?? this.model),
      volume: nextVol,
      maxVolume: nextMax,
      isMuted: isMuted ?? this.isMuted,
      inputSource: inputSource ?? this.inputSource,
      eqPreset: eqPreset ?? this.eqPreset,
      customEq: customEq ?? this.customEq,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      deviceName: deviceName ?? this.deviceName,
      classicBtMac: classicBtMac ?? this.classicBtMac,
      btConnected: btConnected ?? this.btConnected,
      promptToneEnabled: promptToneEnabled ?? this.promptToneEnabled,
      promptToneVolume: promptToneVolume ?? this.promptToneVolume,
      touchLightEnabled: touchLightEnabled ?? this.touchLightEnabled,
      motionLightDurationIndex:
          motionLightDurationIndex ?? smartLightDurationLevel ?? this.motionLightDurationIndex,
      motionLightDistanceIndex:
          motionLightDistanceIndex ?? smartLightDistanceLevel ?? this.motionLightDistanceIndex,
      autoStandbyEnabled: autoStandbyEnabled ?? this.autoStandbyEnabled,
      sleepTimerMinutes: sleepTimerMinutes ?? this.sleepTimerMinutes,
      ldacModeIndex: ldacModeIndex ?? ldacMode ?? this.ldacModeIndex,
      audioDecodingCode:
          clearAudioDecodingCode ? null : (audioDecodingCode ?? this.audioDecodingCode),
      powerOnVolumeMemory: powerOnVolumeMemory ?? this.powerOnVolumeMemory,
      rssi: rssi ?? this.rssi,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      lastHeartbeatAt: lastHeartbeatAt ?? this.lastHeartbeatAt,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      rawExtra: rawExtra ?? this.rawExtra,
    );
  }
}
