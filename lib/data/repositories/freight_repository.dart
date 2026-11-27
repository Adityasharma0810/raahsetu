import 'dart:math' as math;

import '../../models/app_location.dart';
import '../../models/freight_request_model.dart';
import '../../models/freight_state.dart';
import '../../models/journey_plan.dart';
import '../../models/notification_model.dart';
import '../../models/optimisation_model.dart';
import '../../models/porter_model.dart';
import '../../models/return_load_model.dart';
import '../../models/trip_model.dart';
import '../../models/user_model.dart';
import '../../models/vehicle_model.dart';
import '../mock/mock_data.dart';

/// In-memory repository for the RaahSetu demonstration.
///
/// All business actions live here so the UI stays thin and a future backend
/// can replace this class without rewriting screens.
class FreightRepository {
  FreightRepository() : _state = MockData.buildState();

  FreightState _state;
  int _notificationCounter = 0;

  FreightState get state => _state;

  void reset() {
    _state = MockData.buildState();
    _notificationCounter = 0;
  }

  FreightRequest? requestById(String id) => _state.requestById(id);

  Trip? tripById(String id) => _state.tripById(id);

  UserModel get requester => _state.currentRequester;

  PorterModel get porter => _state.currentPorter;

  String postRequest(FreightRequestDraft draft) {
    final UserModel requester = _state.currentRequester;
    final PriceBreakdown breakdown = draft.buildPriceBreakdown();
    final String id = 'FR-${_state.nextRequestNumber}';
    final bool pooled = draft.allowPooling;
    final FreightRequest request = FreightRequest(
      id: id,
      requesterId: requester.id,
      requesterName: requester.name,
      requesterBusiness: requester.businessName,
      requesterCategory: requester.category,
      cargoName: draft.cargoName,
      category: draft.category,
      quantity: draft.quantity,
      unit: draft.unit,
      weightKg: draft.weightKg,
      volumeM3: draft.volumeM3,
      specialHandling: draft.specialHandling,
      isPerishable: draft.isPerishable,
      harvestTime: draft.harvestTime,
      shelfLifeHours: draft.shelfLifeHours,
      maxTransitHours: draft.maxTransitHours,
      urgency: draft.urgency,
      pickup: draft.pickup,
      delivery: draft.delivery,
      distanceKm: draft.distanceKm,
      pickupDate: draft.pickupDate,
      pickupWindow: draft.pickupWindow,
      deliveryDeadline: draft.deliveryDeadline,
      flexiblePickup: draft.flexiblePickup,
      maxWaitingHours: draft.maxWaitingHours,
      budget: draft.budget,
      vehiclePreference: draft.vehiclePreference,
      instructions: draft.instructions,
      allowPooling: pooled,
      expectedDiscountPercent: draft.expectedDiscountPercent,
      multipleStopsAllowed: draft.multipleStopsAllowed,
      estimatedPrice: breakdown.total.toDouble(),
      priceBreakdown: breakdown,
      status: pooled ? RequestStatus.pooling : RequestStatus.waiting,
      isShared: pooled,
      poolSize: pooled ? 1 : null,
      poolId: pooled ? 'POOL-${id.substring(3)}' : null,
      createdAt: DateTime.now(),
      progress: 0,
    );

    final List<AppNotification> notifications = <AppNotification>[
      ..._state.notifications,
      _notification(
        role: UserRole.requester,
        kind: NotificationKind.system,
        title: 'Freight request published',
        message:
            '$id • ${draft.cargoName} is now visible to transporters on your corridor.',
        requestId: id,
      ),
      _notification(
        role: UserRole.porter,
        kind: NotificationKind.match,
        title: 'New load on your corridor',
        message:
            '${draft.cargoName} • ${draft.pickup.town} → ${draft.delivery.town} • ₹${breakdown.total}.',
        requestId: id,
      ),
    ];

    _state = _state.copyWith(
      requests: <FreightRequest>[request, ..._state.requests],
      notifications: notifications,
      nextRequestNumber: _state.nextRequestNumber + 1,
    );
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
    final FreightRequest? request = _state.requestById(id);
    if (request == null) return false;
    final PriceBreakdown breakdown = PriceBreakdown.illustrative(
      distanceKm: request.distanceKm,
      weightKg: weightKg,
      pooled: request.allowPooling,
      discountPercent: request.expectedDiscountPercent,
      extraStops: request.allowPooling ? 1 : 0,
    );
    final FreightRequest updated = request.copyWith(
      cargoName: cargoName,
      quantity: quantity,
      weightKg: weightKg,
      volumeM3: volumeM3,
      deliveryDeadline: deadline,
      instructions: instructions,
      budget: budget ?? request.budget,
      estimatedPrice: breakdown.total.toDouble(),
      priceBreakdown: breakdown,
    );
    _state = _state.copyWith(
      requests: _replaceRequest(updated),
      notifications: <AppNotification>[
        ..._state.notifications,
        _notification(
          role: UserRole.requester,
          kind: NotificationKind.system,
          title: 'Request updated',
          message: '$id has been updated with your latest cargo details.',
          requestId: id,
        ),
      ],
    );
    return true;
  }

