// Legacy demo porter model. The API-backed PorterApiProfile is in freight_state.dart.

import 'app_location.dart';
import 'freight_request_model.dart';
import 'vehicle_model.dart';

/// Type alias kept for backward compatibility with screens that use PorterModel.
typedef PorterModel = DemoPorterModel;

class DemoPorterModel {
  const DemoPorterModel({
    required this.id,
    required this.name,
    required this.phone,
    required this.vehicle,
    required this.currentLocation,
    required this.rating,
    required this.completedTrips,
    required this.etaMinutes,
    required this.availableSpaceKg,
    required this.corridors,
    required this.acceptedCargo,
    required this.experienceYears,
    required this.totalEarnings,
    required this.initials,
    this.isAvailable = true,
  });

  final String id;
  final String name;
  final String phone;
  final DemoVehicleModel vehicle;
  final AppLocation currentLocation;
  final double rating;
  final int completedTrips;
  final int etaMinutes;
  final double availableSpaceKg;
  final List<String> corridors;
  final List<CargoCategory> acceptedCargo;
  final int experienceYears;
  final double totalEarnings;
  final String initials;
  final bool isAvailable;

  double get capacityKg => vehicle.capacityKg;
  double get capacityM3 => vehicle.capacityM3;

  DemoPorterModel copyWith({
    String? name,
    String? phone,
    DemoVehicleModel? vehicle,
    AppLocation? currentLocation,
    double? rating,
    int? completedTrips,
    int? etaMinutes,
    double? availableSpaceKg,
    List<String>? corridors,
    List<CargoCategory>? acceptedCargo,
    int? experienceYears,
    double? totalEarnings,
    String? initials,
    bool? isAvailable,
  }) {
    return DemoPorterModel(
      id: id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      vehicle: vehicle ?? this.vehicle,
      currentLocation: currentLocation ?? this.currentLocation,
      rating: rating ?? this.rating,
      completedTrips: completedTrips ?? this.completedTrips,
      etaMinutes: etaMinutes ?? this.etaMinutes,
      availableSpaceKg: availableSpaceKg ?? this.availableSpaceKg,
      corridors: corridors ?? this.corridors,
      acceptedCargo: acceptedCargo ?? this.acceptedCargo,
      experienceYears: experienceYears ?? this.experienceYears,
      totalEarnings: totalEarnings ?? this.totalEarnings,
      initials: initials ?? this.initials,
      isAvailable: isAvailable ?? this.isAvailable,
    );
  }
}
