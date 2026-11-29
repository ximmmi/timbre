import 'package:flutter/foundation.dart';

import 'eq_models.dart';

/// Audio input sources supported across Edifier active desktop speakers.
enum SpeakerInputSource {
  usb('usb'),
  bluetooth('bluetooth'),
  aux('aux'),
  optical('optical'),
  coaxial('coaxial'),
  lineIn('line_in'),
  hdmi('hdmi'),
  wifi('wifi');

  const SpeakerInputSource(this.code);

  final String code;

  static SpeakerInputSource fromCode(String? code) {
    if (code == null) return SpeakerInputSource.usb;
    final normalized = code.trim().toLowerCase().replaceAll('-', '_');
    return switch (normalized) {
      'usb' || 'usb_audio' || 'usb_c' || 'pc' => SpeakerInputSource.usb,
      'bt' || 'bluetooth' => SpeakerInputSource.bluetooth,
      'aux' || 'aux_in' => SpeakerInputSource.aux,
      'opt' || 'optical' => SpeakerInputSource.optical,
      'cox' || 'coax' || 'coaxial' => SpeakerInputSource.coaxial,
      'line' || 'line_in' || 'linein' || 'rca' || 'trs' => SpeakerInputSource.lineIn,
      'hdmi' || 'hdmi_arc' => SpeakerInputSource.hdmi,
      'wifi' || 'airplay' || 'net' => SpeakerInputSource.wifi,
      _ => SpeakerInputSource.usb,
    };
  }
}

/// Hardware finish / colorway entry for a speaker model.
@immutable
class SpeakerColorVariant {
  const SpeakerColorVariant({
    required this.id,
    required this.nameZh,
    required this.nameEn,
    required this.hexColor,
    this.imageUrl,
    this.thumbnailUrl,
    this.protocolColorCode,
  });

  final String id;
  final String nameZh;
  final String nameEn;
  final String hexColor;
  final String? imageUrl;
  final String? thumbnailUrl;
  final int? protocolColorCode;

  String localizedName(String languageCode) =>
      languageCode.startsWith('zh') ? nameZh : nameEn;

  String? get effectiveThumbnailUrl => thumbnailUrl ?? imageUrl;

  Map<String, dynamic> toJson() => {
        'id': id,
        'nameZh': nameZh,
        'nameEn': nameEn,
        'hexColor': hexColor,
        if (imageUrl != null) 'imageUrl': imageUrl,
        if (thumbnailUrl != null) 'thumbnailUrl': thumbnailUrl,
        if (protocolColorCode != null) 'protocolColorCode': protocolColorCode,
      };

  factory SpeakerColorVariant.fromJson(Map<String, dynamic> json) {
    return SpeakerColorVariant(
      id: (json['id'] ?? json['colorId'] ?? 'default').toString(),
      nameZh: (json['nameZh'] ?? json['name_zh'] ?? json['name'] ?? '标准版').toString(),
      nameEn: (json['nameEn'] ?? json['name_en'] ?? json['name'] ?? 'Standard').toString(),
      hexColor: (json['hexColor'] ?? json['swatchHex'] ?? json['hex'] ?? '#27272A').toString(),
      imageUrl: (json['imageUrl'] ?? json['image_url'] ?? json['pic'] ?? json['url']) as String?,
      thumbnailUrl: (json['thumbnailUrl'] ?? json['thumbnail_url'] ?? json['thumb']) as String?,
      protocolColorCode: (json['protocolColorCode'] ?? json['colorCode']) as int?,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is SpeakerColorVariant &&
            other.id == id &&
            other.nameZh == nameZh &&
            other.nameEn == nameEn &&
            other.hexColor == hexColor &&
            other.imageUrl == imageUrl &&
            other.thumbnailUrl == thumbnailUrl &&
            other.protocolColorCode == protocolColorCode;
  }

  @override
  int get hashCode => Object.hash(
        id,
        nameZh,
        nameEn,
        hexColor,
        imageUrl,
        thumbnailUrl,
        protocolColorCode,
      );
}

/// Hardware capability matrix gating UI controls & BLE commands per speaker model.
/// All optional hardware features default to `false` unless confirmed by the model catalog
/// or live `0xD8` capability bitmap from the speaker.
@immutable
class SpeakerCapabilities {
  const SpeakerCapabilities({
    this.minVolume = 0,
    this.maxVolume = 16,
    this.supportsMute = true,
    this.supportsVolumeControl = true,
    this.supportsCustomEq = true,
    this.customEqBandCount = 6,
    this.customEqMinDb = -3.0,
    this.customEqMaxDb = 3.0,
    this.customEqStepDb = 0.5,
    this.customEqRawZero = 6,
    this.customEqFrequencies = const <double>[62, 250, 1000, 4000, 8000, 16000],
    this.supportsParametricQ = false,
    this.supportsPromptTone = false,
    this.supportsPromptToneVolume = false,
    this.supportsMotionSensorLight = false,
    this.supportsTouchLight = false,
    this.supportsAmbientLight = false,
    this.supportsAutoStandby = false,
    this.supportsSleepTimer = false,
    this.supportsDisconnectBluetoothAudio = false,
    this.supportsEnterBluetoothPairing = false,
    this.supportsFactoryReset = false,
    this.supportsFirmwareRead = true,
    this.supportsLdac = false,
    this.supportsHiResBadge = false,
    this.supportsLineHiResStatic = false,
    this.hiResDynamicByC68 = true,
    this.supportsPowerOnVolumeMemory = false,
    this.supportsEnergySaving = false,
    this.extra = const <String, dynamic>{},
  });

