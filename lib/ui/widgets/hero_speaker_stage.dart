import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/core.dart';
import '../utils/ui_helpers.dart';
import 'cached_speaker_image.dart';

/// Studio showcase stage for the active Edifier speaker model.
/// Displays official cached product photography with grounded ambient studio shadow,
/// clean non-redundant hardware identity (firmware, Classic BT MAC), and colorway swatches.
class HeroSpeakerStage extends StatelessWidget {
  const HeroSpeakerStage({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = controller.strings;
    final state = controller.deviceState;
    final model = controller.activeModel;
    final activeVariant = controller.activeColorVariant;

    final modelName = model?.localizedName(s.languageCode) ?? s.appName;
    final tagline = StudioUiHelpers.cleanTagline(
      model?.localizedTagline(s.languageCode),
    );
    final variants = model?.colorVariants ?? const <SpeakerColorVariant>[];
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      key: const Key('hero_speaker_stage'),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairlineBorder, width: 1),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 680;
          final visualStage = _buildVisualPedestal(
            context,
            tokens: tokens,
            strings: s,
            isDark: isDark,
            state: state,
            model: model,
            activeVariant: activeVariant,
            compactHeight: isNarrow,
          );
          final infoColumn = _buildIdentityColumn(
            context,
            theme: theme,
            tokens: tokens,
            strings: s,
            state: state,
            model: model,
            modelName: modelName,
            tagline: tagline,
            variants: variants,
            activeVariant: activeVariant,
          );

          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                visualStage,
                Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),
                infoColumn,
              ],
            );
          }

          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 44, child: visualStage),
                Container(width: 1, color: tokens.hairlineBorder),
                Expanded(flex: 56, child: infoColumn),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildVisualPedestal(
    BuildContext context, {
    required StudioThemeTokens tokens,
    required AppStrings strings,
    required bool isDark,
    required SpeakerDeviceState state,
    required SpeakerModelSpec? model,
    required SpeakerColorVariant? activeVariant,
    required bool compactHeight,
  }) {
    final hasPhoto = (activeVariant?.imageUrl?.trim().isNotEmpty ?? false);
    final localizedSeries = model != null
        ? model.localizedSeries(strings.languageCode)
        : '';
    final hiResBadges = state.hiResBadges;

    return Container(
      constraints: BoxConstraints(minHeight: compactHeight ? 176 : 196),
      decoration: BoxDecoration(
        borderRadius: compactHeight
            ? const BorderRadius.vertical(top: Radius.circular(13))
            : const BorderRadius.horizontal(left: Radius.circular(13)),
        gradient: RadialGradient(
          center: const Alignment(0, -0.1),
          radius: 0.88,
          colors: [
            tokens.stageGlow,
            tokens.subtleSurface.withValues(alpha: isDark ? 0.4 : 0.65),
          ],
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Subtle grounded floor shadow under official product photos
          if (hasPhoto)
            Positioned(
              bottom: 16,
              child: Container(
                width: 184,
                height: 20,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: [
                    BoxShadow(
                      color: tokens.stageShadow,
                      blurRadius: 22,
                      spreadRadius: 2,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
              ),
            ),

          // Official product photo or colorway-accurate studio silhouette
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
            child: SizedBox(
              height: compactHeight ? 148 : 168,
              width: double.infinity,
              child: CachedSpeakerImage(
                imageCache: controller.imageCache,
                imageUrl: activeVariant?.imageUrl,
                finishHex: activeVariant?.hexColor,
                modelShortName: model?.shortName,
                fit: BoxFit.contain,
              ),
            ),
          ),

          // Top-left official Hi-Res Gold / Gray certification badge(s) (matching Edifier Connect)
          if (hiResBadges.isNotEmpty)
            Positioned(
              top: 12,
              left: 14,
              child: _HiResBadgeStrip(
                badges: hiResBadges,
                decodingCode: state.audioDecodingCode,
                strings: strings,
                isDarkSurface: isDark,
                badgeHeight: compactHeight ? 30.0 : 34.0,
              ),
            ),

          // Top-right localized series chip
          if (localizedSeries.isNotEmpty)
            Positioned(
              top: 12,
              right: 14,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: tokens.cardSurface.withValues(alpha: 0.86),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: tokens.hairlineBorder, width: 1),
                ),
                child: Text(
                  localizedSeries,
                  style: ShadTheme.of(context).textTheme.muted.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildIdentityColumn(
    BuildContext context, {
    required ShadThemeData theme,
    required StudioThemeTokens tokens,
    required AppStrings strings,
    required SpeakerDeviceState state,
    required SpeakerModelSpec? model,
    required String modelName,
    required String? tagline,
    required List<SpeakerColorVariant> variants,
    required SpeakerColorVariant? activeVariant,
  }) {
    final mac = state.classicBtMac ?? state.device?.classicBtMac;
    final showColorSwatches = model?.hasDistinctColorImages ?? false;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Model Heading + Firmware Version Badge
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  modelName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.h2.copyWith(
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.5,
                    height: 1.2,
                  ),
                ),
              ),
              if (state.firmwareVersion != null) ...[
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: tokens.elevatedSurface,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: tokens.hairlineBorder, width: 1),
                  ),
                  child: Text(
                    state.firmwareVersion!,
                    style: StudioUiHelpers.mono(
                      theme.textTheme.muted,
                      fontSize: 11,
                      color: theme.colorScheme.mutedForeground,
                    ),
                  ),
                ),
              ],
            ],
          ),

          if (tagline != null && tagline.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              tagline,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.muted.copyWith(
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ],

          // Clean non-redundant hardware identity badge (Classic BT MAC only)
          if (mac != null && mac.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: tokens.subtleSurface,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: tokens.hairlineBorder, width: 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.bluetooth,
                    size: 12.5,
                    color: theme.colorScheme.mutedForeground,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    mac,
                    style: StudioUiHelpers.mono(
                      theme.textTheme.muted,
                      fontSize: 11.5,
                      color: theme.colorScheme.mutedForeground,
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Only show colorway finish swatches when distinct finish product images exist.
          if (showColorSwatches && model != null) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Text(
                  strings.finishColor,
                  style: theme.textTheme.muted.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 10),
                for (final variant in variants) ...[
                  _ColorSwatchDot(
                    key: Key('color_swatch_${variant.id}'),
                    variant: variant,
                    languageCode: strings.languageCode,
                    selected: activeVariant?.id == variant.id,
                    onTap: () => controller.selectColorVariant(model.id, variant.id),
                  ),
                  const SizedBox(width: 8),
                ],
                if (activeVariant != null) ...[
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      activeVariant.localizedName(strings.languageCode),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.small.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: theme.colorScheme.foreground,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ColorSwatchDot extends StatefulWidget {
  const _ColorSwatchDot({
    super.key,
    required this.variant,
    required this.languageCode,
    required this.selected,
    required this.onTap,
  });

  final SpeakerColorVariant variant;
  final String languageCode;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ColorSwatchDot> createState() => _ColorSwatchDotState();
}

class _ColorSwatchDotState extends State<_ColorSwatchDot> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final fillColor = StudioUiHelpers.parseHexColor(widget.variant.hexColor);
    final isLight = fillColor.computeLuminance() > 0.72;

    return ShadTooltip(
      builder: (_) => Text(widget.variant.localizedName(widget.languageCode)),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            width: 26,
            height: 26,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              // Constant 1.5px ring width prevents layout jitter on selection.
              border: Border.all(
                color: widget.selected
                    ? theme.colorScheme.foreground
                    : (_hovered
                        ? theme.colorScheme.mutedForeground
                        : tokens.hairlineBorder),
                width: 1.5,
              ),
            ),
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: fillColor,
                border: Border.all(
                  color: isLight
                      ? Colors.black.withValues(alpha: 0.16)
                      : Colors.white.withValues(alpha: 0.14),
                  width: 0.8,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Top-left official Hi-Res Audio / Hi-Res Audio Wireless certification badge row.
/// Renders Gold (active) and Gray (inactive) states strictly matching Edifier Connect `0x68` rules.
class _HiResBadgeStrip extends StatelessWidget {
  const _HiResBadgeStrip({
    required this.badges,
    required this.decodingCode,
    required this.strings,
    required this.isDarkSurface,
    required this.badgeHeight,
  });

  final List<HiResBadgeItem> badges;
  final int? decodingCode;
  final AppStrings strings;
  final bool isDarkSurface;
  final double badgeHeight;

  @override
  Widget build(BuildContext context) {
    return Row(
      key: const Key('hires_badge_strip'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < badges.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          _HiResBadgeIcon(
            badge: badges[i],
            decodingCode: decodingCode,
            strings: strings,
            isDarkSurface: isDarkSurface,
            height: badgeHeight,
          ),
        ],
      ],
    );
  }
}

class _HiResBadgeIcon extends StatelessWidget {
  const _HiResBadgeIcon({
    required this.badge,
    required this.decodingCode,
    required this.strings,
    required this.isDarkSurface,
    required this.height,
  });

  final HiResBadgeItem badge;
  final int? decodingCode;
  final AppStrings strings;
  final bool isDarkSurface;
  final double height;

  static const Color _goldIndicator = Color(0xFFEAB308);

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final assetPath = badge.assetPath(isDarkSurface: isDarkSurface);
    final tooltipText = strings.hiResTooltip(badge, decodingCode);
    final lines = tooltipText.split('\n');
    final headline = lines.first;
    final detail = lines.length > 1 ? lines.sublist(1).join('\n') : '';

    return ShadTooltip(
      builder: (_) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 264),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: badge.isActive
                        ? _goldIndicator
                        : theme.colorScheme.mutedForeground,
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    headline,
                    style: theme.textTheme.small.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.popoverForeground,
                    ),
                  ),
                ),
              ],
            ),
            if (detail.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                detail,
                style: theme.textTheme.muted.copyWith(
                  fontSize: 11.5,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ),
      ),
      child: Semantics(
        label: headline,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          opacity: badge.isActive ? 1.0 : 0.78,
          child: AnimatedContainer(
            key: Key(
              'hires_badge_${badge.kind.name}_${badge.isActive ? 'active' : 'inactive'}',
            ),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2.5),
              boxShadow: badge.isActive
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDarkSurface ? 0.34 : 0.14,
                        ),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : const <BoxShadow>[],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: Image.asset(
                  assetPath,
                  key: ValueKey<String>(assetPath),
                  height: height,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
