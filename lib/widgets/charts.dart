import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/constants/app_colors.dart';

class ChartDatum {
  const ChartDatum({required this.label, required this.value});

  final String label;
  final double value;
}

class EarningsBarChart extends StatelessWidget {
  const EarningsBarChart({
    super.key,
    required this.data,
    this.height = 170,
    this.highlightIndex = -1,
    this.color = AppColors.primary,
    this.valuePrefix = '₹',
  });

  final List<ChartDatum> data;
  final double height;
  final int highlightIndex;
  final Color color;
  final String valuePrefix;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _BarChartPainter(
          data: data,
          highlightIndex: highlightIndex,
          color: color,
          valuePrefix: valuePrefix,
        ),
      ),
    );
  }
}

class _BarChartPainter extends CustomPainter {
  _BarChartPainter({
    required this.data,
    required this.highlightIndex,
    required this.color,
    required this.valuePrefix,
  });

  final List<ChartDatum> data;
  final int highlightIndex;
  final Color color;
  final String valuePrefix;

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;
    const double left = 2;
    const double right = 2;
    const double top = 24;
    const double bottom = 26;
    final Rect plot = Rect.fromLTRB(
      left,
      top,
      size.width - right,
      size.height - bottom,
    );
    final double maxValue = data
        .map((ChartDatum item) => item.value)
        .reduce(math.max);
    final double safeMax = maxValue <= 0 ? 1 : maxValue * 1.2;

    final Paint grid = Paint()
      ..color = AppColors.border.withValues(alpha: 0.75)
      ..strokeWidth = 1;
    for (int i = 0; i <= 3; i++) {
      final double y = plot.top + plot.height * i / 3;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
    }

    final double slot = plot.width / data.length;
    final double barWidth = math.min(30, slot * 0.46);

    for (int i = 0; i < data.length; i++) {
      final ChartDatum item = data[i];
      final double fraction = item.value / safeMax;
      final double barHeight = math.max(3, plot.height * fraction);
      final double centerX = plot.left + slot * i + slot / 2;
      final Rect barRect = Rect.fromLTWH(
        centerX - barWidth / 2,
        plot.bottom - barHeight,
        barWidth,
        barHeight,
      );
      final bool highlighted = i == highlightIndex;
      final Color barColor = highlighted
          ? color
          : color.withValues(alpha: 0.24);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          barRect,
          topLeft: const Radius.circular(7),
          topRight: const Radius.circular(7),
        ),
        Paint()..color = barColor,
      );

      if (highlighted) {
        final TextPainter value = _text(
          '$valuePrefix${_compact(item.value)}',
          fontSize: 9.5,
          weight: FontWeight.w800,
          color: color,
        );
        value.paint(
          canvas,
          Offset(centerX - value.width / 2, barRect.top - value.height - 4),
        );
      }

      final TextPainter label = _text(
        item.label,
        fontSize: 9.5,
        weight: FontWeight.w600,
        color: AppColors.textMuted,
      );
      label.paint(canvas, Offset(centerX - label.width / 2, plot.bottom + 8));
    }
  }

  String _compact(double value) {
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)}k';
    return value.round().toString();
  }

  TextPainter _text(
    String value, {
    required double fontSize,
    required FontWeight weight,
    required Color color,
  }) {
    return TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          fontFamily: 'Manrope',
          fontSize: fontSize,
          fontWeight: weight,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  @override
  bool shouldRepaint(covariant _BarChartPainter oldDelegate) =>
      oldDelegate.data != data ||
      oldDelegate.highlightIndex != highlightIndex ||
      oldDelegate.color != color;
}

class EarningsLineChart extends StatelessWidget {
  const EarningsLineChart({
    super.key,
    required this.data,
    this.height = 185,
    this.color = AppColors.secondary,
  });

  final List<ChartDatum> data;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _LineChartPainter(data: data, color: color),
      ),
    );
  }
}

class _LineChartPainter extends CustomPainter {
  _LineChartPainter({required this.data, required this.color});

