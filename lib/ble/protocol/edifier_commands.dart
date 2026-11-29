import 'dart:convert';
import 'dart:typed_data';

import 'package:timbre/core/core.dart';

import 'edifier_frame.dart';

/// Edifier Connect BLE command opcodes (`appCode = 0xEC` unless prefixed `ext*` for `0xED`).
abstract final class EdifierCmd {
  // Identity & metadata
  static const int capabilitiesQuery = 0xD8;
  static const int firmwareVersionQuery = 0xC6;
  static const int classicMacQuery = 0xC8;
  static const int btNameQuery = 0xC9;
  static const int btNameSet = 0xCA;
  static const int a2dpStateQuery = 0xC3;
  static const int deviceStateQuery = 0xF2;

  // Volume (min=0, max reported dynamically by 0x66; software mute via vol=0)
  static const int volumeQuery = 0x66;
  static const int volumeSet = 0x67;

  // Input source
  static const int inputSourceQuery = 0x61;
  static const int inputSourceSet = 0x62;

  // EQ presets
  static const int eqPresetQuery = 0xD5;
  static const int eqPresetSet = 0xC4;

  // Custom multi-band EQ
  static const int customEqQuery = 0x43;
  static const int customEqBandSet = 0x44;
  static const int customEqReset = 0x45;
  static const int customEqSwitchAll = 0x46;
  static const int customEqNameSet = 0x47;

  // Smart light / Touch wake panel & legacy LED
  static const int smartLightQuery = 0x84;
  static const int smartLightSet = 0x85;
  static const int legacyLedQuery = 0xF7;
  static const int legacyLedSet = 0xF8;

  // Prompt tone
  static const int promptToneQuery = 0x86;
  static const int promptToneSet = 0x87;
  static const int legacyPromptToneQuery = 0xF9;
  static const int legacyPromptToneSet = 0xFA;
  static const int promptToneVolumeQuery = 0x05;
  static const int promptToneVolumeSet = 0x06;

  // HD audio codec (LDAC) & live audio decoding / Hi-Res active status
  static const int audioDecodingQuery = 0x68;
  static const int hdAudioCodecQuery = 0x91;
  static const int hdAudioCodecSet = 0x92;

  // Power, sleep timer, standby, volume memory, audio channel
  static const int sleepTimerQuery = 0xD3;
  static const int sleepTimerSet = 0xD1;
  static const int sleepTimerCancel = 0xD2;
  static const int noAudioAutoOffQuery = 0xD7;
  static const int noAudioAutoOffSet = 0xD6;
  static const int energySavingQuery = 0xB1;
  static const int energySavingSet = 0xB2;
  static const int powerOnVolMemoryQuery = 0x1B;
  static const int powerOnVolMemorySet = 0x1C;
  static const int audioChannelQuery = 0xBB;
  static const int audioChannelSet = 0xBC;
  static const int multipointQuery = 0x7C;
  static const int multipointSet = 0x7D;
  static const int bassVolumeQuery = 0xBE;
  static const int bassVolumeSet = 0xBF;

  // Bluetooth connection & pairing management
  static const int disconnectA2dp = 0xCD;
  static const int enterPairing = 0xCF;

  // Destructive commands — NEVER invoke automatically! Require explicit user action.
  static const int factoryReset = 0x07;
  static const int powerOff = 0xCE;
  static const int clearPairing = 0xC7;

  // Extended appCode (0xED) commands
  static const int extPowerSavingQuery = 0x06;
  static const int extPowerSavingSet = 0x07;
  static const int extSubOutQuery = 0x13;
  static const int extSubOutSet = 0x14;
  static const int extEqualLoudnessQuery = 0x18;
  static const int extEqualLoudnessSet = 0x19;
}

/// Decoded `0xD8` capability bitmap returned by the speaker on startup.
class D8Capabilities {
  const D8Capabilities({
    required this.rawBytes,
    required this.supportsBattery,
    required this.supportsBtNameQuery,
    required this.supportsBtNameSet,
    required this.supportsFirmwareQuery,
    required this.supportsDisconnectA2dp,
    required this.supportsEnterPairing,
    required this.supportsNoAudioAutoOff,
    required this.supportsSleepTimerUi,
    required this.supportsPowerOff,
    required this.eqGroupIndex,
    required this.supportsLegacyLed,
    required this.supportsLegacyPromptTone,
    required this.supportsPromptToneVolume,
    required this.supportsFactoryReset,
    required this.supportsInputSource,
    required this.supportsVolume,
    required this.supportsAmbientLight,
    required this.supportsHiRes,
    required this.supportsLineHiRes,
    required this.supportsMultipoint,
    required this.supportsSmartLight,
    required this.supportsPromptTone,
    required this.supportsHdAudioCodec,
    required this.supportsEnergySaving,
    required this.supportsAudioChannel,
    required this.supportsBassVolume,
    required this.supportsPowerOnVolMemory,
    required this.supportsSubOut,
    required this.supportsEqualLoudness,
  });

