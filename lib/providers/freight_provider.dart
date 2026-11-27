import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/freight_repository.dart';
import '../models/app_location.dart';
import '../models/freight_request_model.dart';
import '../models/freight_state.dart';
import '../models/journey_plan.dart';
import '../models/optimisation_model.dart';
import '../models/return_load_model.dart';
import '../models/trip_model.dart';
import '../models/user_model.dart';
import '../models/vehicle_model.dart';

final NotifierProvider<FreightNotifier, FreightState> freightProvider =
    NotifierProvider<FreightNotifier, FreightState>(FreightNotifier.new);

class FreightNotifier extends Notifier<FreightState> {
  late final FreightRepository _repository;

  @override
  FreightState build() {
    _repository = FreightRepository();
    return _repository.state;
  }

  String postRequest(FreightRequestDraft draft) {
    final String id = _repository.postRequest(draft);
    state = _repository.state;
    return id;
  }

  bool updateRequest(
    String id, {
    required String cargoName,
    required double quantity,
    required double weightKg,
    required double volumeM3,
    required DateTime deadline,
    required String instructions,
    double? budget,
  }) {
    final bool result = _repository.updateRequest(
      id,
      cargoName: cargoName,
      quantity: quantity,
      weightKg: weightKg,
      volumeM3: volumeM3,
      deadline: deadline,
      instructions: instructions,
      budget: budget,
    );
    state = _repository.state;
    return result;
  }

  bool cancelRequest(String id) {
    final bool result = _repository.cancelRequest(id);
    state = _repository.state;
    return result;
  }

  bool assignPorter(String requestId, String porterId) {
    final bool result = _repository.assignPorter(requestId, porterId);
    state = _repository.state;
    return result;
  }

  FreightRequest? joinPool(String poolRequestId) {
    final FreightRequest? request = _repository.joinPool(poolRequestId);
    state = _repository.state;
    return request;
  }

  String acceptOpportunity(String requestId) {
    final String tripId = _repository.acceptOpportunity(requestId);
    state = _repository.state;
    return tripId;
  }

  void rejectLoad(String requestId) {
    _repository.rejectLoad(requestId);
    state = _repository.state;
  }

  void resetRejectedLoads() {
    _repository.resetRejectedLoads();
    state = _repository.state;
  }

  void setPorterAvailability(bool value) {
    _repository.setPorterAvailability(value);
    state = _repository.state;
  }

  void updateJourney(JourneyPlan plan) {
    _repository.updateJourney(plan);
    state = _repository.state;
  }

  String acceptOptimisedRoute(OptimisationResult result) {
    final String tripId = _repository.acceptOptimisedRoute(result);
    state = _repository.state;
    return tripId;
  }

  void confirmReroute(
    String tripId, {
    required double additionalKm,
    required int additionalMinutes,
  }) {
    _repository.confirmReroute(
      tripId,
      additionalKm: additionalKm,
      additionalMinutes: additionalMinutes,
    );
    state = _repository.state;
  }

  bool cancelTripRequest(String tripId, String requestId) {
    final bool result = _repository.cancelTripRequest(tripId, requestId);
    state = _repository.state;
    return result;
  }

  Trip? selfHealTrip(String tripId) {
    final Trip? trip = _repository.selfHealTrip(tripId);
    state = _repository.state;
    return trip;
  }

  bool cancelTrip(String tripId) {
    final bool result = _repository.cancelTrip(tripId);
    state = _repository.state;
    return result;
  }

  bool acceptReturnLoad(ReturnLoad load) {
    final bool result = _repository.acceptReturnLoad(load);
    state = _repository.state;
    return result;
  }

  void markNotificationRead(String id) {
    _repository.markNotificationRead(id);
    state = _repository.state;
  }

  void markAllNotificationsRead(UserRole role) {
    _repository.markAllNotificationsRead(role);
    state = _repository.state;
  }

  void updateRequesterProfile({
    required String name,
    required String businessName,
    required String phone,
    required UserCategory category,
    required AppLocation location,
  }) {
    _repository.updateRequesterProfile(
      name: name,
      businessName: businessName,
      phone: phone,
      category: category,
      location: location,
    );
    state = _repository.state;
  }

  void updatePorterProfile({
    required String name,
    required String phone,
    required VehicleType vehicleType,
    required String registrationNumber,
    required double capacityKg,
    required double capacityM3,
    required String fuelType,
    required String dimensions,
  }) {
    _repository.updatePorterProfile(
      name: name,
      phone: phone,
      vehicleType: vehicleType,
      registrationNumber: registrationNumber,
      capacityKg: capacityKg,
      capacityM3: capacityM3,
      fuelType: fuelType,
      dimensions: dimensions,
    );
    state = _repository.state;
  }

  void setLanguage(String language) {
    _repository.setLanguage(language);
    state = _repository.state;
  }

  void resetDemo() {
    _repository.reset();
    state = _repository.state;
  }
}
