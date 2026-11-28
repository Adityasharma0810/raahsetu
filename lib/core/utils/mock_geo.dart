import 'dart:math' as math;

import '../../models/app_location.dart';
import '../../models/freight_request_model.dart';
import '../../models/journey_plan.dart';
import 'locations.dart';

/// Deterministic, illustrative geography helpers.
///
/// RaahSetu never calls a mapping provider in this demo. Road distances are
/// selected from a small demo matrix and all values are explicitly labelled
/// as illustrative in the UI.
abstract final class MockGeo {
  static const Map<String, double> _knownDistances = <String, double>{
    'hoskote|tumakuru': 148,
    'devanahalli|tumakuru': 105,
    'doddaballapur|tumakuru': 78,
    'nelamangala|tumakuru': 66,
    'bengaluru|tumakuru': 96,
    'chikkaballapur|tumakuru': 132,
    'bengaluru|hoskote': 34,
    'devanahalli|hoskote': 38,
    'doddaballapur|hoskote': 46,
    'chikkaballapur|hoskote': 48,
    'hoskote|nelamangala': 58,
    'bengaluru|devanahalli': 42,
    'chikkaballapur|devanahalli': 32,
    'devanahalli|doddaballapur': 24,
    'devanahalli|nelamangala': 44,
    'doddaballapur|nelamangala': 26,
    'bengaluru|doddaballapur': 40,
    'bengaluru|nelamangala': 25,
    'chikkaballapur|nelamangala': 78,
    'bengaluru|chikkaballapur': 62,
    'bengaluru|ramanagara': 50,
    'bengaluru|jigani': 32,
    'bengaluru|whitefield': 24,
    'bengaluru|peenya': 16,
    'bengaluru|bidadi': 30,
    'bengaluru|magadi': 44,
    'hoskote|whitefield': 26,
    'hoskote|ramanagara': 74,
    'chikkaballapur|doddaballapur': 56,
    'ramanagara|tumakuru': 86,
    'jigani|whitefield': 34,
    'bidadi|jigani': 28,
    'hoskote|peenya': 42,
    'doddaballapur|whitefield': 54,
    'magadi|nelamangala': 32,
  };

  static String _key(String a, String b) {
    final List<String> pair = <String>[a, b]..sort();
    return '${pair[0]}|${pair[1]}';
  }

  static double distanceKm(AppLocation a, AppLocation b) {
    if (a.id == b.id) return 0;
    final double? known = _knownDistances[_key(a.id, b.id)];
    if (known != null) return known;
    final double dx = a.mapX - b.mapX;
    final double dy = a.mapY - b.mapY;
    return (math.sqrt(dx * dx + dy * dy) * 185).roundToDouble();
  }

  static int durationMin(double distanceKm) {
    return ((distanceKm / 45) * 60 + 20).round();
  }

  static int directDurationMin(AppLocation a, AppLocation b) {
    final double km = distanceKm(a, b);
    if (a.id == Locations.tumakuru.id && b.id == Locations.hoskote.id) {
      return 240;
    }
    if (a.id == Locations.hoskote.id && b.id == Locations.tumakuru.id) {
      return 240;
    }
    return durationMin(km);
  }

  static String distanceLabel(AppLocation a, AppLocation b) =>
      '${distanceKm(a, b).round()} km';

  /// A simple insertion-detour estimate for a load against a journey.
  static double detourKm(FreightRequest request, JourneyPlan journey) {
    final double direct = distanceKm(journey.from, journey.to);
    final double withStops =
        distanceKm(journey.from, request.pickup) +
        distanceKm(request.pickup, request.delivery) +
        distanceKm(request.delivery, journey.to);
    return math.max(0, withStops - direct);
  }

  static double clampMap(double value) => value.clamp(0.06, 0.94);

  static List<AppLocation> uniqueLocations(List<AppLocation> locations) {
    final List<AppLocation> result = <AppLocation>[];
    for (final AppLocation location in locations) {
      if (!result.contains(location)) result.add(location);
    }
    return result;
  }
}