  final int minVolume;
  final int maxVolume;
  final bool supportsMute;
  final bool supportsVolumeControl;
  final bool supportsCustomEq;
  final int customEqBandCount;
  final double customEqMinDb;
  final double customEqMaxDb;
  final double customEqStepDb;
  final int customEqRawZero;
  final List<double>? customEqFrequencies;
  final bool supportsParametricQ;
  final bool supportsPromptTone;
  final bool supportsPromptToneVolume;

  /// Group 3 capacitive motion-sensor touch light (`0x84`/`0x85`: discrete duration + distance, NO brightness/power switch).
  final bool supportsMotionSensorLight;

  /// Simple binary touch light power switch (only for models with a genuine On/Off toggle; `false` on N300).
  final bool supportsTouchLight;
  final bool supportsAmbientLight;
  final bool supportsAutoStandby;
  final bool supportsSleepTimer;

  /// `0xD8` `b[6]`: disconnect currently connected Bluetooth A2DP source (`0xCD`).
  final bool supportsDisconnectBluetoothAudio;

  /// `0xD8` `b[7]`: force speaker into Bluetooth pairing mode (`0xCF`; `false` on N300).
  final bool supportsEnterBluetoothPairing;

  /// True when at least one Bluetooth audio action (`0xCD` or `0xCF`) is supported.
  bool get supportsBluetoothPairingControl =>
      supportsDisconnectBluetoothAudio || supportsEnterBluetoothPairing;

  final bool supportsFactoryReset;
  final bool supportsFirmwareRead;
  final bool supportsLdac;

  /// `0xD8` `b[20] & 0x04`: speaker supports Hi-Res certification badge display.
  final bool supportsHiResBadge;

  /// `0xD8` `b[23] & 0x10`: speaker displays a dedicated static wired Hi-Res badge alongside wireless.
  final bool supportsLineHiResStatic;

  /// True for group >= 15 speakers (like N300) whose Gold-vs-Gray badge state is driven strictly by `0x68`.
  final bool hiResDynamicByC68;

  final bool supportsPowerOnVolumeMemory;
  final bool supportsEnergySaving;
  final Map<String, dynamic> extra;

  SpeakerCapabilities copyWith({
    int? minVolume,
    int? maxVolume,
    bool? supportsMute,
    bool? supportsVolumeControl,
    bool? supportsCustomEq,
    int? customEqBandCount,
    double? customEqMinDb,
    double? customEqMaxDb,
    double? customEqStepDb,
    int? customEqRawZero,
    List<double>? customEqFrequencies,
    bool? supportsParametricQ,
    bool? supportsPromptTone,
    bool? supportsPromptToneVolume,
    bool? supportsMotionSensorLight,
    bool? supportsTouchLight,
    bool? supportsAmbientLight,
    bool? supportsAutoStandby,
    bool? supportsSleepTimer,
    bool? supportsDisconnectBluetoothAudio,
    bool? supportsEnterBluetoothPairing,
    bool? supportsFactoryReset,
    bool? supportsFirmwareRead,
    bool? supportsLdac,
    bool? supportsHiResBadge,
    bool? supportsLineHiResStatic,
    bool? hiResDynamicByC68,
    bool? supportsPowerOnVolumeMemory,
    bool? supportsEnergySaving,
    Map<String, dynamic>? extra,
  }) {
    return SpeakerCapabilities(
      minVolume: minVolume ?? this.minVolume,
      maxVolume: maxVolume ?? this.maxVolume,
      supportsMute: supportsMute ?? this.supportsMute,
      supportsVolumeControl: supportsVolumeControl ?? this.supportsVolumeControl,
      supportsCustomEq: supportsCustomEq ?? this.supportsCustomEq,
      customEqBandCount: customEqBandCount ?? this.customEqBandCount,
      customEqMinDb: customEqMinDb ?? this.customEqMinDb,
      customEqMaxDb: customEqMaxDb ?? this.customEqMaxDb,
      customEqStepDb: customEqStepDb ?? this.customEqStepDb,
      customEqRawZero: customEqRawZero ?? this.customEqRawZero,
      customEqFrequencies: customEqFrequencies ?? this.customEqFrequencies,
      supportsParametricQ: supportsParametricQ ?? this.supportsParametricQ,
      supportsPromptTone: supportsPromptTone ?? this.supportsPromptTone,
      supportsPromptToneVolume: supportsPromptToneVolume ?? this.supportsPromptToneVolume,
      supportsMotionSensorLight:
          supportsMotionSensorLight ?? this.supportsMotionSensorLight,
      supportsTouchLight: supportsTouchLight ?? this.supportsTouchLight,
      supportsAmbientLight: supportsAmbientLight ?? this.supportsAmbientLight,
      supportsAutoStandby: supportsAutoStandby ?? this.supportsAutoStandby,
      supportsSleepTimer: supportsSleepTimer ?? this.supportsSleepTimer,
      supportsDisconnectBluetoothAudio:
          supportsDisconnectBluetoothAudio ?? this.supportsDisconnectBluetoothAudio,
      supportsEnterBluetoothPairing:
          supportsEnterBluetoothPairing ?? this.supportsEnterBluetoothPairing,
      supportsFactoryReset: supportsFactoryReset ?? this.supportsFactoryReset,
      supportsFirmwareRead: supportsFirmwareRead ?? this.supportsFirmwareRead,
      supportsLdac: supportsLdac ?? this.supportsLdac,
      supportsHiResBadge: supportsHiResBadge ?? this.supportsHiResBadge,
      supportsLineHiResStatic: supportsLineHiResStatic ?? this.supportsLineHiResStatic,
      hiResDynamicByC68: hiResDynamicByC68 ?? this.hiResDynamicByC68,
      supportsPowerOnVolumeMemory:
          supportsPowerOnVolumeMemory ?? this.supportsPowerOnVolumeMemory,
      supportsEnergySaving: supportsEnergySaving ?? this.supportsEnergySaving,
      extra: extra ?? this.extra,
    );
  }

