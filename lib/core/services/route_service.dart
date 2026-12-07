import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Result returned by [RouteService] for a route between two or more points.
class RouteResult {
  const RouteResult({
    required this.points,
    required this.distanceKm,
    required this.durationMinutes,
    required this.isApproximate,
  });

  final List<LatLng> points;
  final double distanceKm;
  final int durationMinutes;
  final bool isApproximate;
}

/// Fetches driving routes from the public OSRM server with in-memory caching
/// and local haversine straight-line fallback when offline or timed out.
///
/// Only coordinates are sent; no user data is transmitted.
class RouteService {
  RouteService({
    http.Client? client,
    this.timeout = const Duration(seconds: 6),
  }) : _client = client ?? http.Client();

  static final RouteService instance = RouteService();

  final http.Client _client;
  final Duration timeout;
  final Map<String, RouteResult> _cache = <String, RouteResult>{};

  static String _cacheKey(List<LatLng> waypoints) {
    return waypoints
        .map(
          (LatLng p) =>
              '${p.latitude.toStringAsFixed(4)},${p.longitude.toStringAsFixed(4)}',
        )
        .join('->');
  }

  /// Clears the in-memory route cache.
  void clearCache() => _cache.clear();

  /// Computes great-circle distance in kilometres between [a] and [b].
  static double haversineKm(LatLng a, LatLng b) {
    const double earthRadiusKm = 6371.0;
    final double dLat = _toRad(b.latitude - a.latitude);
    final double dLon = _toRad(b.longitude - a.longitude);
    final double lat1 = _toRad(a.latitude);
    final double lat2 = _toRad(b.latitude);
    final double h =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final double c = 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h));
    return earthRadiusKm * c;
  }

  static double _toRad(double deg) => deg * (math.pi / 180.0);

  /// Computes total haversine distance across [waypoints].
  static double totalHaversineKm(List<LatLng> waypoints) {
    if (waypoints.length < 2) return 0;
    double sum = 0;
    for (int i = 0; i < waypoints.length - 1; i++) {
      sum += haversineKm(waypoints[i], waypoints[i + 1]);
    }
    return sum;
  }

  static RouteResult approximateFallback(List<LatLng> waypoints) {
    final double km = totalHaversineKm(waypoints);
    final int minutes = km <= 0 ? 0 : ((km / 40.0) * 60).round().clamp(5, 1440);
    return RouteResult(
      points: List<LatLng>.unmodifiable(waypoints),
      distanceKm: km,
      durationMinutes: minutes,
      isApproximate: true,
    );
  }

  Future<RouteResult> fetchRoutePair(LatLng from, LatLng to) =>
      fetchRoute(<LatLng>[from, to]);

  /// Fetches a driving route for [waypoints] from OSRM, returning a cached
  /// result when available or falling back to a straight-line estimate on error.
  Future<RouteResult> fetchRoute(List<LatLng> waypoints) async {
    if (waypoints.length < 2) {
      return RouteResult(
        points: List<LatLng>.unmodifiable(waypoints),
        distanceKm: 0,
        durationMinutes: 0,
        isApproximate: true,
      );
    }

    final String key = _cacheKey(waypoints);
    final RouteResult? cached = _cache[key];
    if (cached != null) return cached;

    try {
      final String coords = waypoints
          .map((LatLng p) => '${p.longitude},${p.latitude}')
          .join(';');
      final Uri uri = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/$coords'
        '?overview=full&geometries=geojson',
      );
      final http.Response response = await _client.get(uri).timeout(timeout);
      if (response.statusCode != 200) {
        return approximateFallback(waypoints);
      }

      final Object? decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return approximateFallback(waypoints);
      }
      final Object? routesRaw = decoded['routes'];
      if (routesRaw is! List || routesRaw.isEmpty) {
        return approximateFallback(waypoints);
      }
      final Object? firstRoute = routesRaw.first;
      if (firstRoute is! Map<String, dynamic>) {
        return approximateFallback(waypoints);
      }

      final Object? geometry = firstRoute['geometry'];
      if (geometry is! Map<String, dynamic>) {
        return approximateFallback(waypoints);
      }
      final Object? coordinates = geometry['coordinates'];
      if (coordinates is! List || coordinates.length < 2) {
        return approximateFallback(waypoints);
      }

      final List<LatLng> parsedPoints = <LatLng>[];
      for (final Object? pair in coordinates) {
        if (pair is List && pair.length >= 2) {
          final double? lng = _asDouble(pair[0]);
          final double? lat = _asDouble(pair[1]);
          if (lat != null && lng != null) {
            parsedPoints.add(LatLng(lat, lng));
          }
        }
      }
      if (parsedPoints.length < 2) {
        return approximateFallback(waypoints);
      }

      final double? distanceMeters = _asDouble(firstRoute['distance']);
      final double? durationSeconds = _asDouble(firstRoute['duration']);
      final double distanceKm = distanceMeters != null
          ? distanceMeters / 1000.0
          : totalHaversineKm(parsedPoints);
      final int durationMinutes = durationSeconds != null
          ? (durationSeconds / 60.0).round().clamp(1, 1440)
          : ((distanceKm / 40.0) * 60).round().clamp(5, 1440);

      final RouteResult result = RouteResult(
        points: List<LatLng>.unmodifiable(parsedPoints),
        distanceKm: distanceKm,
        durationMinutes: durationMinutes,
        isApproximate: false,
      );
      _cache[key] = result;
      return result;
    } on Object {
      return approximateFallback(waypoints);
    }
  }

  static double? _asDouble(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw.trim());
    return null;
  }
}
