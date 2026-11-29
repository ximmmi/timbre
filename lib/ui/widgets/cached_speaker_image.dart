import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/core.dart';
import '../utils/ui_helpers.dart';

/// Displays an official Edifier speaker product image loaded via [ImageCacheService],
/// with zero-flicker in-memory sync lookup, gapless playback (no black/placeholder flash
/// across rebuilds or finish swaps), and a colorway-aware studio vector fallback.
class CachedSpeakerImage extends StatefulWidget {
  const CachedSpeakerImage({
    super.key,
    required this.imageCache,
    this.imageUrl,
    this.finishHex,
    this.modelShortName,
    this.fit = BoxFit.contain,
    this.compact = false,
  });

  final ImageCacheService imageCache;
  final String? imageUrl;
  final String? finishHex;
  final String? modelShortName;
  final BoxFit fit;
  final bool compact;

  @override
  State<CachedSpeakerImage> createState() => _CachedSpeakerImageState();
}

class _CachedSpeakerImageState extends State<CachedSpeakerImage> {
  Uint8List? _bytes;
  String? _loadedUrl;

  @override
  void initState() {
    super.initState();
    _syncOrLoad();
  }

  @override
  void didUpdateWidget(covariant CachedSpeakerImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.imageCache != widget.imageCache) {
      _syncOrLoad();
    }
  }

  void _syncOrLoad() {
    final url = widget.imageUrl?.trim();
    if (url == null || url.isEmpty) {
      _bytes = null;
      _loadedUrl = null;
      return;
    }

    // Same URL already decoded — retain zero-flicker bytes.
    if (url == _loadedUrl && _bytes != null) {
      return;
    }

    final memoryHit = widget.imageCache.peekMemory(url);
    if (memoryHit != null) {
      _bytes = memoryHit;
      _loadedUrl = url;
      return;
    }

    final requestUrl = url;
    widget.imageCache.getImageBytes(requestUrl).then((data) {
      if (!mounted || widget.imageUrl?.trim() != requestUrl) return;
      setState(() {
        _bytes = data;
        _loadedUrl = data != null ? requestUrl : null;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final finishColor = StudioUiHelpers.parseHexColor(
      widget.finishHex,
      fallback: const Color(0xFF27272A),
    );
    final keyId = _bytes != null
        ? 'img:${_loadedUrl ?? widget.imageUrl}'
        : 'vec:${widget.modelShortName ?? 'edifier'}:${widget.finishHex ?? ''}';

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        return FadeTransition(opacity: animation, child: child);
      },
      child: _bytes != null
          ? Image.memory(
              _bytes!,
              key: ValueKey<String>(keyId),
              fit: widget.fit,
              filterQuality: FilterQuality.high,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => _buildFallback(context, finishColor, keyId),
            )
          : _buildFallback(context, finishColor, keyId),
    );
  }

  Widget _buildFallback(BuildContext context, Color finishColor, String keyId) {
    final isDark = ShadTheme.of(context).brightness == Brightness.dark;
    return RepaintBoundary(
      key: ValueKey<String>(keyId),
      child: CustomPaint(
        size: Size.infinite,
        painter: _StudioSpeakerPairPainter(
          cabinetColor: finishColor,
          isDark: isDark,
          compact: widget.compact,
        ),
      ),
    );
  }
}

/// Precision Dieter-Rams-inspired stereo monitor silhouette tinted to the exact
/// active hardware finish (Silk White / Satin Black / Autumn Wood / etc.).
class _StudioSpeakerPairPainter extends CustomPainter {
  const _StudioSpeakerPairPainter({
    required this.cabinetColor,
    required this.isDark,
    required this.compact,
  });

  final Color cabinetColor;
  final bool isDark;
  final bool compact;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final luminance = cabinetColor.computeLuminance();
    final isLightCabinet = luminance > 0.55;
    final cabinetStroke = isLightCabinet
        ? Colors.black.withValues(alpha: isDark ? 0.24 : 0.16)
        : Colors.white.withValues(alpha: isDark ? 0.18 : 0.12);

    if (compact) {
      final cabW = size.width * 0.56;
      final cabH = size.height * 0.78;
      final rect = Rect.fromCenter(
        center: Offset(size.width * 0.5, size.height * 0.5),
        width: cabW,
        height: cabH,
      );
      _drawSpeakerCabinet(
        canvas,
        rect,
        cabinetStroke: cabinetStroke,
        isLightCabinet: isLightCabinet,
        showLed: true,
        compact: true,
      );
      return;
    }

    final cabH = size.height * 0.74;
    final cabW = (cabH * 0.56).clamp(54.0, size.width * 0.34);
    final gap = cabW * 0.26;
    final centerX = size.width * 0.5;
    final bottomY = size.height * 0.87;
    final topY = bottomY - cabH;

    final shadowRect = Rect.fromCenter(
      center: Offset(centerX, bottomY + 5),
      width: cabW * 2 + gap * 1.4,
      height: 18,
    );
    canvas.drawOval(
      shadowRect,
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.45 : 0.14)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );

    final leftRect = Rect.fromLTWH(centerX - gap / 2 - cabW, topY, cabW, cabH);
    final rightRect = Rect.fromLTWH(centerX + gap / 2, topY, cabW, cabH);

    _drawIsolationStand(canvas, leftRect);
    _drawIsolationStand(canvas, rightRect);

    _drawSpeakerCabinet(
      canvas,
      leftRect,
      cabinetStroke: cabinetStroke,
      isLightCabinet: isLightCabinet,
      showLed: false,
      compact: false,
    );
    _drawSpeakerCabinet(
      canvas,
      rightRect,
      cabinetStroke: cabinetStroke,
      isLightCabinet: isLightCabinet,
      showLed: true,
      compact: false,
    );
  }

  void _drawIsolationStand(Canvas canvas, Rect cabRect) {
    final standRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        cabRect.left + cabRect.width * 0.08,
        cabRect.bottom - 2,
        cabRect.width * 0.84,
        7,
      ),
      const Radius.circular(3),
    );
    canvas.drawRRect(
      standRect,
      Paint()..color = isDark ? const Color(0xFF1F1F24) : const Color(0xFFD4D4D8),
    );
  }

  void _drawSpeakerCabinet(
    Canvas canvas,
    Rect rect, {
    required Color cabinetStroke,
    required bool isLightCabinet,
    required bool showLed,
    required bool compact,
  }) {
    final radius = Radius.circular(compact ? 4 : rect.width * 0.12);
    final rrect = RRect.fromRectAndRadius(rect, radius);

    final highlight = Color.lerp(cabinetColor, Colors.white, isLightCabinet ? 0.12 : 0.10)!;
    final shade = Color.lerp(cabinetColor, Colors.black, isLightCabinet ? 0.09 : 0.22)!;
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [highlight, cabinetColor, shade],
        ).createShader(rect),
    );

    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = compact ? 1.0 : 1.25
        ..color = cabinetStroke,
    );

    final baffle = RRect.fromRectAndRadius(
      rect.deflate(compact ? 2.2 : rect.width * 0.07),
      Radius.circular(compact ? 2.5 : rect.width * 0.08),
    );
    canvas.drawRRect(
      baffle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = compact ? 0.7 : 0.9
        ..color = isLightCabinet
            ? Colors.black.withValues(alpha: 0.08)
            : Colors.white.withValues(alpha: 0.07),
    );

    final tweeterCenter = Offset(rect.center.dx, rect.top + rect.height * 0.28);
    final tweeterRadius = rect.width * 0.16;
    canvas.drawCircle(
      tweeterCenter,
      tweeterRadius,
      Paint()..color = const Color(0xFF141417),
    );
    canvas.drawCircle(
      tweeterCenter,
      tweeterRadius * 0.56,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.3),
          colors: const [Color(0xFF52525B), Color(0xFF18181B)],
        ).createShader(Rect.fromCircle(center: tweeterCenter, radius: tweeterRadius * 0.56)),
    );
    if (!compact) {
      canvas.drawCircle(
        tweeterCenter,
        tweeterRadius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = Colors.white.withValues(alpha: 0.14),
      );
    }

    final wooferCenter = Offset(rect.center.dx, rect.top + rect.height * 0.67);
    final wooferRadius = rect.width * 0.31;
    canvas.drawCircle(
      wooferCenter,
      wooferRadius,
      Paint()..color = const Color(0xFF111114),
    );
    canvas.drawCircle(
      wooferCenter,
      wooferRadius * 0.80,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.25, -0.25),
          colors: const [Color(0xFF3F3F46), Color(0xFF1C1C21), Color(0xFF09090B)],
        ).createShader(Rect.fromCircle(center: wooferCenter, radius: wooferRadius * 0.80)),
    );
    canvas.drawCircle(
      wooferCenter,
      wooferRadius * 0.30,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          colors: const [Color(0xFF71717A), Color(0xFF27272A)],
        ).createShader(Rect.fromCircle(center: wooferCenter, radius: wooferRadius * 0.30)),
    );
    if (!compact) {
      canvas.drawCircle(
        wooferCenter,
        wooferRadius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = Colors.white.withValues(alpha: 0.13),
      );
    }

    if (showLed && !compact) {
      final ledCenter = Offset(rect.right - rect.width * 0.17, rect.bottom - rect.height * 0.08);
      canvas.drawCircle(
        ledCenter,
        2.3,
        Paint()..color = const Color(0xFF22C55E),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StudioSpeakerPairPainter oldDelegate) {
    return oldDelegate.cabinetColor != cabinetColor ||
        oldDelegate.isDark != isDark ||
        oldDelegate.compact != compact;
  }
}