  Map<String, dynamic> toJson() => {
        'minVolume': minVolume,
        'maxVolume': maxVolume,
        'supportsMute': supportsMute,
        'supportsVolumeControl': supportsVolumeControl,
        'supportsCustomEq': supportsCustomEq,
        'customEqBandCount': customEqBandCount,
        'customEqMinDb': customEqMinDb,
        'customEqMaxDb': customEqMaxDb,
        'customEqStepDb': customEqStepDb,
        'customEqRawZero': customEqRawZero,
        if (customEqFrequencies != null) 'customEqFrequencies': customEqFrequencies,
        'supportsParametricQ': supportsParametricQ,
        'supportsPromptTone': supportsPromptTone,
        'supportsPromptToneVolume': supportsPromptToneVolume,
        'supportsMotionSensorLight': supportsMotionSensorLight,
        'supportsTouchLight': supportsTouchLight,
        'supportsAmbientLight': supportsAmbientLight,
        'supportsAutoStandby': supportsAutoStandby,
        'supportsSleepTimer': supportsSleepTimer,
        'supportsDisconnectBluetoothAudio': supportsDisconnectBluetoothAudio,
        'supportsEnterBluetoothPairing': supportsEnterBluetoothPairing,
        'supportsFactoryReset': supportsFactoryReset,
        'supportsFirmwareRead': supportsFirmwareRead,
        'supportsLdac': supportsLdac,
        'supportsHiResBadge': supportsHiResBadge,
        'supportsLineHiResStatic': supportsLineHiResStatic,
        'hiResDynamicByC68': hiResDynamicByC68,
        'supportsPowerOnVolumeMemory': supportsPowerOnVolumeMemory,
        'supportsEnergySaving': supportsEnergySaving,
        if (extra.isNotEmpty) 'extra': extra,
      };

