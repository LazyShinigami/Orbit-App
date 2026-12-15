import 'package:flutter/material.dart';

class OrbitVaultIcon extends StatelessWidget {
  const OrbitVaultIcon({super.key, this.size = 40, this.color = Colors.white});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _OrbitVaultIconPainter(color),
  );
}

class _OrbitVaultIconPainter extends CustomPainter {
  const _OrbitVaultIconPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide;
    final center = Offset(size.width / 2, size.height / 2);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = scale * .065
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final shield = Path()
      ..moveTo(center.dx, size.height * .08)
      ..cubicTo(
        size.width * .72,
        size.height * .2,
        size.width * .84,
        size.height * .2,
        size.width * .82,
        size.height * .4,
      )
      ..cubicTo(
        size.width * .8,
        size.height * .68,
        size.width * .66,
        size.height * .84,
        center.dx,
        size.height * .93,
      )
      ..cubicTo(
        size.width * .34,
        size.height * .84,
        size.width * .2,
        size.height * .68,
        size.width * .18,
        size.height * .4,
      )
      ..cubicTo(
        size.width * .16,
        size.height * .2,
        size.width * .28,
        size.height * .2,
        center.dx,
        size.height * .08,
      );
    canvas.drawPath(shield, paint);

    final orbitRect = Rect.fromCenter(
      center: Offset(center.dx, size.height * .51),
      width: scale * .43,
      height: scale * .43,
    );
    canvas.drawArc(orbitRect, -.75, 4.9, false, paint);

    final keyhole = Path()
      ..moveTo(center.dx, size.height * .4)
      ..cubicTo(
        center.dx - scale * .07,
        size.height * .4,
        center.dx - scale * .1,
        size.height * .47,
        center.dx - scale * .06,
        size.height * .52,
      )
      ..lineTo(center.dx - scale * .06, size.height * .67)
      ..moveTo(center.dx, size.height * .52)
      ..lineTo(center.dx, size.height * .67)
      ..moveTo(center.dx + scale * .06, size.height * .52)
      ..lineTo(center.dx + scale * .06, size.height * .67);
    canvas.drawPath(keyhole, paint);
  }

  @override
  bool shouldRepaint(covariant _OrbitVaultIconPainter oldDelegate) =>
      oldDelegate.color != color;
}