  final Uint8List rawBytes;
  final bool supportsBattery;
  final bool supportsBtNameQuery;
  final bool supportsBtNameSet;
  final bool supportsFirmwareQuery;
  final bool supportsDisconnectA2dp;
  final bool supportsEnterPairing;
  final bool supportsNoAudioAutoOff;
  final bool supportsSleepTimerUi;
  final bool supportsPowerOff;
  final int eqGroupIndex;
  final bool supportsLegacyLed;
  final bool supportsLegacyPromptTone;
  final bool supportsPromptToneVolume;
  final bool supportsFactoryReset;
  final bool supportsInputSource;
  final bool supportsVolume;
  final bool supportsAmbientLight;
  final bool supportsHiRes;
  final bool supportsLineHiRes;
  final bool supportsMultipoint;
  final bool supportsSmartLight;
  final bool supportsPromptTone;
  final bool supportsHdAudioCodec;
  final bool supportsEnergySaving;
  final bool supportsAudioChannel;
  final bool supportsBassVolume;
  final bool supportsPowerOnVolMemory;
  final bool supportsSubOut;
  final bool supportsEqualLoudness;

  factory D8Capabilities.parse(List<int> payload) {
    int byteAt(int index) => index < payload.length ? (payload[index] & 0xFF) : 0;
    final b17 = byteAt(17);
    final b19 = byteAt(19);
    final b20 = byteAt(20);
    final b21 = byteAt(21);
    final b22 = byteAt(22);
    final b23 = byteAt(23);
    final b25 = byteAt(25);
    final b26 = byteAt(26);
    final b28 = byteAt(28);
    final b29 = byteAt(29);

    return D8Capabilities(
      rawBytes: Uint8List.fromList(payload),
      supportsBattery: byteAt(1) != 0,
      supportsBtNameQuery: byteAt(2) != 0,
      supportsBtNameSet: byteAt(3) != 0,
      supportsFirmwareQuery: byteAt(5) != 0,
      supportsDisconnectA2dp: byteAt(6) != 0,
      supportsEnterPairing: byteAt(7) != 0,
      supportsNoAudioAutoOff: byteAt(8) != 0,
      supportsSleepTimerUi: byteAt(9) != 0,
      supportsPowerOff: byteAt(10) != 0,
      eqGroupIndex: byteAt(13),
      supportsLegacyLed: (b17 & 0x01) != 0,
      supportsLegacyPromptTone: (b17 & 0x02) != 0,
      // Verified against D8Bean$B17Bean: bit2 (0x04) is in-ear detection,
      // bit4 (0x10) is prompt tone volume.
      supportsPromptToneVolume: (b17 & 0x10) != 0,
      supportsFactoryReset: (b17 & 0x20) != 0,
      supportsInputSource: (b19 & 0x01) != 0,
      supportsVolume: (b19 & 0x02) != 0,
      supportsAmbientLight: (b19 & 0x80) != 0,
      supportsHiRes: (b20 & 0x04) != 0,
      supportsLineHiRes: (b23 & 0x10) != 0,
      supportsMultipoint: (b20 & 0x80) != 0,
      supportsSmartLight: (b21 & 0x10) != 0,
      supportsPromptTone: (b21 & 0x20) != 0,
      supportsHdAudioCodec: (b22 & 0x01) != 0,
      supportsEnergySaving: (b23 & 0x01) != 0,
      supportsAudioChannel: (b23 & 0x80) != 0,
      supportsBassVolume: (b25 & 0x02) != 0,
      supportsPowerOnVolMemory: (b26 & 0x20) != 0,
      supportsSubOut: (b28 & 0x10) != 0,
      supportsEqualLoudness: (b29 & 0x80) != 0,
    );
  }
}

/// Decoded `0x66` volume response (`[maxVolume, currentVolume]`).
class VolumeResponse {
  const VolumeResponse({
    required this.maxVolume,
    required this.currentVolume,
  });

  final int maxVolume;
  final int currentVolume;
}

/// Decoded `0x61` input source response.
class InputSourceResponse {
  const InputSourceResponse({
    required this.groupIndex,
    required this.rawValue,
    required this.source,
    required this.supportedSources,
    this.audioChannelGroup,
    this.audioChannelIndex,
  });

  final int groupIndex;
  final int rawValue;
  final SpeakerInputSource source;
  final List<SpeakerInputSource> supportedSources;
  final int? audioChannelGroup;
  final int? audioChannelIndex;
}

/// Decoded `0xD5` EQ preset response.
class EqPresetResponse {
  const EqPresetResponse({
    required this.eqGroupIndex,
    required this.rawIndex,
    required this.preset,
    required this.supportedPresets,
  });

  final int eqGroupIndex;
  final int rawIndex;
  final EqPresetId preset;
  final List<EqPresetId> supportedPresets;
}

/// Decoded `0x43` custom multi-band EQ configuration and current gains.
class CustomEqResponse {
  const CustomEqResponse({
    required this.groupIndex,
    required this.profile,
    required this.bytesPerBand,
    required this.minGainDb,
    required this.maxGainDb,
    required this.stepDb,
    required this.highPrecisionGain,
    this.eqSlotIndex,
    this.filterModes = const <int>[],
    this.timestampSeconds,
    this.presetName,
  });

