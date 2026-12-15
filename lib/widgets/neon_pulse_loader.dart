import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

/// Unique musical loading animation combining an orbiting neon gradient arc
/// with bouncing harmonic equalizer bars in the center.
class NeonPulseLoader extends StatefulWidget {
  final double size;
  final Color primaryColor;
  final Color secondaryColor;
  final double? progress; // real 0.0..1.0 when known
  final String? label;
  final String? sublabel;

  const NeonPulseLoader({
    this.size = 76,
    this.primaryColor = const Color(0xFFFF2E93),
    this.secondaryColor = const Color(0xFF7C4DFF),
    this.progress,
    this.label,
    this.sublabel,
    super.key,
  });

  @override
  State<NeonPulseLoader> createState() => _NeonPulseLoaderState();
}

class _NeonPulseLoaderState extends State<NeonPulseLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pct = widget.progress != null
        ? '${(widget.progress! * 100).round()}%'
        : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: widget.size,
          height: widget.size,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              return Stack(
                alignment: Alignment.center,
                children: [
                  // Soft outer aura
                  Container(
                    width: widget.size * 0.88,
                    height: widget.size * 0.88,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: widget.primaryColor.withValues(alpha: 0.25),
                          blurRadius: 22,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                  ),
                  // Orbiting neon dual-arc ring
                  CustomPaint(
                    size: Size(widget.size, widget.size),
                    painter: _OrbitRingPainter(
                      t: _controller.value,
                      primary: widget.primaryColor,
                      secondary: widget.secondaryColor,
                      progress: widget.progress,
                    ),
                  ),
                  // Center bouncing 5-bar harmonic equalizer
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: List.generate(5, (i) {
                      final phase =
                          _controller.value * 2 * math.pi + (i * 0.85);
                      final h =
                          widget.size * 0.14 +
                          widget.size * 0.24 * ((math.sin(phase) + 1) / 2);
                      return Container(
                        width: widget.size * 0.055,
                        height: h,
                        margin: EdgeInsets.symmetric(
                          horizontal: widget.size * 0.022,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          gradient: LinearGradient(
                            colors: [
                              widget.primaryColor,
                              widget.secondaryColor,
                            ],
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              );
            },
          ),
        ),
        if (widget.label != null || pct != null) ...[
          const SizedBox(height: 14),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.label != null)
                Text(
                  widget.label!,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              if (pct != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: widget.primaryColor.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: widget.primaryColor.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Text(
                    pct,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.amberAccent,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
        if (widget.sublabel != null) ...[
          const SizedBox(height: 5),
          Text(
            widget.sublabel!,
            style: const TextStyle(fontSize: 12, color: Colors.white60),
          ),
        ],
      ],
    );
  }
}

class _OrbitRingPainter extends CustomPainter {
  final double t;
  final Color primary;
  final Color secondary;
  final double? progress;

  _OrbitRingPainter({
    required this.t,
    required this.primary,
    required this.secondary,
    this.progress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 4;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..color = Colors.white.withValues(alpha: 0.1);
    canvas.drawCircle(center, radius, trackPaint);

    final sweepPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.5
      ..shader = SweepGradient(
        colors: [secondary, primary, Colors.amberAccent, secondary],
        transform: GradientRotation(t * 2 * math.pi),
      ).createShader(rect);

    if (progress != null && progress! > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * progress!.clamp(0.05, 1.0),
        false,
        sweepPaint,
      );
    } else {
      final startAngle = t * 2 * math.pi;
      canvas.drawArc(rect, startAngle, math.pi * 0.75, false, sweepPaint);
      canvas.drawArc(
        rect,
        startAngle + math.pi,
        math.pi * 0.55,
        false,
        sweepPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _OrbitRingPainter oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.progress != progress ||
      oldDelegate.primary != primary;
}

