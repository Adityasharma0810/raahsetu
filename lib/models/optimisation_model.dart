import 'app_location.dart';
import 'trip_model.dart';

class OptimisationCandidate {
  const OptimisationCandidate({
    required this.requestId,
    required this.cargoName,
    required this.pickup,
    required this.delivery,
    required this.weightKg,
    required this.volumeM3,
    required this.earnings,
    required this.detourKm,
    required this.accepted,
    this.reason = '',
    this.perishable = false,
  });

  final String requestId;
  final String cargoName;
  final AppLocation pickup;
  final AppLocation delivery;
  final double weightKg;
  final double volumeM3;
  final double earnings;
  final double detourKm;
  final bool accepted;
  final String reason;
  final bool perishable;
}

class OptimisationStop {
  const OptimisationStop({
    required this.code,
    required this.type,
    required this.location,
    required this.title,
    required this.subtitle,
    required this.cumulativeKm,
    this.requestId,
    this.window,
    this.loads = const <String>[],
  });

  final String code;
  final StopType type;
  final AppLocation location;
  final String title;
  final String subtitle;
  final double cumulativeKm;
  final String? requestId;
  final String? window;
  final List<String> loads;
}

class RouteComparison {
  const RouteComparison({
    required this.label,
    required this.distanceKm,
    required this.durationMin,
    required this.utilisationPercent,
    required this.feasible,
    required this.note,
    this.recommended = false,
  });

  final String label;
  final double distanceKm;
  final int durationMin;
  final int utilisationPercent;
  final bool feasible;
  final String note;
  final bool recommended;
}

class OptimisationResult {
  const OptimisationResult({
    required this.considered,
    required this.accepted,
    required this.totalWeightKg,
    required this.totalVolumeM3,
    required this.weightUtilisation,
    required this.volumeUtilisation,
    required this.distanceKm,
    required this.durationMin,
    required this.directDurationMin,
    required this.pickups,
    required this.deliveries,
    required this.emptyKmAvoided,
    required this.additionalEarnings,
    required this.stops,
    required this.comparisons,
    required this.selectedRequestIds,
    required this.candidates,
  });

  final int considered;
  final int accepted;
  final double totalWeightKg;
  final double totalVolumeM3;
  final int weightUtilisation;
  final int volumeUtilisation;
  final double distanceKm;
  final int durationMin;
  final int directDurationMin;
  final int pickups;
  final int deliveries;
  final double emptyKmAvoided;
  final double additionalEarnings;
  final List<OptimisationStop> stops;
  final List<RouteComparison> comparisons;
  final List<String> selectedRequestIds;
  final List<OptimisationCandidate> candidates;

  int get additionalMinutes => durationMin - directDurationMin;

  String get sequenceLabel =>
      stops.map((OptimisationStop stop) => stop.code).join(' → ');
}
