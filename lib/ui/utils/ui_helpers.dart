import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/core.dart';

/// Shared UI typography, color, icon, and acoustic curve helpers for Timbre.
class StudioUiHelpers {
  StudioUiHelpers._();

  /// Applies bundled Inter + NotoSansSC font stack with tabular numerals.
  static TextStyle tabular(TextStyle base) {
    return base.copyWith(
      fontFamily: StudioTypography.sansFamily,
      fontFamilyFallback: StudioTypography.sansFallback,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
  }

  /// Applies bundled JetBrainsMono + NotoSansSC font stack with tabular numerals
  /// for hardware telemetry (firmware, MAC, RSSI, dB readouts, BLE hex logs).
  static TextStyle mono(TextStyle base, {double? fontSize, Color? color}) {
    return base.copyWith(
      fontFamily: StudioTypography.monoFamily,
      fontFamilyFallback: StudioTypography.monoFallback,
      fontSize: fontSize ?? base.fontSize,
      color: color ?? base.color,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
  }

  /// Style for CustomPainter [TextPainter] labels so canvas text never falls back
  /// to unstyled OS system fonts.
  static TextStyle canvasLabel({
    required Color color,
    required double fontSize,
    FontWeight fontWeight = FontWeight.w500,
    bool monospace = true,
  }) {
    return monospace
        ? StudioTypography.mono(
            color: color,
            fontSize: fontSize,
            fontWeight: fontWeight,
          )
        : StudioTypography.sans(
            color: color,
            fontSize: fontSize,
            fontWeight: fontWeight,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          );
  }

  /// Strips dev-only suffixes (e.g. `· 实时验证` / `· Verified`) from subtitles.
  static String? cleanTagline(String? tagline) {
    if (tagline == null) return null;
    final cleaned = tagline
        .replaceAll(RegExp(r'\s*[·•]\s*(实时验证|Verified)\s*$'), '')
        .trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  /// Parses `#RRGGBB` or `#AARRGGBB` strings safely into a [Color].
  static Color parseHexColor(String? hex, {Color fallback = const Color(0xFF27272A)}) {
    if (hex == null || hex.trim().isEmpty) return fallback;
    final clean = hex.trim().replaceFirst('#', '');
    if (clean.length == 6) {
      final parsed = int.tryParse('FF$clean', radix: 16);
      if (parsed != null) return Color(parsed);
    } else if (clean.length == 8) {
      final parsed = int.tryParse(clean, radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return fallback;
  }

  static IconData iconForInputSource(SpeakerInputSource source) {
    return switch (source) {
      SpeakerInputSource.usb => LucideIcons.usb,
      SpeakerInputSource.bluetooth => LucideIcons.bluetooth,
      SpeakerInputSource.aux => LucideIcons.cable,
      SpeakerInputSource.optical => LucideIcons.sparkles,
      SpeakerInputSource.coaxial => LucideIcons.radio,
      SpeakerInputSource.lineIn => LucideIcons.audioLines,
      SpeakerInputSource.hdmi => LucideIcons.tv,
      SpeakerInputSource.wifi => LucideIcons.wifi,
    };
  }

  static IconData iconForEqPreset(EqPresetId preset) {
    return switch (preset) {
      EqPresetId.music => LucideIcons.music,
      EqPresetId.monitor => LucideIcons.activity,
      EqPresetId.movie => LucideIcons.film,
      EqPresetId.game => LucideIcons.gamepad2,
      EqPresetId.vocal => LucideIcons.mic,
      EqPresetId.dynamicMode => LucideIcons.waves,
      EqPresetId.classic => LucideIcons.disc3,
      EqPresetId.custom => LucideIcons.slidersHorizontal,
    };
  }

  static IconData iconForSceneName(String iconName) {
    return switch (iconName.trim().toLowerCase()) {
      'laptop' || 'work' || 'desk' => LucideIcons.laptop,
      'film' || 'cinema' || 'movie' => LucideIcons.film,
      'moon' || 'night' || 'sleep' => LucideIcons.moon,
      'bluetooth' || 'bt' => LucideIcons.bluetooth,
      'gamepad' || 'gamepad2' || 'game' => LucideIcons.gamepad2,
      'headphones' || 'focus' => LucideIcons.headphones,
      'music' || 'audio' => LucideIcons.music,
      'coffee' || 'lounge' => LucideIcons.coffee,
      _ => LucideIcons.sparkles,
    };
  }

  static const List<String> selectableSceneIcons = <String>[
    'laptop',
    'film',
    'moon',
    'bluetooth',
    'music',
    'gamepad2',
    'headphones',
    'coffee',
    'sparkles',
  ];

  static IconData iconForThemePreference(AppThemePreference pref) {
    return switch (pref) {
      AppThemePreference.dark => LucideIcons.moon,
      AppThemePreference.light => LucideIcons.sun,
      AppThemePreference.system => LucideIcons.monitor,
    };
  }

  static String themeLabel(AppStrings s, AppThemePreference pref) {
    return switch (pref) {
      AppThemePreference.dark => s.themeDark,
      AppThemePreference.light => s.themeLight,
      AppThemePreference.system => s.themeSystem,
    };
  }

  /// Maps RSSI dBm into 1..4 signal bars.
  static int signalBarsForRssi(int? rssi) {
    if (rssi == null) return 0;
    if (rssi >= -55) return 4;
    if (rssi >= -68) return 3;
    if (rssi >= -80) return 2;
    return 1;
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 KB';
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024.0;
    if (kb < 1024) return '${kb.toStringAsFixed(kb < 10 ? 1 : 0)} KB';
    final mb = kb / 1024.0;
    return '${mb.toStringAsFixed(1)} MB';
  }

  /// Reference acoustic contour preview (in dB) shown on the EQ curve graph when a
  /// built-in preset is active, quantized cleanly to hardware 0.5 dB steps.
  static List<double> previewGainsForPreset(
    EqPresetId preset,
    CustomEqProfile customProfile,
  ) {
    final bandCount = customProfile.bands.length;
    if (preset == EqPresetId.custom) {
      return customProfile.bands.map((b) => b.gainDb).toList(growable: false);
    }

    final template6 = switch (preset) {
      EqPresetId.music => const <double>[1.5, 0.8, -0.3, 0.4, 1.4, 1.8],
      EqPresetId.monitor => const <double>[0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
      EqPresetId.movie => const <double>[3.4, 2.0, -0.8, 0.6, 1.6, 2.2],
      EqPresetId.game => const <double>[2.2, 0.4, -0.5, 2.4, 3.0, 1.8],
      EqPresetId.vocal => const <double>[-1.2, -0.4, 1.6, 2.8, 1.4, -0.4],
      EqPresetId.dynamicMode => const <double>[3.0, 1.6, 0.0, 1.0, 2.2, 2.8],
      EqPresetId.classic => const <double>[1.0, 1.4, 0.6, 0.2, -0.4, -0.8],
      EqPresetId.custom => const <double>[0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
    };

    final maxGain = customProfile.bands.isNotEmpty
        ? customProfile.bands.first.maxGainDb
        : 6.0;
    final minGain = customProfile.bands.isNotEmpty
        ? customProfile.bands.first.minGainDb
        : -6.0;
    final scale = (maxGain / 6.0).clamp(0.25, 2.0);

    List<double> scaleAndClamp(List<double> raw) {
      return raw
          .map((g) {
            final scaled = (g * scale).clamp(minGain, maxGain);
            final snapped = (scaled * 2).round() / 2.0;
            return snapped.clamp(minGain, maxGain);
          })
          .toList(growable: false);
    }

    if (bandCount == template6.length) return scaleAndClamp(template6);
    if (bandCount <= 1) return List<double>.filled(bandCount, 0.0);

    // Resample template smoothly to match any speaker model's band count (3..10 bands).
    final resampled = List<double>.generate(bandCount, (i) {
      final t = i / (bandCount - 1) * (template6.length - 1);
      final lo = t.floor().clamp(0, template6.length - 1);
      final hi = t.ceil().clamp(0, template6.length - 1);
      final frac = t - lo;
      return template6[lo] * (1.0 - frac) + template6[hi] * frac;
    }, growable: false);
    return scaleAndClamp(resampled);
  }
}