  final int groupIndex;
  final CustomEqProfile profile;
  final int bytesPerBand;
  final double minGainDb;
  final double maxGainDb;
  final double stepDb;
  final bool highPrecisionGain;
  final int? eqSlotIndex;
  final List<int> filterModes;
  final int? timestampSeconds;
  final String? presetName;
}

/// Decoded `0x84` smart light / capacitive touch wake panel state.
class SmartLightResponse {
  const SmartLightResponse({
    required this.groupIndex,
    required this.param1,
    this.param2,
    required this.isMotionSensor,
    this.enabled,
    this.timeoutSeconds,
    this.motionDurationIndex,
    this.motionDistanceIndex,
  });

  final int groupIndex;
  final int param1;
  final int? param2;

  /// True for Group 3 (`MotionSensorLightOption`, N300/M60): discrete duration + distance,
  /// NO binary power switch and NO brightness slider.
  final bool isMotionSensor;

  /// Binary on/off state for non-motion smart light groups (`null` for Group 3).
  final bool? enabled;
  final int? timeoutSeconds;

  /// For Group 3 (`MotionSensorLightOption`, N300 live): `0=5s, 1=10s, 2=20s, 3=AlwaysOn`.
  final int? motionDurationIndex;

  /// For Group 3 (`MotionSensorLightOption`, N300 live): `0=Far, 1=Normal, 2=Near`.
  final int? motionDistanceIndex;
}

/// Decoded `0x86` device prompt tone state.
class PromptToneResponse {
  const PromptToneResponse({
    required this.groupIndex,
    required this.enabled,
    required this.rawBytes,
  });

  final int groupIndex;
  final bool enabled;
  final Uint8List rawBytes;
}

/// Decoded `0x68` live Audio Decoding / Hi-Res active status (`[code]`).
/// Matches `AudioLogoView.updateAudioLogoByC68Command` in Edifier Connect v8.5.5
/// and live-verified N300 USB response `BB EC 68 00 01 05 15`.
class AudioDecodingResponse {
  const AudioDecodingResponse({required this.code});

  /// Raw unsigned 1-byte decoding code (`payload[0] & 0xFF`).
  final int code;

  static const Set<int> wirelessHiResCodes = <int>{
    0x04, // RES_HI (BT LDAC / LHDC)
    0x09, // RES_HI + RES_192K
    0x0A, // RES_QCM + RES_HI
    0x0C, // RES_HWA + RES_HI
    0x0D, // RES_HI + RES_HI_LINE
    0x0E, // RES_HWA + RES_HI + RES_192K
  };

  static const Set<int> wiredHiResCodes = <int>{
    0x05, // RES_HI_LINE (USB / AUX / Opt / Coax — live N300 USB!)
    0x0D, // RES_HI + RES_HI_LINE
  };

  /// True when Bluetooth wireless Hi-Res (`RES_HI`, LDAC/LHDC) is actively triggered.
  bool get isWirelessHiResActive => wirelessHiResCodes.contains(code);

  /// True when wired Hi-Res (`RES_HI_LINE`, USB/AUX/Optical/Coax) is actively triggered.
  bool get isWiredHiResActive => wiredHiResCodes.contains(code);

  /// True when Qualcomm Snapdragon Sound (`RES_QCM`) is active.
  bool get isSnapdragonSoundActive => code == 0x01 || code == 0x0A;

  /// True when 192 kHz Ultra-Res (`RES_192K`) is active.
  bool get is192kActive => code == 0x06 || code == 0x09 || code == 0x0E;

  /// True when HWA / LHDC-HWA (`RES_HWA`) is active.
  bool get isHwaActive => code == 0x0B || code == 0x0C || code == 0x0E;

  bool get isAnyHiResActive => isWirelessHiResActive || isWiredHiResActive;

  String get label => switch (code) {
        0x00 => 'Standard',
        0x01 => 'Snapdragon Sound',
        0x04 => 'Hi-Res Wireless',
        0x05 => 'Hi-Res Wired',
        0x06 => '192kHz',
        0x09 => 'Hi-Res Wireless + 192kHz',
        0x0A => 'Snapdragon + Hi-Res Wireless',
        0x0B => 'HWA',
        0x0C => 'HWA + Hi-Res Wireless',
        0x0D => 'Hi-Res Dual',
        0x0E => 'HWA + Hi-Res + 192kHz',
        _ => 'Unknown (0x${code.toRadixString(16).toUpperCase().padLeft(2, '0')})',
      };
}

/// Decoded `0x91` HD audio codec (LDAC) state.
class HdAudioCodecResponse {
  const HdAudioCodecResponse({
    required this.groupIndex,
    required this.stateIndex,
  });

  final int groupIndex;

  /// For Group 15 (N300 live): `0=Off, 1=44.1/48kHz, 2=96kHz`.
  final int stateIndex;

  String get label => switch (stateIndex) {
        0 => 'Off',
        1 => 'LDAC 48kHz',
        2 => 'LDAC 96kHz',
        _ => 'Mode $stateIndex',
      };
}

/// Decoded `0xBB` audio channel configuration.
class AudioChannelResponse {
  const AudioChannelResponse({
    required this.groupIndex,
    required this.channelIndex,
  });

  final int groupIndex;
  final int channelIndex;
}

