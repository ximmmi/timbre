import 'package:flutter/foundation.dart';

import 'eq_models.dart';
import 'speaker_model.dart';

/// 1-click desktop scene preset orchestrating input source, EQ, and volume.
@immutable
class ScenePreset {
  const ScenePreset({
    required this.id,
    required this.nameZh,
    required this.nameEn,
    required this.iconName,
    required this.inputSource,
    required this.eqPreset,
    required this.volumePercent,
    this.isBuiltIn = false,
    this.touchLightEnabled,
  });

  final String id;
  final String nameZh;
  final String nameEn;
  final String iconName;
  final SpeakerInputSource inputSource;
  final EqPresetId eqPreset;

  /// Normalized target volume `0..100`, mapped automatically to device `0..maxVolume`.
  final int volumePercent;
  final bool isBuiltIn;
  final bool? touchLightEnabled;

  String localizedName(String languageCode) =>
      languageCode.startsWith('zh') ? nameZh : nameEn;

  int resolveRawVolume(int maxVolume) {
    if (maxVolume <= 0) return 0;
    return ((volumePercent.clamp(0, 100) / 100.0) * maxVolume).round();
  }

  ScenePreset copyWith({
    String? id,
    String? nameZh,
    String? nameEn,
    String? iconName,
    SpeakerInputSource? inputSource,
    EqPresetId? eqPreset,
    int? volumePercent,
    bool? isBuiltIn,
    bool? touchLightEnabled,
    bool clearTouchLight = false,
  }) {
    return ScenePreset(
      id: id ?? this.id,
      nameZh: nameZh ?? this.nameZh,
      nameEn: nameEn ?? this.nameEn,
      iconName: iconName ?? this.iconName,
      inputSource: inputSource ?? this.inputSource,
      eqPreset: eqPreset ?? this.eqPreset,
      volumePercent: (volumePercent ?? this.volumePercent).clamp(0, 100),
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      touchLightEnabled: clearTouchLight
          ? null
          : (touchLightEnabled ?? this.touchLightEnabled),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'nameZh': nameZh,
        'nameEn': nameEn,
        'iconName': iconName,
        'inputSource': inputSource.code,
        'eqPreset': eqPreset.code,
        'volumePercent': volumePercent,
        'isBuiltIn': isBuiltIn,
        if (touchLightEnabled != null) 'touchLightEnabled': touchLightEnabled,
      };

  factory ScenePreset.fromJson(Map<String, dynamic> json) {
    return ScenePreset(
      id: (json['id'] ?? '').toString(),
      nameZh: (json['nameZh'] ?? json['name'] ?? '自定义场景').toString(),
      nameEn: (json['nameEn'] ?? json['name'] ?? 'Custom Scene').toString(),
      iconName: (json['iconName'] ?? 'sparkles').toString(),
      inputSource: SpeakerInputSource.fromCode(json['inputSource'] as String?),
      eqPreset: EqPresetId.fromCode(json['eqPreset'] as String?),
      volumePercent: ((json['volumePercent'] as num?)?.toInt() ?? 40).clamp(0, 100),
      isBuiltIn: json['isBuiltIn'] as bool? ?? false,
      touchLightEnabled: json['touchLightEnabled'] as bool?,
    );
  }

  static List<ScenePreset> defaults() => const [
        ScenePreset(
          id: 'scene_desk_work',
          nameZh: '桌面办公',
          nameEn: 'Desktop Work',
          iconName: 'laptop',
          inputSource: SpeakerInputSource.usb,
          eqPreset: EqPresetId.monitor,
          volumePercent: 38,
          isBuiltIn: true,
        ),
        ScenePreset(
          id: 'scene_cinema',
          nameZh: '观影沉浸',
          nameEn: 'Cinema',
          iconName: 'film',
          inputSource: SpeakerInputSource.usb,
          eqPreset: EqPresetId.movie,
          volumePercent: 62,
          isBuiltIn: true,
        ),
        ScenePreset(
          id: 'scene_late_night',
          nameZh: '深夜柔音',
          nameEn: 'Late Night',
          iconName: 'moon',
          inputSource: SpeakerInputSource.usb,
          eqPreset: EqPresetId.music,
          volumePercent: 18,
          isBuiltIn: true,
        ),
        ScenePreset(
          id: 'scene_bt_lounge',
          nameZh: '蓝牙聆听',
          nameEn: 'BT Lounge',
          iconName: 'bluetooth',
          inputSource: SpeakerInputSource.bluetooth,
          eqPreset: EqPresetId.music,
          volumePercent: 45,
          isBuiltIn: true,
        ),
      ];

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ScenePreset &&
            other.id == id &&
            other.nameZh == nameZh &&
            other.nameEn == nameEn &&
            other.iconName == iconName &&
            other.inputSource == inputSource &&
            other.eqPreset == eqPreset &&
            other.volumePercent == volumePercent &&
            other.isBuiltIn == isBuiltIn &&
            other.touchLightEnabled == touchLightEnabled;
  }

  @override
  int get hashCode => Object.hash(
        id,
        nameZh,
        nameEn,
        iconName,
        inputSource,
        eqPreset,
        volumePercent,
        isBuiltIn,
        touchLightEnabled,
      );
}
