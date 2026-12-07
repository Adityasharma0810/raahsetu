import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:material_ui/material_ui.dart';

import '../core/constants/app_colors.dart';
import '../l10n/l10n.dart';
import '../models/app_location.dart';
import 'common.dart';

enum RouteMarkerKind { start, pickup, delivery, end, waypoint }

class RouteMarker {
  const RouteMarker({
    required this.location,
    this.kind = RouteMarkerKind.waypoint,
    this.label,
    this.code,
  });

  final AppLocation location;
  final RouteMarkerKind kind;
  final String? label;
  final String? code;
}

/// A hand-drawn, illustrative route map.
///
/// RaahSetu does not use a live mapping provider in this demo. All fields,
/// roads and positions are decorative and labelled as illustrative.
class RouteMap extends StatelessWidget {
  const RouteMap({
    super.key,
    required this.route,
    this.markers,
    this.height = 210,
    this.blockedSegmentIndex,
    this.progress,
    this.alternativeRoute,
    this.showLegend = true,
    this.showBadge = true,
    this.radius = 18,
    this.overlay,
  });

  final List<AppLocation> route;
  final List<RouteMarker>? markers;
  final double height;
  final int? blockedSegmentIndex;
  final double? progress;
  final List<AppLocation>? alternativeRoute;
  final bool showLegend;
  final bool showBadge;
  final double radius;
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    final List<RouteMarker> resolvedMarkers =
        markers ??
        <RouteMarker>[
          if (route.isNotEmpty)
            RouteMarker(
              location: route.first,
              kind: RouteMarkerKind.start,
              label: route.first.town,
            ),
          if (route.length > 2)
            for (int i = 1; i < route.length - 1; i++)
              RouteMarker(location: route[i], label: route[i].town),
          if (route.length > 1)
            RouteMarker(
              location: route.last,
              kind: RouteMarkerKind.end,
              label: route.last.town,
            ),
        ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: CustomPaint(
                painter: _RouteMapPainter(
                  route: route,
                  markers: resolvedMarkers,
                  blockedSegmentIndex: blockedSegmentIndex,
                  progress: progress,
                  alternativeRoute: alternativeRoute,
                ),
              ),
            ),
            if (showBadge)
              Positioned(
                top: 10,
                right: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(100),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(
                        Icons.map_outlined,
                        size: 11,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        context.l10n.sharedUi_illustrativeMap,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontSize: 9.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (showLegend)
              Positioned(
                left: 10,
                right: 10,
                bottom: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: <Widget>[
                      _MapLegendItem(color: AppColors.success, label: context.l10n.sharedUi_start),
                      _MapLegendItem(
                        color: AppColors.secondary,
                        label: context.l10n.sharedUi_pickup,
                      ),
                      _MapLegendItem(
                        color: AppColors.warning,
                        label: context.l10n.sharedUi_delivery,
                      ),
                      _MapLegendItem(color: AppColors.primary, label: context.l10n.sharedUi_end),
                      if (blockedSegmentIndex != null)
                        _MapLegendItem(
                          color: AppColors.error,
                          label: context.l10n.sharedUi_blocked,
                          dashed: true,
                        ),
                    ],
                  ),
                ),
              ),
            if (overlay != null) Positioned.fill(child: overlay!),
          ],
        ),
      ),
    );
  }
}

class _MapLegendItem extends StatelessWidget {
  const _MapLegendItem({
    required this.color,
    required this.label,
    this.dashed = false,
  });

