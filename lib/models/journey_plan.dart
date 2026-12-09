// Journey plan used by the porter journey setup and optimizer screens.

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
    required this.cargoCompatibility,
    required this.directDistanceKm,
    required this.directDurationMin,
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
  final String cargoCompatibility;
  final double directDistanceKm;
  final int directDurationMin;
  final double bookedWeightKg;
  final double bookedVolumeM3;

  static const int maxEnRouteExtensionMin = 120;

  int get maxDurationMin => (directDurationMin * 1.5).round();

  int get maxAvailabilityDurationMin => maxDurationMin + maxEnRouteExtensionMin;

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
    String? cargoCompatibility,
    double? directDistanceKm,
    int? directDurationMin,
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
      cargoCompatibility: cargoCompatibility ?? this.cargoCompatibility,
      directDistanceKm: directDistanceKm ?? this.directDistanceKm,
      directDurationMin: directDurationMin ?? this.directDurationMin,
      bookedWeightKg: bookedWeightKg ?? this.bookedWeightKg,
      bookedVolumeM3: bookedVolumeM3 ?? this.bookedVolumeM3,
    );
  }
}
