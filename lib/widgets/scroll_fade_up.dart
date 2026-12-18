import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

/// Scroll-triggered fade-up: animasi hanya saat elemen masuk viewport.
class ScrollFadeUp extends StatefulWidget {
  const ScrollFadeUp({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 450),
    this.offset = const Offset(0, 0.08),
    this.curve = Curves.easeOutCubic,
    this.visibleFraction = 0.1,
  });

  final Widget child;
  final Duration duration;
  final Offset offset;
  final Curve curve;
  final double visibleFraction;

  @override
  State<ScrollFadeUp> createState() => _ScrollFadeUpState();
}

class _ScrollFadeUpState extends State<ScrollFadeUp>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;
  late final Key _visibilityKey;
  bool _isVisible = false;

  @override
  void initState() {
    super.initState();
    _visibilityKey = UniqueKey();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    final curved = CurvedAnimation(parent: _controller, curve: widget.curve);
    _opacity = Tween<double>(begin: 0, end: 1).animate(curved);
    _slide = Tween<Offset>(begin: widget.offset, end: Offset.zero).animate(curved);
  }

  void _onVisibilityChanged(VisibilityInfo info) {
    if (_isVisible) return;
    if (info.visibleFraction > widget.visibleFraction) {
      _isVisible = true;
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: _onVisibilityChanged,
      child: FadeTransition(
        opacity: _opacity,
        child: SlideTransition(
          position: _slide,
          child: widget.child,
        ),
      ),
    );
  }
}
