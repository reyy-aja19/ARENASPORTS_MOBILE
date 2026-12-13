import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Pull-to-refresh kustom ArenaSports.
///
/// Menampilkan bola di tengah, panah melingkar dengan ekor memudar,
/// shuttlecock badminton di kiri bawah, busur tipis di belakang, serta teks
/// status:
/// - "Tarik untuk muat ulang"
/// - "Lepaskan untuk menyegarkan"
/// - "Memperbarui venue..."
class ArenaRefreshIndicator extends StatefulWidget {
  const ArenaRefreshIndicator({
    super.key,
    required this.child,
    required this.onRefresh,
    this.notificationPredicate = defaultScrollNotificationPredicate,
  });

  final Widget child;
  final Future<void> Function() onRefresh;
  final ScrollNotificationPredicate notificationPredicate;

  @override
  State<ArenaRefreshIndicator> createState() => _ArenaRefreshIndicatorState();
}

enum _RefreshPhase { idle, pulling, armed, refreshing }

class _ArenaRefreshIndicatorState extends State<ArenaRefreshIndicator>
    with TickerProviderStateMixin {
  static const Color _emerald = Color(0xFF0E6B38);

  static const double _maxPull = 150;
  static const double _triggerPull = 84;
  static const double _refreshHold = 112;

  final ValueNotifier<double> _pull = ValueNotifier<double>(0);

  late final AnimationController _settle;
  late final AnimationController _orbit;
  late final AnimationController _spin;

  Animation<double>? _settleTween;
  bool _refreshing = false;
  bool _animating = false;
  bool _nativeOverscroll = false;

  @override
  void initState() {
    super.initState();
    _settle = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    )..addListener(() {
        final tween = _settleTween;
        if (tween != null) {
          _pull.value = tween.value.clamp(0.0, _maxPull);
        }
      });
    _orbit = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    _spin = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void dispose() {
    _settle.dispose();
    _orbit.dispose();
    _spin.dispose();
    _pull.dispose();
    super.dispose();
  }

  _RefreshPhase get _phase {
    if (_refreshing) return _RefreshPhase.refreshing;
    if (_pull.value >= _triggerPull) return _RefreshPhase.armed;
    if (_pull.value > 0) return _RefreshPhase.pulling;
    return _RefreshPhase.idle;
  }

  String get _statusText {
    switch (_phase) {
      case _RefreshPhase.pulling:
        return 'Tarik untuk muat ulang';
      case _RefreshPhase.armed:
        return 'Lepaskan untuk menyegarkan';
      case _RefreshPhase.refreshing:
        return 'Memperbarui venue...';
      case _RefreshPhase.idle:
        return '';
    }
  }

  bool _handleNotification(ScrollNotification notification) {
    if (!widget.notificationPredicate(notification)) return false;
    if (notification.metrics.axis != Axis.vertical) return false;
    if (_refreshing || _animating) return false;

    if (notification is ScrollStartNotification) {
      _nativeOverscroll = false;
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      final metrics = notification.metrics;
      final overscroll = metrics.minScrollExtent - metrics.pixels;
      if (overscroll > 0) {
        _nativeOverscroll = true;
        _setPull(overscroll);
      }
      return false;
    }

    if (notification is OverscrollNotification) {
      // Abaikan bila physics sudah menggeser konten (iOS bounce) agar tidak dobel.
      if (_nativeOverscroll) return false;
      final overscroll = -notification.overscroll;
      if (overscroll > 0 && notification.metrics.extentBefore <= 0.5) {
        _setPull(_pull.value + overscroll * 0.58);
      }
      return false;
    }

    if (notification is ScrollEndNotification) {
      _handleRelease();
    }
    return false;
  }

  void _setPull(double value) {
    if (value <= 0) return;
    final next = value.clamp(0.0, _maxPull);
    if ((next - _pull.value).abs() < 0.3) return;
    _pull.value = next;
    if (!_orbit.isAnimating) _orbit.repeat();
  }

  void _handleRelease() {
    if (_refreshing || _animating) return;
    if (_pull.value >= _triggerPull) {
      _startRefresh();
    } else {
      _animatePullTo(
        0,
        curve: Curves.elasticOut,
        duration: const Duration(milliseconds: 480),
        onDone: () {
          if (!_refreshing) _orbit.stop();
        },
      );
    }
  }

  void _animatePullTo(
    double target, {
    Curve curve = Curves.easeOutCubic,
    Duration duration = const Duration(milliseconds: 240),
    VoidCallback? onDone,
  }) {
    _animating = true;
    _settle.duration = duration;
    _settleTween = Tween<double>(begin: _pull.value, end: target).animate(
      CurvedAnimation(parent: _settle, curve: curve),
    );
    _settle.forward(from: 0).whenComplete(() {
      _animating = false;
      _settleTween = null;
      onDone?.call();
    });
  }

  Future<void> _startRefresh() async {
    setState(() => _refreshing = true);
    _orbit.repeat();
    _spin.repeat();
    _animatePullTo(
      _refreshHold,
      curve: Curves.easeOutBack,
      duration: const Duration(milliseconds: 300),
    );

    final stopwatch = Stopwatch()..start();
    try {
      await widget.onRefresh();
    } catch (_) {
      // Error ditangani oleh layar pemanggil (snackbar/state sendiri).
    }
    final remaining = 650 - stopwatch.elapsedMilliseconds;
    if (remaining > 0) {
      await Future<void>.delayed(Duration(milliseconds: remaining));
    }
    if (!mounted) return;

    _spin.stop();
    setState(() => _refreshing = false);
    _animatePullTo(
      0,
      curve: Curves.elasticOut,
      duration: const Duration(milliseconds: 620),
      onDone: () => _orbit.stop(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _handleNotification,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ValueListenableBuilder<double>(
            valueListenable: _pull,
            builder: (context, pull, child) {
              final shift = (pull * 1.2).clamp(0.0, 176.0);
              return Transform.translate(
                offset: Offset(0, shift),
                child: child,
              );
            },
            child: widget.child,
          ),
          Positioned(
            top: 10,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: ValueListenableBuilder<double>(
                valueListenable: _pull,
                builder: (context, pull, _) {
                  return AnimatedBuilder(
                    animation: Listenable.merge([_orbit, _spin]),
                    builder: (context, _) => _buildIndicator(pull),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIndicator(double pull) {
    final progress = (pull / _triggerPull).clamp(0.0, 1.0);
    final visible = (pull / 30).clamp(0.0, 1.0);
    final pulse = _refreshing
        ? 0.5 + 0.5 * math.sin(_spin.value * math.pi * 2)
        : 0.0;

    final rotation = _refreshing
        ? _spin.value * math.pi * 2
        : _orbit.value * math.pi * 2;
    final sweep = (0.30 + 0.70 * progress).clamp(0.30, 1.0);

    return Opacity(
      opacity: visible,
      child: Transform.scale(
        scale: 0.9 + 0.1 * progress + (_refreshing ? 0.02 * pulse : 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 66,
              height: 66,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: const Size(66, 66),
                    painter: _ArenaTrailPainter(
                      color: _emerald,
                      progress: progress,
                    ),
                  ),
                  Transform.rotate(
                    angle: rotation,
                    child: CustomPaint(
                      size: const Size(66, 66),
                      painter: _ArenaArrowPainter(
                        color: _emerald,
                        sweep: sweep,
                        glow: _refreshing ? 0.6 + 0.4 * pulse : progress,
                      ),
                    ),
                  ),
                  const CustomPaint(
                    size: Size(31, 31),
                    painter: _SoccerBallPainter(),
                  ),
                  Positioned(
                    left: -1,
                    bottom: 2,
                    child: Transform.rotate(
                      angle: -math.pi / 4,
                      child: CustomPaint(
                        size: const Size(22, 22),
                        painter: _ShuttlecockPainter(color: _emerald),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 7),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, -0.15),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: Text(
                _statusText,
                key: ValueKey<String>(_statusText),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.1,
                  color: _emerald,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Busur tipis di belakang bola (lingkaran samar + dua busur aksen).
class _ArenaTrailPainter extends CustomPainter {
  const _ArenaTrailPainter({required this.color, required this.progress});

  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final minor = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: 0.10 + 0.10 * progress);

    // Lingkaran samar yang melingkari bola.
    minor
      ..strokeWidth = 1.0
      ..color = color.withValues(alpha: 0.12 + 0.08 * progress);
    canvas.drawCircle(center, size.width * 0.5 - 5.5, minor);

    // Busur aksen kiri & kanan di luar panah utama.
    minor
      ..strokeWidth = 1.7
      ..color = color.withValues(alpha: 0.22 + 0.16 * progress);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: size.width * 0.5 - 2.5),
      math.pi * 0.80,
      math.pi * 0.36,
      false,
      minor,
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: size.width * 0.5 - 2.5),
      math.pi * 1.62,
      math.pi * 0.32,
      false,
      minor,
    );
  }

  @override
  bool shouldRepaint(covariant _ArenaTrailPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}

/// Panah melingkar dengan ekor memudar dan ujung panah.
class _ArenaArrowPainter extends CustomPainter {
  const _ArenaArrowPainter({
    required this.color,
    required this.sweep,
    required this.glow,
  });

  final Color color;
  final double sweep;
  final double glow;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width * 0.5 - 6.5;
    final rect = Rect.fromCircle(center: center, radius: radius);

    const start = math.pi * 0.78;
    final totalSweep = math.pi * 1.02;
    final sweepAngle = totalSweep * sweep;
    final end = start + sweepAngle;

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8 + 0.5 * glow
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: start,
        endAngle: end,
        colors: [
          color.withValues(alpha: 0.0),
          color.withValues(alpha: 0.55),
          color,
          color,
        ],
        stops: const [0.0, 0.12, 0.32, 1.0],
      ).createShader(rect);
    canvas.drawArc(rect, start, sweepAngle, false, paint);

    final tip = center +
        Offset(math.cos(end), math.sin(end)) * radius;
    final tangent = end + math.pi / 2;
    final back = tangent + math.pi;
    final head = 5.2;

    final arrow = Path()
      ..moveTo(
        tip.dx + math.cos(tangent) * head,
        tip.dy + math.sin(tangent) * head,
      )
      ..lineTo(
        tip.dx + math.cos(back + 0.68) * head,
        tip.dy + math.sin(back + 0.68) * head,
      )
      ..lineTo(
        tip.dx + math.cos(back - 0.68) * head,
        tip.dy + math.sin(back - 0.68) * head,
      )
      ..close();

    canvas.drawPath(
      arrow,
      Paint()..color = color.withValues(alpha: 1.0),
    );
  }

  @override
  bool shouldRepaint(covariant _ArenaArrowPainter oldDelegate) {
    return oldDelegate.sweep != sweep ||
        oldDelegate.glow != glow ||
        oldDelegate.color != color;
  }
}

/// Bola sepak/futsal dengan panel pentagon.
class _SoccerBallPainter extends CustomPainter {
  const _SoccerBallPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width * 0.5;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final base = Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.35, -0.4),
        radius: 1.0,
        colors: [
          Color(0xFF54B985),
          Color(0xFF278054),
          Color(0xFF115C37),
        ],
        stops: [0.0, 0.5, 1.0],
      ).createShader(rect);
    canvas.drawCircle(center, radius, base);

    canvas.save();
    canvas.clipPath(Path()..addOval(rect));

    final patch = Paint()..color = const Color(0xFFF7FCF9);
    final patchEdge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = const Color(0xFF0E5A35).withValues(alpha: 0.75);

    final centerPatchRadius = radius * 0.29;

    // Pentagon tengah.
    _pentagon(
      canvas,
      center,
      centerPatchRadius,
      -math.pi / 2 + math.pi / 5,
      patch,
      patchEdge,
    );

    // Lima pentagon di sekelilingnya, ujungnya mengarah ke tengah.
    final outerPatchRadius = radius * 0.245;
    final distance = radius * 0.80;
    for (var i = 0; i < 5; i++) {
      final angle = -math.pi / 2 + i * 2 * math.pi / 5;
      final direction = Offset(math.cos(angle), math.sin(angle));
      final patchCenter = center + direction * distance;

      // Jahitan dari panel tengah menuju panel luar.
      canvas.drawLine(
        center + direction * (centerPatchRadius * 0.9),
        center + direction * (distance - outerPatchRadius * 0.7),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFF0B4D2C).withValues(alpha: 0.65),
      );

      _pentagon(
        canvas,
        patchCenter,
        outerPatchRadius,
        angle + math.pi,
        patch,
        patchEdge,
      );
    }

    canvas.restore();

    // Garis tepi bola.
    canvas.drawCircle(
      center,
      radius - 0.55,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = const Color(0xFF0B4F2D).withValues(alpha: 0.60),
    );
  }

  void _pentagon(
    Canvas canvas,
    Offset center,
    double radius,
    double rotation,
    Paint fill,
    Paint edge,
  ) {
    final path = Path();
    for (var i = 0; i < 5; i++) {
      final angle = rotation + i * 2 * math.pi / 5;
      final point = center + Offset(math.cos(angle), math.sin(angle)) * radius;
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    canvas.drawPath(path, fill);
    canvas.drawPath(path, edge);
  }

  @override
  bool shouldRepaint(covariant _SoccerBallPainter oldDelegate) => false;
}

/// Ikon shuttlecock badminton (bulu putih bergaris hijau).
class _ShuttlecockPainter extends CustomPainter {
  const _ShuttlecockPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, w * 0.075)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final white = Paint()..color = Colors.white;

    // Kerucut bulu.
    final skirt = Path()
      ..moveTo(w * 0.30, h * 0.58)
      ..quadraticBezierTo(w * 0.36, h * 0.20, w * 0.50, h * 0.07)
      ..quadraticBezierTo(w * 0.64, h * 0.20, w * 0.70, h * 0.58)
      ..lineTo(w * 0.58, h * 0.63)
      ..lineTo(w * 0.42, h * 0.63)
      ..close();
    canvas.drawPath(skirt, white);
    canvas.drawPath(skirt, line);

    // Garis-garis bulu.
    canvas.drawLine(Offset(w * 0.50, h * 0.10), Offset(w * 0.50, h * 0.61), line);
    canvas.drawLine(Offset(w * 0.37, h * 0.43), Offset(w * 0.63, h * 0.43), line);
    canvas.drawLine(Offset(w * 0.34, h * 0.53), Offset(w * 0.66, h * 0.53), line);

    // Gagang / cork.
    canvas.drawCircle(Offset(w * 0.50, h * 0.79), w * 0.135, white);
    canvas.drawCircle(Offset(w * 0.50, h * 0.79), w * 0.135, line);
  }

  @override
  bool shouldRepaint(covariant _ShuttlecockPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
