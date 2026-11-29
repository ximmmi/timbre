import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/core.dart';
import '../utils/ui_helpers.dart';

/// Tactile input source segmented selector with smooth sliding active indicator
/// plus capability-gated quick hardware controls (Touch Light / Prompt Tone / BT Pairing).
class InputSourceSwitcher extends StatelessWidget {
  const InputSourceSwitcher({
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
    final caps = model?.capabilities ?? const SpeakerCapabilities();
    final inputs = model?.supportedInputs ??
        const <SpeakerInputSource>[
          SpeakerInputSource.usb,
          SpeakerInputSource.bluetooth,
          SpeakerInputSource.aux,
        ];
    final activeIndex = inputs.indexOf(state.inputSource).clamp(0, inputs.length - 1);
    final isConnected = state.isConnected;

    return Container(
      key: const Key('input_source_switcher'),
      padding: const EdgeInsets.fromLTRB(18, 15, 18, 15),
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
                  s.inputSource,
                  style: theme.textTheme.small.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                s.inputSourceLabel(state.inputSource),
                style: theme.textTheme.muted.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Sliding segmented pill control
          Container(
            height: 42,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: tokens.elevatedSurface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: tokens.hairlineBorder, width: 1),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final count = inputs.isEmpty ? 1 : inputs.length;
                final segWidth = constraints.maxWidth / count;

                return Stack(
                  children: [
                    // Smooth sliding active pill indicator
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 210),
                      curve: Curves.easeOutCubic,
                      left: activeIndex * segWidth,
                      top: 0,
                      bottom: 0,
                      width: segWidth,
                      child: Container(
                        decoration: BoxDecoration(
                          color: isConnected
                              ? theme.colorScheme.primary
                              : tokens.cardSurface,
                          borderRadius: BorderRadius.circular(7.5),
                          boxShadow: isConnected
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.16),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ]
                              : const [],
                        ),
                      ),
                    ),
                    // Interactive source items
                    Row(
                      children: [
                        for (var i = 0; i < inputs.length; i++)
                          Expanded(
                            child: _InputSegmentItem(
                              key: Key('input_source_${inputs[i].code}'),
                              icon: StudioUiHelpers.iconForInputSource(inputs[i]),
                              label: s.inputSourceLabel(inputs[i]),
                              selected: i == activeIndex,
                              enabled: isConnected,
                              onTap: () => controller.setInputSource(inputs[i]),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),

          ...() {
            final quickPills = <Widget>[
              if (caps.supportsTouchLight)
                _QuickTogglePill(
                  key: const Key('quick_touch_light_toggle'),
                  icon: LucideIcons.lightbulb,
                  label: s.touchLight,
                  active: state.touchLightEnabled == true,
                  enabled: isConnected,
                  onTap: () => controller.setTouchLightEnabled(
                    !(state.touchLightEnabled ?? false),
                  ),
                ),
              if (caps.supportsPromptTone)
                _QuickTogglePill(
                  key: const Key('quick_prompt_tone_toggle'),
                  icon: LucideIcons.bell,
                  label: s.promptTone,
                  active: state.promptToneEnabled == true,
                  enabled: isConnected,
                  onTap: () => controller.setPromptToneEnabled(
                    !(state.promptToneEnabled ?? false),
                  ),
                ),
              if (caps.supportsEnterBluetoothPairing &&
                  state.inputSource == SpeakerInputSource.bluetooth)
                _QuickTogglePill(
                  key: const Key('quick_bt_pair_button'),
                  icon: LucideIcons.bluetoothSearching,
                  label: s.enterBtPairing,
                  active: false,
                  enabled: isConnected,
                  onTap: controller.enterBluetoothPairing,
                ),
              if (caps.supportsDisconnectBluetoothAudio &&
                  state.inputSource == SpeakerInputSource.bluetooth)
                _QuickTogglePill(
                  key: const Key('quick_bt_disconnect_button'),
                  icon: LucideIcons.bluetoothOff,
                  label: s.disconnectBtAudio,
                  active: false,
                  enabled: isConnected,
                  onTap: controller.disconnectBluetoothAudio,
                ),
            ];
            if (quickPills.isEmpty) return const <Widget>[];
            return <Widget>[
              const SizedBox(height: 14),
              Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: quickPills,
              ),
            ];
          }(),
        ],
      ),
    );
  }
}

class _InputSegmentItem extends StatefulWidget {
  const _InputSegmentItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_InputSegmentItem> createState() => _InputSegmentItemState();
}

class _InputSegmentItemState extends State<_InputSegmentItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final fg = widget.selected
        ? (widget.enabled
            ? theme.colorScheme.primaryForeground
            : theme.colorScheme.foreground)
        : (_hovered && widget.enabled
            ? theme.colorScheme.foreground
            : theme.colorScheme.mutedForeground);

    return MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? widget.onTap : null,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon, size: 14, color: fg),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    widget.label,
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
          ),
        ),
      ),
    );
  }
}

class _QuickTogglePill extends StatefulWidget {
  const _QuickTogglePill({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_QuickTogglePill> createState() => _QuickTogglePillState();
}

class _QuickTogglePillState extends State<_QuickTogglePill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);

    // Use opaque parent tokens.cardSurface when idle so AnimatedContainer never lerps through black.
    final bg = widget.active
        ? tokens.elevatedSurface
        : (_hovered && widget.enabled ? tokens.subtleSurface : tokens.cardSurface);
    final borderColor = widget.active
        ? theme.colorScheme.foreground.withValues(alpha: 0.26)
        : (_hovered && widget.enabled
            ? theme.colorScheme.foreground.withValues(alpha: 0.16)
            : tokens.hairlineBorder);
    final fg = !widget.enabled
        ? theme.colorScheme.mutedForeground.withValues(alpha: 0.5)
        : (widget.active
            ? theme.colorScheme.foreground
            : theme.colorScheme.mutedForeground);

    return MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.enabled ? widget.onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: 13, color: fg),
              const SizedBox(width: 6),
              Text(
                widget.label,
                style: theme.textTheme.small.copyWith(
                  fontSize: 12,
                  fontWeight: widget.active ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.active
                      ? tokens.connectedStatus
                      : tokens.hairlineBorder,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
