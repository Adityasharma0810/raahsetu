import 'app_location.dart';

/// A demo route plan. All coordinates are illustrative and are rendered by
/// the app's CustomPainter map, never by a live mapping service.
class RoutePlan {
  const RoutePlan({
    required this.id,
    required this.waypoints,
    required this.distanceKm,
    required this.durationMin,
    this.blockedSegmentIndex,
    this.isAlternative = false,
  });

  final String id;
  final List<AppLocation> waypoints;
  final double distanceKm;
  final int durationMin;
  final int? blockedSegmentIndex;
  final bool isAlternative;

  RoutePlan copyWith({
    List<AppLocation>? waypoints,
    double? distanceKm,
    int? durationMin,
    int? blockedSegmentIndex,
    bool? isAlternative,
  }) {
    return RoutePlan(
      id: id,
      waypoints: waypoints ?? this.waypoints,
      distanceKm: distanceKm ?? this.distanceKm,
      durationMin: durationMin ?? this.durationMin,
      blockedSegmentIndex: blockedSegmentIndex ?? this.blockedSegmentIndex,
      isAlternative: isAlternative ?? this.isAlternative,
    );
  }
}