  bool cancelRequest(String id) {
    final FreightRequest? request = _state.requestById(id);
    if (request == null || !request.canCancel) return false;

    final FreightRequest cancelled = request.copyWith(
      status: RequestStatus.cancelled,
      clearAssignment: true,
      progress: 0,
    );

    final List<Trip> trips = <Trip>[];
    final List<AppNotification> newNotifications = <AppNotification>[];
    for (final Trip trip in _state.trips) {
      if (trip.status.isActive && trip.requestIds.contains(id)) {
        final List<String> remaining = trip.requestIds
            .where((String requestId) => requestId != id)
            .toList();
        final List<TripStop> stops = trip.stops
            .where((TripStop stop) => stop.requestId != id)
            .toList();
        trips.add(
          trip.copyWith(
            requestIds: remaining,
            totalWeightKg: math
                .max(0, trip.totalWeightKg - request.weightKg)
                .toDouble(),
            totalVolumeM3: math
                .max(0, trip.totalVolumeM3 - request.volumeM3)
                .toDouble(),
            expectedEarnings: math
                .max(0, trip.expectedEarnings - request.estimatedPrice)
                .toDouble(),
            stops: stops,
            needsReoptimisation: remaining.isNotEmpty,
            status: remaining.isEmpty ? TripStatus.cancelled : trip.status,
          ),
        );
        newNotifications.add(
          _notification(
            role: UserRole.porter,
            kind: NotificationKind.warning,
            title: 'Cargo cancelled on ${trip.id}',
            message:
                '$id was cancelled. A self-healing route is available for the remaining stops.',
            tripId: trip.id,
            requestId: id,
          ),
        );
      } else {
        trips.add(trip);
      }
    }

    _state = _state.copyWith(
      requests: _replaceRequest(cancelled),
      trips: trips,
      notifications: <AppNotification>[
        ..._state.notifications,
        ...newNotifications,
        _notification(
          role: UserRole.requester,
          kind: NotificationKind.system,
          title: 'Request cancelled',
          message:
              '$id has been cancelled. No further charges apply in this demo.',
          requestId: id,
        ),
      ],
    );
    return true;
  }

  bool assignPorter(String requestId, String porterId) {
    final FreightRequest? request = _state.requestById(requestId);
    final PorterModel? porter = _state.porterById(porterId);
    if (request == null ||
        porter == null ||
        request.status == RequestStatus.cancelled ||
        request.status == RequestStatus.delivered) {
      return false;
    }
    if (request.porterId == porterId &&
        _state.trips.any(
          (Trip trip) =>
              trip.status.isActive && trip.requestIds.contains(requestId),
        )) {
      return true;
    }

    final FreightRequest matched = request.copyWith(
      status: RequestStatus.matched,
      porterId: porter.id,
      porterName: porter.name,
      vehicleNumber: porter.vehicle.registrationNumber,
      vehicleType: porter.vehicle.type.label,
      progress: math.max(request.progress, 0.12),
    );
    final String tripId = _createQuickTrip(request: matched, porter: porter);

    _state = _state.copyWith(
      requests: _replaceRequest(matched),
      notifications: <AppNotification>[
        ..._state.notifications,
        _notification(
          role: UserRole.requester,
          kind: NotificationKind.match,
          title: 'Transporter assigned',
          message:
              '${porter.name} • ${porter.vehicle.registrationNumber} will handle $requestId.',
          requestId: requestId,
          tripId: tripId,
        ),
        _notification(
          role: UserRole.porter,
          kind: NotificationKind.match,
          title: 'New trip assignment',
          message:
              '$requestId • ${request.pickup.town} → ${request.delivery.town} • $tripId.',
          requestId: requestId,
          tripId: tripId,
        ),
      ],
    );
    return true;
  }

