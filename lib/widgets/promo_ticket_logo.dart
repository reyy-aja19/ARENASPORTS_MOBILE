import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

/// Logo tiket diskon ArenaSports (tiket hijau dengan simbol % dan garis putus-putus).
class PromoTicketLogo extends StatelessWidget {
  const PromoTicketLogo({
    super.key,
    this.size = 48,
    this.color = AppColors.primary,
    this.rotate = true,
  });

  final double size;
  final Color color;
  final bool rotate;

  @override
  Widget build(BuildContext context) {
    final ticket = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _PromoTicketPainter(color)),
    );
    if (!rotate) return ticket;
    return Transform.rotate(angle: -0.16, child: ticket);
  }
}

class _PromoTicketPainter extends CustomPainter {
  const _PromoTicketPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.04, h * 0.18, w * 0.92, h * 0.64),
      Radius.circular(w * 0.10),
    );

    final notchRadius = w * 0.075;
    final notchY = h * 0.5;
    final notches = Path()
      ..addOval(
        Rect.fromCircle(
          center: Offset(w * 0.04, notchY),
          radius: notchRadius,
        ),
      )
      ..addOval(
        Rect.fromCircle(
          center: Offset(w * 0.96, notchY),
          radius: notchRadius,
        ),
      );

    final ticketPath = Path.combine(
      PathOperation.difference,
      Path()..addRRect(body),
      notches,
    );

    final gradient = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [color, Color.lerp(color, AppColors.darkGreen, 0.75)!],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(ticketPath, gradient);

    // Garis perforasi putus-putus.
    final dashPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.85)
      ..strokeWidth = math.max(1, w * 0.028)
      ..strokeCap = StrokeCap.round;
    final dashX = w * 0.34;
    final segment = h * 0.055;
    final gap = h * 0.04;
    var y = h * 0.26;
    final dashBottom = h * 0.74;
    while (y < dashBottom) {
      canvas.drawLine(
        Offset(dashX, y),
        Offset(dashX, math.min(y + segment, dashBottom)),
        dashPaint,
      );
      y += segment + gap;
    }

    // Simbol %.
    final painter = TextPainter(
      text: TextSpan(
        text: '%',
        style: TextStyle(
          color: Colors.white,
          fontSize: w * 0.30,
          fontWeight: FontWeight.w800,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset(
        w * 0.56 - painter.width / 2,
        h * 0.5 - painter.height / 2,
      ),
    );
  }

  @override
  bool shouldRepaint(covariant _PromoTicketPainter oldDelegate) =>
      oldDelegate.color != color;
}
