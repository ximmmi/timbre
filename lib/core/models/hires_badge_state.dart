import 'package:flutter/foundation.dart';

import 'speaker_model.dart';
import 'speaker_state.dart';

/// Official Edifier Connect Hi-Res certification badge variants.
enum HiResBadgeKind {
  /// Square "Hi-Res AUDIO" badge (wired USB / AUX / Optical / Coaxial / Line-In).
  wired,

  /// Tall "Hi-Res AUDIO WIRELESS" badge (Bluetooth LDAC / LHDC).
  wireless,
}

/// Resolved Hi-Res badge entry ready for UI rendering.
@immutable
class HiResBadgeItem {
  const HiResBadgeItem({
    required this.kind,
    required this.isActive,
  });

  final HiResBadgeKind kind;

  /// `true` = Gold active (金标亮起); `false` = Gray inactive (灰态未触发).
  final bool isActive;

  /// Official APK-extracted PNG asset path matching active state and surface brightness.
  String assetPath({required bool isDarkSurface}) {
    return switch (kind) {
      HiResBadgeKind.wired => isActive
          ? 'assets/icons/hires/icon_audio_hi_res_line_on.png'
          : 'assets/icons/hires/icon_audio_hi_res_line_off.png',
      HiResBadgeKind.wireless => switch ((isActive, isDarkSurface)) {
          (true, true) => 'assets/icons/hires/icon_audio_hi_res_on_white.png',
          (false, true) => 'assets/icons/hires/icon_audio_hi_res_off_white.png',
          (true, false) => 'assets/icons/hires/icon_audio_hi_res_on_black.png',
          (false, false) => 'assets/icons/hires/icon_audio_hi_res_off_black.png',
        },
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HiResBadgeItem && other.kind == kind && other.isActive == isActive;

  @override
  int get hashCode => Object.hash(kind, isActive);
}

/// Live `0x68` (`queryAudioDecoding`) status codes and Edifier Connect `AudioLogoView`
/// Gold-vs-Gray Hi-Res badge state resolver.
class AudioDecodingStatus {
  AudioDecodingStatus._();

  static const int inactive = 0x00;
  static const int qcmOnly = 0x01;
  static const int wirelessHiRes = 0x04;
  static const int wiredHiRes = 0x05;
  static const int khz192 = 0x06;
  static const int wirelessAnd192k = 0x09;
  static const int qcmAndWireless = 0x0A;
  static const int hwaOnly = 0x0B;
  static const int hwaAndWireless = 0x0C;
  static const int bothHiRes = 0x0D;
  static const int hwaWirelessAnd192k = 0x0E;

  static const Set<int> _wirelessActiveCodes = <int>{
    wirelessHiRes,
    wirelessAnd192k,
    qcmAndWireless,
    hwaAndWireless,
    bothHiRes,
    hwaWirelessAnd192k,
  };

  static const Set<int> _wiredActiveCodes = <int>{
    wiredHiRes,
    bothHiRes,
  };

  /// Matches `AudioLogoView.updateAudioLogoByC68Command` wireless Hi-Res predicate.
  static bool isWirelessHiResActive(int? code) =>
      code != null && _wirelessActiveCodes.contains(code);

  /// Matches `AudioLogoView.updateAudioLogoByC68Command` wired Hi-Res predicate.
  static bool isWiredHiResActive(int? code) =>
      code != null && _wiredActiveCodes.contains(code);

  /// Resolves the exact visible Hi-Res badge(s) and their Gold/Gray active states
  /// for the connected speaker, mirroring Edifier Connect v8.5.5 `AudioLogoView`.
  static List<HiResBadgeItem> resolveBadges({
    required SpeakerDeviceState state,
  }) {
    if (!state.isConnected) return const <HiResBadgeItem>[];
    final model = state.model;
    if (model == null) return const <HiResBadgeItem>[];

    final caps = model.capabilities;
    if (!caps.supportsHiResBadge && !caps.supportsLineHiResStatic) {
      return const <HiResBadgeItem>[];
    }

    final code = state.audioDecodingCode;
    final dynamicByC68 = caps.hiResDynamicByC68 || model.inputSourceGroupIndex >= 15;
    final wirelessGold = isWirelessHiResActive(code);
    final wiredGold = isWiredHiResActive(code);

    // Case 1: Both d8.b20&0x04 and d8.b23&0x10 are set -> display both badges.
    if (caps.supportsHiResBadge && caps.supportsLineHiResStatic) {
      return <HiResBadgeItem>[
        HiResBadgeItem(kind: HiResBadgeKind.wireless, isActive: wirelessGold),
        HiResBadgeItem(kind: HiResBadgeKind.wired, isActive: wiredGold),
      ];
    }

    // Case 2: Only d8.b23&0x10 (wired-only Hi-Res speaker).
    if (!caps.supportsHiResBadge && caps.supportsLineHiResStatic) {
      final active = dynamicByC68 ? wiredGold : (code == null ? true : wiredGold);
      return <HiResBadgeItem>[
        HiResBadgeItem(kind: HiResBadgeKind.wired, isActive: active),
      ];
    }

    // Case 3: Standard N300 / M60 (`d8.b20&0x04 == 1`, `d8.b23&0x10 == 0`):
    // Switch between wired square badge (USB/AUX/etc.) and wireless badge (Bluetooth).
    final input = state.inputSource;
    final inputFlags = model.inputHiResMeta[input];
    final isLineSource = inputFlags != null
        ? inputFlags.lineHiRes
        : input != SpeakerInputSource.bluetooth && input != SpeakerInputSource.wifi;
    final sourceSupportsHiRes = inputFlags?.hiRes ?? true;

    if (!sourceSupportsHiRes) {
      return const <HiResBadgeItem>[];
    }

    if (isLineSource) {
      final active = dynamicByC68 ? wiredGold : true;
      return <HiResBadgeItem>[
        HiResBadgeItem(kind: HiResBadgeKind.wired, isActive: active),
      ];
    } else {
      return <HiResBadgeItem>[
        HiResBadgeItem(kind: HiResBadgeKind.wireless, isActive: wirelessGold),
      ];
    }
  }
}
