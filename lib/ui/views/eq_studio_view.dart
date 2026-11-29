import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/core.dart';
import '../utils/ui_helpers.dart';
import '../widgets/eq_curve_editor.dart';

/// Full Acoustic EQ Studio workspace combining model-matched Sound Profile presets
/// and the interactive Custom Multi-Band EQ Curve Editor.
class EqStudioView extends StatelessWidget {
  const EqStudioView({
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
    final presets = model?.supportedEqPresets ??
        const <EqPresetId>[
          EqPresetId.music,
          EqPresetId.monitor,
          EqPresetId.movie,
          EqPresetId.game,
          EqPresetId.custom,
        ];
    final supportsCustom = model?.capabilities.supportsCustomEq ?? true;

    return SingleChildScrollView(
      key: const Key('eq_studio_view'),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Page Header
          Row(
            children: [
              Expanded(
                child: Text(
                  s.eqStudio,
                  style: theme.textTheme.h3.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              if (model != null)
                Text(
                  model.localizedName(s.languageCode),
                  style: theme.textTheme.muted.copyWith(fontSize: 12.5),
                ),
            ],
          ),

          const SizedBox(height: 10),

          // Sound Profiles Grid Panel
          Container(
            padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
            decoration: BoxDecoration(
              color: tokens.cardSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: tokens.hairlineBorder, width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  s.eqPresets,
                  style: theme.textTheme.small.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final useRow = constraints.maxWidth >= 640 && presets.length <= 6;
                    if (useRow) {
                      return Row(
                        children: [
                          for (var i = 0; i < presets.length; i++) ...[
                            Expanded(
                              child: _EqStudioPresetCard(
                                key: Key('eq_preset_card_${presets[i].code}'),
                                preset: presets[i],
                                strings: s,
                                selected: state.eqPreset == presets[i],
                                enabled: state.isConnected,
                                onTap: () => controller.setEqPreset(presets[i]),
                              ),
                            ),
                            if (i < presets.length - 1) const SizedBox(width: 10),
                          ],
                        ],
                      );
                    }
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final preset in presets)
                          SizedBox(
                            width: 152,
                            child: _EqStudioPresetCard(
                              key: Key('eq_preset_card_${preset.code}'),
                              preset: preset,
                              strings: s,
                              selected: state.eqPreset == preset,
                              enabled: state.isConnected,
                              onTap: () => controller.setEqPreset(preset),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),

          if (supportsCustom) ...[
            const SizedBox(height: 12),
            EqCurveEditor(controller: controller),
          ],
        ],
      ),
    );
  }
}

class _EqStudioPresetCard extends StatefulWidget {
  const _EqStudioPresetCard({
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
  State<_EqStudioPresetCard> createState() => _EqStudioPresetCardState();
}

class _EqStudioPresetCardState extends State<_EqStudioPresetCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = widget.strings;

    final bg = widget.selected
        ? theme.colorScheme.primary
        : (_hovered && widget.enabled ? tokens.elevatedSurface : tokens.subtleSurface);
    final border = widget.selected
        ? theme.colorScheme.primary
        : (_hovered && widget.enabled
            ? theme.colorScheme.foreground.withValues(alpha: 0.25)
            : tokens.hairlineBorder);
    final fg = widget.selected
        ? theme.colorScheme.primaryForeground
        : (widget.enabled
            ? theme.colorScheme.foreground
            : theme.colorScheme.mutedForeground);
    final subFg = widget.selected
        ? theme.colorScheme.primaryForeground.withValues(alpha: 0.78)
        : theme.colorScheme.mutedForeground;

    return MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.enabled ? widget.onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 170),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(11),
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
                    size: 16,
                    color: fg,
                  ),
                  const Spacer(),
                  if (widget.selected)
                    Icon(LucideIcons.check, size: 14, color: fg),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                s.eqPresetLabel(widget.preset),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.small.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                s.eqPresetDescription(widget.preset),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.muted.copyWith(
                  fontSize: 11.5,
                  height: 1.35,
                  color: subFg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
