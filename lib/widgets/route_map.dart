import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../core/constants/app_colors.dart';
import '../core/services/route_service.dart';
import '../core/utils/formatters.dart';
import '../core/utils/locations.dart';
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

/// Interactive OpenStreetMap route map powered by `flutter_map` and OSRM
/// driving routes with local haversine fallback.
class RouteMap extends StatefulWidget {
  const RouteMap({
    super.key,
    required this.route,
    this.markers,
    this.height = 220,
    this.blockedSegmentIndex,
    this.progress,
    this.alternativeRoute,
    this.showLegend = true,
    this.showBadge = true,
    this.radius = 18,
    this.overlay,
    this.routeService,
    this.interactive = true,
    this.selectableLocations,
    this.selectedPickup,
    this.selectedDelivery,
    this.onLocationTap,
    this.enableTileLayer = true,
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
  final RouteService? routeService;
  final bool interactive;
  final List<AppLocation>? selectableLocations;
  final AppLocation? selectedPickup;
  final AppLocation? selectedDelivery;
  final ValueChanged<AppLocation>? onLocationTap;
  final bool enableTileLayer;

  @override
  State<RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends State<RouteMap> with TickerProviderStateMixin {
  final MapController _mapController = MapController();
  late final AnimationController _lineAnimController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  late final AnimationController _vehiclePulseController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  RouteResult? _routeResult;
  String? _tappedPlaceName;
  int _fetchSeq = 0;

  RouteService get _service => widget.routeService ?? RouteService.instance;

  @override
  void initState() {
    super.initState();
    _loadRoute();
  }

  @override
  void didUpdateWidget(covariant RouteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameLocations(oldWidget.route, widget.route) ||
        oldWidget.routeService != widget.routeService) {
      _loadRoute();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fitCamera();
      });
    } else if (oldWidget.selectedPickup?.id != widget.selectedPickup?.id ||
        oldWidget.selectedDelivery?.id != widget.selectedDelivery?.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fitCamera();
      });
    }
  }

  @override
  void dispose() {
    _lineAnimController.dispose();
    _vehiclePulseController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  bool _sameLocations(List<AppLocation> a, List<AppLocation> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id ||
          a[i].latitude != b[i].latitude ||
          a[i].longitude != b[i].longitude) {
        return false;
      }
    }
    return true;
  }

  List<LatLng> _waypointsFromRoute() {
    return widget.route
        .map((AppLocation loc) => LatLng(loc.latitude, loc.longitude))
        .toList();
  }

  Future<void> _loadRoute() async {
    final List<LatLng> waypoints = _waypointsFromRoute();
    if (waypoints.length < 2) {
      setState(() {
        _routeResult = null;
      });
      return;
    }

    final int seq = ++_fetchSeq;
    final RouteResult immediate = RouteService.approximateFallback(waypoints);
    setState(() {
      _routeResult = immediate;
    });
    _lineAnimController.forward(from: 0);

    final RouteResult fetched = await _service.fetchRoute(waypoints);
    if (!mounted || seq != _fetchSeq) return;
    setState(() {
      _routeResult = fetched;
    });
    _lineAnimController.forward(from: 0);
  }

  List<LatLng> _allFitPoints() {
    final List<LatLng> pts = <LatLng>[];
    if (_routeResult != null && _routeResult!.points.isNotEmpty) {
      pts.addAll(_routeResult!.points);
    }
    for (final AppLocation loc in widget.route) {
      pts.add(LatLng(loc.latitude, loc.longitude));
    }
    if (pts.isEmpty && widget.selectableLocations != null) {
      for (final AppLocation loc in widget.selectableLocations!) {
        pts.add(LatLng(loc.latitude, loc.longitude));
      }
    }
    if (pts.isEmpty) {
      pts.add(LatLng(Locations.bengaluru.latitude, Locations.bengaluru.longitude));
      pts.add(LatLng(Locations.tumakuru.latitude, Locations.tumakuru.longitude));
    }
    return pts;
  }

  CameraFit _buildCameraFit() {
    final List<LatLng> pts = _allFitPoints();
    if (pts.length == 1) {
      final LatLng p = pts.first;
      return CameraFit.bounds(
        bounds: LatLngBounds(
          LatLng(p.latitude - 0.08, p.longitude - 0.08),
          LatLng(p.latitude + 0.08, p.longitude + 0.08),
        ),
        padding: const EdgeInsets.all(42),
      );
    }
    return CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(pts),
      padding: const EdgeInsets.all(42),
    );
  }

  void _fitCamera() {
    try {
      final CameraFit fit = _buildCameraFit();
      _mapController.fitCamera(fit);
    } on Object {
      // MapController may not be attached yet in early test frames.
    }
  }

  List<RouteMarker> _resolvedMarkers() {
    if (widget.markers != null) return widget.markers!;
    final List<RouteMarker> out = <RouteMarker>[];
    if (widget.route.isNotEmpty) {
      out.add(
        RouteMarker(
          location: widget.route.first,
          kind: RouteMarkerKind.pickup,
          label: widget.route.first.town,
        ),
      );
    }
    if (widget.route.length > 2) {
      for (int i = 1; i < widget.route.length - 1; i++) {
        out.add(
          RouteMarker(
            location: widget.route[i],
            kind: RouteMarkerKind.waypoint,
            label: widget.route[i].town,
            code: '$i',
          ),
        );
      }
    }
    if (widget.route.length > 1) {
      out.add(
        RouteMarker(
          location: widget.route.last,
          kind: RouteMarkerKind.delivery,
          label: widget.route.last.town,
        ),
      );
    }
    return out;
  }

  List<LatLng> _animatedLinePoints(List<LatLng> points, double t) {
    if (points.length < 2 || t >= 0.999) return points;
    if (t <= 0) return <LatLng>[points.first, points.first];
    final int maxIndex = ((points.length - 1) * t).floor().clamp(0, points.length - 2);
    final double segT = ((points.length - 1) * t) - maxIndex;
    final LatLng a = points[maxIndex];
    final LatLng b = points[maxIndex + 1];
    final LatLng interp = LatLng(
      a.latitude + (b.latitude - a.latitude) * segT,
      a.longitude + (b.longitude - a.longitude) * segT,
    );
    return <LatLng>[...points.sublist(0, maxIndex + 1), interp];
  }

  LatLng? _vehiclePosition(List<LatLng> points, double progress) {
    if (points.length < 2) return null;
    final double clamped = progress.clamp(0.0, 1.0);
    final double exact = clamped * (points.length - 1);
    final int idx = exact.floor().clamp(0, points.length - 2);
    final double frac = exact - idx;
    final LatLng a = points[idx];
    final LatLng b = points[idx + 1];
    return LatLng(
      a.latitude + (b.latitude - a.latitude) * frac,
      a.longitude + (b.longitude - a.longitude) * frac,
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final List<RouteMarker> resolvedMarkers = _resolvedMarkers();
    final List<LatLng> routePoints = _routeResult?.points ?? _waypointsFromRoute();
    final bool isApproximate = _routeResult?.isApproximate ?? false;

    final int distanceKm = (_routeResult?.distanceKm ?? 0).round();
    final int durationMinutes = _routeResult?.durationMinutes ?? 0;
    final String timeLabel = formatDuration(durationMinutes);

    final Set<String> activeMarkerIds = <String>{
      for (final RouteMarker m in resolvedMarkers) m.location.id,
      if (widget.selectedPickup != null) widget.selectedPickup!.id,
      if (widget.selectedDelivery != null) widget.selectedDelivery!.id,
    };

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: CustomPaint(
                painter: const _OfflineCanvasPainter(),
              ),
            ),
            Positioned.fill(
              child: FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCameraFit: _buildCameraFit(),
                  interactionOptions: InteractionOptions(
                    flags: widget.interactive
                        ? (InteractiveFlag.all & ~InteractiveFlag.rotate)
                        : InteractiveFlag.none,
                  ),
                ),
                children: <Widget>[
                  if (widget.enableTileLayer)
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.raahsetu.app',
                      errorTileCallback: (_, _, _) {},
                      evictErrorTileStrategy: EvictErrorTileStrategy.dispose,
                    ),
                  if (widget.alternativeRoute != null &&
                      widget.alternativeRoute!.length >= 2)
                    PolylineLayer(
                      polylines: <Polyline>[
                        Polyline(
                          points: widget.alternativeRoute!
                              .map((AppLocation l) => LatLng(l.latitude, l.longitude))
                              .toList(),
                          color: AppColors.secondary,
                          strokeWidth: 4,
                          pattern: StrokePattern.dashed(
                            segments: const <double>[8, 6],
                          ),
                        ),
                      ],
                    ),
                  if (routePoints.length >= 2)
                    AnimatedBuilder(
                      animation: _lineAnimController,
                      builder: (BuildContext context, _) {
                        final List<LatLng> animatedPts = _animatedLinePoints(
                          routePoints,
                          _lineAnimController.value,
                        );
                        return PolylineLayer(
                          polylines: <Polyline>[
                            Polyline(
                              points: animatedPts,
                              color: AppColors.primary,
                              borderColor: Colors.white,
                              borderStrokeWidth: 2.5,
                              strokeWidth: 5.5,
                              pattern: isApproximate
                                  ? StrokePattern.dashed(
                                      segments: const <double>[10, 7],
                                    )
                                  : const StrokePattern.solid(),
                            ),
                          ],
                        );
                      },
                    ),
                  if (widget.selectableLocations != null)
                    MarkerLayer(
                      markers: <Marker>[
                        for (final AppLocation loc
                            in widget.selectableLocations!)
                          if (!activeMarkerIds.contains(loc.id))
                            Marker(
                              point: LatLng(loc.latitude, loc.longitude),
                              width: 48,
                              height: 48,
                              child: GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _tappedPlaceName = loc.localizedName(l10n);
                                  });
                                  widget.onLocationTap?.call(loc);
                                },
                                child: Center(
                                  child: Container(
                                    width: 18,
                                    height: 18,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: AppColors.secondary,
                                        width: 2.5,
                                      ),
                                      boxShadow: const <BoxShadow>[
                                        BoxShadow(
                                          color: AppColors.shadowStrong,
                                          blurRadius: 4,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ),
                  MarkerLayer(
                    markers: <Marker>[
                      for (int i = 0; i < resolvedMarkers.length; i++)
                        _buildPinMarker(
                          context,
                          resolvedMarkers[i],
                          index: i,
                        ),
                      if (widget.progress != null && routePoints.length >= 2)
                        _buildVehicleMarker(routePoints),
                    ],
                  ),
                ],
              ),
            ),
            if (widget.showBadge && distanceKm > 0)
              Positioned(
                top: 10,
                left: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(100),
                        border: Border.all(color: AppColors.border),
                        boxShadow: const <BoxShadow>[
                          BoxShadow(
                            color: AppColors.shadow,
                            blurRadius: 8,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(
                            Icons.directions_rounded,
                            size: 15,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            l10n.mapDistanceAndTime(distanceKm, timeLabel),
                            style: text.labelSmall?.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isApproximate) ...<Widget>[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.warningLight.withValues(alpha: 0.96),
                          borderRadius: BorderRadius.circular(100),
                          border: Border.all(
                            color: AppColors.warning.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          l10n.mapApproxRoute,
                          style: text.labelSmall?.copyWith(
                            fontSize: 11,
                            color: const Color(0xFF6B4A10),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            if (widget.interactive)
              Positioned(
                top: 10,
                right: 10,
                child: Material(
                  color: Colors.white.withValues(alpha: 0.94),
                  shape: const CircleBorder(),
                  elevation: 2,
                  child: IconButton(
                    tooltip: l10n.mapRecenter,
                    onPressed: _fitCamera,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    icon: const Icon(
                      Icons.my_location_rounded,
                      size: 20,
                      color: AppColors.primaryDark,
                    ),
                  ),
                ),
              ),
            if (_tappedPlaceName != null)
              Positioned(
                left: 10,
                bottom: 28,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.textPrimary.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(100),
                  ),
                  child: Text(
                    _tappedPlaceName!,
                    style: text.labelSmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            if (widget.showLegend)
              Positioned(
                left: 10,
                bottom: 6,
                child: _LegendRow(l10n: l10n),
              ),
            Positioned(
              right: 8,
              bottom: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.86),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  l10n.mapOsmAttribution,
                  style: const TextStyle(
                    fontSize: 10,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            if (widget.overlay != null) widget.overlay!,
          ],
        ),
      ),
    );
  }

  Marker _buildPinMarker(
    BuildContext context,
    RouteMarker marker, {
    required int index,
  }) {
    final AppLocalizations l10n = context.l10n;
    final bool isPickup = marker.kind == RouteMarkerKind.pickup ||
        marker.kind == RouteMarkerKind.start;
    final bool isDrop = marker.kind == RouteMarkerKind.delivery ||
        marker.kind == RouteMarkerKind.end;
    final Color pinColor = isPickup
        ? AppColors.primary
        : isDrop
            ? AppColors.error
            : AppColors.secondary;
    final String prefix = isPickup
        ? l10n.mapFrom
        : isDrop
            ? l10n.mapTo
            : (marker.code ?? '${index + 1}');
    final String placeName = marker.location.localizedName(l10n);
    final String badgeText =
        (isPickup || isDrop) ? '$prefix: $placeName' : '$prefix • $placeName';

    return Marker(
      point: LatLng(marker.location.latitude, marker.location.longitude),
      width: 170,
      height: 68,
      alignment: Alignment.topCenter,
      child: GestureDetector(
        onTap: () {
          setState(() => _tappedPlaceName = placeName);
          widget.onLocationTap?.call(marker.location);
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(100),
                border: Border.all(color: pinColor, width: 1.5),
                boxShadow: const <BoxShadow>[
                  BoxShadow(
                    color: AppColors.shadowStrong,
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Text(
                badgeText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: pinColor,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: pinColor,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2.5),
                boxShadow: const <BoxShadow>[
                  BoxShadow(
                    color: AppColors.shadowStrong,
                    blurRadius: 6,
                  ),
                ],
              ),
              child: Center(
                child: (!isPickup && !isDrop && marker.code != null)
                    ? Text(
                        marker.code!,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        isPickup
                            ? Icons.trip_origin_rounded
                            : Icons.location_on_rounded,
                        size: 13,
                        color: Colors.white,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Marker _buildVehicleMarker(List<LatLng> routePoints) {
    final LatLng pos =
        _vehiclePosition(routePoints, widget.progress ?? 0) ?? routePoints.first;
    return Marker(
      point: pos,
      width: 44,
      height: 44,
      child: AnimatedBuilder(
        animation: _vehiclePulseController,
        builder: (BuildContext context, _) {
          final double scale = 0.95 + (_vehiclePulseController.value * 0.12);
          return Transform.scale(
            scale: scale,
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.primaryDark,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2.5),
                boxShadow: const <BoxShadow>[
                  BoxShadow(
                    color: AppColors.shadowStrong,
                    blurRadius: 8,
                  ),
                ],
              ),
              child: const Icon(
                Icons.local_shipping_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const _Dot(color: AppColors.primary),
          const SizedBox(width: 4),
          Text(
            l10n.mapFrom,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(width: 8),
          const _Dot(color: AppColors.error),
          const SizedBox(width: 4),
          Text(
            l10n.mapTo,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _OfflineCanvasPainter extends CustomPainter {
  const _OfflineCanvasPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = AppColors.mapBackground,
    );
    final Paint gridPaint = Paint()
      ..color = AppColors.mapRoadEdge.withValues(alpha: 0.5)
      ..strokeWidth = 1;
    const double step = 36;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    final Paint fieldPaint = Paint()..color = AppColors.mapField;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          size.width * 0.08,
          size.height * 0.14,
          math.max(40, size.width * 0.35),
          math.max(30, size.height * 0.3),
        ),
        const Radius.circular(18),
      ),
      fieldPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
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
    return rest == 0
        ? l10n.sharedUi_durationHours(hours)
        : l10n.sharedUi_durationHoursMinutes(hours, rest);
  }
}
