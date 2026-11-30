import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/api_providers.dart';
import '../data/repositories/profile_api_repository.dart';
import '../data/repositories/bookings_api_repository.dart';
import '../data/repositories/shipments_api_repository.dart';
import '../data/repositories/trips_api_repository.dart';
import '../data/repositories/vehicles_api_repository.dart';
import '../models/freight_state.dart';
import '../models/freight_request_model.dart';
import '../models/app_location.dart';
import '../models/user_model.dart';
import '../models/journey_plan.dart';
import '../models/trip_model.dart';
import '../models/return_load_model.dart';
import '../models/vehicle_model.dart';
import 'auth_provider.dart';

/// API-backed freight notifier. All data is fetched from and persisted through
/// the FastAPI backend. No mock repositories are used.
///
/// Extends [AsyncNotifier] so that [build] can safely perform async work
/// (HTTP calls) before the first state is available.
class FreightNotifier extends AsyncNotifier<FreightState> {
  late ShipmentsApiRepository _shipmentsRepo;
  late VehiclesApiRepository _vehiclesRepo;
  late TripsApiRepository _tripsRepo;
  late BookingsApiRepository _bookingsRepo;

  @override
  Future<FreightState> build() async {
    _shipmentsRepo =
        ShipmentsApiRepository(apiClient: ref.read(apiClientProvider));
    _vehiclesRepo =
        VehiclesApiRepository(apiClient: ref.read(apiClientProvider));
    _tripsRepo = TripsApiRepository(apiClient: ref.read(apiClientProvider));
    _bookingsRepo =
        BookingsApiRepository(apiClient: ref.read(apiClientProvider));

    return _loadInitialState();
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  Future<FreightState> _loadInitialState() async {
      final profile = await ref.read(authControllerProvider.future);
      if (profile == null) return const FreightState();
      final String currentUserId = profile.id;
      final bool isTransporter = profile.role == UserRole.porter;

      final List<ShipmentDto> shipmentDtos = await _shipmentsRepo.listShipments();
      final List<VehicleDto> vehicleDtos = isTransporter
          ? await _vehiclesRepo.listVehicles()
          : <VehicleDto>[];
      final List<TripDto> tripDtos = await _tripsRepo.listTrips();

      final List<ShipmentModel> shipments = shipmentDtos
          .map((dto) => ShipmentModel.fromJson(_shipmentDtoToMap(dto)))
          .toList();

      final List<ApiVehicleModel> vehicles = vehicleDtos
          .map((dto) => ApiVehicleModel.fromJson(_vehicleDtoToMap(dto)))
          .toList();

      final List<TripModel> trips = tripDtos
          .map((dto) => TripModel.fromJson(_tripDtoToMap(dto)))
          .toList();

      return FreightState(
        shipments: shipments,
        vehicles: vehicles,
        trips: trips,
        currentRequesterId: isTransporter ? null : currentUserId,
        currentPorterId: isTransporter ? currentUserId : null,
      );
  }

  // ---------------------------------------------------------------------------
  // DTO -> Map helpers (avoid re-serialising by calling fromJson with a map)
  // ---------------------------------------------------------------------------

  Map<String, dynamic> _shipmentDtoToMap(ShipmentDto dto) => {
        'id': dto.id,
        'shipper_id': dto.shipperId,
        'pickup_location': dto.pickupLocation,
        'pickup_latitude': dto.pickupLatitude,
        'pickup_longitude': dto.pickupLongitude,
        'destination': dto.destination,
        'destination_latitude': dto.destinationLatitude,
        'destination_longitude': dto.destinationLongitude,
        'goods_type': dto.goodsType,
        'quantity_kg': dto.quantityKg,
        'is_perishable': dto.isPerishable,
        'urgency': dto.urgency,
        'pickup_time': dto.pickupTime,
        'delivery_deadline': dto.deliveryDeadline,
        'vehicle_preference': dto.vehiclePreference,
        'additional_notes': dto.additionalNotes,
        'status': dto.status,
        'created_at': dto.createdAt,
        'updated_at': dto.updatedAt,
      };

  Map<String, dynamic> _vehicleDtoToMap(VehicleDto dto) => {
        'id': dto.id,
        'transporter_id': dto.transporterId,
        'vehicle_name': dto.vehicleName,
        'vehicle_type': dto.vehicleType,
        'capacity_kg': dto.capacityKg,
        'capacity_m3': dto.capacityM3,
        'fuel_type': dto.fuelType,
        'dimensions': dto.dimensions,
        'status': dto.status,
        'current_location_name': dto.currentLocationName,
        'current_latitude': dto.currentLatitude,
        'current_longitude': dto.currentLongitude,
        'available_from': dto.availableFrom,
        'available_until': dto.availableUntil,
        'max_trip_duration_hours': dto.maxTripDurationHours,
        'return_available_from': dto.returnAvailableFrom,
        'cargo_restrictions': dto.cargoRestrictions,
        'created_at': dto.createdAt,
        'updated_at': dto.updatedAt,
      };

  Map<String, dynamic> _tripDtoToMap(TripDto dto) => {
        'id': dto.id,
        'vehicle_id': dto.vehicleId,
        'optimization_run_id': null,
        'status': dto.status,
        'description': null,
        'distance_km': dto.totalDistanceKm,
        'estimated_duration_hours': dto.estimatedDurationHours,
        'estimated_total_cost': dto.estimatedTotalCost,
        'actual_total_cost': dto.actualTotalCost,
        'total_cargo_kg': dto.totalCargoKg,
        'proposed_at': dto.proposedAt,
        'accepted_at': dto.acceptedAt,
        'started_at': dto.startedAt,
        'completed_at': dto.completedAt,
        'created_at': dto.createdAt,
        'updated_at': dto.updatedAt,
        'trip_stops': dto.stops,
        'trip_orders': dto.orders,
        'vehicle': dto.vehicle,
      };

  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  /// Reload all data from the backend and update state.
  Future<void> refresh() async {
    if (state is AsyncLoading<FreightState>) return; // prevent concurrent refreshes
    state = const AsyncLoading();
    final result = await AsyncValue.guard(_loadInitialState);
    state = result;
    if (result.hasError) throw result.error!;
  }

  // ---- Shipment operations -------------------------------------------------

  Future<String> createShipment(Map<String, dynamic> payload) async {
    final dto = await _shipmentsRepo.createShipment(payload);
    await refresh();
    return dto.id;
  }

  Future<void> updateShipment(String id, Map<String, dynamic> payload) async {
    await _shipmentsRepo.updateShipment(id, payload);
    await refresh();
  }

  Future<void> deleteShipment(String id) async {
    await _shipmentsRepo.deleteShipment(id);
    await refresh();
  }

  Future<void> cancelShipment(String id) async {
    await _shipmentsRepo.cancelShipment(id);
    await refresh();
  }

  // ---- Vehicle operations --------------------------------------------------

  Future<String> createVehicle(Map<String, dynamic> payload) async {
    final dto = await _vehiclesRepo.createVehicle(payload);
    await refresh();
    return dto.id;
  }

  Future<void> updateVehicle(String id, Map<String, dynamic> payload) async {
    await _vehiclesRepo.updateVehicle(id, payload);
    await refresh();
  }

  Future<void> deleteVehicle(String id) async {
    await _vehiclesRepo.deleteVehicle(id);
    await refresh();
  }

  // ---- Trip operations -----------------------------------------------------

  Future<void> acceptTrip(String id) async {
    await _tripsRepo.acceptTrip(id);
    await refresh();
  }

  Future<void> rejectTrip(String id) async {
    await _tripsRepo.rejectTrip(id);
    await refresh();
  }

  Future<void> startTrip(String id) async {
    await _tripsRepo.startTrip(id);
    await refresh();
  }

  Future<void> completeTrip(String id) async {
    await _tripsRepo.completeTrip(id);
    await refresh();
  }

  // ---- Booking operations --------------------------------------------------

  Future<void> createBooking(String tripId) async {
    await _bookingsRepo.createBooking(tripId);
    await refresh();
  }

  Future<void> cancelBooking(String id) async {
    await _bookingsRepo.cancelBooking(id);
    await refresh();
  }

  // ---- Stub methods called by screens / legacy code ------------------------
  // These are placeholder implementations. Full logic will be added when
  // the corresponding backend endpoints are available.

  /// Accept an available load opportunity (porter flow).
  /// Returns a trip ID string (empty if the load is no longer available).
  Future<String> acceptOpportunity(String shipmentId) async {
    final availableVehicle = state.valueOrNull?.vehicles
        .where((v) => v.status == 'available')
        .firstOrNull;
    if (availableVehicle == null) {
      throw StateError('Add an available vehicle before accepting a shipment.');
    }
    final trip = await _tripsRepo.createTrip({
      'vehicle_id': availableVehicle.id,
      'shipment_ids': <String>[shipmentId],
    });
    await refresh();
    return trip.id;
  }

  /// Reject an available load (porter flow).
  void rejectLoad(String shipmentId) {
    // TODO: track rejected loads locally or via API
  }

  /// Clear the list of rejected loads so they reappear.
  void resetRejectedLoads() {
    // TODO: clear local rejected-load tracking
  }

  /// Run self-healing re-optimisation for a trip.
  /// Returns the updated trip if successful, null otherwise.
  Future<Trip?> selfHealTrip(String tripId) async {
    return null;
  }

  /// Cancel an active trip.
  Future<void> cancelTrip(String tripId) async {
    await _tripsRepo.cancelTrip(tripId);
    await refresh();
  }

  /// Join a cargo pool.
  Future<void> joinPool(String poolId) async {
    throw UnsupportedError('Pooling is not enabled on this server.');
  }

  /// Accept a return load (porter flow).
  Future<bool> acceptReturnLoad(ReturnLoad load) async {
    throw UnsupportedError('Return-load matching is not connected to the backend.');
  }

  /// Assign a porter to a shipment (requester flow).
  Future<void> assignPorter(String shipmentId, String porterId) async {
    // TODO: integrate assignment endpoint
  }

  /// Update the requester's profile.
  Future<void> updateRequesterProfile({
    String? name,
    String? businessName,
    String? phone,
    UserCategory? category,
    AppLocation? location,
  }) async {
    final repo = ProfileApi(apiClient: ref.read(apiClientProvider));
    await repo.updateProfile({
      if (name != null) 'full_name': name,
      if (businessName != null) 'business_name': businessName,
      if (phone != null) 'phone': phone,
      if (category != null) 'category': category.name,
      if (location != null) 'base_location_name': location.shortLabel,
      if (location != null) 'base_latitude': location.latitude,
      if (location != null) 'base_longitude': location.longitude,
    });
    await ref.read(authControllerProvider.notifier).refreshProfile();
  }

  /// Update the porter's profile.
  Future<void> updatePorterProfile({
    String? name,
    String? phone,
    VehicleType? vehicleType,
    String? registrationNumber,
    double? capacityKg,
    double? capacityM3,
    String? fuelType,
    String? dimensions,
  }) async {
    final repo = ProfileApi(apiClient: ref.read(apiClientProvider));
    await repo.updateProfile({
      if (name != null) 'full_name': name,
      if (phone != null) 'phone': phone,
    });
    await ref.read(authControllerProvider.notifier).refreshProfile();
    final vehicles = state.valueOrNull?.vehicles ?? const <ApiVehicleModel>[];
    if (vehicleType != null && registrationNumber != null && capacityKg != null) {
      final payload = <String, dynamic>{
        'vehicle_name': registrationNumber,
        'vehicle_type': vehicleType.name,
        'capacity_kg': capacityKg,
        if (capacityM3 != null) 'capacity_m3': capacityM3,
        if (fuelType != null) 'fuel_type': fuelType,
        if (dimensions != null) 'dimensions': dimensions,
      };
      if (vehicles.isEmpty) {
        await createVehicle(payload);
      } else {
        await updateVehicle(vehicles.first.id, payload);
      }
    }
  }

  /// Mark a single notification as read.
  void markNotificationRead(String notificationId) {
    // TODO: persist via API when notification endpoint exists
  }

  /// Mark all notifications for a role as read.
  void markAllNotificationsRead(UserRole role) {
    // TODO: persist via API when notification endpoint exists
  }

  /// Update the porter's journey plan.
  Future<void> updateJourney(JourneyPlan plan) async {
    final vehicles = state.valueOrNull?.vehicles ?? const <ApiVehicleModel>[];
    final payload = <String, dynamic>{
      'vehicle_name': plan.registrationNumber,
      'vehicle_type': plan.vehicleType.name,
      'capacity_kg': plan.capacityKg,
      'capacity_m3': plan.capacityM3,
      'fuel_type': plan.fuelType,
      'current_location_name': plan.from.shortLabel,
      'current_latitude': plan.from.latitude,
      'current_longitude': plan.from.longitude,
      'available_from': plan.departure.toIso8601String(),
      'max_trip_duration_hours': plan.directDurationMin / 60,
      'cargo_restrictions': <String>[],
    };
    if (vehicles.isEmpty) {
      await createVehicle(payload);
    } else {
      await updateVehicle(vehicles.first.id, payload);
    }
  }

  /// Confirm a route deviation/reroute for a trip.
  Future<void> confirmReroute(
    String tripId, {
    double? additionalKm,
    int? additionalMinutes,
    Object? newRoute,
  }) async {
    throw UnsupportedError('Live route changes are not configured on this server.');
  }

  /// Post a new freight request (legacy compatibility).
  /// Returns a generated request ID string.
  Future<String> postRequest(FreightRequestDraft draft) async {
    final created = await createShipment({
      'pickup_location': draft.pickup.shortLabel,
      'pickup_latitude': draft.pickup.latitude,
      'pickup_longitude': draft.pickup.longitude,
      'destination': draft.delivery.shortLabel,
      'destination_latitude': draft.delivery.latitude,
      'destination_longitude': draft.delivery.longitude,
      'goods_type': draft.cargoName,
      'quantity_kg': draft.weightKg,
      'is_perishable': draft.isPerishable,
      'urgency': draft.urgency.name,
      'pickup_time': draft.pickupDate.toIso8601String(),
      'delivery_deadline': draft.deliveryDeadline.toIso8601String(),
      'vehicle_preference': draft.vehiclePreference,
      'additional_notes': draft.instructions,
    });
    return created;
  }

  /// Cancel a freight request by ID (legacy compatibility).
  Future<void> cancelRequest(String id) async {
    await cancelShipment(id);
  }

  /// Accept an optimised route from the demo optimiser.
  /// Returns a demo trip ID string.
  String acceptOptimisedRoute() {
    throw UnsupportedError('The optimizer is not connected to a live solver.');
  }

  /// Legacy: update a request field (noop until backend edit endpoint exists).
  Future<void> updateRequest(
    String id, {
    String? cargoName,
    double? quantity,
    double? weightKg,
    double? volumeM3,
    DateTime? deadline,
    String? instructions,
    double? budget,
  }) {
    return updateShipment(id, {
      if (cargoName != null) 'goods_type': cargoName,
      if (weightKg != null) 'quantity_kg': weightKg,
      if (instructions != null) 'additional_notes': instructions,
    });
  }
}

final AsyncNotifierProvider<FreightNotifier, FreightState> freightProvider =
    AsyncNotifierProvider<FreightNotifier, FreightState>(FreightNotifier.new);