  factory SpeakerCapabilities.fromJson(
    Map<String, dynamic> json, {
    Map<String, dynamic>? customEqJson,
  }) {
    final rawFreqs = (customEqJson?['frequenciesHz'] ?? json['customEqFrequencies']) as List<dynamic>?;
    final bandCount = ((customEqJson?['bandCount'] ?? json['customEqBandCount']) as num?)?.toInt() ?? 6;
    final minDb = ((customEqJson?['gainMinDb'] ?? json['customEqMinDb']) as num?)?.toDouble() ?? -3.0;
    final maxDb = ((customEqJson?['gainMaxDb'] ?? json['customEqMaxDb']) as num?)?.toDouble() ?? 3.0;
    final stepDb = ((customEqJson?['gainStepDb'] ?? json['customEqStepDb']) as num?)?.toDouble() ?? 0.5;
    final rawZero = ((customEqJson?['rawGainZero'] ?? json['customEqRawZero']) as num?)?.toInt() ?? 6;

    final smartLight = json['smartLight'] as bool? ?? false;
    final smartLightType = (json['smartLightType'] ?? '').toString().toLowerCase();
    final isMotionSensor = smartLight &&
        (smartLightType.contains('motion_sensor') || json['smartLightDurations'] is List);
    final smartLightHasPowerSwitch =
        (json['smartLightHasPowerSwitch'] as bool?) ?? (smartLight && !isMotionSensor);

    final supportsMotionSensorLight =
        (json['supportsMotionSensorLight'] as bool?) ?? isMotionSensor;
    final supportsTouchLight =
        (json['supportsTouchLight'] as bool?) ?? (smartLight && smartLightHasPowerSwitch);

    final promptToggle = (json['promptToneToggle'] as bool?) ??
        (json['supportsPromptTone'] as bool?) ??
        false;
    final promptVolume = (json['promptToneVolume'] as bool?) ??
        (json['supportsPromptToneVolume'] as bool?) ??
        false;

    final energySaving = (json['energySavingMode'] as bool?) ??
        (json['supportsEnergySaving'] as bool?) ??
        false;
    final noAudioAutoPowerOff = json['noAudioAutoPowerOff'] as bool? ?? false;
    final supportsAutoStandby =
        (json['supportsAutoStandby'] as bool?) ?? (noAudioAutoPowerOff || energySaving);
    final autoPowerOff = (json['autoPowerOffTimer'] as bool?) ??
        (json['supportsSleepTimer'] as bool?) ??
        false;

    final disconnectBt = (json['bluetoothDisconnectA2dp'] as bool?) ??
        (json['supportsDisconnectBluetoothAudio'] as bool?) ??
        false;
    final enterPairing = (json['bluetoothEnterPairing'] as bool?) ??
        (json['supportsEnterBluetoothPairing'] as bool?) ??
        false;

    final customEqSupported = (customEqJson?['supported'] as bool?) ??
        (json['customEq'] as bool?) ??
        (json['supportsCustomEq'] as bool?) ??
        true;

    return SpeakerCapabilities(
      minVolume: ((json['volumeMin'] ?? json['minVolume']) as num?)?.toInt() ?? 0,
      maxVolume: ((json['volumeMax'] ?? json['maxVolume']) as num?)?.toInt() ?? 16,
      supportsMute: json['supportsMute'] as bool? ?? true,
      supportsVolumeControl:
          (json['volumeControl'] as bool?) ?? (json['supportsVolumeControl'] as bool?) ?? true,
      supportsCustomEq: customEqSupported,
      customEqBandCount: bandCount,
      customEqMinDb: minDb,
      customEqMaxDb: maxDb,
      customEqStepDb: stepDb,
      customEqRawZero: rawZero,
      customEqFrequencies: rawFreqs?.map((e) => (e as num).toDouble()).toList(growable: false) ??
          const <double>[62, 250, 1000, 4000, 8000, 16000],
      supportsParametricQ:
          (customEqJson?['qAdjustable'] as bool?) ?? (json['supportsParametricQ'] as bool?) ?? false,
      supportsPromptTone: promptToggle,
      supportsPromptToneVolume: promptVolume,
      supportsMotionSensorLight: supportsMotionSensorLight,
      supportsTouchLight: supportsTouchLight,
      supportsAmbientLight: json['supportsAmbientLight'] as bool? ?? false,
      supportsAutoStandby: supportsAutoStandby,
      supportsSleepTimer: autoPowerOff,
      supportsDisconnectBluetoothAudio: disconnectBt,
      supportsEnterBluetoothPairing: enterPairing,
      supportsFactoryReset:
          (json['factoryReset'] as bool?) ?? (json['supportsFactoryReset'] as bool?) ?? false,
      supportsFirmwareRead: json['supportsFirmwareRead'] as bool? ?? true,
      supportsLdac: (json['ldacHiRes'] as bool?) ?? (json['supportsLdac'] as bool?) ?? false,
      supportsHiResBadge:
          (json['hiResBadge'] as bool?) ?? (json['supportsHiResBadge'] as bool?) ?? false,
      supportsLineHiResStatic: (json['lineHiResStaticFlag'] as bool?) ??
          (json['supportsLineHiResStatic'] as bool?) ??
          false,
      hiResDynamicByC68: json['hiResDynamicByC68'] as bool? ?? true,
      supportsPowerOnVolumeMemory: (json['powerOnVolumeMemory'] as bool?) ??
          (json['supportsPowerOnVolumeMemory'] as bool?) ??
          false,
      supportsEnergySaving: energySaving,
      extra: Map<String, dynamic>.unmodifiable(
        json['extra'] is Map<String, dynamic> ? json['extra'] as Map<String, dynamic> : json,
      ),
    );
  }
}

/// Catalog specification for an Edifier BLE speaker model.
@immutable
class SpeakerModelSpec {
  const SpeakerModelSpec({
    required this.id,
    required this.nameZh,
    required this.nameEn,
    required this.shortName,
    required this.series,
    this.seriesZh,
    this.taglineZh,
    this.taglineEn,
    this.advertisedServiceUuids = const <String>[],
    this.gattServiceUuid,
    this.notifyCharacteristicUuid = defaultNotifyCharUuid,
    this.writeCharacteristicUuid = defaultWriteCharUuid,
    this.nameKeywords = const <String>[],
    this.aliases = const <String>[],
    this.productIds = const <int>[],
    this.supportedInputs = const <SpeakerInputSource>[
      SpeakerInputSource.usb,
      SpeakerInputSource.bluetooth,
      SpeakerInputSource.aux,
    ],
    this.supportedEqPresets = const <EqPresetId>[
      EqPresetId.music,
      EqPresetId.monitor,
      EqPresetId.game,
      EqPresetId.movie,
      EqPresetId.custom,
    ],
    this.colorVariants = const <SpeakerColorVariant>[],
    this.capabilities = const SpeakerCapabilities(),
    this.protocolVersion = 2,
    this.encryptionMethod = 0,
    this.inputSourceGroupIndex = 15,
    this.inputProtocolValues = defaultInputProtocolValues,
    this.inputHiResMeta = const <SpeakerInputSource, ({bool hiRes, bool lineHiRes})>{},
    this.eqGroupIndex = 19,
    this.eqProtocolValues = defaultEqProtocolValues,
    this.customEqGroupIndex = 2,
    this.liveHardwareVerified = false,
    this.defaultImageUrl,
  });

