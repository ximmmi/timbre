import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

/// Shared typography tokens backed by locally bundled offline Google Fonts
/// (`Inter` + `NotoSansSC` + `JetBrainsMono`) for identical crisp rendering on Windows & macOS.
class StudioTypography {
  StudioTypography._();

  static const String sansFamily = 'Inter';
  static const String cjkFamily = 'NotoSansSC';
  static const String monoFamily = 'JetBrainsMono';

  static const List<String> sansFallback = <String>[cjkFamily];
  static const List<String> monoFallback = <String>[cjkFamily, sansFamily];

  static TextStyle sans({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? height,
    double? letterSpacing,
    List<FontFeature>? fontFeatures,
  }) {
    return TextStyle(
      fontFamily: sansFamily,
      fontFamilyFallback: sansFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
      fontFeatures: fontFeatures,
    );
  }

  static TextStyle mono({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? height,
    double? letterSpacing,
    bool tabularFigures = true,
  }) {
    return TextStyle(
      fontFamily: monoFamily,
      fontFamilyFallback: monoFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
      fontFeatures: tabularFigures ? const [FontFeature.tabularFigures()] : null,
    );
  }
}

/// Additional refined acoustic studio semantic tokens layered alongside [ShadThemeData].
@immutable
class StudioThemeTokens extends ThemeExtension<StudioThemeTokens> {
  const StudioThemeTokens({
    required this.canvasBackground,
    required this.sidebarBackground,
    required this.cardSurface,
    required this.elevatedSurface,
    required this.subtleSurface,
    required this.hairlineBorder,
    required this.connectedStatus,
    required this.reconnectingStatus,
    required this.demoAccent,
    required this.stageGlow,
    required this.stageShadow,
    required this.curveStroke,
    required this.curveFill,
    required this.curveGrid,
  });

  final Color canvasBackground;
  final Color sidebarBackground;
  final Color cardSurface;
  final Color elevatedSurface;
  final Color subtleSurface;
  final Color hairlineBorder;
  final Color connectedStatus;
  final Color reconnectingStatus;
  final Color demoAccent;
  final Color stageGlow;
  final Color stageShadow;
  final Color curveStroke;
  final Color curveFill;
  final Color curveGrid;

  static const StudioThemeTokens dark = StudioThemeTokens(
    canvasBackground: Color(0xFF09090B),
    sidebarBackground: Color(0xFF0C0C0F),
    cardSurface: Color(0xFF111114),
    elevatedSurface: Color(0xFF18181B),
    subtleSurface: Color(0xFF141418),
    hairlineBorder: Color(0xFF242429),
    connectedStatus: Color(0xFF22C55E),
    reconnectingStatus: Color(0xFFF59E0B),
    demoAccent: Color(0xFFD4A373),
    stageGlow: Color(0x14FFFFFF),
    stageShadow: Color(0x66000000),
    curveStroke: Color(0xFFFAFAFA),
    curveFill: Color(0x1FFAFAFA),
    curveGrid: Color(0xFF27272A),
  );

  static const StudioThemeTokens light = StudioThemeTokens(
    canvasBackground: Color(0xFFF7F7F8),
    sidebarBackground: Color(0xFFF1F1F4),
    cardSurface: Color(0xFFFFFFFF),
    elevatedSurface: Color(0xFFF4F4F5),
    subtleSurface: Color(0xFFFAFAFB),
    hairlineBorder: Color(0xFFE4E4E7),
    connectedStatus: Color(0xFF16A34A),
    reconnectingStatus: Color(0xFFD97706),
    demoAccent: Color(0xFFB45309),
    stageGlow: Color(0x0D09090B),
    stageShadow: Color(0x1A09090B),
    curveStroke: Color(0xFF18181B),
    curveFill: Color(0x1418181B),
    curveGrid: Color(0xFFE4E4E7),
  );

  static StudioThemeTokens of(BuildContext context) {
    final brightness = ShadTheme.maybeOf(context)?.brightness ??
        Theme.of(context).brightness;
    return brightness == Brightness.dark ? dark : light;
  }

  @override
  StudioThemeTokens copyWith({
    Color? canvasBackground,
    Color? sidebarBackground,
    Color? cardSurface,
    Color? elevatedSurface,
    Color? subtleSurface,
    Color? hairlineBorder,
    Color? connectedStatus,
    Color? reconnectingStatus,
    Color? demoAccent,
    Color? stageGlow,
    Color? stageShadow,
    Color? curveStroke,
    Color? curveFill,
    Color? curveGrid,
  }) {
    return StudioThemeTokens(
      canvasBackground: canvasBackground ?? this.canvasBackground,
      sidebarBackground: sidebarBackground ?? this.sidebarBackground,
      cardSurface: cardSurface ?? this.cardSurface,
      elevatedSurface: elevatedSurface ?? this.elevatedSurface,
      subtleSurface: subtleSurface ?? this.subtleSurface,
      hairlineBorder: hairlineBorder ?? this.hairlineBorder,
      connectedStatus: connectedStatus ?? this.connectedStatus,
      reconnectingStatus: reconnectingStatus ?? this.reconnectingStatus,
      demoAccent: demoAccent ?? this.demoAccent,
      stageGlow: stageGlow ?? this.stageGlow,
      stageShadow: stageShadow ?? this.stageShadow,
      curveStroke: curveStroke ?? this.curveStroke,
      curveFill: curveFill ?? this.curveFill,
      curveGrid: curveGrid ?? this.curveGrid,
    );
  }

