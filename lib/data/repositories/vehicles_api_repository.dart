import 'dart:convert';

import '../../core/api/api_client.dart';

class VehicleDto {
  final String id;
  final String transporterId;
  final String? vehicleName;
  final String vehicleType;
  final double capacityKg;
  final double? capacityM3;
  final String? fuelType;
  final String? dimensions;
  final String? status;
  final String? currentLocationName;
  final double? currentLatitude;
  final double? currentLongitude;
  final String? availableFrom;
  final String? availableUntil;
  final double? maxTripDurationHours;
  final String? returnAvailableFrom;
  final dynamic cargoRestrictions;
  final String? createdAt;
  final String? updatedAt;

  VehicleDto({
    required this.id,
    required this.transporterId,
    this.vehicleName,
    required this.vehicleType,
    required this.capacityKg,
    this.capacityM3,
    this.fuelType,
    this.dimensions,
    this.status,
    this.currentLocationName,
    this.currentLatitude,
    this.currentLongitude,
    this.availableFrom,
    this.availableUntil,
    this.maxTripDurationHours,
    this.returnAvailableFrom,
    this.cargoRestrictions,
    this.createdAt,
    this.updatedAt,
  });

  factory VehicleDto.fromJson(Map<String, dynamic> json) {
    return VehicleDto(
      id: json['id'] as String,
      transporterId: json['transporter_id'] as String,
      vehicleName: json['vehicle_name'] as String?,
      vehicleType: json['vehicle_type'] as String,
      capacityKg: (json['capacity_kg'] as num).toDouble(),
      capacityM3: (json['capacity_m3'] as num?)?.toDouble(),
      fuelType: json['fuel_type'] as String?,
      dimensions: json['dimensions'] as String?,
      status: json['status'] as String?,
      currentLocationName: json['current_location_name'] as String?,
      currentLatitude: json['current_latitude'] != null ? (json['current_latitude'] as num).toDouble() : null,
      currentLongitude: json['current_longitude'] != null ? (json['current_longitude'] as num).toDouble() : null,
      availableFrom: json['available_from'] as String?,
      availableUntil: json['available_until'] as String?,
      maxTripDurationHours: json['max_trip_duration_hours'] != null ? (json['max_trip_duration_hours'] as num).toDouble() : null,
      returnAvailableFrom: json['return_available_from'] as String?,
      cargoRestrictions: json['cargo_restrictions'],
      createdAt: json['created_at'] as String?,
      updatedAt: json['updated_at'] as String?,
    );
  }
}

class VehiclesApiRepository {
  VehiclesApiRepository({required this.apiClient});
  final ApiClient apiClient;

  Future<List<VehicleDto>> listVehicles() async {
    final res = await apiClient.get('/api/vehicles');
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final list = jsonDecode(res.body) as List<dynamic>;
      return list.map((e) => VehicleDto.fromJson(e as Map<String, dynamic>)).toList();
    }
    throw Exception('Failed to load vehicles: ${res.statusCode} ${res.body}');
  }

  Future<VehicleDto> createVehicle(Map<String, dynamic> payload) async {
    final res = await apiClient.post('/api/vehicles', body: payload);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return VehicleDto.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception('Failed to create vehicle: ${res.statusCode} ${res.body}');
  }

  Future<VehicleDto> updateVehicle(String id, Map<String, dynamic> payload) async {
    final res = await apiClient.patch('/api/vehicles/$id', body: payload);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return VehicleDto.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception('Failed to update vehicle: ${res.statusCode} ${res.body}');
  }

  Future<void> deleteVehicle(String id) async {
    final res = await apiClient.delete('/api/vehicles/$id');
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    throw Exception('Failed to delete vehicle: ${res.statusCode} ${res.body}');
  }
}
