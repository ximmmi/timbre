import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/core.dart';
import '../utils/ui_helpers.dart';

/// 1-click Scene Presets strip orchestrating Input Source + EQ Preset + Volume,
/// plus a `+ 新建场景 / New Scene` modal editor built with [ShadDialog].
class ScenePresetsStrip extends StatelessWidget {
  const ScenePresetsStrip({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = controller.strings;
    final scenes = controller.scenes;
    final activeId = controller.activeSceneId;
    final isConnected = controller.deviceState.isConnected;

    return Container(
      key: const Key('scene_presets_strip'),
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
                  s.scenePresets,
                  style: theme.textTheme.small.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              ShadButton.outline(
                key: const Key('new_scene_button'),
                size: ShadButtonSize.sm,
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                leading: const Icon(LucideIcons.plus, size: 13),
                onPressed: () => _openSceneEditor(context),
                child: Text(
                  s.newScene,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final scene in scenes)
                _SceneChip(
                  key: Key('scene_chip_${scene.id}'),
                  scene: scene,
                  strings: s,
                  active: activeId == scene.id,
                  enabled: isConnected,
                  onApply: () => controller.applyScene(scene),
                  onEdit: scene.isBuiltIn
                      ? null
                      : () => _openSceneEditor(context, existing: scene),
                  onDelete: scene.isBuiltIn
                      ? null
                      : () => controller.deleteScene(scene.id),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openSceneEditor(
    BuildContext context, {
    ScenePreset? existing,
  }) async {
    final result = await showShadDialog<ScenePreset>(
      context: context,
      builder: (dialogContext) => _SceneEditorDialog(
        controller: controller,
        existing: existing,
      ),
    );
    if (result != null) {
      await controller.saveScene(result);
    }
  }
}

class _SceneChip extends StatefulWidget {
  const _SceneChip({
    super.key,
    required this.scene,
    required this.strings,
    required this.active,
    required this.enabled,
    required this.onApply,
    this.onEdit,
    this.onDelete,
  });

  final ScenePreset scene;
  final AppStrings strings;
  final bool active;
  final bool enabled;
  final VoidCallback onApply;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  State<_SceneChip> createState() => _SceneChipState();
}

class _SceneChipState extends State<_SceneChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = widget.strings;
    final scene = widget.scene;

    final bg = widget.active
        ? theme.colorScheme.primary
        : (_hovered && widget.enabled ? tokens.elevatedSurface : tokens.subtleSurface);
    final border = widget.active
        ? theme.colorScheme.primary
        : (_hovered && widget.enabled
            ? theme.colorScheme.foreground.withValues(alpha: 0.24)
            : tokens.hairlineBorder);
    final fg = widget.active
        ? theme.colorScheme.primaryForeground
        : (widget.enabled
            ? theme.colorScheme.foreground
            : theme.colorScheme.mutedForeground);
    final subFg = widget.active
        ? theme.colorScheme.primaryForeground.withValues(alpha: 0.78)
        : theme.colorScheme.mutedForeground;

    final meta =
        '${s.inputSourceLabel(scene.inputSource)} · ${s.eqPresetLabel(scene.eqPreset)} · ${scene.volumePercent}%';

    return MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.enabled ? widget.onApply : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 170),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                StudioUiHelpers.iconForSceneName(scene.iconName),
                size: 15,
                color: fg,
              ),
              const SizedBox(width: 9),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        scene.localizedName(s.languageCode),
                        style: theme.textTheme.small.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: fg,
                        ),
                      ),
                      if (widget.active) ...[
                        const SizedBox(width: 6),
                        Icon(LucideIcons.check, size: 13, color: fg),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    style: StudioUiHelpers.tabular(
                      theme.textTheme.muted.copyWith(
                        fontSize: 11,
                        color: subFg,
                      ),
                    ),
                  ),
                ],
              ),
              if (widget.onEdit != null || widget.onDelete != null) ...[
                const SizedBox(width: 8),
                if (widget.onEdit != null)
                  _MiniChipAction(
                    icon: LucideIcons.pencil,
                    color: subFg,
                    onTap: widget.onEdit!,
                  ),
                if (widget.onDelete != null)
                  _MiniChipAction(
                    key: Key('delete_scene_${scene.id}'),
                    icon: LucideIcons.trash2,
                    color: subFg,
                    onTap: widget.onDelete!,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniChipAction extends StatelessWidget {
  const _MiniChipAction({
    super.key,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(icon, size: 13, color: color),
      ),
    );
  }
}

class _SceneEditorDialog extends StatefulWidget {
  const _SceneEditorDialog({
    required this.controller,
    this.existing,
  });

  final AppController controller;
  final ScenePreset? existing;

  @override
  State<_SceneEditorDialog> createState() => _SceneEditorDialogState();
}

class _SceneEditorDialogState extends State<_SceneEditorDialog> {
  late final TextEditingController _nameController;
  late final ShadSliderController _volumeSliderController;
  late SpeakerInputSource _selectedInput;
  late EqPresetId _selectedEq;
  late int _volumePercent;
  late String _iconName;
  bool? _touchLightEnabled;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final state = widget.controller.deviceState;
    final model = widget.controller.activeModel;
    final inputs = model?.supportedInputs ?? const [SpeakerInputSource.usb];
    final eqs = model?.supportedEqPresets ?? const [EqPresetId.music];

    _nameController = TextEditingController(
      text: existing?.localizedName(widget.controller.strings.languageCode) ?? '',
    );
    _selectedInput = existing != null && inputs.contains(existing.inputSource)
        ? existing.inputSource
        : (inputs.contains(state.inputSource) ? state.inputSource : inputs.first);
    _selectedEq = existing != null && eqs.contains(existing.eqPreset)
        ? existing.eqPreset
        : (eqs.contains(state.eqPreset) ? state.eqPreset : eqs.first);
    _volumePercent = existing?.volumePercent ?? state.volumePercent;
    _volumeSliderController = ShadSliderController(
      initialValue: _volumePercent.toDouble(),
    );
    _iconName = existing?.iconName ?? 'sparkles';
    _touchLightEnabled = existing?.touchLightEnabled;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _volumeSliderController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = widget.controller.strings;
    final model = widget.controller.activeModel;
    final inputs = model?.supportedInputs ??
        const <SpeakerInputSource>[
          SpeakerInputSource.usb,
          SpeakerInputSource.bluetooth,
          SpeakerInputSource.aux,
        ];
    final eqPresets = model?.supportedEqPresets ??
        const <EqPresetId>[
          EqPresetId.music,
          EqPresetId.monitor,
          EqPresetId.movie,
          EqPresetId.game,
        ];
    final supportsTouchLight = model?.capabilities.supportsTouchLight ?? false;

    return ShadDialog(
      constraints: const BoxConstraints(maxWidth: 460),
      title: Text(widget.existing == null ? s.newScene : s.editScene),
      actions: [
        ShadButton.outline(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.cancel),
        ),
        ShadButton(
          key: const Key('save_scene_confirm_button'),
          onPressed: _submit,
          child: Text(s.saveScene),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Scene name
            Text(
              s.sceneName,
              style: theme.textTheme.small.copyWith(fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 6),
            ShadInput(
              key: const Key('scene_name_input'),
              controller: _nameController,
              placeholder: Text(s.sceneNamePlaceholder),
              autofocus: true,
            ),
            const SizedBox(height: 14),

            // Icon picker
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final name in StudioUiHelpers.selectableSceneIcons)
                  GestureDetector(
                    onTap: () => setState(() => _iconName = name),
                    child: Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _iconName == name
                            ? theme.colorScheme.primary
                            : tokens.elevatedSurface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _iconName == name
                              ? theme.colorScheme.primary
                              : tokens.hairlineBorder,
                        ),
                      ),
                      child: Icon(
                        StudioUiHelpers.iconForSceneName(name),
                        size: 14,
                        color: _iconName == name
                            ? theme.colorScheme.primaryForeground
                            : theme.colorScheme.mutedForeground,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            // Input source selection
            Text(
              s.inputSource,
              style: theme.textTheme.small.copyWith(fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final input in inputs)
                  _DialogChoicePill(
                    label: s.inputSourceLabel(input),
                    icon: StudioUiHelpers.iconForInputSource(input),
                    selected: _selectedInput == input,
                    onTap: () => setState(() => _selectedInput = input),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            // EQ preset selection
            Text(
              s.eqPresets,
              style: theme.textTheme.small.copyWith(fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final eq in eqPresets)
                  _DialogChoicePill(
                    label: s.eqPresetLabel(eq),
                    icon: StudioUiHelpers.iconForEqPreset(eq),
                    selected: _selectedEq == eq,
                    onTap: () => setState(() => _selectedEq = eq),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            // Target volume slider
            Row(
              children: [
                Text(
                  s.targetVolume,
                  style: theme.textTheme.small.copyWith(fontWeight: FontWeight.w500),
                ),
                const Spacer(),
                Text(
                  '$_volumePercent%',
                  style: StudioUiHelpers.tabular(
                    theme.textTheme.small.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ShadSlider(
              controller: _volumeSliderController,
              min: 0,
              max: 100,
              divisions: 100,
              onChanged: (val) => setState(() => _volumePercent = val.round()),
            ),

            if (supportsTouchLight) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.touchLight,
                      style: theme.textTheme.small.copyWith(fontWeight: FontWeight.w500),
                    ),
                  ),
                  ShadSwitch(
                    value: _touchLightEnabled ?? true,
                    onChanged: (v) => setState(() => _touchLightEnabled = v),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _submit() {
    final trimmed = _nameController.text.trim();
    final fallbackName = widget.controller.strings.isZh ? '自定义场景' : 'Custom Scene';
    final name = trimmed.isEmpty ? fallbackName : trimmed;
    final id = widget.existing?.id ?? 'scene_${DateTime.now().millisecondsSinceEpoch}';

    Navigator.of(context).pop(
      ScenePreset(
        id: id,
        nameZh: name,
        nameEn: name,
        iconName: _iconName,
        inputSource: _selectedInput,
        eqPreset: _selectedEq,
        volumePercent: _volumePercent,
        isBuiltIn: false,
        touchLightEnabled: _touchLightEnabled,
      ),
    );
  }
}

class _DialogChoicePill extends StatelessWidget {
  const _DialogChoicePill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? theme.colorScheme.primary : tokens.elevatedSurface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? theme.colorScheme.primary : tokens.hairlineBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: selected
                  ? theme.colorScheme.primaryForeground
                  : theme.colorScheme.mutedForeground,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: theme.textTheme.small.copyWith(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected
                    ? theme.colorScheme.primaryForeground
                    : theme.colorScheme.foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