  FreightRequest? joinPool(String poolRequestId) {
    final FreightRequest? pool = _state.requestById(poolRequestId);
    if (pool == null || !pool.allowPooling) return null;
    final String requesterId = _state.currentRequesterId;
    final bool alreadyJoined = _state.requests.any(
      (FreightRequest request) =>
          request.requesterId == requesterId &&
          request.poolId == pool.poolId &&
          request.status.isActive,
    );
    if (alreadyJoined) return null;

    final UserModel requester = _state.currentRequester;
    final String id = 'FR-${_state.nextRequestNumber}';
    final PriceBreakdown breakdown = PriceBreakdown.illustrative(
      distanceKm: pool.distanceKm,
      weightKg: 220,
      pooled: true,
      discountPercent: 20,
    );
    final FreightRequest joined = FreightRequest(
      id: id,
      requesterId: requester.id,
      requesterName: requester.name,
      requesterBusiness: requester.businessName,
      requesterCategory: requester.category,
      cargoName: 'Shared part-load • mixed goods',
      category: CargoCategory.packaged,
      quantity: 220,
      unit: WeightUnit.kilograms,
      weightKg: 220,
      volumeM3: 0.8,
      specialHandling: 'Shared consignment • secured with other loads',
      isPerishable: false,
      urgency: Urgency.standard,
      pickup: pool.pickup,
      delivery: pool.delivery,
      distanceKm: pool.distanceKm,
      pickupDate: pool.pickupDate,
      pickupWindow: pool.pickupWindow,
      deliveryDeadline: pool.deliveryDeadline,
      flexiblePickup: true,
      maxWaitingHours: 3,
      vehiclePreference: pool.vehiclePreference,
      instructions: 'Joined pooled corridor ${pool.poolId}.',
      allowPooling: true,
      expectedDiscountPercent: 20,
      multipleStopsAllowed: true,
      estimatedPrice: breakdown.total.toDouble(),
      priceBreakdown: breakdown,
      status: RequestStatus.pooling,
      isShared: true,
      poolSize: (pool.poolSize ?? 1) + 1,
      poolId: pool.poolId,
      createdAt: DateTime.now(),
      progress: 0,
    );

    final FreightRequest updatedPool = pool.copyWith(
      poolSize: (pool.poolSize ?? 1) + 1,
    );

    _state = _state.copyWith(
      requests: <FreightRequest>[
        joined,
        ..._state.requests.map(
          (FreightRequest request) =>
              request.id == updatedPool.id ? updatedPool : request,
        ),
      ],
      notifications: <AppNotification>[
        ..._state.notifications,
        _notification(
          role: UserRole.requester,
          kind: NotificationKind.pooling,
          title: 'Joined shared load pool',
          message:
              '$id was added to ${pool.poolId}. Estimated saving: ₹${breakdown.saved}.',
          requestId: id,
        ),
        _notification(
          role: UserRole.porter,
          kind: NotificationKind.pooling,
          title: 'Another requester joined a pooled trip',
          message:
              '${pool.pickup.town} → ${pool.delivery.town} now has ${updatedPool.poolSize} partners.',
          requestId: pool.id,
        ),
      ],
      nextRequestNumber: _state.nextRequestNumber + 1,
    );
    return joined;
  }