/// Typed encoders and decoders matching `docs/protocol/edifier_ble_protocol.md`.
class EdifierCommands {
  const EdifierCommands._();

  // --- Input Source Group Tables (from APK CommandParserHelper.getInputSource) ---

  static const Map<int, Map<int, SpeakerInputSource>> inputSourceGroups =
      <int, Map<int, SpeakerInputSource>>{
    0x01: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.lineIn,
      3: SpeakerInputSource.lineIn, // XLR
      4: SpeakerInputSource.usb,
      5: SpeakerInputSource.optical,
      6: SpeakerInputSource.coaxial,
    },
    0x02: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.aux,
      3: SpeakerInputSource.usb,
    },
    0x03: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.lineIn,
      3: SpeakerInputSource.aux, // LineIn2
      4: SpeakerInputSource.optical,
      5: SpeakerInputSource.coaxial,
    },
    0x05: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.aux,
      3: SpeakerInputSource.usb,
    },
    0x06: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.lineIn,
      3: SpeakerInputSource.aux,
    },
    0x07: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.aux,
    },
    0x08: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.lineIn,
      3: SpeakerInputSource.aux,
    },
    0x09: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.usb,
      3: SpeakerInputSource.lineIn,
    },
    0x0A: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.aux,
      3: SpeakerInputSource.usb,
      4: SpeakerInputSource.wifi,
    },
    0x0D: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.usb,
      3: SpeakerInputSource.aux,
      4: SpeakerInputSource.wifi,
    },
    0x0E: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.aux,
      3: SpeakerInputSource.optical,
    },
    // Live-verified N300 / M60 Group 15 (0x0F): 1=BT, 2=USB, 3=AUX
    0x0F: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.usb,
      3: SpeakerInputSource.aux,
    },
    0x10: {
      1: SpeakerInputSource.usb,
      2: SpeakerInputSource.lineIn,
      3: SpeakerInputSource.aux,
      4: SpeakerInputSource.bluetooth,
      5: SpeakerInputSource.optical,
      6: SpeakerInputSource.coaxial,
    },
    0x11: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.aux,
      3: SpeakerInputSource.usb,
      4: SpeakerInputSource.wifi,
    },
    0x12: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.usb,
    },
    0x13: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.usb,
      3: SpeakerInputSource.aux,
    },
    0x15: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.usb,
    },
    0x16: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.coaxial,
      3: SpeakerInputSource.aux,
      4: SpeakerInputSource.usb,
    },
    0x19: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.lineIn,
      3: SpeakerInputSource.coaxial,
      4: SpeakerInputSource.optical,
      5: SpeakerInputSource.usb,
    },
    0x1E: {
      1: SpeakerInputSource.bluetooth,
      2: SpeakerInputSource.aux,
      3: SpeakerInputSource.usb,
      4: SpeakerInputSource.wifi,
    },
  };

  // --- EQ Group Tables (from APK ProtocolConfigurations.getEQ) ---

  static const Map<int, List<EqPresetId>> eqPresetGroups =
      <int, List<EqPresetId>>{
    12: [EqPresetId.music, EqPresetId.game, EqPresetId.movie, EqPresetId.custom],
    15: [EqPresetId.music, EqPresetId.movie, EqPresetId.game, EqPresetId.custom],
    18: [
      EqPresetId.classic,
      EqPresetId.monitor,
      EqPresetId.game,
      EqPresetId.vocal,
      EqPresetId.custom,
    ],
    // Live-verified N300 / M60 Group 19 (0x13)
    19: [
      EqPresetId.music,
      EqPresetId.monitor,
      EqPresetId.game,
      EqPresetId.movie,
      EqPresetId.custom,
    ],
    21: [
      EqPresetId.movie,
      EqPresetId.music,
      EqPresetId.vocal, // News
      EqPresetId.game,
      EqPresetId.custom,
    ],
    24: [EqPresetId.classic, EqPresetId.dynamicMode, EqPresetId.custom],
    26: [
      EqPresetId.classic,
      EqPresetId.music,
      EqPresetId.monitor,
      EqPresetId.dynamicMode,
      EqPresetId.movie,
    ],
    35: [
      EqPresetId.classic,
      EqPresetId.music,
      EqPresetId.monitor,
      EqPresetId.dynamicMode,
      EqPresetId.movie,
      EqPresetId.custom,
    ],
  };

  /// Graphic (4-byte band record) custom EQ group indices.
  static const Set<int> graphicCustomEqGroups = <int>{2, 7, 12, 16, 17, 18};

  /// Custom EQ groups that include a leading 1-byte `eqSlotIndex` before band 0.
  static const Set<int> slottedCustomEqGroups = <int>{7, 12};

  /// Custom EQ groups whose `rawGain` is multiplied by 5 for high precision.
  static const Set<int> highPrecisionCustomEqGroups = <int>{5, 9};

  // =========================================================================
  // TX Command Builders
  // =========================================================================

  static EdifierFrame _tx(
    int cmd, {
    List<int> payload = const <int>[],
    int appCode = EdifierFrameCodec.appCodeStandard,
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) {
    return EdifierFrameCodec.encodeTx(
      command: cmd,
      payload: payload,
      appCode: appCode,
      version: version,
      encryptionMethod: encryptionMethod,
    );
  }

  static EdifierFrame queryCapabilities({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.capabilitiesQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame queryFirmwareVersion({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.firmwareVersionQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame queryClassicMac({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.classicMacQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame queryBtName({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.btNameQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame setBtName(
    String name, {
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(
        EdifierCmd.btNameSet,
        payload: utf8.encode(name.trim()),
        version: version,
        encryptionMethod: encryptionMethod,
      );

  static EdifierFrame queryA2dpState({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.a2dpStateQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame queryVolume({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.volumeQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame setVolume(
    int volume, {
    int maxVolume = 16,
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) {
    final clamped = volume.clamp(0, maxVolume);
    return _tx(
      EdifierCmd.volumeSet,
      payload: <int>[clamped],
      version: version,
      encryptionMethod: encryptionMethod,
    );
  }

  static EdifierFrame queryInputSource({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.inputSourceQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame setInputSource({
    required int groupIndex,
    required SpeakerInputSource source,
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) {
    final value = encodeInputSourceValue(groupIndex, source);
    return _tx(
      EdifierCmd.inputSourceSet,
      payload: <int>[groupIndex & 0xFF, value & 0xFF],
      version: version,
      encryptionMethod: encryptionMethod,
    );
  }

  static EdifierFrame queryEqPreset({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.eqPresetQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame setEqPreset({
    required int eqGroupIndex,
    required EqPresetId preset,
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) {
    final index = encodeEqPresetIndex(eqGroupIndex, preset);
    return _tx(
      EdifierCmd.eqPresetSet,
      payload: <int>[index & 0xFF],
      version: version,
      encryptionMethod: encryptionMethod,
    );
  }

  static EdifierFrame queryCustomEq({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.customEqQuery, version: version, encryptionMethod: encryptionMethod);

  /// Encodes a single-band `0x44` Custom EQ update.
  ///
  /// For N300 Group 2 (4-byte graphic format):
  /// `[bandIndex, freqHi, freqLo, rawGain]` where `rawGain = 0..12` (`-3.0..+3.0 dB`, step `0.5 dB`).
  static EdifierFrame setCustomEqBand({
    required EqBand band,
    required int groupIndex,
    double minGainDb = -3.0,
    double maxGainDb = 3.0,
    double stepDb = 0.5,
    int filterMode = 0,
    int? eqSlotIndex,
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) {
    final isGraphic = graphicCustomEqGroups.contains(groupIndex);
    final isHighPrecision = highPrecisionCustomEqGroups.contains(groupIndex);
    final freq = band.frequencyHz.round().clamp(20, 20000);
    final freqHi = (freq >> 8) & 0xFF;
    final freqLo = freq & 0xFF;

    final clampedGain = band.gainDb.clamp(minGainDb, maxGainDb);
    final rawUnits = ((clampedGain - minGainDb) / stepDb).round();
    final rawGain = (isHighPrecision ? rawUnits * 5 : rawUnits).clamp(0, 255);

    final payload = <int>[];
    if (slottedCustomEqGroups.contains(groupIndex) && eqSlotIndex != null) {
      payload.add(eqSlotIndex & 0xFF);
    }

    if (isGraphic) {
      payload.addAll(<int>[band.index & 0xFF, freqHi, freqLo, rawGain]);
    } else {
      final qTimes10 = (band.qFactor * 10.0).round().clamp(5, 100);
      payload.addAll(<int>[
        band.index & 0xFF,
        filterMode & 0xFF,
        freqHi,
        freqLo,
        rawGain,
        qTimes10,
      ]);
    }

    return _tx(
      EdifierCmd.customEqBandSet,
      payload: payload,
      version: version,
      encryptionMethod: encryptionMethod,
    );
  }

  static EdifierFrame resetCustomEq({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.customEqReset, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame querySmartLight({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.smartLightQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame setSmartLight({
    required int groupIndex,
    required int param1,
    int? param2,
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(
        EdifierCmd.smartLightSet,
        payload: <int>[
          groupIndex & 0xFF,
          param1 & 0xFF,
          if (param2 != null) param2 & 0xFF,
        ],
        version: version,
        encryptionMethod: encryptionMethod,
      );

  static EdifierFrame queryPromptTone({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.promptToneQuery, version: version, encryptionMethod: encryptionMethod);

  /// Encodes `0x87` Device Prompt Tone Set (TLV format).
  /// For N300 GI02 (`groupIndex = 2`): `[0x02, 0x01, enabled ? 1 : 0]`.
  static EdifierFrame setPromptTone({
    required int groupIndex,
    required bool enabled,
    int itemId = 0x01,
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(
        EdifierCmd.promptToneSet,
        payload: <int>[groupIndex & 0xFF, itemId & 0xFF, enabled ? 1 : 0],
        version: version,
        encryptionMethod: encryptionMethod,
      );

  static EdifierFrame queryLegacyPromptTone({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.legacyPromptToneQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame setLegacyPromptTone(
    bool enabled, {
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(
        EdifierCmd.legacyPromptToneSet,
        payload: <int>[enabled ? 1 : 0],
        version: version,
        encryptionMethod: encryptionMethod,
      );

  static EdifierFrame queryPromptToneVolume({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.promptToneVolumeQuery, version: version, encryptionMethod: encryptionMethod);

  /// Legacy prompt tone volume (`0..15` hardware level, mapped from `0..100` UI percent).
  static EdifierFrame setPromptToneVolumePercent(
    int percent, {
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) {
    final level = ((percent.clamp(0, 100) / 100.0) * 15.0).round().clamp(0, 15);
    return _tx(
      EdifierCmd.promptToneVolumeSet,
      payload: <int>[level],
      version: version,
      encryptionMethod: encryptionMethod,
    );
  }

  /// Queries live Audio Decoding / Hi-Res status (`0x68`, empty payload -> `AA EC 68 00 00 FE`).
  static EdifierFrame queryAudioDecoding({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(
        EdifierCmd.audioDecodingQuery,
        version: version,
        encryptionMethod: encryptionMethod,
      );

  static EdifierFrame queryHdAudioCodec({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.hdAudioCodecQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame setHdAudioCodec({
    required int groupIndex,
    required int stateIndex,
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(
        EdifierCmd.hdAudioCodecSet,
        payload: <int>[groupIndex & 0xFF, stateIndex & 0xFF],
        version: version,
        encryptionMethod: encryptionMethod,
      );

  static EdifierFrame querySleepTimer({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.sleepTimerQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame setSleepTimerMinutes(
    int minutes, {
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) {
    if (minutes <= 0) {
      return _tx(
        EdifierCmd.sleepTimerCancel,
        version: version,
        encryptionMethod: encryptionMethod,
      );
    }
    final clamped = minutes.clamp(1, 65535);
    return _tx(
      EdifierCmd.sleepTimerSet,
      payload: <int>[(clamped >> 8) & 0xFF, clamped & 0xFF],
      version: version,
      encryptionMethod: encryptionMethod,
    );
  }

  static EdifierFrame queryNoAudioAutoOff({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.noAudioAutoOffQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame setNoAudioAutoOff(
    bool enabled, {
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(
        EdifierCmd.noAudioAutoOffSet,
        payload: <int>[enabled ? 1 : 0],
        version: version,
        encryptionMethod: encryptionMethod,
      );

  static EdifierFrame queryEnergySaving({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.energySavingQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame setEnergySaving(
    bool enabled, {
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(
        EdifierCmd.energySavingSet,
        payload: <int>[enabled ? 1 : 0],
        version: version,
        encryptionMethod: encryptionMethod,
      );

  static EdifierFrame queryPowerOnVolMemory({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.powerOnVolMemoryQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame queryAudioChannel({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.audioChannelQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame queryMultipoint({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.multipointQuery, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame enterBluetoothPairing({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.enterPairing, version: version, encryptionMethod: encryptionMethod);

  static EdifierFrame disconnectBluetoothAudio({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.disconnectA2dp, version: version, encryptionMethod: encryptionMethod);

  /// DESTRUCTIVE: Only invoke when explicitly confirmed by the user!
  static EdifierFrame factoryReset({
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = EdifierFrameCodec.encryptionNone,
  }) =>
      _tx(EdifierCmd.factoryReset, version: version, encryptionMethod: encryptionMethod);

  // =========================================================================
  // RX Payload Parsers
  // =========================================================================

  static D8Capabilities parseCapabilities(List<int> payload) =>
      D8Capabilities.parse(payload);

  static String? parseFirmwareVersion(List<int> payload) {
    if (payload.isEmpty) return null;
    return payload.map((b) => (b & 0xFF).toString()).join('.');
  }

  static String? parseClassicMac(List<int> payload) {
    if (payload.length < 6) return null;
    return payload
        .take(6)
        .map((b) => (b & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(':');
  }

  static String? parseBtName(List<int> payload) {
    if (payload.isEmpty) return null;
    final trimmed = payload.takeWhile((b) => b != 0).toList(growable: false);
    if (trimmed.isEmpty) return null;
    return utf8.decode(trimmed, allowMalformed: true).trim();
  }

  static VolumeResponse? parseVolume(List<int> payload) {
    if (payload.length < 2) return null;
    final maxVol = payload[0] & 0xFF;
    final curVol = payload[1] & 0xFF;
    if (maxVol <= 0) return null;
    return VolumeResponse(
      maxVolume: maxVol,
      currentVolume: curVol.clamp(0, maxVol),
    );
  }

  static int encodeInputSourceValue(int groupIndex, SpeakerInputSource source) {
    final table = inputSourceGroups[groupIndex] ?? inputSourceGroups[0x0F]!;
    for (final entry in table.entries) {
      if (entry.value == source) return entry.key;
    }
    return table.keys.first;
  }

  static InputSourceResponse? parseInputSource(List<int> payload) {
    if (payload.length < 2) return null;
    final groupIndex = payload[0] & 0xFF;
    final rawValue = payload[1] & 0xFF;
    final table = inputSourceGroups[groupIndex] ?? inputSourceGroups[0x0F]!;
    final source = table[rawValue] ?? SpeakerInputSource.usb;
    final supported = <SpeakerInputSource>[];
    for (final s in table.values) {
      if (!supported.contains(s)) supported.add(s);
    }
    return InputSourceResponse(
      groupIndex: groupIndex,
      rawValue: rawValue,
      source: source,
      supportedSources: List<SpeakerInputSource>.unmodifiable(supported),
      audioChannelGroup: payload.length >= 4 ? (payload[2] & 0xFF) : null,
      audioChannelIndex: payload.length >= 4 ? (payload[3] & 0xFF) : null,
    );
  }

  static int encodeEqPresetIndex(int eqGroupIndex, EqPresetId preset) {
    final list = eqPresetGroups[eqGroupIndex] ?? eqPresetGroups[19]!;
    final idx = list.indexOf(preset);
    if (idx >= 0) return idx;
    return 0;
  }

  static EqPresetResponse? parseEqPreset(
    List<int> payload, {
    int eqGroupIndex = 19,
  }) {
    if (payload.isEmpty) return null;
    final rawIndex = payload[0] & 0xFF;
    final list = eqPresetGroups[eqGroupIndex] ?? eqPresetGroups[19]!;
    final preset =
        (rawIndex >= 0 && rawIndex < list.length) ? list[rawIndex] : list.first;
    return EqPresetResponse(
      eqGroupIndex: eqGroupIndex,
      rawIndex: rawIndex,
      preset: preset,
      supportedPresets: List<EqPresetId>.unmodifiable(list),
    );
  }

  /// Parses `0x43` Custom EQ response across graphic (4B/band, e.g. N300 Group 2)
  /// and parametric (6B/band) speaker groups.
  static CustomEqResponse? parseCustomEq(List<int> payload) {
    if (payload.length < 2) return null;
    final groupIndex = payload[0] & 0xFF;
    final bandCount = payload[1] & 0xFF;
    if (bandCount == 0 || bandCount > 16) return null;

    final isGraphic = graphicCustomEqGroups.contains(groupIndex);
    final isSlotted = slottedCustomEqGroups.contains(groupIndex);
    final isHighPrecision = highPrecisionCustomEqGroups.contains(groupIndex);
    final bytesPerBand = isGraphic ? 4 : 6;

    // Gain specs by group (N300 Group 2 live-verified: -3.0..+3.0 dB, step 0.5 dB).
    final (minDb, maxDb, stepDb) = switch (groupIndex) {
      2 => (-3.0, 3.0, 0.5),
      16 || 17 || 18 => (-6.0, 6.0, 0.5),
      _ => (-6.0, 6.0, 0.5),
    };

    var cursor = 2;
    int? eqSlotIndex;
    if (isSlotted) {
      if (cursor >= payload.length) return null;
      eqSlotIndex = payload[cursor++] & 0xFF;
    }

    if (cursor + bandCount * bytesPerBand > payload.length) {
      return null;
    }

    final bands = <EqBand>[];
    final filterModes = <int>[];

    for (var i = 0; i < bandCount; i++) {
      if (isGraphic) {
        final bandIdx = payload[cursor++] & 0xFF;
        final freqHi = payload[cursor++] & 0xFF;
        final freqLo = payload[cursor++] & 0xFF;
        final rawGain = payload[cursor++] & 0xFF;

        final freqHz = ((freqHi << 8) | freqLo).toDouble();
        final gainUnits = isHighPrecision ? (rawGain / 5.0) : rawGain.toDouble();
        final gainDb = (minDb + gainUnits * stepDb).clamp(minDb, maxDb);

        bands.add(
          EqBand(
            index: bandIdx,
            frequencyHz: freqHz,
            gainDb: gainDb,
            qFactor: 1.0,
            minGainDb: minDb,
            maxGainDb: maxDb,
          ),
        );
      } else {
        final bandIdx = payload[cursor++] & 0xFF;
        final filterMode = payload[cursor++] & 0xFF;
        final freqHi = payload[cursor++] & 0xFF;
        final freqLo = payload[cursor++] & 0xFF;
        final rawGain = payload[cursor++] & 0xFF;
        final qTimes10 = payload[cursor++] & 0xFF;

        final freqHz = ((freqHi << 8) | freqLo).toDouble();
        final gainUnits = isHighPrecision ? (rawGain / 5.0) : rawGain.toDouble();
        final gainDb = (minDb + gainUnits * stepDb).clamp(minDb, maxDb);
        final q = qTimes10 > 0 ? (qTimes10 / 10.0) : 1.0;

        filterModes.add(filterMode);
        bands.add(
          EqBand(
            index: bandIdx,
            frequencyHz: freqHz,
            gainDb: gainDb,
            qFactor: q,
            minGainDb: minDb,
            maxGainDb: maxDb,
          ),
        );
      }
    }

    int? timestampSeconds;
    String? presetName;
    if (cursor + 4 <= payload.length) {
      timestampSeconds = ((payload[cursor] & 0xFF) << 24) |
          ((payload[cursor + 1] & 0xFF) << 16) |
          ((payload[cursor + 2] & 0xFF) << 8) |
          (payload[cursor + 3] & 0xFF);
      cursor += 4;
      if (cursor < payload.length) {
        final nameBytes = payload.sublist(cursor).takeWhile((b) => b != 0).toList();
        if (nameBytes.isNotEmpty) {
          presetName = utf8.decode(nameBytes, allowMalformed: true).trim();
        }
      }
    }

    return CustomEqResponse(
      groupIndex: groupIndex,
      profile: CustomEqProfile(
        name: (presetName != null && presetName.isNotEmpty) ? presetName : 'Custom',
        bands: List<EqBand>.unmodifiable(bands),
        isParametric: !isGraphic,
      ),
      bytesPerBand: bytesPerBand,
      minGainDb: minDb,
      maxGainDb: maxDb,
      stepDb: stepDb,
      highPrecisionGain: isHighPrecision,
      eqSlotIndex: eqSlotIndex,
      filterModes: List<int>.unmodifiable(filterModes),
      timestampSeconds: timestampSeconds,
      presetName: presetName,
    );
  }

  /// Parses `0x84` / `0x85` Smart Light response.
  ///
  /// For live N300 Group `0x03` (`MotionSensorLightOption`):
  /// `[0x03, duration(0=5s,1=10s,2=20s,3=AlwaysOn), distance(0=Far,1=Normal,2=Near)]`.
  static SmartLightResponse? parseSmartLight(List<int> payload) {
    if (payload.length < 2) return null;
    final groupIndex = payload[0] & 0xFF;
    final param1 = payload[1] & 0xFF;
    final param2 = payload.length >= 3 ? (payload[2] & 0xFF) : null;

    return switch (groupIndex) {
      0x03 => SmartLightResponse(
          groupIndex: groupIndex,
          param1: param1,
          param2: param2 ?? 1,
          isMotionSensor: true,
          enabled: null,
          timeoutSeconds: switch (param1) {
            0 => 5,
            1 => 10,
            2 => 20,
            3 => 0, // AlwaysOn
            _ => 10,
          },
          motionDurationIndex: param1.clamp(0, 3),
          motionDistanceIndex: (param2 ?? 1).clamp(0, 2),
        ),
      0x04 => SmartLightResponse(
          groupIndex: groupIndex,
          param1: param1,
          isMotionSensor: false,
          enabled: param1 != 0,
          timeoutSeconds: switch (param1) {
            1 => 300,
            2 => 600,
            _ => 0,
          },
        ),
      _ => SmartLightResponse(
          groupIndex: groupIndex,
          param1: param1,
          param2: param2,
          isMotionSensor: false,
          enabled: param1 != 0,
        ),
    };
  }

  /// Parses `0x86` / `0x87` Device Prompt Tone response.
  /// For live N300 GI02 (`[0x02, 0x01]`): `enabled = payload[1] != 0`.
  static PromptToneResponse? parsePromptTone(List<int> payload) {
    if (payload.length < 2) return null;
    final groupIndex = payload[0] & 0xFF;
    final enabled = (payload[1] & 0xFF) != 0;
    return PromptToneResponse(
      groupIndex: groupIndex,
      enabled: enabled,
      rawBytes: Uint8List.fromList(payload),
    );
  }

  /// Parses `0x68` Audio Decoding / Hi-Res active status (`[code]`).
  /// Live-verified N300 USB response: `BB EC 68 00 01 05 15` -> `code=0x05` (Wired Hi-Res ON).
  static AudioDecodingResponse? parseAudioDecoding(List<int> payload) {
    if (payload.isEmpty) return null;
    return AudioDecodingResponse(code: payload[0] & 0xFF);
  }

  /// Parses `0x91` / `0x92` HD Audio Codec (LDAC) response.
  static HdAudioCodecResponse? parseHdAudioCodec(List<int> payload) {
    if (payload.length < 2) return null;
    return HdAudioCodecResponse(
      groupIndex: payload[0] & 0xFF,
      stateIndex: payload[1] & 0xFF,
    );
  }

  /// Parses `0xD3` Auto Power-Off Sleep Timer (2-byte BE minutes; `0` = off).
  static int? parseSleepTimerMinutes(List<int> payload) {
    if (payload.length < 2) return null;
    return ((payload[0] & 0xFF) << 8) | (payload[1] & 0xFF);
  }

  /// Parses 1-byte boolean state (`0xB1`, `0xD7`, `0xF9`, `0xF7`).
  static bool? parseBoolFlag(List<int> payload) {
    if (payload.isEmpty) return null;
    return (payload[0] & 0xFF) != 0;
  }

  /// Parses legacy prompt tone volume (`0..15` -> `0..100` percent).
  static int? parsePromptToneVolumePercent(List<int> payload) {
    if (payload.isEmpty) return null;
    final raw = (payload[0] & 0xFF).clamp(0, 15);
    return ((raw / 15.0) * 100.0).round();
  }

  /// Parses `0xBB` Audio Channel Config (`[groupIndex, channelIndex]`).
  static AudioChannelResponse? parseAudioChannel(List<int> payload) {
    if (payload.length < 2) return null;
    return AudioChannelResponse(
      groupIndex: payload[0] & 0xFF,
      channelIndex: payload[1] & 0xFF,
    );
  }
}
