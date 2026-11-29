import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/api_providers.dart';
import '../core/auth/auth_providers.dart';
import '../data/repositories/bookings_api_repository.dart';
import '../data/repositories/shipments_api_repository.dart';
import '../data/repositories/trips_api_repository.dart';
import '../data/repositories/vehicles_api_repository.dart';
import '../models/freight_state.dart';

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
    try {
      // Determine the authenticated user's ID
      final currentUser = ref.read(currentUserProvider);
      final String? currentUserId = currentUser?.id;

      // Load shipments, vehicles, and trips from the API
      final List<ShipmentDto> shipmentDtos =
          await _shipmentsRepo.listShipments();
      final List<VehicleDto> vehicleDtos = await _vehiclesRepo.listVehicles();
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
        currentRequesterId: currentUserId,
        currentPorterId: currentUserId,
      );
    } catch (_) {
      // Return empty state on error (e.g. no backend connection)
      return const FreightState();
    }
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
      };

  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  /// Reload all data from the backend and update state.
  Future<void> refresh() async {
    if (state is AsyncLoading<FreightState>) return; // prevent concurrent refreshes
    state = const AsyncLoading();
    state = await AsyncValue.guard(_loadInitialState);
  }

  // ---- Shipment operations -------------------------------------------------

  Future<String> createShipment(Map<String, dynamic> payload) async {
    final dto = await _shipmentsRepo.createShipment(payload);
    await refresh();
    return dto.id;
  }

  Future<void> updateShipment(String id, Map<String, dynamic> payload) async {
    // TODO: implement PATCH /api/shipments/{id} when backend supports it
    await refresh();
  }

  Future<void> deleteShipment(String id) async {
    // TODO: implement DELETE /api/shipments/{id} when backend supports it
    await refresh();
  }

  // ---- Vehicle operations --------------------------------------------------

  Future<String> createVehicle(Map<String, dynamic> payload) async {
    final dto = await _vehiclesRepo.createVehicle(payload);
    await refresh();
    return dto.id;
  }

  Future<void> updateVehicle(String id, Map<String, dynamic> payload) async {
    // TODO: implement PATCH /api/vehicles/{id} when backend supports it
    await refresh();
  }

  Future<void> deleteVehicle(String id) async {
    // TODO: implement DELETE /api/vehicles/{id} when backend supports it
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
    // TODO: integrate with backend trip-creation from shipment
    return '';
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
  /// Returns the updated Trip if successful, null otherwise.
  // ignore: avoid_returning_null
  dynamic selfHealTrip(String tripId) {
    // TODO: call optimizer endpoint when available
    return null;
  }

  /// Cancel an active trip.
  Future<void> cancelTrip(String tripId) async {
    // TODO: call PATCH /api/trips/{id}/cancel when backend supports it
  }

  /// Join a cargo pool.
  /// Returns null until pooling is integrated.
  // ignore: avoid_returning_null
  dynamic joinPool(String poolId) {
    // TODO: integrate pooling endpoint
    return null;
  }

  /// Accept a return load (porter flow). Returns false until backend endpoint exists.
  bool acceptReturnLoad(dynamic load) {
    // TODO: integrate return-load acceptance when backend endpoint is available
    return false;
  }

  /// Assign a porter to a shipment (requester flow).
  Future<void> assignPorter(String shipmentId, String porterId) async {
    // TODO: integrate assignment endpoint
  }

  /// Update the requester's profile.
  // ignore: avoid_annotating_with_dynamic
  Future<void> updateRequesterProfile({
    String? name,
    String? businessName,
    String? phone,
    dynamic category,
    dynamic location,
  }) async {
    // TODO: call PATCH /api/profiles/me when backend supports it
  }

  /// Update the porter's profile.
  Future<void> updatePorterProfile({
    String? name,
    String? phone,
    dynamic vehicleType,
    String? registrationNumber,
    double? capacityKg,
    double? capacityM3,
    String? fuelType,
    String? dimensions,
  }) async {
    // TODO: call PATCH /api/profiles/me when backend supports it
  }

  /// Mark a single notification as read.
  void markNotificationRead(String notificationId) {
    // TODO: persist via API when notification endpoint exists
  }

  /// Mark all notifications for a role as read.
  void markAllNotificationsRead(dynamic role) {
    // TODO: persist via API when notification endpoint exists
  }

  /// Update the porter's journey plan.
  void updateJourney(dynamic plan) {
    // TODO: persist journey plan via API
  }

  /// Confirm a route deviation/reroute for a trip.
  Future<void> confirmReroute(
    String tripId, {
    double? additionalKm,
    int? additionalMinutes,
    dynamic newRoute,
  }) async {
    // TODO: call route-update endpoint when available
  }

  /// Post a new freight request (legacy compatibility).
  /// Returns a generated request ID string.
  String postRequest(dynamic draft) {
    // TODO: convert draft to ShipmentModel and call createShipment
    return 'pending-${DateTime.now().millisecondsSinceEpoch}';
  }

  /// Cancel a freight request by ID (legacy compatibility).
  void cancelRequest(String id) {
    // TODO: call deleteShipment or update status via API
  }

  /// Accept an optimised route from the demo optimiser.
  /// Returns a demo trip ID string.
  String acceptOptimisedRoute() {
    return 'trip-opt-${DateTime.now().millisecondsSinceEpoch}';
  }

  /// Legacy: update a request field (noop until backend edit endpoint exists).
  bool updateRequest(
    String id, {
    String? cargoName,
    double? quantity,
    double? weightKg,
    double? volumeM3,
    DateTime? deadline,
    String? instructions,
    double? budget,
  }) {
    // TODO: implement PATCH when backend supports it
    return false;
  }
}

final AsyncNotifierProvider<FreightNotifier, FreightState> freightProvider =
    AsyncNotifierProvider<FreightNotifier, FreightState>(FreightNotifier.new);