  String acceptOpportunity(String requestId) {
    final FreightRequest? request = _state.requestById(requestId);
    if (request == null) return '';
    final PorterModel porter = _state.currentPorter;
    if (request.status == RequestStatus.cancelled ||
        request.status == RequestStatus.delivered) {
      return '';
    }
    final Trip? existing = _state.trips
        .where(
          (Trip trip) =>
              trip.status.isActive &&
              trip.requestIds.contains(requestId) &&
              trip.porterId == porter.id,
        )
        .firstOrNull;
    if (existing != null) return existing.id;

    final FreightRequest matched = request.copyWith(
      status: RequestStatus.matched,
      porterId: porter.id,
      porterName: porter.name,
      vehicleNumber: porter.vehicle.registrationNumber,
      vehicleType: porter.vehicle.type.label,
      progress: 0.12,
    );
    final String tripId = _createQuickTrip(request: matched, porter: porter);

    _state = _state.copyWith(
      requests: _replaceRequest(matched),
      notifications: <AppNotification>[
        ..._state.notifications,
        _notification(
          role: UserRole.porter,
          kind: NotificationKind.match,
          title: 'Load accepted',
          message:
              '$requestId • ${request.pickup.town} → ${request.delivery.town} added to $tripId.',
          requestId: requestId,
          tripId: tripId,
        ),
        _notification(
          role: UserRole.requester,
          kind: NotificationKind.match,
          title: 'Your request was accepted',
          message:
              '${porter.name} accepted $requestId. Open My Requests to see the assignment.',
          requestId: requestId,
        ),
      ],
    );
    return tripId;
  }

  void rejectLoad(String requestId) {
    if (_state.rejectedLoadIds.contains(requestId)) return;
    _state = _state.copyWith(
      rejectedLoadIds: <String>[..._state.rejectedLoadIds, requestId],
    );
  }

  void resetRejectedLoads() {
    _state = _state.copyWith(rejectedLoadIds: const <String>[]);
  }

  void setPorterAvailability(bool value) {
    _state = _state.copyWith(porterAvailable: value);
  }

  void updateJourney(JourneyPlan plan) {
    final PorterModel porter = _state.currentPorter;
    final VehicleModel vehicle = porter.vehicle.copyWith(
      type: plan.vehicleType,
      registrationNumber: plan.registrationNumber,
      capacityKg: plan.capacityKg,
      capacityM3: plan.capacityM3,
      fuelType: plan.fuelType,
    );
    _state = _state.copyWith(
      journeyPlan: plan,
      porters: _state.porters
          .map(
            (PorterModel item) =>
                item.id == porter.id ? porter.copyWith(vehicle: vehicle) : item,
          )
          .toList(),
    );
  }

