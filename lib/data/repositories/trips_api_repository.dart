import 'dart:convert';

import '../../core/api/api_client.dart';

class TripDto {
  final String id;
  final String vehicleId;
  final String status;
  final double? totalDistanceKm;
  final double? estimatedDurationHours;
  final double? estimatedTotalCost;
  final double? actualTotalCost;
  final double? totalCargoKg;
  final String? proposedAt;
  final String? acceptedAt;
  final String? startedAt;
  final String? completedAt;
  final String? createdAt;
  final String? updatedAt;
  final List<Map<String, dynamic>> stops;
  final List<Map<String, dynamic>> orders;
  final Map<String, dynamic>? vehicle;

  TripDto({
    required this.id,
    required this.vehicleId,
    required this.status,
    this.totalDistanceKm,
    this.estimatedDurationHours,
    this.estimatedTotalCost,
    this.actualTotalCost,
    this.totalCargoKg,
    this.proposedAt,
    this.acceptedAt,
    this.startedAt,
    this.completedAt,
    this.createdAt,
    this.updatedAt,
    this.stops = const <Map<String, dynamic>>[],
    this.orders = const <Map<String, dynamic>>[],
    this.vehicle,
  });

  factory TripDto.fromJson(Map<String, dynamic> json) {
    return TripDto(
      id: json['id'] as String,
      vehicleId: json['vehicle_id'] as String,
      status: json['status'] as String? ?? 'proposed',
      totalDistanceKm: json['total_distance_km'] != null
          ? (json['total_distance_km'] as num).toDouble()
          : null,
      estimatedDurationHours: json['estimated_duration_hours'] != null
          ? (json['estimated_duration_hours'] as num).toDouble()
          : null,
      estimatedTotalCost: json['estimated_total_cost'] != null
          ? (json['estimated_total_cost'] as num).toDouble()
          : null,
      actualTotalCost: json['actual_total_cost'] != null
          ? (json['actual_total_cost'] as num).toDouble()
          : null,
      totalCargoKg: json['total_cargo_kg'] != null
          ? (json['total_cargo_kg'] as num).toDouble()
          : null,
      proposedAt: json['proposed_at'] as String?,
      acceptedAt: json['accepted_at'] as String?,
      startedAt: json['started_at'] as String?,
      completedAt: json['completed_at'] as String?,
      createdAt: json['created_at'] as String?,
      updatedAt: json['updated_at'] as String?,
      stops: (json['trip_stops'] as List<dynamic>? ?? const <dynamic>[])
          .cast<Map<String, dynamic>>(),
      orders: (json['trip_orders'] as List<dynamic>? ?? const <dynamic>[])
          .cast<Map<String, dynamic>>(),
      vehicle: json['vehicle'] as Map<String, dynamic>?,
    );
  }
}

class TripsApiRepository {
  TripsApiRepository({required this.apiClient});
  final ApiClient apiClient;

  /// GET /api/trips
  Future<List<TripDto>> listTrips({String? status}) async {
    final query = <String, String>{};
    if (status != null) query['status'] = status;
    final res = await apiClient.get(
      '/api/trips',
      query: query.isEmpty ? null : query,
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final list = jsonDecode(res.body) as List<dynamic>;
      return list
          .map((e) => TripDto.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw Exception('Failed to load trips: ${res.statusCode} ${res.body}');
  }

  /// GET /api/trips/{id}
  Future<TripDto> getTrip(String id) async {
    final res = await apiClient.get('/api/trips/$id');
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return TripDto.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception('Failed to get trip $id: ${res.statusCode} ${res.body}');
  }

  Future<TripDto> createTrip(Map<String, dynamic> payload) async {
    final res = await apiClient.post('/api/trips', body: payload);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return TripDto.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception('Failed to create trip: ${res.statusCode} ${res.body}');
  }

  Future<TripDto> cancelTrip(String id) async {
    final res = await apiClient.patch('/api/trips/$id/cancel');
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return TripDto.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception('Failed to cancel trip: ${res.statusCode} ${res.body}');
  }

  /// PATCH /api/trips/{id}/accept
  Future<TripDto> acceptTrip(String id) async {
    final res = await apiClient.patch('/api/trips/$id/accept');
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return TripDto.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception(
        'Failed to accept trip $id: ${res.statusCode} ${res.body}');
  }

  /// PATCH /api/trips/{id}/reject
  Future<TripDto> rejectTrip(String id) async {
    final res = await apiClient.patch('/api/trips/$id/reject');
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return TripDto.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception(
        'Failed to reject trip $id: ${res.statusCode} ${res.body}');
  }

  /// PATCH /api/trips/{id}/start
  Future<TripDto> startTrip(String id) async {
    final res = await apiClient.patch('/api/trips/$id/start');
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return TripDto.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception('Failed to start trip $id: ${res.statusCode} ${res.body}');
  }

  /// PATCH /api/trips/{id}/complete
  Future<TripDto> completeTrip(String id) async {
    final res = await apiClient.patch('/api/trips/$id/complete');
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return TripDto.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception(
        'Failed to complete trip $id: ${res.statusCode} ${res.body}');
  }
}
