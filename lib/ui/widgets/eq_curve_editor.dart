import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/core.dart';
import '../utils/ui_helpers.dart';

/// Interactive Multi-Band Custom EQ Curve Editor with smooth Catmull-Rom cubic Bezier
/// rendering, precision dB axis gridlines, draggable curve nodes, vertical fine faders,
/// optional parametric Q-factor controls, and smooth curve morphing across presets.
class EqCurveEditor extends StatefulWidget {
  const EqCurveEditor({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  State<EqCurveEditor> createState() => _EqCurveEditorState();
}

class _EqCurveEditorState extends State<EqCurveEditor>
    with SingleTickerProviderStateMixin {
  late final AnimationController _morphController;
  List<double> _fromGains = const <double>[];
  List<double> _toGains = const <double>[];
  int? _draggingBandIndex;
  int? _hoveredBandIndex;
  double? _lastDispatchedGain;

  @override
  void initState() {
    super.initState();
    _morphController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..value = 1.0;

    final target = _computeTargetGains();
    _fromGains = target;
    _toGains = target;
  }

  @override
  void didUpdateWidget(covariant EqCurveEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTargetCurve();
  }

  List<double> _computeTargetGains() {
    final state = widget.controller.deviceState;
    return StudioUiHelpers.previewGainsForPreset(state.eqPreset, state.customEq);
  }

  void _syncTargetCurve() {
    final nextTarget = _computeTargetGains();
    if (_gainsMatch(_toGains, nextTarget)) return;

    if (_draggingBandIndex != null || _toGains.length != nextTarget.length) {
      _fromGains = nextTarget;
      _toGains = nextTarget;
      _morphController.value = 1.0;
      return;
    }

    _fromGains = _currentInterpolatedGains();
    _toGains = nextTarget;
    _morphController.forward(from: 0.0);
  }

  bool _gainsMatch(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 0.01) return false;
    }
    return true;
  }

  List<double> _currentInterpolatedGains() {
    if (_toGains.isEmpty) return const <double>[];
    if (_fromGains.length != _toGains.length) return _toGains;
    final t = Curves.easeOutCubic.transform(_morphController.value);
    return List<double>.generate(
      _toGains.length,
      (i) => _fromGains[i] + (_toGains[i] - _fromGains[i]) * t,
      growable: false,
    );
  }

  @override
  void dispose() {
    _morphController.dispose();
    super.dispose();
  }

  void _updateBandGain(int bandIndex, double gainDb) {
    final state = widget.controller.deviceState;
    final bands = state.customEq.bands;
    if (bandIndex < 0 || bandIndex >= bands.length) return;

    final band = bands[bandIndex];
    final snapped = (gainDb * 2).round() / 2.0; // 0.5 dB precision
    final clamped = snapped.clamp(band.minGainDb, band.maxGainDb);

    // Deduplicate: skip redundant BLE writes when dragging within the same 0.5 dB step
    // (including before an async BLE ACK updates controller.deviceState).
    if (_draggingBandIndex == bandIndex &&
        _lastDispatchedGain != null &&
        (_lastDispatchedGain! - clamped).abs() < 0.01) {
      return;
    }
    if (state.eqPreset == EqPresetId.custom &&
        (band.gainDb - clamped).abs() < 0.01) {
      _lastDispatchedGain = clamped;
      return;
    }
    _lastDispatchedGain = clamped;

    // If user drags while on a built-in preset, seed custom curve from current displayed gains
    // quantized to hardware 0.5 dB steps.
    CustomEqProfile baseProfile = state.customEq;
    if (state.eqPreset != EqPresetId.custom) {
      final displayed = _computeTargetGains();
      final seededBands = List<EqBand>.generate(
        bands.length,
        (i) {
          final b = bands[i];
          final raw = i < displayed.length ? displayed[i] : b.gainDb;
          final quantized = ((raw * 2).round() / 2.0).clamp(b.minGainDb, b.maxGainDb);
          return b.copyWith(gainDb: quantized);
        },
        growable: false,
      );
      baseProfile = state.customEq.copyWith(bands: seededBands);
    }

    final updated = baseProfile.updateBand(band.index, gainDb: clamped);
    _fromGains = updated.bands.map((b) => b.gainDb).toList(growable: false);
    _toGains = _fromGains;
    _morphController.value = 1.0;
    widget.controller.setCustomEq(updated);
  }