  String acceptOptimisedRoute(OptimisationResult result) {
    final Trip? existing = _state.trips
        .where(
          (Trip trip) =>
              trip.status.isActive &&
              trip.requestIds.length == result.selectedRequestIds.length &&
              result.selectedRequestIds.every(trip.requestIds.contains),
        )
        .firstOrNull;
    if (existing != null) {
      _state = _state.copyWith(optimisedTripId: existing.id);
      return existing.id;
    }

    final String tripId = 'TR-${_state.nextTripNumber}';
    final PorterModel porter = _state.currentPorter;
    final DateTime departure = _state.journeyPlan.departure;
    final List<TripStop> stops = <TripStop>[];
    for (int i = 0; i < result.stops.length; i++) {
      final OptimisationStop stop = result.stops[i];
      stops.add(
        TripStop(
          id: '$tripId-S${i + 1}',
          sequence: i + 1,
          type: stop.type,
          location: stop.location,
          label: '${stop.code} • ${stop.title}',
          requestId: stop.requestId,
          cargoName: stop.subtitle,
          scheduledAt: departure.add(
            Duration(
              minutes: result.distanceKm == 0
                  ? 0
                  : (stop.cumulativeKm / result.distanceKm * result.durationMin)
                        .round(),
            ),
          ),
          loads: stop.loads,
        ),
      );
    }

    final List<FreightRequest> updatedRequests = _state.requests.map((
      FreightRequest request,
    ) {
      if (!result.selectedRequestIds.contains(request.id)) return request;
      return request.copyWith(
        status: RequestStatus.matched,
        porterId: porter.id,
        porterName: porter.name,
        vehicleNumber: porter.vehicle.registrationNumber,
        vehicleType: porter.vehicle.type.label,
        progress: 0.12,
      );
    }).toList();

    final double earnings = updatedRequests
        .where(
          (FreightRequest request) =>
              result.selectedRequestIds.contains(request.id),
        )
        .fold<double>(
          0,
          (double sum, FreightRequest request) => sum + request.estimatedPrice,
        );

    final Trip trip = Trip(
      id: tripId,
      porterId: porter.id,
      start: result.stops.first.location,
      end: result.stops.last.location,
      requestIds: result.selectedRequestIds,
      totalWeightKg: result.totalWeightKg,
      totalVolumeM3: result.totalVolumeM3,
      distanceKm: result.distanceKm,
      durationMin: result.durationMin,
      expectedEarnings: earnings,
      status: TripStatus.upcoming,
      departure: departure,
      stops: stops,
      vehicleLabel: porter.vehicle.type.label,
      vehicleNumber: porter.vehicle.registrationNumber,
      capacityKg: _state.journeyPlan.capacityKg,
      capacityM3: _state.journeyPlan.capacityM3,
      notes:
          'QCG-DPD optimised route • ${result.accepted} loads • ${result.deliveries} delivery stops.',
    );

    final List<AppNotification> newNotifications = <AppNotification>[
      _notification(
        role: UserRole.porter,
        kind: NotificationKind.route,
        title: 'Optimised route accepted',
        message:
            '$tripId now carries ${result.totalWeightKg.round()} kg across ${result.accepted} loads.',
        tripId: tripId,
      ),
    ];
    for (final String requestId in result.selectedRequestIds) {
      final FreightRequest? request = _state.requestById(requestId);
      if (request == null) continue;
      newNotifications.add(
        _notification(
          role: UserRole.requester,
          kind: NotificationKind.match,
          title: 'Your request joined an optimised trip',
          message:
              '$requestId is matched with ${porter.name} on $tripId. Shared-route savings are applied.',
          requestId: requestId,
          tripId: tripId,
        ),
      );
    }

    final JourneyPlan journey = _state.journeyPlan.copyWith(
      bookedWeightKg: result.totalWeightKg,
      bookedVolumeM3: result.totalVolumeM3,
    );

    _state = _state.copyWith(
      requests: updatedRequests,
      trips: <Trip>[..._state.trips, trip],
      notifications: <AppNotification>[
        ..._state.notifications,
        ...newNotifications,
      ],
      journeyPlan: journey,
      nextTripNumber: _state.nextTripNumber + 1,
      optimisedTripId: tripId,
      porters: _state.porters
          .map(
            (PorterModel item) => item.id == porter.id
                ? item.copyWith(
                    availableSpaceKg: math
                        .max(0, item.capacityKg - result.totalWeightKg)
                        .toDouble(),
                  )
                : item,
          )
          .toList(),
    );
    return tripId;
  }

  void confirmReroute(
    String tripId, {
    required double additionalKm,
    required int additionalMinutes,
  }) {
    final Trip? trip = _state.tripById(tripId);
    if (trip == null) return;
    final Trip updated = trip.copyWith(
      distanceKm: trip.distanceKm + additionalKm,
      durationMin: trip.durationMin + additionalMinutes,
      notes: '${trip.notes} Route updated after a simulated road blockage.',
    );
    _state = _state.copyWith(
      trips: _state.trips
          .map((Trip item) => item.id == tripId ? updated : item)
          .toList(),
      notifications: <AppNotification>[
        ..._state.notifications,
        _notification(
          role: UserRole.porter,
          kind: NotificationKind.route,
          title: 'New route confirmed',
          message:
              '$tripId now uses an alternative route • +${additionalKm.toStringAsFixed(0)} km • +$additionalMinutes min.',
          tripId: tripId,
        ),
      ],
    );
  }