  static const int edifierCompanyId = 0x07E0;
  static const String defaultNotifyCharUuid = '48090001-1a48-11e9-ab14-d663bd873d93';
  static const String defaultWriteCharUuid = '48090002-1a48-11e9-ab14-d663bd873d93';

  static const Map<SpeakerInputSource, int> defaultInputProtocolValues = {
    SpeakerInputSource.bluetooth: 1,
    SpeakerInputSource.usb: 2,
    SpeakerInputSource.aux: 3,
  };

  static const Map<EqPresetId, int> defaultEqProtocolValues = {
    EqPresetId.music: 0,
    EqPresetId.monitor: 1,
    EqPresetId.game: 2,
    EqPresetId.movie: 3,
    EqPresetId.custom: 4,
  };

  final String id;
  final String nameZh;
  final String nameEn;
  final String shortName;
  final String series;
  final String? seriesZh;
  final String? taglineZh;
  final String? taglineEn;
  final List<String> advertisedServiceUuids;
  final String? gattServiceUuid;
  final String notifyCharacteristicUuid;
  final String writeCharacteristicUuid;
  final List<String> nameKeywords;
  final List<String> aliases;
  final List<int> productIds;
  final List<SpeakerInputSource> supportedInputs;
  final List<EqPresetId> supportedEqPresets;
  final List<SpeakerColorVariant> colorVariants;
  final SpeakerCapabilities capabilities;
  final int protocolVersion;
  final int encryptionMethod;
  final int inputSourceGroupIndex;
  final Map<SpeakerInputSource, int> inputProtocolValues;
  final Map<SpeakerInputSource, ({bool hiRes, bool lineHiRes})> inputHiResMeta;
  final int eqGroupIndex;
  final Map<EqPresetId, int> eqProtocolValues;
  final int customEqGroupIndex;
  final bool liveHardwareVerified;
  final String? defaultImageUrl;

  String localizedName(String languageCode) =>
      languageCode.startsWith('zh') ? nameZh : nameEn;

  String localizedSeries(String languageCode) {
    if (languageCode.startsWith('zh')) {
      return seriesZh ?? _inferSeriesZh(series, shortName);
    }
    return series;
  }

  String? localizedTagline(String languageCode) =>
      languageCode.startsWith('zh') ? taglineZh : taglineEn;

  SpeakerColorVariant? variantById(String? variantId) {
    if (colorVariants.isEmpty) return null;
    if (variantId == null) return colorVariants.first;
    for (final v in colorVariants) {
      if (v.id == variantId) return v;
    }
    return colorVariants.first;
  }

  /// True ONLY when this model has 2+ color variants backed by distinct product image URLs.
  /// Prevents showing fake color swatches that do not change the speaker photo.
  bool get hasDistinctColorImages {
    if (colorVariants.length <= 1) return false;
    final distinctUrls = colorVariants
        .map((v) => v.imageUrl?.trim())
        .whereType<String>()
        .where((u) => u.isNotEmpty)
        .toSet();
    return distinctUrls.length > 1;
  }

  /// Checks whether any advertised 16-bit or 128-bit UUID matches this model.
  bool matchesServiceUuid(String uuid) {
    final clean = _normalizeUuid(uuid);
    for (final target in advertisedServiceUuids) {
      final t = _normalizeUuid(target);
      if (t.isEmpty) continue;
      if (clean == t) return true;
      if (t.length == 4 && clean.contains('0000$t-')) return true;
      if (t.length == 4 && clean.startsWith('4809$t-')) return true;
    }
    if (gattServiceUuid != null && gattServiceUuid!.isNotEmpty) {
      final g = _normalizeUuid(gattServiceUuid!);
      if (clean == g) return true;
      if (g.startsWith('4809') && g.length >= 8) {
        final short4 = g.substring(4, 8);
        if (clean == short4 || clean.contains('0000$short4-')) return true;
      }
    }
    return false;
  }

  static String _normalizeUuid(String uuid) =>
      uuid.trim().toLowerCase().replaceFirst('0x', '');

  static String _cleanLocalizedSeries(List<dynamic>? rawList, {required bool zh}) {
    if (rawList == null || rawList.isEmpty) return '';
    final raw = rawList.first.toString();
    final tag = zh ? 'zh-CN' : 'en-US';
    final match = RegExp('<$tag>([\\s\\S]*?)</$tag>').firstMatch(raw);
    final extracted = (match?.group(1) ?? raw).replaceAll(RegExp(r'<[^>]+>'), '').trim();
    if (extracted.isEmpty) {
      return raw.replaceAll(RegExp(r'<[^>]+>'), ' ').trim();
    }
    return extracted;
  }

