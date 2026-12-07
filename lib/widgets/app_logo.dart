import 'dart:ui' show PathMetric, PathMetrics;

import 'package:material_ui/material_ui.dart';

import '../core/constants/app_colors.dart';
import '../l10n/l10n.dart';

/// The RaahSetu mark: a winding rural road drawn inside a rounded tile.
class RaahSetuMark extends StatelessWidget {
  const RaahSetuMark({super.key, this.size = 56, this.onDark = false});

  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: onDark ? Colors.white : AppColors.primary,
        borderRadius: BorderRadius.circular(size * 0.28),
        boxShadow: onDark
            ? null
            : const <BoxShadow>[
                BoxShadow(
                  color: AppColors.shadow,
                  blurRadius: 18,
                  offset: Offset(0, 8),
                ),
              ],
      ),
      child: CustomPaint(
        painter: _RoadMarkPainter(
          roadColor: onDark ? AppColors.primary : Colors.white,
          accentColor: onDark ? AppColors.secondary : AppColors.logoMint,
        ),
      ),
    );
  }
}

class _RoadMarkPainter extends CustomPainter {
  _RoadMarkPainter({required this.roadColor, required this.accentColor});

  final Color roadColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Path road = Path()
      ..moveTo(w * 0.26, h * 0.82)
      ..cubicTo(w * 0.72, h * 0.70, w * 0.20, h * 0.46, w * 0.50, h * 0.34)
      ..cubicTo(w * 0.72, h * 0.25, w * 0.68, h * 0.20, w * 0.78, h * 0.16);

    final Paint roadPaint = Paint()
      ..color = roadColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.105
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(road, roadPaint);

    final Paint dashPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.022
      ..strokeCap = StrokeCap.round;

    final PathMetrics metrics = road.computeMetrics();
    for (final PathMetric metric in metrics) {
      double distance = metric.length * 0.12;
      while (distance < metric.length * 0.82) {
        final Path dash = metric.extractPath(
          distance,
          distance + metric.length * 0.07,
        );
        canvas.drawPath(dash, dashPaint);
        distance += metric.length * 0.17;
      }
    }

    final Paint nodePaint = Paint()..color = accentColor;
    canvas.drawCircle(Offset(w * 0.26, h * 0.82), w * 0.052, nodePaint);
    canvas.drawCircle(Offset(w * 0.78, h * 0.16), w * 0.052, nodePaint);
    canvas.drawCircle(
      Offset(w * 0.50, h * 0.34),
      w * 0.034,
      Paint()..color = roadColor,
    );
  }

  @override
  bool shouldRepaint(covariant _RoadMarkPainter oldDelegate) =>
      oldDelegate.roadColor != roadColor ||
      oldDelegate.accentColor != accentColor;
}

class RaahSetuWordmark extends StatelessWidget {
  const RaahSetuWordmark({
    super.key,
    this.onDark = false,
    this.fontSize = 24,
    this.showTagline = false,
  });

  final bool onDark;
  final double fontSize;
  final bool showTagline;

  @override
  Widget build(BuildContext context) {
    final Color first = onDark ? Colors.white : AppColors.primary;
    final Color second = onDark ? AppColors.logoMint : AppColors.secondary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text.rich(
          TextSpan(
            children: <InlineSpan>[
              TextSpan(
                text: 'Raah',
                style: TextStyle(color: first),
              ),
              TextSpan(
                text: 'Setu',
                style: TextStyle(color: second),
              ),
            ],
          ),
          style: TextStyle(
            fontFamily: 'Manrope',
            fontSize: fontSize,
            height: 1.05,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.8,
          ),
        ),
        if (showTagline) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            context.l10n.appTagline,
            style: TextStyle(
              fontFamily: 'Manrope',
              fontSize: fontSize * 0.42,
              height: 1.3,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.1,
              color: onDark
                  ? Colors.white.withValues(alpha: 0.78)
                  : AppColors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}

class RaahSetuLockup extends StatelessWidget {
  const RaahSetuLockup({
    super.key,
    this.size = 42,
    this.onDark = false,
    this.showTagline = false,
  });

  final double size;
  final bool onDark;
  final bool showTagline;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        RaahSetuMark(size: size, onDark: onDark),
        const SizedBox(width: 12),
        RaahSetuWordmark(
          onDark: onDark,
          fontSize: size * 0.55,
          showTagline: showTagline,
        ),
      ],
    );
  }
}
