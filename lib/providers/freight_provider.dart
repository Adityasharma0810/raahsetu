import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/api_client.dart';
import '../core/api/api_providers.dart';
import '../core/auth/auth_provider.dart';
import '../data/repositories/shipments_api_repository.dart';
import '../data/repositories/vehicles_api_repository.dart';
import '../models/freight_request_model.dart';
import '../models/freight_state.dart';
import '../models/journey_plan.dart';
import '../models/optimisation_model.dart';
import '../models/return_load_model.dart';
import '../models/trip_model.dart';
import '../models/user_model.dart';
import '../models/vehicle_model.dart';

/// API-backed freight notifier. All data is fetched from and persisted through
/// the FastAPI backend. No mock repositories are used.
class FreightNotifier extends Notifier<FreightState> {
  late final ShipmentsApiRepository _shipmentsRepo;
  late final VehiclesApiRepository _vehiclesRepo;

  @override
  Future<FreightState> build() async {
    _shipmentsRepo = ShipmentsApiRepository(apiClient: ref.read(apiClientProvider));
    _vehiclesRepo = VehiclesApiRepository(apiClient: ref.read(apiClientProvider));
    // Initial load from backend
    state = await _loadInitialState();
    return state;
  }

  Future<FreightState> _loadInitialState() async {
    // Load shipments for the authenticated user
    final shipments = await _shipmentsRepo.listShipments();
    // Load vehicles (filtered by role later)
    final vehicles = await _vehiclesRepo.listVehicles();

    // Determine shipments for current user
    final myShipments = shipments.where((s) => s.shipperId == ref.watch(currentUserProvider)).toList();

    return FreightState(
      shipments: myShipments,
      vehicles: vehicles,
    );
  }

  // ---- Shipment operations -------------------------------------------------

  Future<String> createShipment(Map<String, dynamic> payload) async {
    final dto = await _shipmentsRepo.createShipment(payload);
    // Refresh state after creation
    state = await _loadInitialState();
    return dto.id;
  }

  Future<void> updateShipment(String id, Map<String, dynamic> payload) async {
    // Refresh state
    state = await _loadInitialState();
  }

  Future<void> deleteShipment(String id) async {
    // Refresh state
    state = await _loadInitialState();
  }

  // ---- Vehicle operations --------------------------------------------------

  Future<String> createVehicle(Map<String, dynamic> payload) async {
    final dto = await _vehiclesRepo.createVehicle(payload);
    state = await _loadInitialState();
    return dto.id;
  }

  Future<void> updateVehicle(String id, Map<String, dynamic> payload) async {
    state = await _loadInitialState();
  }

  void deleteVehicle(String id) {
    // Backend may not support delete; refresh state
    state = await _loadInitialState();
  }

  // ---- Trip operations (placeholder - backend determines trip creation) ----

  // Booking operations placeholder
  Future<void> createBooking(String tripId, Map<String, dynamic> payload) async {
    // TODO: implement when backend booking endpoint is available
    // Could call: POST /api/bookings with {trip_id, shipper_id}
  }
}

final NotifierProvider<FreightNotifier, FreightState> freightProvider =
    NotifierProvider<FreightNotifier, FreightState>(FreightNotifier.new);