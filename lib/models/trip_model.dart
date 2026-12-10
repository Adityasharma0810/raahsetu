import 'app_location.dart';
import 'freight_request_model.dart';

enum TripStatus {
  upcoming('Upcoming'),
  inProgress('In progress'),
  completed('Completed'),
  cancelled('Cancelled');

  const TripStatus(this.label);

  final String label;

  bool get isActive =>
      this == TripStatus.upcoming || this == TripStatus.inProgress;
}

enum StopType { start, pickup, delivery, end }

class TripStop {
  const TripStop({
    required this.id,
    required this.sequence,
    required this.type,
    required this.location,
    required this.label,
    this.requestId,
    this.cargoName,
    this.scheduledAt,
    this.completed = false,
    this.loads = const <String>[],
    this.isReturnLeg = false,
  });

  final String id;
  final int sequence;
  final StopType type;
  final AppLocation location;
  final String label;
  final String? requestId;
  final String? cargoName;
  final DateTime? scheduledAt;
  final bool completed;

  /// Multiple requests can be handled at one stop (e.g. two deliveries at
  /// the same mandi).
  final List<String> loads;
  final bool isReturnLeg;

  TripStop copyWith({
    int? sequence,
    String? label,
    bool? completed,
    DateTime? scheduledAt,
  }) {
    return TripStop(
      id: id,
      sequence: sequence ?? this.sequence,
      type: type,
      location: location,
      label: label ?? this.label,
      requestId: requestId,
      cargoName: cargoName,
      scheduledAt: scheduledAt ?? this.scheduledAt,
      completed: completed ?? this.completed,
      loads: loads,
      isReturnLeg: isReturnLeg,
    );
  }
}

class Trip {
  const Trip({
    required this.id,
    required this.porterId,
    required this.start,
    required this.end,
    required this.requestIds,
    required this.totalWeightKg,
    required this.totalVolumeM3,
    required this.distanceKm,
    required this.durationMin,
    required this.expectedEarnings,
    required this.status,
    required this.departure,
    required this.stops,
    required this.vehicleLabel,
    required this.vehicleNumber,
    required this.capacityKg,
    required this.capacityM3,
    this.actualEarnings,
    this.completedAt,
    this.needsReoptimisation = false,
    this.isReturnTrip = false,
    this.notes = '',
  });

  final String id;
  final String porterId;
  final AppLocation start;
  final AppLocation end;
  final List<String> requestIds;
  final double totalWeightKg;
  final double totalVolumeM3;
  final double distanceKm;
  final int durationMin;
  final double expectedEarnings;
  final double? actualEarnings;
  final TripStatus status;
  final DateTime departure;
  final DateTime? completedAt;
  final List<TripStop> stops;
  final String vehicleLabel;
  final String vehicleNumber;
  final double capacityKg;
  final double capacityM3;
  final bool needsReoptimisation;
  final bool isReturnTrip;
  final String notes;

  double get weightUtilisation =>
      capacityKg <= 0 ? 0 : (totalWeightKg / capacityKg).clamp(0, 1.2);

  double get volumeUtilisation =>
      capacityM3 <= 0 ? 0 : (totalVolumeM3 / capacityM3).clamp(0, 1.2);

  int get cargoCount => requestIds.length;

  double get displayEarnings => actualEarnings ?? expectedEarnings;

  Trip copyWith({
    AppLocation? start,
    AppLocation? end,
    List<String>? requestIds,
    double? totalWeightKg,
    double? totalVolumeM3,
    double? distanceKm,
    int? durationMin,
    double? expectedEarnings,
    double? actualEarnings,
    TripStatus? status,
    DateTime? completedAt,
    List<TripStop>? stops,
    bool? needsReoptimisation,
    bool? isReturnTrip,
    String? notes,
  }) {
    return Trip(
      id: id,
      porterId: porterId,
      start: start ?? this.start,
      end: end ?? this.end,
      requestIds: requestIds ?? this.requestIds,
      totalWeightKg: totalWeightKg ?? this.totalWeightKg,
      totalVolumeM3: totalVolumeM3 ?? this.totalVolumeM3,
      distanceKm: distanceKm ?? this.distanceKm,
      durationMin: durationMin ?? this.durationMin,
      expectedEarnings: expectedEarnings ?? this.expectedEarnings,
      actualEarnings: actualEarnings ?? this.actualEarnings,
      status: status ?? this.status,
      departure: departure,
      completedAt: completedAt ?? this.completedAt,
      stops: stops ?? this.stops,
      vehicleLabel: vehicleLabel,
      vehicleNumber: vehicleNumber,
      capacityKg: capacityKg,
      capacityM3: capacityM3,
      needsReoptimisation: needsReoptimisation ?? this.needsReoptimisation,
      isReturnTrip: isReturnTrip ?? this.isReturnTrip,
      notes: notes ?? this.notes,
    );
  }

  /// Builds a lightweight trip used by the "quick accept" action.
  factory Trip.quick({
    required String id,
    required String porterId,
    required FreightRequest request,
    required String vehicleLabel,
    required String vehicleNumber,
    required double capacityKg,
    required double capacityM3,
    required DateTime departure,
  }) {
    final int duration = (request.distanceKm / 42 * 60).round() + 20;
    return Trip(
      id: id,
      porterId: porterId,
      start: request.pickup,
      end: request.delivery,
      requestIds: <String>[request.id],
      totalWeightKg: request.weightKg,
      totalVolumeM3: request.volumeM3,
      distanceKm: request.distanceKm,
      durationMin: duration,
      expectedEarnings: request.estimatedPrice,
      status: TripStatus.upcoming,
      departure: departure,
      stops: <TripStop>[
        TripStop(
          id: '$id-S1',
          sequence: 1,
          type: StopType.start,
          location: request.pickup,
          label: 'Start',
          requestId: request.id,
          cargoName: request.cargoName,
          scheduledAt: departure,
          loads: <String>[request.cargoName],
        ),
        TripStop(
          id: '$id-S2',
          sequence: 2,
          type: StopType.delivery,
          location: request.delivery,
          label: 'Delivery',
          requestId: request.id,
          cargoName: request.cargoName,
          scheduledAt: departure.add(Duration(minutes: duration)),
          loads: <String>[request.cargoName],
        ),
      ],
      vehicleLabel: vehicleLabel,
      vehicleNumber: vehicleNumber,
      capacityKg: capacityKg,
      capacityM3: capacityM3,
      notes: 'Quick-accepted load from the route feed.',
    );
  }
}
