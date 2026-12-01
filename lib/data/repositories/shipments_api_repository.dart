import 'dart:convert';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/json_parsing.dart';

class ShipmentDto {
  final String id;
  final String shipperId;
  final String pickupLocation;
  final double pickupLatitude;
  final double pickupLongitude;
  final String destination;
  final double destinationLatitude;
  final double destinationLongitude;
  final String goodsType;
  final double quantityKg;
  final bool? isPerishable;
  final String? urgency;
  final String pickupTime;
  final String deliveryDeadline;
  final String? vehiclePreference;
  final String? additionalNotes;
  final String? status;
  final String? createdAt;
  final String? updatedAt;

  ShipmentDto({
    required this.id,
    required this.shipperId,
    required this.pickupLocation,
    required this.pickupLatitude,
    required this.pickupLongitude,
    required this.destination,
    required this.destinationLatitude,
    required this.destinationLongitude,
    required this.goodsType,
    required this.quantityKg,
    this.isPerishable,
    this.urgency,
    required this.pickupTime,
    required this.deliveryDeadline,
    this.vehiclePreference,
    this.additionalNotes,
    this.status,
    this.createdAt,
    this.updatedAt,
  });

  factory ShipmentDto.fromJson(Map<String, dynamic> json) {
    return ShipmentDto(
      id: json['id'] as String,
      shipperId: json['shipper_id'] as String,
      pickupLocation: json['pickup_location'] as String,
      pickupLatitude:
          parseDoubleRequired(json['pickup_latitude'], 'pickup_latitude'),
      pickupLongitude:
          parseDoubleRequired(json['pickup_longitude'], 'pickup_longitude'),
      destination: json['destination'] as String,
      destinationLatitude:
          parseDoubleRequired(json['destination_latitude'], 'destination_latitude'),
      destinationLongitude: parseDoubleRequired(
          json['destination_longitude'], 'destination_longitude'),
      goodsType: json['goods_type'] as String,
      quantityKg: parseDoubleRequired(json['quantity_kg'], 'quantity_kg'),
      isPerishable: json['is_perishable'] as bool?,
      urgency: json['urgency'] as String?,
      pickupTime: json['pickup_time'] as String,
      deliveryDeadline: json['delivery_deadline'] as String,
      vehiclePreference: json['vehicle_preference'] as String?,
      additionalNotes: json['additional_notes'] as String?,
      status: json['status'] as String?,
      createdAt: json['created_at'] as String?,
      updatedAt: json['updated_at'] as String?,
    );
  }
}

class ShipmentsApiRepository {
  ShipmentsApiRepository({required this.apiClient});
  final ApiClient apiClient;

  Future<List<ShipmentDto>> listShipments({String? status}) async {
    final query = <String, String>{};
    if (status != null) query['status'] = status;
    final res = await apiClient.get('/api/shipments', query: query.isEmpty ? null : query);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final list = jsonDecode(res.body) as List<dynamic>;
      return list.map((e) => ShipmentDto.fromJson(e as Map<String, dynamic>)).toList();
    }
    throw Exception('Failed to load shipments: ${res.statusCode} ${res.body}');
  }

  Future<ShipmentDto> createShipment(Map<String, dynamic> payload) async {
    final res = await apiClient.post('/api/shipments', body: payload);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return ShipmentDto.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw ApiException(res.statusCode, res.body);
  }

  Future<ShipmentDto> updateShipment(String id, Map<String, dynamic> payload) async {
    final res = await apiClient.patch('/api/shipments/$id', body: payload);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return ShipmentDto.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception('Failed to update shipment: ${res.statusCode} ${res.body}');
  }

  Future<void> deleteShipment(String id) async {
    final res = await apiClient.delete('/api/shipments/$id');
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    throw Exception('Failed to delete shipment: ${res.statusCode} ${res.body}');
  }

  Future<ShipmentDto> cancelShipment(String id) async {
    final res = await apiClient.patch('/api/shipments/$id/cancel');
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return ShipmentDto.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception('Failed to cancel shipment: ${res.statusCode} ${res.body}');
  }
}