  static String _inferSeriesEn(String shortName, String rawSeries) {
    if (rawSeries.isNotEmpty) return rawSeries;
    final upper = shortName.toUpperCase();
    if (upper.startsWith('N3') || upper.startsWith('N5')) return 'N Series';
    if (upper.startsWith('MR')) return 'MR Monitor Series';
    if (upper.startsWith('M')) return 'M Series';
    if (upper.startsWith('S')) return 'S Series';
    if (upper.startsWith('R')) return 'R Series';
    if (upper.startsWith('Q') ||
        upper.contains('HALO') ||
        upper.contains('EVO') ||
        shortName.contains('花再')) {
      return 'Q Series';
    }
    if (upper.startsWith('G') || upper.contains('HECATE') || upper.contains('CYBER')) {
      return 'HECATE Series';
    }
    return 'Desktop Series';
  }

  static String _inferSeriesZh(String seriesEn, String shortName) {
    final s = seriesEn.trim().toLowerCase();
    if (s == 'n series') return 'N 系列';
    if (s == 'mr monitor series' || s == 'mr series') return 'MR 监听系列';
    if (s == 'm series') return 'M 系列';
    if (s == 's series') return 'S 系列';
    if (s == 'r series') return 'R 系列';
    if (s == 'q series') return '花再系列';
    if (s == 'b series') return 'B 系列';
    if (s == 'e series') return 'e 系列';
    if (s == 'hecate series') return 'HECATE 电竞系列';
    if (s == 'wireless series') return '无线系列';
    if (s == 'desktop series' || s == 'desktop') return '桌面系列';
    final upper = shortName.toUpperCase();
    if (upper.startsWith('N3') || upper.startsWith('N5')) return 'N 系列';
    if (upper.startsWith('MR')) return 'MR 监听系列';
    if (upper.startsWith('M')) return 'M 系列';
    if (upper.startsWith('S')) return 'S 系列';
    if (upper.startsWith('R')) return 'R 系列';
    return seriesEn.isNotEmpty ? seriesEn : '桌面系列';
  }

  static String _slugify(String raw) {
    final lower = raw.trim().toLowerCase();
    return lower.replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'nameZh': nameZh,
        'nameEn': nameEn,
        'shortName': shortName,
        'series': series,
        if (seriesZh != null) 'seriesZh': seriesZh,
        if (taglineZh != null) 'taglineZh': taglineZh,
        if (taglineEn != null) 'taglineEn': taglineEn,
        'advertisedServiceUuids': advertisedServiceUuids,
        if (gattServiceUuid != null) 'gattServiceUuid': gattServiceUuid,
        'notifyCharacteristicUuid': notifyCharacteristicUuid,
        'writeCharacteristicUuid': writeCharacteristicUuid,
        'nameKeywords': nameKeywords,
        'aliases': aliases,
        'productIds': productIds,
        'supportedInputs': supportedInputs.map((e) => e.code).toList(growable: false),
        'supportedEqPresets': supportedEqPresets.map((e) => e.code).toList(growable: false),
        'colorVariants': colorVariants.map((e) => e.toJson()).toList(growable: false),
        'capabilities': capabilities.toJson(),
        'protocolVersion': protocolVersion,
        'encryptionMethod': encryptionMethod,
        'liveHardwareVerified': liveHardwareVerified,
        if (defaultImageUrl != null) 'defaultImageUrl': defaultImageUrl,
      };