  final Color color;
  final String label;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (dashed)
          Row(
            children: List<Widget>.generate(
              3,
              (int index) => Container(
                width: 4,
                height: 2,
                margin: const EdgeInsets.only(right: 2),
                color: color,
              ),
            ),
          )
        else
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        const SizedBox(width: 4),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(fontSize: 9.5, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

class RouteSummaryBar extends StatelessWidget {
  const RouteSummaryBar({
    super.key,
    required this.from,
    required this.to,
    required this.distanceKm,
    required this.durationMin,
    this.trailing,
  });

  final AppLocation from;
  final AppLocation to;
  final double distanceKm;
  final int durationMin;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            children: <Widget>[
              Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                ),
              ),
              Container(
                width: 1.5,
                height: 27,
                margin: const EdgeInsets.symmetric(vertical: 3),
                child: Column(
                  children: List<Widget>.generate(
                    6,
                    (int index) => Expanded(
                      child: Container(
                        width: 1.5,
                        margin: const EdgeInsets.symmetric(vertical: 1),
                        color: AppColors.border,
                      ),
                    ),
                  ),
                ),
              ),
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.secondary, width: 2),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                from.town,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.titleSmall,
              ),
              Text(
                from.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall?.copyWith(fontSize: 10.5),
              ),
              const SizedBox(height: 10),
              Text(
                to.town,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.titleSmall,
              ),
              Text(
                to.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall?.copyWith(fontSize: 10.5),
              ),
            ],
          ),
        ),
        if (trailing != null) ...<Widget>[
          const SizedBox(width: 8),
          trailing!,
        ] else ...<Widget>[
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              SoftChip(
                label: context.l10n.sharedUi_distanceKm('${distanceKm.round()}'),
                icon: Icons.straighten_rounded,
                dense: true,
                foreground: AppColors.textSecondary,
                background: AppColors.softGrey,
              ),
              const SizedBox(height: 5),
              SoftChip(
                label: _duration(context.l10n, durationMin),
                icon: Icons.schedule_rounded,
                dense: true,
                foreground: AppColors.textSecondary,
                background: AppColors.softGrey,
              ),
            ],
          ),
        ],
      ],
    );
  }

  static String _duration(AppLocalizations l10n, int minutes) {
    if (minutes < 60) return l10n.sharedUi_durationMinutes(minutes);
    final int hours = minutes ~/ 60;
    final int rest = minutes % 60;
    return rest == 0 ? l10n.sharedUi_durationHours(hours) : l10n.sharedUi_durationHoursMinutes(hours, rest);
  }
}

class _RouteMapPainter extends CustomPainter {
  _RouteMapPainter({
    required this.route,
    required this.markers,
    required this.blockedSegmentIndex,
    required this.progress,
    required this.alternativeRoute,
  });

  final List<AppLocation> route;
  final List<RouteMarker> markers;
  final int? blockedSegmentIndex;
  final double? progress;
  final List<AppLocation>? alternativeRoute;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect full = Offset.zero & size;
    canvas.drawRect(full, Paint()..color = AppColors.mapBackground);

    _paintFields(canvas, size);
    _paintRiver(canvas, size);
    _paintSecondaryRoads(canvas, size);

    if (route.isEmpty) return;

    final List<Offset> points = route
        .map((AppLocation location) => _offsetFor(location, size))
        .toList();

    if (alternativeRoute != null && alternativeRoute!.length > 1) {
      final List<Offset> altPoints = alternativeRoute!
          .map((AppLocation location) => _offsetFor(location, size))
          .toList();
      _paintPolyline(
        canvas,
        altPoints,
        casing: Colors.white.withValues(alpha: 0.9),
        casingWidth: 7,
        color: AppColors.secondary,
        width: 3,
        dashed: true,
      );
    }

    _paintPolyline(
      canvas,
      points,
      casing: Colors.white,
      casingWidth: 9,
      color: AppColors.primary,
      width: 4.5,
    );

    for (int i = 0; i < points.length - 1; i++) {
      final bool blocked = blockedSegmentIndex == i;
      _paintSegment(
        canvas,
        points[i],
        points[i + 1],
        color: blocked ? AppColors.error : AppColors.primary,
        width: blocked ? 4 : 4.5,
        dashed: blocked,
      );
      if (blocked) {
        _paintBlockage(canvas, points[i], points[i + 1]);
      }
    }