  bool cancelTripRequest(String tripId, String requestId) {
    final Trip? trip = _state.tripById(tripId);
    final FreightRequest? request = _state.requestById(requestId);
    if (trip == null ||
        request == null ||
        !trip.status.isActive ||
        !trip.requestIds.contains(requestId)) {
      return false;
    }

    final List<String> remainingIds = trip.requestIds
        .where((String id) => id != requestId)
        .toList();
    final List<TripStop> remainingStops = trip.stops
        .where((TripStop stop) => stop.requestId != requestId)
        .toList();
    for (int i = 0; i < remainingStops.length; i++) {
      remainingStops[i] = remainingStops[i].copyWith(sequence: i + 1);
    }

    final Trip updatedTrip = trip.copyWith(
      requestIds: remainingIds,
      totalWeightKg: math
          .max(0, trip.totalWeightKg - request.weightKg)
          .toDouble(),
      totalVolumeM3: math
          .max(0, trip.totalVolumeM3 - request.volumeM3)
          .toDouble(),
      expectedEarnings: math
          .max(0, trip.expectedEarnings - request.estimatedPrice)
          .toDouble(),
      stops: remainingStops,
      needsReoptimisation: remainingIds.isNotEmpty,
      status: remainingIds.isEmpty ? TripStatus.cancelled : trip.status,
    );

    final FreightRequest cancelled = request.copyWith(
      status: RequestStatus.cancelled,
      clearAssignment: true,
      progress: 0,
    );

    _state = _state.copyWith(
      requests: _replaceRequest(cancelled),
      trips: _state.trips
          .map((Trip item) => item.id == tripId ? updatedTrip : item)
          .toList(),
      notifications: <AppNotification>[
        ..._state.notifications,
        _notification(
          role: UserRole.porter,
          kind: NotificationKind.warning,
          title: 'Cargo cancelled on $tripId',
          message:
              '$requestId was removed. Self-healing re-optimisation is ready for the remaining stops.',
          tripId: tripId,
          requestId: requestId,
        ),
        _notification(
          role: UserRole.requester,
          kind: NotificationKind.system,
          title: 'Cargo cancelled',
          message: '$requestId was removed from trip $tripId.',
          requestId: requestId,
          tripId: tripId,
        ),
      ],
    );
    return true;
  }

  Trip? selfHealTrip(String tripId) {
    final Trip? trip = _state.tripById(tripId);
    if (trip == null || !trip.status.isActive) return null;

    final List<TripStop> completed = trip.stops
        .where((TripStop stop) => stop.completed)
        .toList();
    final List<TripStop> pending = trip.stops
        .where((TripStop stop) => !stop.completed)
        .toList();
    final List<TripStop> ordered = <TripStop>[];
    for (final TripStop stop in completed) {
      ordered.add(stop.copyWith(sequence: ordered.length + 1));
    }

    final TripStop? start = pending
        .where((TripStop stop) => stop.type == StopType.start)
        .firstOrNull;
    final TripStop? end = pending
        .where((TripStop stop) => stop.type == StopType.end)
        .firstOrNull;
    final List<TripStop> middle = pending
        .where(
          (TripStop stop) =>
              stop.type != StopType.start && stop.type != StopType.end,
        )
        .toList();

    // A lightweight demo heuristic: pickups before deliveries, then order by
    // the illustrative map position. This is not presented as a real solver.
    middle.sort((TripStop a, TripStop b) {
      final int typeOrder = _stopOrder(a.type).compareTo(_stopOrder(b.type));
      if (typeOrder != 0) return typeOrder;
      return a.location.mapX.compareTo(b.location.mapX);
    });

    if (start != null) {
      ordered.add(start.copyWith(sequence: ordered.length + 1));
    }
    for (final TripStop stop in middle) {
      ordered.add(stop.copyWith(sequence: ordered.length + 1));
    }
    if (end != null) ordered.add(end.copyWith(sequence: ordered.length + 1));

    final Trip healed = trip.copyWith(
      stops: ordered,
      needsReoptimisation: false,
      distanceKm: math.max(0, trip.distanceKm - 4).toDouble(),
      durationMin: math.max(30, trip.durationMin - 8),
      notes:
          '${trip.notes} Self-healing plan generated for the remaining stops.',
    );

    _state = _state.copyWith(
      trips: _state.trips
          .map((Trip item) => item.id == tripId ? healed : item)
          .toList(),
      notifications: <AppNotification>[
        ..._state.notifications,
        _notification(
          role: UserRole.porter,
          kind: NotificationKind.route,
          title: 'Self-healing route ready',
          message:
              '$tripId was re-verified for ${healed.stops.length} remaining stops. Completed stops were preserved.',
          tripId: tripId,
        ),
      ],
    );
    return healed;
  }

