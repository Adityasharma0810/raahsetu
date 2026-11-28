import 'dart:convert';

import '../../core/api/api_client.dart';

class BookingDto {
  final String id;
  final String tripId;
  final String shipperId;
  final String status;
  final double? estimatedCost;
  final double? confirmedCost;
  final String? acceptedAt;
  final String? cancelledAt;
  final String? createdAt;
  final String? updatedAt;

  BookingDto({
    required this.id,
    required this.tripId,
    required this.shipperId,
    required this.status,
    this.estimatedCost,
    this.confirmedCost,
    this.acceptedAt,
    this.cancelledAt,
    this.createdAt,
    this.updatedAt,
  });

  factory BookingDto.fromJson(Map<String, dynamic> json) {
    return BookingDto(
      id: json['id'] as String,
      tripId: json['trip_id'] as String,
      shipperId: json['shipper_id'] as String,
      status: json['status'] as String,
      estimatedCost: json['estimated_cost'] != null
          ? (json['estimated_cost'] as num).toDouble()
          : null,
      confirmedCost: json['confirmed_cost'] != null
          ? (json['confirmed_cost'] as num).toDouble()
          : null,
      acceptedAt: json['accepted_at'] as String?,
      cancelledAt: json['cancelled_at'] as String?,
      createdAt: json['created_at'] as String?,
      updatedAt: json['updated_at'] as String?,
    );
  }
}

class BookingsApiRepository {
  BookingsApiRepository({required this.apiClient});
  final ApiClient apiClient;

  /// GET /api/bookings
  Future<List<BookingDto>> listBookings({String? status}) async {
    final query = <String, String>{};
    if (status != null) query['status'] = status;
    final res = await apiClient.get(
      '/api/bookings',
      query: query.isEmpty ? null : query,
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final list = jsonDecode(res.body) as List<dynamic>;
      return list
          .map((e) => BookingDto.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw Exception(
        'Failed to load bookings: ${res.statusCode} ${res.body}');
  }

  /// POST /api/bookings
  Future<BookingDto> createBooking(String tripId) async {
    final res = await apiClient.post(
      '/api/bookings',
      body: <String, dynamic>{'trip_id': tripId},
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return BookingDto.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception(
        'Failed to create booking: ${res.statusCode} ${res.body}');
  }

  /// PATCH /api/bookings/{id}/cancel
  Future<BookingDto> cancelBooking(String id) async {
    final res = await apiClient.patch('/api/bookings/$id/cancel');
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return BookingDto.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception(
        'Failed to cancel booking $id: ${res.statusCode} ${res.body}');
  }
}
