import 'package:marquee/marquee.dart';
import 'package:material_ui/material_ui.dart';

/// Displays crisp static single-line text when the content fits the available width,
/// and smoothly scrolls with [Marquee] only when the text overflows.
class SmartMarqueeText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final double velocity;
  final double blankSpace;

  const SmartMarqueeText({
    required this.text,
    required this.style,
    this.velocity = 34.0,
    this.blankSpace = 48.0,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          maxLines: 1,
          textDirection: Directionality.of(ctx),
        )..layout(maxWidth: double.infinity);

        final maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(ctx).width;

        if (painter.width <= maxWidth - 2) {
          return Align(
            alignment: Alignment.centerLeft,
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          );
        }

        return Marquee(
          text: text,
          style: style,
          velocity: velocity,
          blankSpace: blankSpace,
          pauseAfterRound: const Duration(seconds: 1),
          startPadding: 6.0,
        );
      },
    );
  }
}