  bool cancelTrip(String tripId) {
    final Trip? trip = _state.tripById(tripId);
    if (trip == null || !trip.status.isActive) return false;
    final List<FreightRequest> updated = _state.requests.map((
      FreightRequest request,
    ) {
      if (!trip.requestIds.contains(request.id)) return request;
      return request.copyWith(
        status: RequestStatus.waiting,
        clearAssignment: true,
        progress: 0,
      );
    }).toList();
    final Trip cancelledTrip = trip.copyWith(status: TripStatus.cancelled);
    _state = _state.copyWith(
      requests: updated,
      trips: _state.trips
          .map((Trip item) => item.id == tripId ? cancelledTrip : item)
          .toList(),
      notifications: <AppNotification>[
        ..._state.notifications,
        _notification(
          role: UserRole.porter,
          kind: NotificationKind.warning,
          title: 'Trip cancelled',
          message:
              '$tripId was cancelled. Its loads are back in the freight feed.',
          tripId: tripId,
        ),
        _notification(
          role: UserRole.requester,
          kind: NotificationKind.warning,
          title: 'Transporter cancelled a trip',
          message:
              'Cargo on $tripId has returned to the matching pool. You can assign another transporter.',
          tripId: tripId,
        ),
      ],
    );
    return true;
  }

  bool acceptReturnLoad(ReturnLoad load) {
    if (_state.acceptedReturnLoadIds.contains(load.id)) return false;
    _state = _state.copyWith(
      acceptedReturnLoadIds: <String>[..._state.acceptedReturnLoadIds, load.id],
      notifications: <AppNotification>[
        ..._state.notifications,
        _notification(
          role: UserRole.porter,
          kind: NotificationKind.earning,
          title: 'Return cargo attached',
          message:
              '${load.cargoName} • ${load.pickup.town} → ${load.drop.town} • illustrative +₹${load.earnings.round()}.',
        ),
      ],
    );
    return true;
  }

  void markNotificationRead(String id) {
    _state = _state.copyWith(
      notifications: _state.notifications
          .map(
            (AppNotification notification) => notification.id == id
                ? notification.copyWith(isRead: true)
                : notification,
          )
          .toList(),
    );
  }

  void markAllNotificationsRead(UserRole role) {
    _state = _state.copyWith(
      notifications: _state.notifications
          .map(
            (AppNotification notification) => notification.role == role
                ? notification.copyWith(isRead: true)
                : notification,
          )
          .toList(),
    );
  }

  void updateRequesterProfile({
    required String name,
    required String businessName,
    required String phone,
    required UserCategory category,
    required AppLocation location,
  }) {
    final UserModel updated = _state.currentRequester.copyWith(
      name: name,
      businessName: businessName,
      phone: phone,
      category: category,
      location: location,
      initials: _initials(name),
    );
    _state = _state.copyWith(
      users: _state.users
          .map((UserModel user) => user.id == updated.id ? updated : user)
          .toList(),
      requests: _state.requests.map((FreightRequest request) {
        if (request.requesterId != updated.id) return request;
        return FreightRequest(
          id: request.id,
          requesterId: request.requesterId,
          requesterName: updated.name,
          requesterBusiness: updated.businessName,
          requesterCategory: updated.category,
          cargoName: request.cargoName,
          category: request.category,
          quantity: request.quantity,
          unit: request.unit,
          weightKg: request.weightKg,
          volumeM3: request.volumeM3,
          specialHandling: request.specialHandling,
          isPerishable: request.isPerishable,
          harvestTime: request.harvestTime,
          shelfLifeHours: request.shelfLifeHours,
          maxTransitHours: request.maxTransitHours,
          urgency: request.urgency,
          pickup: request.pickup,
          delivery: request.delivery,
          distanceKm: request.distanceKm,
          pickupDate: request.pickupDate,
          pickupWindow: request.pickupWindow,
          deliveryDeadline: request.deliveryDeadline,
          flexiblePickup: request.flexiblePickup,
          maxWaitingHours: request.maxWaitingHours,
          budget: request.budget,
          vehiclePreference: request.vehiclePreference,
          instructions: request.instructions,
          allowPooling: request.allowPooling,
          expectedDiscountPercent: request.expectedDiscountPercent,
          multipleStopsAllowed: request.multipleStopsAllowed,
          estimatedPrice: request.estimatedPrice,
          priceBreakdown: request.priceBreakdown,
          status: request.status,
          porterId: request.porterId,
          porterName: request.porterName,
          vehicleNumber: request.vehicleNumber,
          vehicleType: request.vehicleType,
          isShared: request.isShared,
          poolSize: request.poolSize,
          poolId: request.poolId,
          createdAt: request.createdAt,
          progress: request.progress,
        );
      }).toList(),
    );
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
    final PorterModel porter = _state.currentPorter;
    final VehicleModel vehicle = porter.vehicle.copyWith(
      type: vehicleType,
      registrationNumber: registrationNumber,
      capacityKg: capacityKg,
      capacityM3: capacityM3,
      fuelType: fuelType,
      dimensions: dimensions,
    );
    final PorterModel updated = porter.copyWith(
      name: name,
      phone: phone,
      initials: _initials(name),
      vehicle: vehicle,
    );
    _state = _state.copyWith(
      porters: _state.porters
          .map((PorterModel item) => item.id == updated.id ? updated : item)
          .toList(),
      requests: _state.requests.map((FreightRequest request) {
        if (request.porterId != updated.id) return request;
        return request.copyWith(
          porterName: updated.name,
          vehicleNumber: vehicle.registrationNumber,
          vehicleType: vehicle.type.label,
        );
      }).toList(),
      trips: _state.trips.map((Trip trip) {
        if (trip.porterId != updated.id) return trip;
        return Trip(
          id: trip.id,
          porterId: trip.porterId,
          start: trip.start,
          end: trip.end,
          requestIds: trip.requestIds,
          totalWeightKg: trip.totalWeightKg,
          totalVolumeM3: trip.totalVolumeM3,
          distanceKm: trip.distanceKm,
          durationMin: trip.durationMin,
          expectedEarnings: trip.expectedEarnings,
          actualEarnings: trip.actualEarnings,
          status: trip.status,
          departure: trip.departure,
          completedAt: trip.completedAt,
          stops: trip.stops,
          vehicleLabel: vehicle.type.label,
          vehicleNumber: vehicle.registrationNumber,
          capacityKg: capacityKg,
          capacityM3: capacityM3,
          needsReoptimisation: trip.needsReoptimisation,
          isReturnTrip: trip.isReturnTrip,
          notes: trip.notes,
        );
      }).toList(),
    );
  }

