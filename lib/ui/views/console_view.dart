import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/core.dart';
import '../utils/ui_helpers.dart';
import '../widgets/hero_speaker_stage.dart';
import '../widgets/input_source_switcher.dart';
import '../widgets/scene_presets_strip.dart';
import '../widgets/volume_deck.dart';

/// Main studio control console combining the Hero Speaker Stage,
/// Volume & Input Source Bento Deck, 1-Click Scene Presets Strip,
/// and quick Acoustic EQ Profile switcher.
class ConsoleView extends StatelessWidget {
  const ConsoleView({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const Key('console_scroll_view'),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 680;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Hero Speaker Stage
              HeroSpeakerStage(controller: controller),
              const SizedBox(height: 12),

              // 2. Core Control Bento Row (Volume Deck + Input Source Switcher)
              if (isWide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 56,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 156),
                        child: VolumeDeck(controller: controller),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 44,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 156),
                        child: InputSourceSwitcher(controller: controller),
                      ),
                    ),
                  ],
                )
              else ...[
                VolumeDeck(controller: controller),
                const SizedBox(height: 12),
                InputSourceSwitcher(controller: controller),
              ],

              const SizedBox(height: 12),

              // 3. 1-Click Scene Presets Strip
              ScenePresetsStrip(controller: controller),

              const SizedBox(height: 12),

              // 4. Quick EQ & Acoustic Profile Strip (with jump to full Curve Editor)
              _QuickEqProfileStrip(controller: controller),
            ],
          );
        },
      ),
    );
  }
}

class _QuickEqProfileStrip extends StatelessWidget {
  const _QuickEqProfileStrip({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = controller.strings;
    final state = controller.deviceState;
    final model = controller.activeModel;
    final presets = model?.supportedEqPresets ??
        const <EqPresetId>[
          EqPresetId.music,
          EqPresetId.monitor,
          EqPresetId.movie,
          EqPresetId.game,
          EqPresetId.custom,
        ];
    final supportsCustom = model?.capabilities.supportsCustomEq ?? true;

    return Container(
      key: const Key('quick_eq_strip'),
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairlineBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  s.eqPresets,
                  style: theme.textTheme.small.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (supportsCustom)
                ShadButton.ghost(
                  key: const Key('open_eq_studio_button'),
                  size: ShadButtonSize.sm,
                  height: 26,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  trailing: const Icon(LucideIcons.chevronRight, size: 14),
                  onPressed: () => controller.setActiveTab(StudioTab.eq),
                  child: Text(
                    s.customEqEditor,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 9),
          LayoutBuilder(
            builder: (context, constraints) {
              final useRow = constraints.maxWidth >= 560 && presets.length <= 6;
              if (useRow) {
                return Row(
                  children: [
                    for (var i = 0; i < presets.length; i++) ...[
                      Expanded(
                        child: _EqProfileTile(
                          key: Key('console_eq_${presets[i].code}'),
                          preset: presets[i],
                          strings: s,
                          selected: state.eqPreset == presets[i],
                          enabled: state.isConnected,
                          onTap: () {
                            controller.setEqPreset(presets[i]);
                            if (presets[i] == EqPresetId.custom && supportsCustom) {
                              controller.setActiveTab(StudioTab.eq);
                            }
                          },
                        ),
                      ),
                      if (i < presets.length - 1) const SizedBox(width: 8),
                    ],
                  ],
                );
              }
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in presets)
                    SizedBox(
                      width: 126,
                      child: _EqProfileTile(
                        key: Key('console_eq_${preset.code}'),
                        preset: preset,
                        strings: s,
                        selected: state.eqPreset == preset,
                        enabled: state.isConnected,
                        onTap: () {
                          controller.setEqPreset(preset);
                          if (preset == EqPresetId.custom && supportsCustom) {
                            controller.setActiveTab(StudioTab.eq);
                          }
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _EqProfileTile extends StatefulWidget {
  const _EqProfileTile({
    super.key,
    required this.preset,
    required this.strings,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final EqPresetId preset;
  final AppStrings strings;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_EqProfileTile> createState() => _EqProfileTileState();
}

class _EqProfileTileState extends State<_EqProfileTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = widget.strings;

    // Never interpolate from Colors.transparent (0x00000000) — causes a dark/black flash in Light mode!
    final hoverBg = Color.lerp(tokens.cardSurface, tokens.elevatedSurface, 0.65)!;
    final bg = widget.selected
        ? tokens.elevatedSurface
        : (_hovered && widget.enabled ? hoverBg : tokens.cardSurface);
    final border = widget.selected
        ? theme.colorScheme.foreground.withValues(alpha: 0.42)
        : (_hovered && widget.enabled
            ? theme.colorScheme.foreground.withValues(alpha: 0.22)
            : tokens.hairlineBorder);
    final fg = !widget.enabled
        ? theme.colorScheme.mutedForeground.withValues(alpha: 0.5)
        : (widget.selected || _hovered
            ? theme.colorScheme.foreground
            : theme.colorScheme.mutedForeground);

    return MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.enabled ? widget.onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            // Constant 1px border width guarantees zero subpixel jump on selection/hover.
            border: Border.all(color: border, width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(
                    StudioUiHelpers.iconForEqPreset(widget.preset),
                    size: 14,
                    color: fg,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      s.eqPresetLabel(widget.preset),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.small.copyWith(
                        fontSize: 12.5,
                        fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                s.eqPresetDescription(widget.preset),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.muted.copyWith(fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
