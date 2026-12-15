import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/wallet_theme.dart';

class WalletBackdrop extends StatelessWidget {
  const WalletBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = WalletPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: palette.dark
              ? const [Color(0xFF101321), Color(0xFF080A11)]
              : const [Color(0xFFFBF6ED), Color(0xFFF2EBDE)],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -180,
            right: -120,
            child: _Glow(color: palette.indigo, size: 340, opacity: 0.10),
          ),
          Positioned(
            bottom: -220,
            left: -140,
            child: _Glow(color: palette.sage, size: 360, opacity: 0.06),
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
  Widget build(BuildContext context) => IgnorePointer(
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

class WalletSurface extends StatelessWidget {
  const WalletSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.accent,
    this.radius = 20,
    this.onTap,
    this.highlight = false,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color? accent;
  final double radius;
  final VoidCallback? onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final palette = WalletPalette.of(context);
    final base = highlight
        ? Color.alphaBlend(
            (accent ?? palette.indigo).withValues(
              alpha: palette.dark ? 0.18 : 0.12,
            ),
            palette.surface,
          )
        : palette.surface;
    final border = accent?.withValues(alpha: 0.20) ?? palette.line;
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: base,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border),
        boxShadow: palette.dark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF8A7A5D).withValues(alpha: 0.08),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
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

class WalletSectionLabel extends StatelessWidget {
  const WalletSectionLabel(
    this.label, {
    super.key,
    this.trailing,
    this.top = 20,
  });

  final String label;
  final Widget? trailing;
  final double top;

  @override
  Widget build(BuildContext context) {
    final palette = WalletPalette.of(context);
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: 10),
      child: Row(
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              color: palette.muted,
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.7,
            ),
          ),
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}

class WalletPill extends StatelessWidget {
  const WalletPill({
    super.key,
    required this.label,
    this.color,
    this.selected = false,
    this.icon,
    this.onTap,
    this.filled = false,
  });

  final String label;
  final Color? color;
  final bool selected;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final palette = WalletPalette.of(context);
    final accent = color ?? palette.indigo;
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: selected || filled
            ? accent.withValues(alpha: palette.dark ? 0.20 : 0.14)
            : palette.surface,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(
          color: selected ? accent.withValues(alpha: 0.6) : palette.line,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: accent),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              color: selected ? accent : palette.ink,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return child;
    return GestureDetector(onTap: onTap, child: child);
  }
}

class WalletBar extends StatelessWidget {
  const WalletBar({
    super.key,
    required this.progress,
    required this.color,
    this.height = 7,
    this.track,
  });

  final double progress;
  final Color color;
  final double height;
  final Color? track;

  @override
  Widget build(BuildContext context) {
    final palette = WalletPalette.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: Stack(
        children: [
          Container(
            height: height,
            color: track ?? palette.line.withValues(alpha: 0.7),
          ),
          FractionallySizedBox(
            widthFactor: progress.clamp(0.0, 1.0),
            child: Container(
              height: height,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    color,
                    Color.alphaBlend(
                      Colors.white.withValues(alpha: 0.18),
                      color,
                    ),
                  ],
                ),
                borderRadius: BorderRadius.circular(height),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class WalletRing extends StatelessWidget {
  const WalletRing({
    super.key,
    required this.progress,
    required this.color,
    required this.size,
    this.stroke = 8,
    this.child,
  });

  final double progress;
  final Color color;
  final double size;
  final double stroke;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final palette = WalletPalette.of(context);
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
              track: palette.line,
              stroke: stroke,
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
  });

  final double progress;
  final Color color;
  final Color track;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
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
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.color != color || old.track != track;
}

/// Paired income/expense columns used by the trend card.
class WalletTrendChart extends StatelessWidget {
  const WalletTrendChart({
    super.key,
    required this.expenses,
    required this.incomes,
    required this.labels,
    this.height = 120,
  });

  final List<int> expenses;
  final List<int> incomes;
  final List<String> labels;
  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = WalletPalette.of(context);
    final maxValue = [...expenses, ...incomes, 1].reduce(math.max);
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var index = 0; index < expenses.length; index++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    SizedBox(
                      height: height - 22,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _bar(
                            expenses[index],
                            maxValue,
                            palette.coral,
                            height - 22,
                          ),
                          const SizedBox(width: 3),
                          _bar(
                            incomes[index],
                            maxValue,
                            palette.sage,
                            height - 22,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      labels[index],
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 8.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _bar(int value, int maxValue, Color color, double maxHeight) {
    final fraction = maxValue == 0 ? 0.0 : value / maxValue;
    return Container(
      width: 7,
      height: math.max(2, maxHeight * fraction),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }
}

class WalletStat extends StatelessWidget {
  const WalletStat({
    super.key,
    required this.label,
    required this.value,
    this.accent,
    this.icon,
    this.caption,
  });

  final String label;
  final String value;
  final Color? accent;
  final IconData? icon;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final palette = WalletPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13, color: accent ?? palette.muted),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 8.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: accent ?? palette.ink,
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (caption != null) ...[
          const SizedBox(height: 2),
          Text(
            caption!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: palette.muted, fontSize: 9.5),
          ),
        ],
      ],
    );
  }
}