  void setLanguage(String language) {
    _state = _state.copyWith(language: language);
  }

  String _createQuickTrip({
    required FreightRequest request,
    required PorterModel porter,
  }) {
    final String tripId = 'TR-${_state.nextTripNumber}';
    final Trip trip = Trip.quick(
      id: tripId,
      porterId: porter.id,
      request: request,
      vehicleLabel: porter.vehicle.type.label,
      vehicleNumber: porter.vehicle.registrationNumber,
      capacityKg: porter.capacityKg,
      capacityM3: porter.capacityM3,
      departure: request.pickupDate,
    );
    _state = _state.copyWith(
      trips: <Trip>[..._state.trips, trip],
      nextTripNumber: _state.nextTripNumber + 1,
      porters: _state.porters
          .map(
            (PorterModel item) => item.id == porter.id
                ? item.copyWith(
                    availableSpaceKg: math
                        .max(0, item.availableSpaceKg - request.weightKg)
                        .toDouble(),
                  )
                : item,
          )
          .toList(),
    );
    return tripId;
  }

  List<FreightRequest> _replaceRequest(FreightRequest updated) {
    return _state.requests
        .map(
          (FreightRequest request) =>
              request.id == updated.id ? updated : request,
        )
        .toList();
  }

  AppNotification _notification({
    required UserRole role,
    required NotificationKind kind,
    required String title,
    required String message,
    String? requestId,
    String? tripId,
  }) {
    _notificationCounter++;
    return AppNotification(
      id: 'N-${DateTime.now().millisecondsSinceEpoch}-$_notificationCounter',
      role: role,
      kind: kind,
      title: title,
      message: message,
      createdAt: DateTime.now(),
      requestId: requestId,
      tripId: tripId,
    );
  }

  int _stopOrder(StopType type) {
    switch (type) {
      case StopType.start:
        return 0;
      case StopType.pickup:
        return 1;
      case StopType.delivery:
        return 2;
      case StopType.end:
        return 3;
    }
  }

  String _initials(String name) {
    final List<String> parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((String part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'RS';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final Iterator<T> iterator = this.iterator;
    if (!iterator.moveNext()) return null;
    return iterator.current;
  }
}
