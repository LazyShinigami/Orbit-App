import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/timer_theme.dart';

class TimerBackdrop extends StatelessWidget {
  const TimerBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = TimerPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: palette.dark
              ? const [Color(0xFF11121F), Color(0xFF0B0C14)]
              : const [Color(0xFFFCF7EE), Color(0xFFF1E9DC)],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -160,
            right: -110,
            child: _Glow(color: palette.lavender, size: 330, opacity: 0.10),
          ),
          Positioned(
            bottom: -190,
            left: -130,
            child: _Glow(color: palette.blue, size: 340, opacity: 0.09),
          ),
          Positioned(
            top: 280,
            left: -170,
            child: _Glow(color: palette.amber, size: 260, opacity: 0.06),
          ),
          child,
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color, required this.size, required this.opacity});

  final Color color;
  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              color.withValues(alpha: opacity),
              color.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
  }
}

/// A segmented circular gauge used by session cards and the detail screen.
class TimerRing extends StatelessWidget {
  const TimerRing({
    super.key,
    required this.progress,
    required this.color,
    required this.trackColor,
    this.size = 76,
    this.stroke = 5,
    this.segments = 48,
    this.child,
  });

  final double progress;
  final Color color;
  final Color trackColor;
  final double size;
  final double stroke;
  final int segments;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _RingPainter(
              progress: progress.clamp(0.0, 1.0),
              color: color,
              track: trackColor,
              stroke: stroke,
              segments: segments,
            ),
          ),
          ?child,
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.color,
    required this.track,
    required this.stroke,
    required this.segments,
  });

  final double progress;
  final Color color;
  final Color track;
  final double stroke;
  final int segments;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke + 4
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: 0.18)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * progress, false, glow);

    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);

    final active = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * progress, false, active);

    // Tick marks add the segmented, mechanical feel without hiding progress.
    final tickCount = segments.clamp(12, 72);
    final tickPaint = Paint()
      ..strokeWidth = 1.2
      ..color = track.withValues(alpha: 0.55);
    for (var i = 0; i < tickCount; i++) {
      if (i / tickCount <= progress) continue;
      final angle = -math.pi / 2 + (math.pi * 2 * i / tickCount);
      final inner =
          center + Offset(math.cos(angle), math.sin(angle)) * (radius - 2);
      final outer =
          center + Offset(math.cos(angle), math.sin(angle)) * (radius + 2);
      canvas.drawLine(inner, outer, tickPaint);
    }
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.track != track ||
      oldDelegate.segments != segments;
}

class TimerSurface extends StatelessWidget {
  const TimerSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.accent,
    this.radius = 22,
    this.onTap,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color? accent;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = TimerPalette.of(context);
    final base = palette.dark ? palette.raised : palette.surface;
    final border = accent?.withValues(alpha: 0.22) ?? palette.line;
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            base,
            Color.alphaBlend(
              (accent ?? palette.lavender).withValues(
                alpha: palette.dark ? 0.07 : 0.05,
              ),
              base,
            ),
          ],
        ),
        border: Border.all(color: border),
        boxShadow: palette.dark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ]
            : [
                BoxShadow(
                  color: const Color(0xFF8A7A5D).withValues(alpha: 0.10),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
      ),
      child: child,
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: content,
      ),
    );
  }
}

class TimerPill extends StatelessWidget {
  const TimerPill({
    super.key,
    required this.label,
    this.color,
    this.icon,
    this.filled = false,
    this.onTap,
    this.selected = false,
  });

  final String label;
  final Color? color;
  final IconData? icon;
  final bool filled;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final palette = TimerPalette.of(context);
    final accent = color ?? palette.lavender;
    final background = filled
        ? accent.withValues(alpha: palette.dark ? 0.22 : 0.16)
        : selected
        ? accent.withValues(alpha: palette.dark ? 0.22 : 0.16)
        : (palette.dark ? palette.surface : palette.surface);
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(
          color: selected ? accent.withValues(alpha: 0.6) : palette.line,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: accent),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: TextStyle(
              color: selected ? accent : palette.ink,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.1,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return child;
    return GestureDetector(onTap: onTap, child: child);
  }
}

class TimerSectionLabel extends StatelessWidget {
  const TimerSectionLabel(this.label, {super.key, this.trailing});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = TimerPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 11),
      child: Row(
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              color: palette.muted,
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.6,
            ),
          ),
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}
