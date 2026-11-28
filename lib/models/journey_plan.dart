// Journey plan used by the porter journey setup and optimiser screens.
// Not yet persisted to the backend; kept locally in the provider state.

import 'app_location.dart';
import 'vehicle_model.dart';

class JourneyPlan {
  JourneyPlan({
    required this.from,
    required this.to,
    required this.departure,
    required this.vehicleType,
    required this.registrationNumber,
    required this.capacityKg,
    required this.capacityM3,
    required this.fuelType,
    required this.preferredRoute,
    required this.cargoCompatibility,
    required this.directDistanceKm,
    required this.directDurationMin,
    required this.maxDetourKm,
    this.bookedWeightKg = 0,
    this.bookedVolumeM3 = 0,
  });

  final AppLocation from;
  final AppLocation to;
  final DateTime departure;
  final VehicleType vehicleType;
  final String registrationNumber;
  final double capacityKg;
  final double capacityM3;
  final String fuelType;
  final String preferredRoute;
  final String cargoCompatibility;
  final double directDistanceKm;
  final int directDurationMin;
  final int maxDetourKm;
  final double bookedWeightKg;
  final double bookedVolumeM3;

  int get maxDurationMin => (directDurationMin * 1.5).round();

  double get weightUtilisation =>
      capacityKg <= 0 ? 0 : (bookedWeightKg / capacityKg).clamp(0, 1);

  double get volumeUtilisation =>
      capacityM3 <= 0 ? 0 : (bookedVolumeM3 / capacityM3).clamp(0, 1);

  double get availableWeightKg =>
      (capacityKg - bookedWeightKg).clamp(0, capacityKg);

  JourneyPlan copyWith({
    AppLocation? from,
    AppLocation? to,
    DateTime? departure,
    VehicleType? vehicleType,
    String? registrationNumber,
    double? capacityKg,
    double? capacityM3,
    String? fuelType,
    String? preferredRoute,
    String? cargoCompatibility,
    double? directDistanceKm,
    int? directDurationMin,
    int? maxDetourKm,
    double? bookedWeightKg,
    double? bookedVolumeM3,
  }) {
    return JourneyPlan(
      from: from ?? this.from,
      to: to ?? this.to,
      departure: departure ?? this.departure,
      vehicleType: vehicleType ?? this.vehicleType,
      registrationNumber: registrationNumber ?? this.registrationNumber,
      capacityKg: capacityKg ?? this.capacityKg,
      capacityM3: capacityM3 ?? this.capacityM3,
      fuelType: fuelType ?? this.fuelType,
      preferredRoute: preferredRoute ?? this.preferredRoute,
      cargoCompatibility: cargoCompatibility ?? this.cargoCompatibility,
      directDistanceKm: directDistanceKm ?? this.directDistanceKm,
      directDurationMin: directDurationMin ?? this.directDurationMin,
      maxDetourKm: maxDetourKm ?? this.maxDetourKm,
      bookedWeightKg: bookedWeightKg ?? this.bookedWeightKg,
      bookedVolumeM3: bookedVolumeM3 ?? this.bookedVolumeM3,
    );
  }
}