    _paintMarkers(canvas, size, points);

    if (progress != null) {
      final Offset? position = _pointAlong(points, progress!.clamp(0.0, 1.0));
      if (position != null) _paintTruck(canvas, position);
    }
  }

  void _paintFields(Canvas canvas, Size size) {
    final Paint fieldA = Paint()..color = AppColors.mapField;
    final Paint fieldB = Paint()..color = AppColors.mapFieldAlt;
    final Paint fieldC = Paint()..color = const Color(0xFFE4EFE1);

    void patch(Rect rect, Paint paint, {double radius = 18}) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(radius)),
        paint,
      );
    }

    patch(
      Rect.fromLTWH(
        -size.width * 0.08,
        size.height * 0.05,
        size.width * 0.46,
        size.height * 0.32,
      ),
      fieldA,
      radius: 26,
    );
    patch(
      Rect.fromLTWH(
        size.width * 0.52,
        -size.height * 0.08,
        size.width * 0.4,
        size.height * 0.28,
      ),
      fieldB,
      radius: 24,
    );
    patch(
      Rect.fromLTWH(
        size.width * 0.56,
        size.height * 0.56,
        size.width * 0.5,
        size.height * 0.46,
      ),
      fieldC,
      radius: 28,
    );
    patch(
      Rect.fromLTWH(
        -size.width * 0.05,
        size.height * 0.66,
        size.width * 0.34,
        size.height * 0.3,
      ),
      fieldB,
      radius: 22,
    );
    patch(
      Rect.fromLTWH(
        size.width * 0.28,
        size.height * 0.28,
        size.width * 0.24,
        size.height * 0.2,
      ),
      fieldC,
      radius: 18,
    );

    final Paint rowPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.26)
      ..strokeWidth = 1;
    for (double y = size.height * 0.1; y < size.height * 0.9; y += 14) {
      canvas.drawLine(
        Offset(size.width * 0.03, y),
        Offset(size.width * 0.3, y - 6),
        rowPaint,
      );
      canvas.drawLine(
        Offset(size.width * 0.66, y),
        Offset(size.width * 0.94, y - 4),
        rowPaint,
      );
    }
  }

  void _paintRiver(Canvas canvas, Size size) {
    final Path river = Path()
      ..moveTo(-10, size.height * 0.2)
      ..cubicTo(
        size.width * 0.22,
        size.height * 0.34,
        size.width * 0.18,
        size.height * 0.66,
        size.width * 0.48,
        size.height * 0.74,
      )
      ..cubicTo(
        size.width * 0.68,
        size.height * 0.8,
        size.width * 0.7,
        size.height * 0.55,
        size.width + 10,
        size.height * 0.48,
      );
    canvas.drawPath(
      river,
      Paint()
        ..color = AppColors.mapWater
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.height * 0.055
        ..strokeCap = StrokeCap.round,
    );
  }

  void _paintSecondaryRoads(Canvas canvas, Size size) {
    final Paint edge = Paint()
      ..color = AppColors.mapRoadEdge
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;
    final Paint fill = Paint()
      ..color = AppColors.mapRoadSecondary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;

    final List<List<Offset>> roads = <List<Offset>>[
      <Offset>[
        Offset(size.width * 0.02, size.height * 0.86),
        Offset(size.width * 0.28, size.height * 0.68),
        Offset(size.width * 0.48, size.height * 0.56),
        Offset(size.width * 0.72, size.height * 0.44),
        Offset(size.width * 0.98, size.height * 0.3),
      ],
      <Offset>[
        Offset(size.width * 0.12, size.height * 0.02),
        Offset(size.width * 0.3, size.height * 0.26),
        Offset(size.width * 0.5, size.height * 0.4),
        Offset(size.width * 0.62, size.height * 0.66),
        Offset(size.width * 0.58, size.height * 0.98),
      ],
      <Offset>[
        Offset(size.width * 0.04, size.height * 0.42),
        Offset(size.width * 0.36, size.height * 0.38),
        Offset(size.width * 0.66, size.height * 0.5),
        Offset(size.width * 0.94, size.height * 0.68),
      ],
    ];

    for (final List<Offset> road in roads) {
      final Path path = _smoothPath(road);
      canvas.drawPath(path, edge);
      canvas.drawPath(path, fill);
    }
  }

  Path _smoothPath(List<Offset> points) {
    final Path path = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length - 1; i++) {
      final Offset midpoint = Offset(
        (points[i].dx + points[i + 1].dx) / 2,
        (points[i].dy + points[i + 1].dy) / 2,
      );
      path.quadraticBezierTo(
        points[i].dx,
        points[i].dy,
        midpoint.dx,
        midpoint.dy,
      );
    }
    path.lineTo(points.last.dx, points.last.dy);
    return path;
  }

  void _paintPolyline(
    Canvas canvas,
    List<Offset> points, {
    required Color casing,
    required double casingWidth,
    required Color color,
    required double width,
    bool dashed = false,
  }) {
    if (points.length < 2) return;
    final Path path = _smoothPath(points);
    canvas.drawPath(
      path,
      Paint()
        ..color = casing
        ..style = PaintingStyle.stroke
        ..strokeWidth = casingWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    if (dashed) {
      _drawDashedPath(
        canvas,
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
        dash: 7,
        gap: 5,
      );
    } else {
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  void _paintSegment(
    Canvas canvas,
    Offset start,
    Offset end, {
    required Color color,
    required double width,
    bool dashed = false,
  }) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    if (dashed) {
      final Path path = Path()
        ..moveTo(start.dx, start.dy)
        ..lineTo(end.dx, end.dy);
      _drawDashedPath(canvas, path, paint, dash: 7, gap: 5);
    } else {
      canvas.drawLine(start, end, paint);
    }
  }

  void _drawDashedPath(
    Canvas canvas,
    Path path,
    Paint paint, {
    required double dash,
    required double gap,
  }) {
    for (final PathMetric metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final double end = math.min(distance + dash, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + gap;
      }
    }
  }

  void _paintMarkers(Canvas canvas, Size size, List<Offset> points) {
    final Set<String> painted = <String>{};
    final List<Rect> occupied = <Rect>[];
    for (int i = 0; i < markers.length; i++) {
      final RouteMarker marker = markers[i];
      if (!painted.add(marker.location.id)) continue;
      final Offset point = _offsetFor(marker.location, size);
      final Color color = _markerColor(marker.kind);
      canvas.drawCircle(point, 9, Paint()..color = Colors.white);
      canvas.drawCircle(point, 7.2, Paint()..color = color);
      canvas.drawCircle(point, 3.2, Paint()..color = Colors.white);

      final String label = marker.label ?? marker.location.town;
      final TextPainter textPainter = TextPainter(
        text: TextSpan(
          text: marker.code == null ? label : '${marker.code} · $label',
          style: const TextStyle(
            fontFamily: 'Manrope',
            fontSize: 9,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: size.width * 0.32);
      final Size textSize = textPainter.size;
      Offset labelTopLeft = Offset(
        point.dx - textSize.width / 2,
        point.dy + 13,
      );
      if (labelTopLeft.dx < 6) labelTopLeft = Offset(6, labelTopLeft.dy);
      if (labelTopLeft.dx + textSize.width > size.width - 6) {
        labelTopLeft = Offset(size.width - 6 - textSize.width, labelTopLeft.dy);
      }
      Rect labelRect = Rect.fromLTWH(
        labelTopLeft.dx - 4,
        labelTopLeft.dy - 2,
        textSize.width + 8,
        textSize.height + 4,
      );
      if (labelRect.bottom > size.height - 6) {
        labelRect = labelRect.translate(0, -(textSize.height + 21));
        labelTopLeft = labelTopLeft.translate(0, -(textSize.height + 21));
      }
      bool overlaps = false;
      for (final Rect rect in occupied) {
        if (rect.overlaps(labelRect.deflate(2))) {
          overlaps = true;
          break;
        }
      }
      if (overlaps) continue;
      occupied.add(labelRect);
      canvas.drawRRect(
        RRect.fromRectAndRadius(labelRect, const Radius.circular(5)),
        Paint()..color = Colors.white.withValues(alpha: 0.9),
      );
      textPainter.paint(canvas, labelTopLeft);
    }
  }

  void _paintBlockage(Canvas canvas, Offset start, Offset end) {
    final Offset midpoint = Offset(
      (start.dx + end.dx) / 2,
      (start.dy + end.dy) / 2,
    );
    canvas.drawCircle(midpoint, 12, Paint()..color = Colors.white);
    canvas.drawCircle(midpoint, 10.5, Paint()..color = AppColors.error);
    final Paint cross = Paint()
      ..color = Colors.white
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      midpoint.translate(-4, -4),
      midpoint.translate(4, 4),
      cross,
    );
    canvas.drawLine(
      midpoint.translate(4, -4),
      midpoint.translate(-4, 4),
      cross,
    );
  }

  void _paintTruck(Canvas canvas, Offset point) {
    canvas.drawCircle(
      point.translate(0, 2),
      14,
      Paint()..color = Colors.black.withValues(alpha: 0.08),
    );
    canvas.drawCircle(point, 13, Paint()..color = Colors.white);
    canvas.drawCircle(
      point,
      11.5,
      Paint()
        ..color = AppColors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final TextPainter icon = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(Icons.local_shipping_rounded.codePoint),
        style: TextStyle(
          fontFamily: Icons.local_shipping_rounded.fontFamily,
          package: Icons.local_shipping_rounded.fontPackage,
          fontSize: 12,
          color: AppColors.primary,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    icon.paint(
      canvas,
      Offset(point.dx - icon.width / 2, point.dy - icon.height / 2),
    );
  }

  Color _markerColor(RouteMarkerKind kind) {
    switch (kind) {
      case RouteMarkerKind.start:
        return AppColors.success;
      case RouteMarkerKind.pickup:
        return AppColors.secondary;
      case RouteMarkerKind.delivery:
        return AppColors.warning;
      case RouteMarkerKind.end:
        return AppColors.primary;
      case RouteMarkerKind.waypoint:
        return AppColors.secondary;
    }
  }

  Offset _offsetFor(AppLocation location, Size size) {
    final double padX = size.width * 0.075;
    final double padY = size.height * 0.12;
    return Offset(
      padX + location.mapX * (size.width - padX * 2),
      padY + location.mapY * (size.height - padY * 2),
    );
  }

  Offset? _pointAlong(List<Offset> points, double fraction) {
    if (points.length < 2) return null;
    final List<double> lengths = <double>[];
    double total = 0;
    for (int i = 0; i < points.length - 1; i++) {
      final double length = (points[i + 1] - points[i]).distance;
      lengths.add(length);
      total += length;
    }
    if (total == 0) return points.first;
    double target = total * fraction;
    for (int i = 0; i < lengths.length; i++) {
      if (target <= lengths[i]) {
        final double t = lengths[i] == 0 ? 0 : target / lengths[i];
        return Offset.lerp(points[i], points[i + 1], t);
      }
      target -= lengths[i];
    }
    return points.last;
  }

  @override
  bool shouldRepaint(covariant _RouteMapPainter oldDelegate) {
    return oldDelegate.route != route ||
        oldDelegate.progress != progress ||
        oldDelegate.blockedSegmentIndex != blockedSegmentIndex ||
        oldDelegate.alternativeRoute != alternativeRoute ||
        oldDelegate.markers != markers;
  }
}