  final List<ChartDatum> data;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (data.length < 2) return;
    const double top = 20;
    const double bottom = 28;
    const double left = 8;
    const double right = 8;
    final Rect plot = Rect.fromLTRB(
      left,
      top,
      size.width - right,
      size.height - bottom,
    );
    final double maxValue = data
        .map((ChartDatum item) => item.value)
        .reduce(math.max);
    final double minValue = data
        .map((ChartDatum item) => item.value)
        .reduce(math.min);
    final double range = math.max(
      1,
      maxValue - math.min(minValue * 0.72, minValue),
    );
    final double baseline = math.min(minValue * 0.72, minValue);

    final Paint grid = Paint()
      ..color = AppColors.border.withValues(alpha: 0.7)
      ..strokeWidth = 1;
    for (int i = 0; i <= 3; i++) {
      final double y = plot.top + plot.height * i / 3;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
    }

    final List<Offset> points = <Offset>[];
    for (int i = 0; i < data.length; i++) {
      final double x = plot.left + plot.width * i / (data.length - 1);
      final double normalized = (data[i].value - baseline) / range;
      final double y = plot.bottom - plot.height * normalized.clamp(0.0, 1.0);
      points.add(Offset(x, y));
    }

    final Path line = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 0; i < points.length - 1; i++) {
      final Offset p0 = points[i];
      final Offset p1 = points[i + 1];
      final double midX = (p0.dx + p1.dx) / 2;
      line.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    final Path fill = Path.from(line)
      ..lineTo(points.last.dx, plot.bottom)
      ..lineTo(points.first.dx, plot.bottom)
      ..close();

    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            color.withValues(alpha: 0.22),
            color.withValues(alpha: 0.01),
          ],
        ).createShader(plot),
    );

    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );

    for (int i = 0; i < points.length; i++) {
      final bool last = i == points.length - 1;
      canvas.drawCircle(
        points[i],
        last ? 5.5 : 3.5,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(points[i], last ? 4 : 2.4, Paint()..color = color);
      final TextPainter label = TextPainter(
        text: TextSpan(
          text: data[i].label,
          style: const TextStyle(
            fontFamily: 'Manrope',
            fontSize: 9,
            fontWeight: FontWeight.w600,
            color: AppColors.textMuted,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(
        canvas,
        Offset(points[i].dx - label.width / 2, plot.bottom + 9),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter oldDelegate) =>
      oldDelegate.data != data || oldDelegate.color != color;
}

class DonutSegment {
  const DonutSegment({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final double value;
  final Color color;
}

class DonutChart extends StatelessWidget {
  const DonutChart({
    super.key,
    required this.segments,
    this.size = 132,
    this.center,
    this.strokeWidth = 16,
  });

  final List<DonutSegment> segments;
  final double size;
  final Widget? center;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          CustomPaint(
            size: Size.square(size),
            painter: _DonutPainter(
              segments: segments,
              strokeWidth: strokeWidth,
            ),
          ),
          ?center,
        ],
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({required this.segments, required this.strokeWidth});

  final List<DonutSegment> segments;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final double total = segments.fold<double>(
      0,
      (double sum, DonutSegment segment) => sum + segment.value,
    );
    final Rect rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (size.width - strokeWidth) / 2,
    );
    if (total <= 0) {
      canvas.drawArc(
        rect,
        0,
        math.pi * 2,
        false,
        Paint()
          ..color = AppColors.softGrey
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth,
      );
      return;
    }
    double start = -math.pi / 2;
    const double gap = 0.035;
    for (final DonutSegment segment in segments) {
      final double sweep = (segment.value / total) * math.pi * 2;
      canvas.drawArc(
        rect,
        start + gap / 2,
        math.max(0.02, sweep - gap),
        false,
        Paint()
          ..color = segment.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) =>
      oldDelegate.segments != segments;
}

class MiniSparkline extends StatelessWidget {
  const MiniSparkline({
    super.key,
    required this.values,
    this.color = AppColors.primary,
    this.height = 34,
    this.width = 80,
  });

  final List<double> values;
  final Color color;
  final double height;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _SparklinePainter(values: values, color: color),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final double maxValue = values.reduce(math.max);
    final double minValue = values.reduce(math.min);
    final double range = math.max(1, maxValue - minValue);
    final Path path = Path();
    for (int i = 0; i < values.length; i++) {
      final double x = size.width * i / (values.length - 1);
      final double y =
          size.height -
          ((values[i] - minValue) / range) * (size.height - 5) -
          2.5;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.color != color;
}