  /// Parses BOTH the decrypted APK `speakers_catalog.json` format and simplified test JSON.
  factory SpeakerModelSpec.fromJson(
    Map<String, dynamic> json, {
    Set<String>? usedIds,
  }) {
    final isApkCatalogFormat =
        json['ble'] is Map<String, dynamic> || json['media'] is Map<String, dynamic>;
    if (isApkCatalogFormat) {
      return _fromApkCatalogJson(json, usedIds: usedIds);
    }

    final rawInputs =
        (json['supportedInputs'] as List<dynamic>? ?? const ['usb', 'bluetooth', 'aux']);
    final rawEq = (json['supportedEqPresets'] as List<dynamic>? ??
        const ['music', 'monitor', 'game', 'movie', 'custom']);
    final rawVariants = (json['colorVariants'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(SpeakerColorVariant.fromJson)
        .toList(growable: false);

    return SpeakerModelSpec(
      id: (json['id'] ?? '').toString(),
      nameZh: (json['nameZh'] ?? json['name_zh'] ?? json['name'] ?? '').toString(),
      nameEn: (json['nameEn'] ?? json['name_en'] ?? json['name'] ?? '').toString(),
      shortName: (json['shortName'] ?? json['short_name'] ?? json['id'] ?? '').toString(),
      series: (json['series'] ?? 'Desktop Series').toString(),
      seriesZh: (json['seriesZh'] ?? json['series_zh']) as String?,
      taglineZh: (json['taglineZh'] ?? json['tagline_zh']) as String?,
      taglineEn: (json['taglineEn'] ?? json['tagline_en']) as String?,
      advertisedServiceUuids: (json['advertisedServiceUuids'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      gattServiceUuid: json['gattServiceUuid'] as String?,
      notifyCharacteristicUuid:
          (json['notifyCharacteristicUuid'] as String?) ?? defaultNotifyCharUuid,
      writeCharacteristicUuid:
          (json['writeCharacteristicUuid'] as String?) ?? defaultWriteCharUuid,
      nameKeywords: (json['nameKeywords'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      aliases: (json['aliases'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      productIds: (json['productIds'] as List<dynamic>? ?? const [])
          .map((e) => (e as num).toInt())
          .toList(growable: false),
      supportedInputs: rawInputs
          .map((e) => SpeakerInputSource.fromCode(e.toString()))
          .toList(growable: false),
      supportedEqPresets: rawEq
          .map((e) => EqPresetId.fromCode(e.toString()))
          .toList(growable: false),
      colorVariants: rawVariants,
      capabilities: json['capabilities'] is Map<String, dynamic>
          ? SpeakerCapabilities.fromJson(json['capabilities'] as Map<String, dynamic>)
          : const SpeakerCapabilities(),
      protocolVersion: (json['protocolVersion'] as num?)?.toInt() ?? 2,
      encryptionMethod: (json['encryptionMethod'] as num?)?.toInt() ?? 0,
      liveHardwareVerified: json['liveHardwareVerified'] as bool? ?? false,
      defaultImageUrl: json['defaultImageUrl'] as String? ??
          (rawVariants.isNotEmpty ? rawVariants.first.imageUrl : null),
    );
  }

  static SpeakerModelSpec _fromApkCatalogJson(
    Map<String, dynamic> json, {
    Set<String>? usedIds,
  }) {
    final numericId = (json['id'] as num?)?.toInt();
    final productModel = (json['productModel'] ?? json['productName'] ?? '').toString().trim();
    final rawNameZh = (json['nameZh'] ?? productModel).toString().trim();
    final rawNameEn = (json['nameEn'] ?? productModel).toString().trim();

    String slug;
    if (numericId == 607) {
      slug = 'n300';
    } else if (numericId == 363) {
      slug = 'n300_gen1';
    } else {
      slug = _slugify(productModel);
      if (slug.isEmpty) {
        slug = 'edifier_${numericId ?? 0}';
      }
      if (usedIds != null && usedIds.contains(slug)) {
        slug = '${slug}_${numericId ?? usedIds.length}';
      }
    }
    usedIds?.add(slug);

    final ble = (json['ble'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    final media = (json['media'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    final capsJson = (json['capabilities'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    final customEqJson = json['customEq'] as Map<String, dynamic>?;

    final advertisedUuids = <String>{
      if ((ble['searchUuid'] as String?)?.isNotEmpty == true) ble['searchUuid'] as String,
      if ((ble['searchUuid16'] as String?)?.isNotEmpty == true)
        (ble['searchUuid16'] as String).replaceFirst('0x', '').replaceFirst('0X', ''),
      if ((ble['serviceShortId'] as String?)?.isNotEmpty == true) ble['serviceShortId'] as String,
    }.toList(growable: false);

    final defaultImg = media['imageUrl'] as String?;
    final rawColorVariants = (media['colorVariants'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(SpeakerColorVariant.fromJson)
        .toList(growable: false);
    final variants = rawColorVariants.isNotEmpty
        ? rawColorVariants
        : (defaultImg != null
            ? <SpeakerColorVariant>[
                SpeakerColorVariant(
                  id: 'default',
                  nameZh: '标准版',
                  nameEn: 'Standard',
                  hexColor: '#27272A',
                  imageUrl: defaultImg,
                ),
              ]
            : const <SpeakerColorVariant>[]);

    final rawInputs = json['supportedInputSources'] as List<dynamic>?;
    final parsedInputs = <SpeakerInputSource>[];
    final inputProtoMap = <SpeakerInputSource, int>{};
    final inputHiResMap = <SpeakerInputSource, ({bool hiRes, bool lineHiRes})>{};
    int inputGroupIdx = (capsJson['inputSourceGroupIndex'] as num?)?.toInt() ?? 15;
    if (rawInputs != null && rawInputs.isNotEmpty) {
      for (final item in rawInputs) {
        if (item is Map<String, dynamic>) {
          final src = SpeakerInputSource.fromCode(item['id']?.toString());
          if (!parsedInputs.contains(src)) parsedInputs.add(src);
          final val = (item['value'] as num?)?.toInt();
          if (val != null) inputProtoMap[src] = val;
          final gi = (item['groupIndex'] as num?)?.toInt();
          if (gi != null) inputGroupIdx = gi;
          if (item.containsKey('hiRes') || item.containsKey('lineHiRes')) {
            inputHiResMap[src] = (
              hiRes: item['hiRes'] as bool? ?? false,
              lineHiRes: item['lineHiRes'] as bool? ?? false,
            );
          }
        } else if (item is String) {
          final src = SpeakerInputSource.fromCode(item);
          if (!parsedInputs.contains(src)) parsedInputs.add(src);
        }
      }
    }
    final finalInputs = parsedInputs.isEmpty
        ? const <SpeakerInputSource>[
            SpeakerInputSource.usb,
            SpeakerInputSource.bluetooth,
            SpeakerInputSource.aux,
          ]
        : parsedInputs;
    final finalInputProtoMap = inputProtoMap.isEmpty ? defaultInputProtocolValues : inputProtoMap;

    final rawEq = json['eqPresets'] as List<dynamic>?;
    final parsedEq = <EqPresetId>[];
    final eqProtoMap = <EqPresetId, int>{};
    if (rawEq != null && rawEq.isNotEmpty) {
      for (final item in rawEq) {
        if (item is Map<String, dynamic>) {
          final eq = EqPresetId.fromCode(item['id']?.toString());
          if (!parsedEq.contains(eq)) parsedEq.add(eq);
          final idx = (item['index'] as num?)?.toInt();
          if (idx != null) eqProtoMap[eq] = idx;
        } else if (item is String) {
          final eq = EqPresetId.fromCode(item);
          if (!parsedEq.contains(eq)) parsedEq.add(eq);
        }
      }
    }
    final finalEq = parsedEq.isEmpty
        ? const <EqPresetId>[
            EqPresetId.music,
            EqPresetId.monitor,
            EqPresetId.game,
            EqPresetId.movie,
            EqPresetId.custom,
          ]
        : parsedEq;
    final finalEqProtoMap = eqProtoMap.isEmpty ? defaultEqProtocolValues : eqProtoMap;

    final aliases = (json['aliases'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();
    if (numericId == 607 && !aliases.contains('N300-26版')) {
      aliases.add('N300-26版');
    }

    final displayNameZh = numericId == 607
        ? '漫步者 N300'
        : (rawNameZh.startsWith('漫步者') ||
                rawNameZh.startsWith('花再') ||
                rawNameZh.startsWith('HECATE')
            ? rawNameZh
            : '漫步者 $rawNameZh');
    final displayNameEn = numericId == 607
        ? 'Edifier N300'
        : (rawNameEn.toLowerCase().startsWith('edifier') ? rawNameEn : 'Edifier $rawNameEn');
    final shortName = numericId == 607 ? 'N300' : productModel;

    final parsedSeriesEn = _cleanLocalizedSeries(
      json['seriesNamesEn'] as List<dynamic>?,
      zh: false,
    );
    final parsedSeriesZh = _cleanLocalizedSeries(
      json['seriesNamesZh'] as List<dynamic>?,
      zh: true,
    );
    final seriesEn = (numericId == 607 || numericId == 363)
        ? 'N Series'
        : _inferSeriesEn(shortName, parsedSeriesEn);
    final seriesZh = (numericId == 607 || numericId == 363)
        ? 'N 系列'
        : (parsedSeriesZh.isNotEmpty ? parsedSeriesZh : _inferSeriesZh(seriesEn, shortName));

    final keywords = <String>{
      productModel,
      shortName,
      rawNameEn,
      'EDIFIER $shortName',
      ...aliases,
    }.where((k) => k.trim().isNotEmpty).toList(growable: false);

    return SpeakerModelSpec(
      id: slug,
      nameZh: displayNameZh,
      nameEn: displayNameEn,
      shortName: shortName,
      series: seriesEn,
      seriesZh: seriesZh,
      taglineZh: (numericId == 607 || numericId == 363)
          ? 'Hi-Res 桌面有源监听音箱 · 66W'
          : '漫步者 BLE 桌面声学音箱',
      taglineEn: (numericId == 607 || numericId == 363)
          ? 'Hi-Res Desktop Active Monitor · 66W'
          : 'Edifier BLE Desktop Speaker',
      advertisedServiceUuids: advertisedUuids,
      gattServiceUuid: ble['serviceUuid'] as String?,
      notifyCharacteristicUuid: (ble['notifyReadUuid'] as String?) ?? defaultNotifyCharUuid,
      writeCharacteristicUuid: (ble['writeUuid'] as String?) ?? defaultWriteCharUuid,
      nameKeywords: keywords,
      aliases: List<String>.unmodifiable(aliases),
      productIds: numericId != null ? <int>[numericId] : const <int>[],
      supportedInputs: List<SpeakerInputSource>.unmodifiable(finalInputs),
      supportedEqPresets: List<EqPresetId>.unmodifiable(finalEq),
      colorVariants: List<SpeakerColorVariant>.unmodifiable(variants),
      capabilities: SpeakerCapabilities.fromJson(capsJson, customEqJson: customEqJson),
      protocolVersion: (ble['protocolVersion'] as num?)?.toInt() ?? 2,
      encryptionMethod: (ble['encryptionMethod'] as num?)?.toInt() ?? 0,
      inputSourceGroupIndex: inputGroupIdx,
      inputProtocolValues: Map<SpeakerInputSource, int>.unmodifiable(finalInputProtoMap),
      inputHiResMeta: Map<SpeakerInputSource, ({bool hiRes, bool lineHiRes})>.unmodifiable(
        inputHiResMap,
      ),
      eqGroupIndex: (capsJson['eqGroupIndex'] as num?)?.toInt() ?? 19,
      eqProtocolValues: Map<EqPresetId, int>.unmodifiable(finalEqProtoMap),
      customEqGroupIndex: (capsJson['customEqGroupIndex'] as num?)?.toInt() ??
          (customEqJson?['groupIndex'] as num?)?.toInt() ??
          2,
      liveHardwareVerified: json['liveHardwareVerified'] as bool? ?? false,
      defaultImageUrl: defaultImg,
    );
  }
}