  @override
  StudioThemeTokens lerp(ThemeExtension<StudioThemeTokens>? other, double t) {
    if (other is! StudioThemeTokens) return this;
    return StudioThemeTokens(
      canvasBackground: Color.lerp(canvasBackground, other.canvasBackground, t)!,
      sidebarBackground: Color.lerp(sidebarBackground, other.sidebarBackground, t)!,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t)!,
      elevatedSurface: Color.lerp(elevatedSurface, other.elevatedSurface, t)!,
      subtleSurface: Color.lerp(subtleSurface, other.subtleSurface, t)!,
      hairlineBorder: Color.lerp(hairlineBorder, other.hairlineBorder, t)!,
      connectedStatus: Color.lerp(connectedStatus, other.connectedStatus, t)!,
      reconnectingStatus: Color.lerp(reconnectingStatus, other.reconnectingStatus, t)!,
      demoAccent: Color.lerp(demoAccent, other.demoAccent, t)!,
      stageGlow: Color.lerp(stageGlow, other.stageGlow, t)!,
      stageShadow: Color.lerp(stageShadow, other.stageShadow, t)!,
      curveStroke: Color.lerp(curveStroke, other.curveStroke, t)!,
      curveFill: Color.lerp(curveFill, other.curveFill, t)!,
      curveGrid: Color.lerp(curveGrid, other.curveGrid, t)!,
    );
  }
}

/// Refined Zinc/Neutral studio Shadcn theme definitions for Dark and Light modes.
class AppTheme {
  AppTheme._();

  static ShadThemeData dark() {
    const scheme = ShadZincColorScheme.dark(
      background: Color(0xFF09090B),
      foreground: Color(0xFFFAFAFA),
      card: Color(0xFF111114),
      cardForeground: Color(0xFFFAFAFA),
      popover: Color(0xFF141418),
      popoverForeground: Color(0xFFFAFAFA),
      primary: Color(0xFFFAFAFA),
      primaryForeground: Color(0xFF09090B),
      secondary: Color(0xFF1E1E22),
      secondaryForeground: Color(0xFFFAFAFA),
      muted: Color(0xFF1A1A1E),
      mutedForeground: Color(0xFFA1A1AA),
      accent: Color(0xFF232329),
      accentForeground: Color(0xFFFAFAFA),
      destructive: Color(0xFFEF4444),
      destructiveForeground: Color(0xFFFAFAFA),
      border: Color(0xFF242429),
      input: Color(0xFF27272A),
      ring: Color(0xFFD4D4D8),
      selection: Color(0xFF3F3F46),
    );
    return ShadThemeData(
      brightness: Brightness.dark,
      colorScheme: scheme,
      radius: const BorderRadius.all(Radius.circular(10)),
      textTheme: _studioTextTheme(scheme.foreground, scheme.mutedForeground),
      cardTheme: ShadCardTheme(
        backgroundColor: const Color(0xFF111114),
        radius: const BorderRadius.all(Radius.circular(12)),
        border: ShadBorder.all(color: const Color(0xFF242429), width: 1),
        shadows: const [],
      ),
    );
  }

  static ShadThemeData light() {
    const scheme = ShadZincColorScheme.light(
      background: Color(0xFFF7F7F8),
      foreground: Color(0xFF09090B),
      card: Color(0xFFFFFFFF),
      cardForeground: Color(0xFF09090B),
      popover: Color(0xFFFFFFFF),
      popoverForeground: Color(0xFF09090B),
      primary: Color(0xFF18181B),
      primaryForeground: Color(0xFFFAFAFA),
      secondary: Color(0xFFF1F1F4),
      secondaryForeground: Color(0xFF18181B),
      muted: Color(0xFFF4F4F5),
      mutedForeground: Color(0xFF71717A),
      accent: Color(0xFFECECF0),
      accentForeground: Color(0xFF18181B),
      destructive: Color(0xFFDC2626),
      destructiveForeground: Color(0xFFFAFAFA),
      border: Color(0xFFE4E4E7),
      input: Color(0xFFD4D4D8),
      ring: Color(0xFF18181B),
      selection: Color(0xFFD4D4D8),
    );
    return ShadThemeData(
      brightness: Brightness.light,
      colorScheme: scheme,
      radius: const BorderRadius.all(Radius.circular(10)),
      textTheme: _studioTextTheme(scheme.foreground, scheme.mutedForeground),
      cardTheme: ShadCardTheme(
        backgroundColor: const Color(0xFFFFFFFF),
        radius: const BorderRadius.all(Radius.circular(12)),
        border: ShadBorder.all(color: const Color(0xFFE4E4E7), width: 1),
        shadows: const [],
      ),
    );
  }

  static ShadTextTheme _studioTextTheme(Color foreground, Color mutedForeground) {
    TextStyle base(Color color) => TextStyle(
          fontFamily: StudioTypography.sansFamily,
          fontFamilyFallback: StudioTypography.sansFallback,
          color: color,
        );

    return ShadTextTheme(
      family: StudioTypography.sansFamily,
      h1Large: base(foreground),
      h1: base(foreground),
      h2: base(foreground),
      h3: base(foreground),
      h4: base(foreground),
      p: base(foreground),
      blockquote: base(foreground),
      table: base(foreground),
      list: base(foreground),
      lead: base(mutedForeground),
      large: base(foreground),
      small: base(foreground),
      muted: base(mutedForeground),
    );
  }
}
