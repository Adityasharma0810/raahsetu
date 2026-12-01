// The backend historically encoded Decimal columns as JSON strings. These
// fixtures keep that wire format under test so the app works with either form.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:raahsetu/core/api/api_client.dart';
import 'package:raahsetu/data/repositories/bookings_api_repository.dart';
import 'package:raahsetu/data/repositories/shipments_api_repository.dart';
import 'package:raahsetu/data/repositories/trips_api_repository.dart';
import 'package:raahsetu/data/repositories/vehicles_api_repository.dart';
import 'package:raahsetu/models/freight_state.dart';

Map<String, dynamic> _shipment() => <String, dynamic>{
      'id': 'S-1',
      'shipper_id': 'U-1',
      'pickup_location': 'Tumakuru',
      'pickup_latitude': 13.2,
      'pickup_longitude': 77.1,
      'destination': 'Nelamangala',
      'destination_latitude': 13.0,
      'destination_longitude': 77.0,
      'goods_type': 'Rice',
      'quantity_kg': '1000.00',
      'is_perishable': false,
      'urgency': 'normal',
      'pickup_time': '2026-12-01T09:00:00Z',
      'delivery_deadline': '2026-12-02T09:00:00Z',
      'vehicle_preference': 'truck',
      'additional_notes': '',
      'status': 'pending',
      'created_at': '2026-11-30T09:00:00Z',
      'updated_at': '2026-11-30T09:00:00Z',
    };

Map<String, dynamic> _vehicle() => <String, dynamic>{
      'id': 'V-1',
      'transporter_id': 'U-2',
      'vehicle_name': 'TN-01-AB-1234',
      'vehicle_type': 'truck',
      'capacity_kg': '12000.00',
      'capacity_m3': '45.50',
      'fuel_type': 'diesel',
      'dimensions': '6x2x2',
      'status': 'available',
      'current_location_name': 'Bengaluru',
      'current_latitude': '12.97',
      'current_longitude': '77.59',
      'available_from': '2026-12-01T09:00:00Z',
      'available_until': '2026-12-05T09:00:00Z',
      'max_trip_duration_hours': '10.25',
      'return_available_from': null,
      'cargo_restrictions': null,
      'created_at': '2026-11-30T09:00:00Z',
      'updated_at': '2026-11-30T09:00:00Z',
    };

Map<String, dynamic> _trip() => <String, dynamic>{
      'id': 'T-1',
      'vehicle_id': 'V-1',
      'optimization_run_id': null,
      'status': 'proposed',
      'total_distance_km': '120.75',
      'estimated_duration_hours': '3.50',
      'estimated_total_cost': '4500.00',
      'actual_total_cost': '4700.25',
      'total_cargo_kg': '950.00',
      'proposed_at': '2026-11-30T09:00:00Z',
      'accepted_at': null,
      'started_at': null,
      'completed_at': null,
      'created_at': '2026-11-30T09:00:00Z',
      'updated_at': '2026-11-30T09:00:00Z',
      'trip_stops': <dynamic>[],
      'trip_orders': <dynamic>[],
      'vehicle': null,
    };

Map<String, dynamic> _booking() => <String, dynamic>{
      'id': 'B-1',
      'trip_id': 'T-1',
      'shipper_id': 'U-1',
      'status': 'pending',
      'estimated_cost': '4500.00',
      'confirmed_cost': '4600.50',
      'accepted_at': null,
      'cancelled_at': null,
      'created_at': '2026-11-30T09:00:00Z',
      'updated_at': '2026-11-30T09:00:00Z',
    };

Map<String, dynamic> _porterProfile() => <String, dynamic>{
      'id': 'U-2',
      'name': 'Test Porter',
      'business_name': 'Test Transport',
      'phone': '9999999999',
      'registration_number': 'TN-01-AB-1234',
      'vehicle_type': 'truck',
      'capacity_kg': '12000.00',
      'capacity_m3': '45.50',
      'fuel_type': 'diesel',
      'dimensions': '6x2x2',
      'location_name': 'Bengaluru',
      'latitude': '12.97',
      'longitude': '77.59',
      'is_available': true,
      'is_online': false,
      'last_seen': '2026-11-30T09:00:00Z',
      'joined_at': '2026-01-01T00:00:00Z',
      'today_earnings': '1250.75',
      'completed_trips': '12',
    };

class DecimalStringApiClient extends ApiClient {
  static http.Response _json(Object body) => http.Response(
        jsonEncode(body),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      );

  @override
  Future<http.Response> get(String path, {Map<String, String>? query}) async {
    switch (path) {
      case '/api/shipments':
        return _json(<dynamic>[_shipment()]);
      case '/api/vehicles':
        return _json(<dynamic>[_vehicle()]);
      case '/api/trips':
        return _json(<dynamic>[_trip()]);
      case '/api/bookings':
        return _json(<dynamic>[_booking()]);
      default:
        throw StateError('Unexpected GET $path');
    }
  }
}

void main() {
  test('ShipmentDto and ShipmentModel parse string decimals', () {
    final Map<String, dynamic> json = _shipment();
    expect(ShipmentDto.fromJson(json).quantityKg, 1000.0);
    expect(ShipmentModel.fromJson(json).quantityKg, 1000.0);
  });

  test('VehicleDto and ApiVehicleModel parse string decimals', () {
    final Map<String, dynamic> json = _vehicle();
    final VehicleDto dto = VehicleDto.fromJson(json);
    final ApiVehicleModel model = ApiVehicleModel.fromJson(json);
    expect(dto.capacityKg, 12000.0);
    expect(dto.capacityM3, 45.5);
    expect(dto.maxTripDurationHours, 10.25);
    expect(model.capacityKg, 12000.0);
    expect(model.capacityM3, 45.5);
    expect(model.currentLatitude, 12.97);
    expect(model.maxTripDurationHours, 10.25);
  });

  test('TripDto and TripModel parse string decimals', () {
    final Map<String, dynamic> json = _trip();
    final TripDto dto = TripDto.fromJson(json);
    final TripModel model = TripModel.fromJson(json);
    expect(dto.totalDistanceKm, 120.75);
    expect(dto.estimatedDurationHours, 3.5);
    expect(dto.estimatedTotalCost, 4500.0);
    expect(dto.actualTotalCost, 4700.25);
    expect(dto.totalCargoKg, 950.0);
    expect(model.distanceKm, 120.75);
    expect(model.totalCargoKg, 950.0);
  });

  test('BookingDto parses string decimals', () {
    final BookingDto dto = BookingDto.fromJson(_booking());
    expect(dto.estimatedCost, 4500.0);
    expect(dto.confirmedCost, 4600.5);
  });

  test('PorterApiProfile parses string decimals, counts and dates', () {
    final PorterApiProfile profile = PorterApiProfile.fromJson(_porterProfile());
    expect(profile.capacityKg, 12000.0);
    expect(profile.capacityM3, 45.5);
    expect(profile.todayEarnings, 1250.75);
    expect(profile.completedTrips, 12);
    expect(profile.lastSeen!.isUtc, isTrue);
  });

  test('repositories parse the same string decimals from API responses', () async {
    final DecimalStringApiClient api = DecimalStringApiClient();
    expect((await ShipmentsApiRepository(apiClient: api).listShipments()).single.quantityKg, 1000.0);
    expect((await VehiclesApiRepository(apiClient: api).listVehicles()).single.capacityKg, 12000.0);
    expect((await TripsApiRepository(apiClient: api).listTrips()).single.totalDistanceKm, 120.75);
    expect((await BookingsApiRepository(apiClient: api).listBookings()).single.estimatedCost, 4500.0);
  });
}