  void _updateBandQ(int bandIndex, double delta) {
    final state = widget.controller.deviceState;
    final bands = state.customEq.bands;
    if (bandIndex < 0 || bandIndex >= bands.length) return;
    final band = bands[bandIndex];
    final nextQ = ((band.qFactor + delta) * 10).round() / 10.0;
    final clampedQ = nextQ.clamp(0.5, 4.0);
    widget.controller.setCustomEq(
      state.customEq.updateBand(band.index, qFactor: clampedQ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _syncTargetCurve();

    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = widget.controller.strings;
    final state = widget.controller.deviceState;
    final caps = widget.controller.activeModel?.capabilities ?? const SpeakerCapabilities();
    final profile = state.customEq;
    final bands = profile.bands;
    final isConnected = state.isConnected;
    final isCustomActive = state.eqPreset == EqPresetId.custom;
    final canReset = isConnected && (!profile.isFlat || isCustomActive);

    return Container(
      key: const Key('eq_curve_editor'),
      padding: const EdgeInsets.fromLTRB(18, 15, 18, 15),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairlineBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.customEqEditor,
                      style: theme.textTheme.small.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      s.dragNodesHint,
                      style: theme.textTheme.muted.copyWith(fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (!isCustomActive)
                Container(
                  margin: const EdgeInsets.only(right: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: tokens.elevatedSurface,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: tokens.hairlineBorder),
                  ),
                  child: Text(
                    s.eqPresetLabel(state.eqPreset),
                    style: theme.textTheme.muted.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ShadButton.outline(
                key: const Key('eq_reset_flat_button'),
                size: ShadButtonSize.sm,
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 11),
                enabled: canReset,
                leading: const Icon(LucideIcons.rotateCcw, size: 13),
                onPressed: widget.controller.resetCustomEqFlat,
                child: Text(
                  s.resetFlat,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Interactive Cubic Bezier Graph Canvas
          Container(
            height: 204,
            decoration: BoxDecoration(
              color: tokens.canvasBackground,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: tokens.hairlineBorder, width: 1),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final canvasSize = Size(constraints.maxWidth, constraints.maxHeight);
                  final graphRect = _EqGraphGeometry.plotRect(canvasSize);

                  return AnimatedBuilder(
                    animation: _morphController,
                    builder: (context, _) {
                      final gains = _currentInterpolatedGains();
                      final minDb = bands.isNotEmpty ? bands.first.minGainDb : -6.0;
                      final maxDb = bands.isNotEmpty ? bands.first.maxGainDb : 6.0;

                      return MouseRegion(
                        cursor: isConnected
                            ? (_draggingBandIndex != null
                                ? SystemMouseCursors.grabbing
                                : (_hoveredBandIndex != null
                                    ? SystemMouseCursors.grab
                                    : SystemMouseCursors.basic))
                            : SystemMouseCursors.basic,
                        onHover: (event) {
                          if (!isConnected) return;
                          final hit = _EqGraphGeometry.hitTestNode(
                            event.localPosition,
                            graphRect,
                            gains,
                            minDb,
                            maxDb,
                          );
                          if (hit != _hoveredBandIndex) {
                            setState(() => _hoveredBandIndex = hit);
                          }
                        },
                        onExit: (_) {
                          if (_hoveredBandIndex != null) {
                            setState(() => _hoveredBandIndex = null);
                          }
                        },
                        child: GestureDetector(
                          key: const Key('eq_curve_canvas'),
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (details) {
                            if (!isConnected || bands.isEmpty) return;
                            final bandIdx = _EqGraphGeometry.nearestBandX(
                              details.localPosition.dx,
                              graphRect,
                              bands.length,
                            );
                            final targetDb = _EqGraphGeometry.yToDb(
                              details.localPosition.dy,
                              graphRect,
                              minDb,
                              maxDb,
                            );
                            _lastDispatchedGain = null;
                            _updateBandGain(bandIdx, targetDb);
                          },
                          onPanStart: (details) {
                            if (!isConnected || bands.isEmpty) return;
                            final hit = _EqGraphGeometry.hitTestNode(
                                  details.localPosition,
                                  graphRect,
                                  gains,
                                  minDb,
                                  maxDb,
                                ) ??
                                _EqGraphGeometry.nearestBandX(
                                  details.localPosition.dx,
                                  graphRect,
                                  bands.length,
                                );
                            _lastDispatchedGain = null;
                            setState(() => _draggingBandIndex = hit);
                            final targetDb = _EqGraphGeometry.yToDb(
                              details.localPosition.dy,
                              graphRect,
                              minDb,
                              maxDb,
                            );
                            _updateBandGain(hit, targetDb);
                          },
                          onPanUpdate: (details) {
                            final idx = _draggingBandIndex;
                            if (!isConnected || idx == null) return;
                            final targetDb = _EqGraphGeometry.yToDb(
                              details.localPosition.dy,
                              graphRect,
                              minDb,
                              maxDb,
                            );
                            _updateBandGain(idx, targetDb);
                          },
                          onPanEnd: (_) {
                            _lastDispatchedGain = null;
                            if (_draggingBandIndex != null) {
                              setState(() => _draggingBandIndex = null);
                            }
                          },
                          onPanCancel: () {
                            _lastDispatchedGain = null;
                            if (_draggingBandIndex != null) {
                              setState(() => _draggingBandIndex = null);
                            }
                          },
                          child: CustomPaint(
                            size: canvasSize,
                            painter: _EqBezierCurvePainter(
                              bands: bands,
                              gains: gains,
                              minDb: minDb,
                              maxDb: maxDb,
                              activeIndex: _draggingBandIndex ?? _hoveredBandIndex,
                              isDragging: _draggingBandIndex != null,
                              isCustomMode: isCustomActive,
                              isConnected: isConnected,
                              curveStroke: tokens.curveStroke,
                              curveFill: tokens.curveFill,
                              gridColor: tokens.curveGrid,
                              labelColor: theme.colorScheme.mutedForeground,
                              nodeFill: theme.colorScheme.background,
                              tooltipBg: theme.colorScheme.primary,
                              tooltipFg: theme.colorScheme.primaryForeground,
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),

          const SizedBox(height: 13),

          // Precision Band Vertical Sliders Row
          AnimatedBuilder(
            animation: _morphController,
            builder: (context, _) {
              final displayedGains = _currentInterpolatedGains();
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < bands.length; i++)
                    Expanded(
                      child: _EqBandFaderColumn(
                        key: Key('eq_band_column_$i'),
                        band: bands[i],
                        displayedGain:
                            i < displayedGains.length ? displayedGains[i] : bands[i].gainDb,
                        enabled: isConnected,
                        highlighted: _draggingBandIndex == i || _hoveredBandIndex == i,
                        supportsParametricQ: caps.supportsParametricQ,
                        qLabel: s.qFactor,
                        onDragStart: () {
                          _lastDispatchedGain = null;
                          setState(() => _draggingBandIndex = i);
                        },
                        onDragEnd: () {
                          _lastDispatchedGain = null;
                          if (_draggingBandIndex == i) {
                            setState(() => _draggingBandIndex = null);
                          }
                        },
                        onGainChanged: (g) => _updateBandGain(i, g),
                        onQDelta: (d) => _updateBandQ(i, d),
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

class _EqBandFaderColumn extends StatelessWidget {
  const _EqBandFaderColumn({
    super.key,
    required this.band,
    required this.displayedGain,
    required this.enabled,
    required this.highlighted,
    required this.supportsParametricQ,
    required this.qLabel,
    required this.onDragStart,
    required this.onDragEnd,
    required this.onGainChanged,
    required this.onQDelta,
  });

  final EqBand band;
  final double displayedGain;
  final bool enabled;
  final bool highlighted;
  final bool supportsParametricQ;
  final String qLabel;
  final VoidCallback onDragStart;
  final VoidCallback onDragEnd;
  final ValueChanged<double> onGainChanged;
  final ValueChanged<double> onQDelta;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final sign = displayedGain > 0.04 ? '+' : '';
    final formattedGain = '$sign${displayedGain.toStringAsFixed(1)}';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Tabular gain value pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: highlighted ? tokens.elevatedSurface : tokens.cardSurface,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: highlighted
                    ? tokens.hairlineBorder
                    : tokens.hairlineBorder.withValues(alpha: 0.0),
              ),
            ),
            child: Text(
              '$formattedGain dB',
              style: StudioUiHelpers.mono(
                theme.textTheme.small,
                fontSize: 11.5,
                color: highlighted
                    ? theme.colorScheme.foreground
                    : theme.colorScheme.mutedForeground,
              ).copyWith(
                fontWeight: highlighted ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),

          const SizedBox(height: 8),

          // Vertical tactile studio fader
          _VerticalBandSlider(
            key: Key('eq_band_slider_${band.index}'),
            value: displayedGain,
            min: band.minGainDb,
            max: band.maxGainDb,
            enabled: enabled,
            highlighted: highlighted,
            onDragStart: onDragStart,
            onDragEnd: onDragEnd,
            onChanged: onGainChanged,
          ),

          const SizedBox(height: 8),

          // Frequency label with uniform spacing (e.g. "62 Hz", "1 kHz")
          Text(
            band.frequencyHz >= 1000
                ? '${band.frequencyLabel.replaceFirst('k', '')} kHz'
                : '${band.frequencyLabel} Hz',
            style: StudioUiHelpers.tabular(
              theme.textTheme.small.copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.foreground,
              ),
            ),
          ),

          // Optional parametric Q-factor control (e.g. MR3)
          if (supportsParametricQ) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _MiniQButton(
                  icon: LucideIcons.minus,
                  enabled: enabled,
                  onTap: () => onQDelta(-0.2),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    'Q ${band.qFactor.toStringAsFixed(1)}',
                    style: StudioUiHelpers.tabular(
                      theme.textTheme.muted.copyWith(fontSize: 10.5),
                    ),
                  ),
                ),
                _MiniQButton(
                  icon: LucideIcons.plus,
                  enabled: enabled,
                  onTap: () => onQDelta(0.2),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _VerticalBandSlider extends StatelessWidget {
  const _VerticalBandSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.enabled,
    required this.highlighted,
    required this.onDragStart,
    required this.onDragEnd,
    required this.onChanged,
  });

  final double value;
  final double min;
  final double max;
  final bool enabled;
  final bool highlighted;
  final VoidCallback onDragStart;
  final VoidCallback onDragEnd;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    const height = 88.0;
    const thumbSize = 14.0;
    final range = (max - min).abs() < 0.001 ? 12.0 : (max - min);
    final norm = ((value - min) / range).clamp(0.0, 1.0);
    final zeroNorm = ((0.0 - min) / range).clamp(0.0, 1.0);

    final thumbY = (1.0 - norm) * (height - thumbSize);
    final zeroY = (1.0 - zeroNorm) * height;
    final currentY = (1.0 - norm) * height;
    final fillTop = math.min(zeroY, currentY);
    final fillHeight = (zeroY - currentY).abs().clamp(2.0, height);

    void handleDy(double dy) {
      if (!enabled) return;
      final t = (1.0 - (dy / height)).clamp(0.0, 1.0);
      onChanged(min + t * range);
    }

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => handleDy(d.localPosition.dy),
        onVerticalDragStart: (d) {
          if (!enabled) return;
          onDragStart();
          handleDy(d.localPosition.dy);
        },
        onVerticalDragUpdate: (d) => handleDy(d.localPosition.dy),
        onVerticalDragEnd: (_) => onDragEnd(),
        onVerticalDragCancel: onDragEnd,
        child: SizedBox(
          width: 34,
          height: height,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Track rail
              Container(
                width: 4,
                height: height,
                decoration: BoxDecoration(
                  color: tokens.elevatedSurface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: tokens.hairlineBorder, width: 0.7),
                ),
              ),
              // 0 dB center notch
              Positioned(
                top: zeroY - 0.5,
                child: Container(
                  width: 14,
                  height: 1,
                  color: tokens.hairlineBorder,
                ),
              ),
              // Bipolar gain fill from 0 dB centerline
              Positioned(
                top: fillTop,
                child: Container(
                  width: 4,
                  height: fillHeight,
                  decoration: BoxDecoration(
                    color: enabled
                        ? theme.colorScheme.primary
                        : theme.colorScheme.mutedForeground.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              // Thumb knob
              Positioned(
                top: thumbY,
                child: Container(
                  width: thumbSize,
                  height: thumbSize,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.background,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: enabled
                          ? (highlighted
                              ? theme.colorScheme.primary
                              : theme.colorScheme.foreground)
                          : tokens.hairlineBorder,
                      width: highlighted ? 2.2 : 1.7,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.22),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniQButton extends StatelessWidget {
  const _MiniQButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = StudioThemeTokens.of(context);
    final theme = ShadTheme.of(context);
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Container(
        width: 18,
        height: 18,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: tokens.elevatedSurface,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: tokens.hairlineBorder),
        ),
        child: Icon(
          icon,
          size: 10,
          color: enabled
              ? theme.colorScheme.foreground
              : theme.colorScheme.mutedForeground.withValues(alpha: 0.4),
        ),
      ),
    );
  }
}

class _EqGraphGeometry {
  static Rect plotRect(Size size) {
    const leftPad = 48.0;
    const rightPad = 24.0;
    const topPad = 24.0;
    const bottomPad = 30.0;
    return Rect.fromLTRB(
      leftPad,
      topPad,
      math.max(leftPad + 10, size.width - rightPad),
      math.max(topPad + 10, size.height - bottomPad),
    );
  }

  static double xForBand(int index, int count, Rect rect) {
    if (count <= 1) return rect.center.dx;
    return rect.left + (index / (count - 1)) * rect.width;
  }

  static double yForDb(double db, Rect rect, double minDb, double maxDb) {
    final range = (maxDb - minDb).abs() < 0.001 ? 12.0 : (maxDb - minDb);
    final norm = ((db - minDb) / range).clamp(0.0, 1.0);
    return rect.bottom - norm * rect.height;
  }

  static double yToDb(double y, Rect rect, double minDb, double maxDb) {
    final norm = ((rect.bottom - y) / rect.height).clamp(0.0, 1.0);
    return minDb + norm * (maxDb - minDb);
  }

  static int nearestBandX(double dx, Rect rect, int count) {
    if (count <= 1) return 0;
    final norm = ((dx - rect.left) / rect.width).clamp(0.0, 1.0);
    return (norm * (count - 1)).round().clamp(0, count - 1);
  }

  static int? hitTestNode(
    Offset pos,
    Rect rect,
    List<double> gains,
    double minDb,
    double maxDb,
  ) {
    int? bestIdx;
    var bestDist = 26.0;
    for (var i = 0; i < gains.length; i++) {
      final pt = Offset(
        xForBand(i, gains.length, rect),
        yForDb(gains[i], rect, minDb, maxDb),
      );
      final d = (pos - pt).distance;
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    return bestIdx;
  }
}

class _EqBezierCurvePainter extends CustomPainter {
  const _EqBezierCurvePainter({
    required this.bands,
    required this.gains,
    required this.minDb,
    required this.maxDb,
    required this.activeIndex,
    required this.isDragging,
    required this.isCustomMode,
    required this.isConnected,
    required this.curveStroke,
    required this.curveFill,
    required this.gridColor,
    required this.labelColor,
    required this.nodeFill,
    required this.tooltipBg,
    required this.tooltipFg,
  });

  final List<EqBand> bands;
  final List<double> gains;
  final double minDb;
  final double maxDb;
  final int? activeIndex;
  final bool isDragging;
  final bool isCustomMode;
  final bool isConnected;
  final Color curveStroke;
  final Color curveFill;
  final Color gridColor;
  final Color labelColor;
  final Color nodeFill;
  final Color tooltipBg;
  final Color tooltipFg;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || bands.isEmpty) return;

    final rect = _EqGraphGeometry.plotRect(size);
    final zeroY = _EqGraphGeometry.yForDb(0.0, rect, minDb, maxDb);

    // 1. Horizontal dB reference gridlines & labels
    final span = maxDb - minDb;
    final step = span <= 6.5 ? 1.5 : (span <= 12.5 ? 3.0 : 4.0);
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;
    final zeroPaint = Paint()
      ..color = gridColor.withValues(alpha: 1.0)
      ..strokeWidth = 1.4;

    for (var db = minDb; db <= maxDb + 0.01; db += step) {
      final y = _EqGraphGeometry.yForDb(db, rect, minDb, maxDb);
      final isZero = db.abs() < 0.05;
      canvas.drawLine(
        Offset(rect.left, y),
        Offset(rect.right, y),
        isZero ? zeroPaint : gridPaint,
      );

      final sign = db > 0.05 ? '+' : '';
      final numStr = (db - db.roundToDouble()).abs() < 0.05
          ? '${db.round()}'
          : db.toStringAsFixed(1);
      final text = '$sign${numStr}dB';
      _drawText(
        canvas,
        text,
        Offset(rect.left - 8, y),
        alignRight: true,
        color: isZero ? labelColor.withValues(alpha: 0.95) : labelColor.withValues(alpha: 0.72),
        fontSize: 10.5,
      );
    }

    // 2. Vertical frequency gridlines & axis labels
    final points = <Offset>[];
    for (var i = 0; i < bands.length; i++) {
      final x = _EqGraphGeometry.xForBand(i, bands.length, rect);
      final gain = i < gains.length ? gains[i] : bands[i].gainDb;
      final y = _EqGraphGeometry.yForDb(gain, rect, minDb, maxDb);
      points.add(Offset(x, y));

      canvas.drawLine(
        Offset(x, rect.top),
        Offset(x, rect.bottom),
        Paint()
          ..color = gridColor.withValues(alpha: 0.55)
          ..strokeWidth = 1.0,
      );

      _drawText(
        canvas,
        bands[i].frequencyLabel,
        Offset(x, rect.bottom + 14),
        alignCenter: true,
        color: activeIndex == i
            ? curveStroke
            : labelColor.withValues(alpha: 0.8),
        fontSize: 10.5,
      );
    }

    if (points.length < 2) return;

    // 3. Smooth Catmull-Rom cubic Bezier path across frequency points
    final curvePath = _buildSmoothPath(points);

    // Subtle shaded acoustic response area towards 0 dB centerline
    final fillPath = Path.from(curvePath)
      ..lineTo(points.last.dx, zeroY)
      ..lineTo(points.first.dx, zeroY)
      ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, rect.top),
          Offset(0, rect.bottom),
          [
            curveFill,
            curveFill.withValues(alpha: 0.04),
            curveFill,
          ],
          const [0.0, 0.5, 1.0],
        ),
    );

    // Primary acoustic response curve stroke
    canvas.drawPath(
      curvePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = isConnected
            ? curveStroke
            : curveStroke.withValues(alpha: 0.45),
    );

    // 4. Interactive draggable frequency nodes
    for (var i = 0; i < points.length; i++) {
      final pt = points[i];
      final isActive = activeIndex == i;
      final radius = isActive ? (isDragging ? 7.0 : 6.2) : 4.6;

      if (isActive) {
        canvas.drawCircle(
          pt,
          radius + 5.5,
          Paint()..color = curveStroke.withValues(alpha: 0.14),
        );
      }

      canvas.drawCircle(pt, radius, Paint()..color = nodeFill);
      canvas.drawCircle(
        pt,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isActive ? 2.4 : 2.0
          ..color = isConnected
              ? curveStroke
              : curveStroke.withValues(alpha: 0.45),
      );
    }

    // 5. Floating live gain pill above active/dragged node
    if (activeIndex != null && activeIndex! < points.length) {
      final i = activeIndex!;
      final pt = points[i];
      final gain = i < gains.length ? gains[i] : bands[i].gainDb;
      final sign = gain > 0.04 ? '+' : '';
      final pillText = '${bands[i].frequencyLabel} · $sign${gain.toStringAsFixed(1)} dB';
      _drawValuePill(canvas, pillText, pt, rect);
    }
  }

  Path _buildSmoothPath(List<Offset> pts) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    const tension = 0.24;
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = i > 0 ? pts[i - 1] : pts[i];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = i + 2 < pts.length ? pts[i + 2] : p2;

      final cp1 = Offset(
        p1.dx + (p2.dx - p0.dx) * tension,
        p1.dy + (p2.dy - p0.dy) * tension,
      );
      final cp2 = Offset(
        p2.dx - (p3.dx - p1.dx) * tension,
        p2.dy - (p3.dy - p1.dy) * tension,
      );
      path.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, p2.dx, p2.dy);
    }
    return path;
  }

  void _drawValuePill(Canvas canvas, String text, Offset anchor, Rect bounds) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: StudioUiHelpers.canvasLabel(
          color: tooltipFg,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          monospace: true,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final pillW = tp.width + 14;
    final pillH = tp.height + 8;
    var left = anchor.dx - pillW / 2;
    left = left.clamp(bounds.left, bounds.right - pillW);
    var top = anchor.dy - pillH - 13;
    if (top < 4) {
      top = anchor.dy + 14;
    }

    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, pillW, pillH),
      const Radius.circular(6),
    );
    canvas.drawRRect(rrect, Paint()..color = tooltipBg);
    tp.paint(canvas, Offset(left + 7, top + 4));
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset pos, {
    required Color color,
    required double fontSize,
    bool alignRight = false,
    bool alignCenter = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: StudioUiHelpers.canvasLabel(
          color: color,
          fontSize: fontSize,
          fontWeight: FontWeight.w500,
          monospace: true,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    var dx = pos.dx;
    if (alignRight) dx -= tp.width;
    if (alignCenter) dx -= tp.width / 2;
    tp.paint(canvas, Offset(dx, pos.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _EqBezierCurvePainter oldDelegate) {
    return oldDelegate.bands != bands ||
        oldDelegate.gains != gains ||
        oldDelegate.activeIndex != activeIndex ||
        oldDelegate.isDragging != isDragging ||
        oldDelegate.isCustomMode != isCustomMode ||
        oldDelegate.isConnected != isConnected ||
        oldDelegate.curveStroke != curveStroke ||
        oldDelegate.gridColor != gridColor;
  }
}
