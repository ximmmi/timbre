import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/core.dart';
import '../utils/ui_helpers.dart';

/// Tactile studio master volume deck with custom precision fader bar,
/// large tabular readout, animated mute toggle, and fine step controls.
class VolumeDeck extends StatefulWidget {
  const VolumeDeck({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  State<VolumeDeck> createState() => _VolumeDeckState();
}

class _VolumeDeckState extends State<VolumeDeck> {
  double? _dragFraction;
  int? _lastDispatchedRaw;
  bool _hoveredTrack = false;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = widget.controller.strings;
    final state = widget.controller.deviceState;
    final caps = widget.controller.activeModel?.capabilities ?? const SpeakerCapabilities();
    final enabled = state.isConnected && caps.supportsVolumeControl;

    final maxVol = state.maxVolume > 0 ? state.maxVolume : 100;
    final displayFraction = _dragFraction ?? state.volumeFraction;
    final displayRaw = _dragFraction != null
        ? (_dragFraction! * maxVol).round().clamp(0, maxVol)
        : state.volume;
    final displayPercent = (displayFraction * 100).round().clamp(0, 100);
    final isMuted = state.isMuted;

    final muteIcon = isMuted || displayRaw == 0
        ? LucideIcons.volumeX
        : (displayPercent < 45 ? LucideIcons.volume1 : LucideIcons.volume2);

    return Container(
      key: const Key('volume_deck'),
      padding: const EdgeInsets.fromLTRB(18, 15, 18, 15),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairlineBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header row: label + large tabular readout + mute button
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.volume,
                      style: theme.textTheme.small.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isMuted ? s.muted : '$displayRaw / $maxVol',
                      style: StudioUiHelpers.tabular(
                        theme.textTheme.muted.copyWith(
                          fontSize: 12,
                          color: isMuted
                              ? theme.colorScheme.destructive
                              : theme.colorScheme.mutedForeground,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Large tabular percentage readout
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 160),
                style: StudioUiHelpers.tabular(
                  theme.textTheme.h2.copyWith(
                    fontSize: 28,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.8,
                    color: !enabled
                        ? theme.colorScheme.mutedForeground
                        : (isMuted
                            ? theme.colorScheme.mutedForeground.withValues(alpha: 0.55)
                            : theme.colorScheme.foreground),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('$displayPercent', key: const Key('volume_percent_text')),
                    const SizedBox(width: 2),
                    Text(
                      '%',
                      style: theme.textTheme.muted.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              if (caps.supportsMute) ...[
                const SizedBox(width: 14),
                ShadTooltip(
                  builder: (_) => Text(isMuted ? s.unmute : s.mute),
                  child: ShadIconButton.outline(
                    key: const Key('mute_toggle_button'),
                    width: 34,
                    height: 34,
                    enabled: state.isConnected,
                    backgroundColor: isMuted
                        ? theme.colorScheme.destructive.withValues(alpha: 0.14)
                        : null,
                    foregroundColor: isMuted ? theme.colorScheme.destructive : null,
                    onPressed: widget.controller.toggleMute,
                    icon: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 160),
                      transitionBuilder: (child, anim) => ScaleTransition(
                        scale: Tween<double>(begin: 0.85, end: 1.0).animate(anim),
                        child: FadeTransition(opacity: anim, child: child),
                      ),
                      child: Icon(
                        muteIcon,
                        key: ValueKey<IconData>(muteIcon),
                        size: 16,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),

          const SizedBox(height: 12),

          // Custom Tactile Studio Fader Rail
          _buildTactileFader(
            context,
            theme: theme,
            tokens: tokens,
            fraction: displayFraction,
            maxVol: maxVol,
            enabled: enabled,
            isMuted: isMuted,
          ),

          const SizedBox(height: 10),

          // Precision Step Buttons Row
          Builder(
            builder: (context) {
              final bigStep = maxVol <= 32 ? 2 : 5;
              final midLabel = maxVol ~/ 2;
              return Row(
                children: [
                  _StepButton(
                    key: const Key('volume_step_minus_large'),
                    label: '-$bigStep',
                    enabled: enabled && displayRaw > 0,
                    onPressed: () => widget.controller.stepVolume(-bigStep),
                  ),
                  const SizedBox(width: 6),
                  _StepButton(
                    key: const Key('volume_step_minus1'),
                    icon: LucideIcons.minus,
                    enabled: enabled && displayRaw > 0,
                    onPressed: () => widget.controller.stepVolume(-1),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '0',
                            style: StudioUiHelpers.tabular(
                              theme.textTheme.muted.copyWith(fontSize: 11),
                            ),
                          ),
                          Text(
                            '$midLabel',
                            style: StudioUiHelpers.tabular(
                              theme.textTheme.muted.copyWith(fontSize: 11),
                            ),
                          ),
                          Text(
                            '$maxVol',
                            style: StudioUiHelpers.tabular(
                              theme.textTheme.muted.copyWith(fontSize: 11),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _StepButton(
                    key: const Key('volume_step_plus1'),
                    icon: LucideIcons.plus,
                    enabled: enabled && displayRaw < maxVol,
                    onPressed: () => widget.controller.stepVolume(1),
                  ),
                  const SizedBox(width: 6),
                  _StepButton(
                    key: const Key('volume_step_plus_large'),
                    label: '+$bigStep',
                    enabled: enabled && displayRaw < maxVol,
                    onPressed: () => widget.controller.stepVolume(bigStep),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTactileFader(
    BuildContext context, {
    required ShadThemeData theme,
    required StudioThemeTokens tokens,
    required double fraction,
    required int maxVol,
    required bool enabled,
    required bool isMuted,
  }) {
    final fillColor = !enabled
        ? theme.colorScheme.mutedForeground.withValues(alpha: 0.35)
        : (isMuted
            ? theme.colorScheme.mutedForeground.withValues(alpha: 0.5)
            : theme.colorScheme.primary);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.clamp(1.0, double.infinity);

        void updateFromLocalX(double dx, {bool commit = false}) {
          if (!enabled) return;
          final nextFrac = (dx / width).clamp(0.0, 1.0);
          final targetRaw = (nextFrac * maxVol).round().clamp(0, maxVol);
          setState(() => _dragFraction = commit ? null : nextFrac);
          if (commit) {
            final prev = _lastDispatchedRaw;
            _lastDispatchedRaw = null;
            if (targetRaw != prev || targetRaw != widget.controller.deviceState.volume) {
              widget.controller.setVolume(targetRaw);
            }
          } else if (targetRaw != _lastDispatchedRaw &&
              targetRaw != widget.controller.deviceState.volume) {
            _lastDispatchedRaw = targetRaw;
            widget.controller.setVolume(targetRaw);
          }
        }

        final isActiveDrag = _dragFraction != null;
        const knobWidth = 12.0;
        const knobHeight = 24.0;
        final knobScale = (isActiveDrag || _hoveredTrack) ? 1.12 : 1.0;
        final fillWidth = (width * fraction).clamp(0.0, width);
        final knobLeft = (fillWidth - knobWidth / 2).clamp(0.0, width - knobWidth);

        return MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hoveredTrack = true),
          onExit: (_) => setState(() => _hoveredTrack = false),
          child: GestureDetector(
            key: const Key('volume_fader_track'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) => updateFromLocalX(details.localPosition.dx, commit: true),
            onHorizontalDragStart: (details) =>
                updateFromLocalX(details.localPosition.dx, commit: false),
            onHorizontalDragUpdate: (details) =>
                updateFromLocalX(details.localPosition.dx, commit: false),
            onHorizontalDragEnd: (_) {
              if (_dragFraction != null) {
                final targetRaw = (_dragFraction! * maxVol).round().clamp(0, maxVol);
                final prev = _lastDispatchedRaw;
                _lastDispatchedRaw = null;
                setState(() => _dragFraction = null);
                if (targetRaw != prev) {
                  widget.controller.setVolume(targetRaw);
                }
              }
            },
            onHorizontalDragCancel: () {
              _lastDispatchedRaw = null;
              if (_dragFraction != null) {
                setState(() => _dragFraction = null);
              }
            },
            child: SizedBox(
              height: 36,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  // Recessed studio rail
                  Container(
                    height: 10,
                    decoration: BoxDecoration(
                      color: tokens.elevatedSurface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: tokens.hairlineBorder, width: 1),
                    ),
                  ),

                  // Subtle 25 / 50 / 75 calibration marks
                  for (final mark in const [0.25, 0.5, 0.75])
                    Positioned(
                      left: width * mark - 0.5,
                      child: Container(
                        width: 1,
                        height: 10,
                        color: tokens.hairlineBorder.withValues(alpha: 0.9),
                      ),
                    ),

                  // Active volume fill bar
                  AnimatedContainer(
                    duration: isActiveDrag
                        ? Duration.zero
                        : const Duration(milliseconds: 140),
                    curve: Curves.easeOutCubic,
                    height: 10,
                    width: fillWidth,
                    decoration: BoxDecoration(
                      color: fillColor,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),

                  // Tactile anodized studio fader thumb (scales symmetrically around center)
                  AnimatedPositioned(
                    duration: isActiveDrag
                        ? Duration.zero
                        : const Duration(milliseconds: 140),
                    curve: Curves.easeOutCubic,
                    left: knobLeft,
                    child: AnimatedScale(
                      duration: const Duration(milliseconds: 140),
                      curve: Curves.easeOutCubic,
                      scale: knobScale,
                      child: Container(
                        width: knobWidth,
                        height: knobHeight,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.background,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: enabled
                                ? theme.colorScheme.foreground
                                : tokens.hairlineBorder,
                            width: 1.8,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.24),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: Container(
                          width: 1.5,
                          height: 8,
                          decoration: BoxDecoration(
                            color: enabled
                                ? theme.colorScheme.mutedForeground
                                : tokens.hairlineBorder,
                            borderRadius: BorderRadius.circular(1),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    super.key,
    this.label,
    this.icon,
    required this.enabled,
    required this.onPressed,
  });

  final String? label;
  final IconData? icon;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return ShadButton.outline(
      size: ShadButtonSize.sm,
      height: 30,
      padding: EdgeInsets.symmetric(horizontal: icon != null ? 9 : 10),
      enabled: enabled,
      onPressed: onPressed,
      child: icon != null
          ? Icon(icon, size: 13)
          : Text(
              label ?? '',
              style: StudioUiHelpers.tabular(
                const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500),
              ),
            ),
    );
  }
}
