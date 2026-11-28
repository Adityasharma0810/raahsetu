// Legacy demo vehicle types.

enum VehicleType {
  miniTruck('Mini truck', 2000, 8),
  truck('Truck', 5000, 18),
  tempo('Tempo', 1000, 4.5),
  tractorTrailer('Tractor + trailer', 2500, 10),
  pickup('Pickup', 750, 2.5);

  const VehicleType(this.label, this.defaultCapacityKg, this.defaultCapacityM3);

  final String label;
  final double defaultCapacityKg;
  final double defaultCapacityM3;
}

/// Type alias kept for backward compatibility with screens that use VehicleModel.
typedef VehicleModel = DemoVehicleModel;

class DemoVehicleModel {
  const DemoVehicleModel({
    required this.id,
    required this.type,
    required this.registrationNumber,
    required this.capacityKg,
    required this.capacityM3,
    required this.fuelType,
    required this.bodyType,
    this.dimensions = '8 ft × 5 ft × 5 ft',
  });

  final String id;
  final VehicleType type;
  final String registrationNumber;
  final double capacityKg;
  final double capacityM3;
  final String fuelType;
  final String bodyType;
  final String dimensions;

  String get displayName => type.label;

  String get shortLabel => '${type.label} • $registrationNumber';

  DemoVehicleModel copyWith({
    VehicleType? type,
    String? registrationNumber,
    double? capacityKg,
    double? capacityM3,
    String? fuelType,
    String? bodyType,
    String? dimensions,
  }) {
    return DemoVehicleModel(
      id: id,
      type: type ?? this.type,
      registrationNumber: registrationNumber ?? this.registrationNumber,
      capacityKg: capacityKg ?? this.capacityKg,
      capacityM3: capacityM3 ?? this.capacityM3,
      fuelType: fuelType ?? this.fuelType,
      bodyType: bodyType ?? this.bodyType,
      dimensions: dimensions ?? this.dimensions,
    );
  }
}
