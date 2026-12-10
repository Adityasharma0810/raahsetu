import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/json_parsing.dart';
import '../core/utils/locations.dart';
import '../models/app_location.dart';
import '../models/freight_request_model.dart';
import '../models/freight_state.dart';
import '../data/repositories/optimization_api_repository.dart';
import '../models/journey_plan.dart';
import '../models/notification_model.dart';
import '../models/porter_model.dart';
import '../models/return_load_model.dart';
import '../models/trip_model.dart';
import '../models/user_model.dart';
import '../models/vehicle_model.dart';
import '../providers/freight_provider.dart';
import 'auth_provider.dart';

T? _firstOrNull<T>(Iterable<T> items) {
  final Iterator<T> iterator = items.iterator;
  if (!iterator.moveNext()) return null;
  return iterator.current;
}

/// Returns the current FreightState synchronously, or a default empty state
/// while the async provider is loading.
FreightState _freightStateSync(Ref ref) {
  return ref.watch(freightProvider).valueOrNull ?? const FreightState();
}

final porterTripSyncProvider = Provider.autoDispose<void>((Ref ref) {
  final profile = ref.watch(authControllerProvider).valueOrNull;
  if (profile?.role != UserRole.porter) return;

  bool disposed = false;
  bool refreshing = false;
  bool refreshErrorReported = false;

  Future<void> refreshTrips() async {
    if (disposed || refreshing) return;
    refreshing = true;
    try {
      await ref.read(freightProvider.notifier).refresh();
      refreshErrorReported = false;
    } catch (error, stack) {
      if (!refreshErrorReported) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'porter trip sync',
            context: ErrorDescription(
              'while refreshing trip proposals in the background',
            ),
          ),
        );
        refreshErrorReported = true;
      }
    } finally {
      refreshing = false;
    }
  }

  final Timer timer = Timer.periodic(const Duration(seconds: 10), (_) {
    unawaited(refreshTrips());
  });
  ref.onDispose(() {
    disposed = true;
    timer.cancel();
  });
});

/// The default journey plan used until a porter saves one via journey setup.
JourneyPlan kDefaultJourneyPlan = JourneyPlan(
  from: Locations.tumakuru,
  to: Locations.nelamangala,
  departure: DateTime.now(),
  vehicleType: VehicleType.miniTruck,
  registrationNumber: 'KA-01-1234',
  capacityKg: 5000,
  capacityM3: 10,
  fuelType: 'Diesel',
  cargoCompatibility: 'General cargo',
  directDistanceKm: 48,
  directDurationMin: 72,
);

/// The porter's current journey plan. Serves the journey setup and
/// optimizer screens; its availability and vehicle fields are persisted.
final StateProvider<JourneyPlan> journeyPlanProvider =
    StateProvider<JourneyPlan>((Ref ref) => kDefaultJourneyPlan);

/// The current porter as a [UserModel] placeholder until the backend
/// profile endpoint is wired into the porter UI.
final Provider<UserModel> currentPorterProvider = Provider<UserModel>((
  Ref ref,
) {
  final profile = ref.watch(authControllerProvider).valueOrNull;
  final location =
      profile?.baseLatitude != null && profile?.baseLongitude != null
      ? AppLocation.fromCoordinates(
          name: profile!.baseLocationName ?? '',
          lat: profile.baseLatitude!,
          lng: profile.baseLongitude!,
        )
      : null;
  final name = profile?.fullName ?? '';
  return UserModel(
    id: profile?.id ?? '',
    name: name,
    businessName: profile?.businessName ?? '',
    category: UserCategory.other,
    phone: profile?.phone ?? '',
    location: location,
    initials: name.isEmpty ? '' : name[0].toUpperCase(),
    role: UserRole.porter,
  );
});

/// A [DemoPorterModel] instance with placeholder values for the edit-profile
/// screen until a real porter backend profile is available.
final Provider<DemoPorterModel> demoPorterProvider = Provider<DemoPorterModel>(
  (Ref ref) => DemoPorterModel(
    id: 'porter',
    name: 'Porter',
    phone: '',
    vehicle: const DemoVehicleModel(
      id: 'v1',
      registrationNumber: 'KA-01-1234',
      type: VehicleType.miniTruck,
      capacityKg: 5000,
      capacityM3: 10,
      dimensions: '5m x 2m x 2m',
      fuelType: 'Diesel',
      bodyType: 'Closed',
    ),
    currentLocation: Locations.bengaluru,
    rating: 4.5,
    completedTrips: 0,
    etaMinutes: 0,
    availableSpaceKg: 5000,
    corridors: const <String>[],
    acceptedCargo: const <CargoCategory>[],
    experienceYears: 0,
    totalEarnings: 0,
    initials: 'P',
  ),
);

/// Nearby porters for the requester matching flow.
/// Empty until the backend matching endpoint is available.
final Provider<List<PorterModel>> nearbyPortersProvider =
    Provider<List<PorterModel>>((Ref ref) => <PorterModel>[]);

/// Convert an API [TripModel] into the rich demo [Trip] used by the
/// porter trip screens.
Trip tripFromApi(TripModel model) {
  final List<TripStop> stops = model.stops.map((raw) {
    final stopType = raw['stop_type'] == 'delivery'
        ? StopType.delivery
        : StopType.pickup;
    final location = AppLocation.fromCoordinates(
      name: raw['location_name'] as String? ?? '',
      lat: parseDouble(raw['latitude'], 'latitude') ?? 0,
      lng: parseDouble(raw['longitude'], 'longitude') ?? 0,
    );
    return TripStop(
      id: raw['id'] as String? ?? '',
      sequence: parseInteger(raw['stop_sequence'] ?? 0, 'stop_sequence'),
      type: stopType,
      location: location,
      label: location.shortLabel,
      requestId: raw['shipment_id'] as String?,
      scheduledAt: parseDateTime(raw['planned_arrival'], 'planned_arrival'),
      completed: raw['completed'] as bool? ?? false,
      isReturnLeg: raw['is_return_leg'] as bool? ?? false,
    );
  }).toList()..sort((a, b) => a.sequence.compareTo(b.sequence));
  final List<TripStop> outboundStops = stops
      .where((TripStop stop) => !stop.isReturnLeg)
      .toList();
  final locationFallback = AppLocation.fromCoordinates(
    name: '',
    lat: 0,
    lng: 0,
  );
  final vehicle = model.vehicle ?? const <String, dynamic>{};
  return Trip(
    id: model.id,
    porterId: model.vehicleId,
    start: outboundStops.isEmpty
        ? locationFallback
        : outboundStops.first.location,
    end: outboundStops.isEmpty ? locationFallback : outboundStops.last.location,
    requestIds: model.orders
        .map((order) => order['shipment_id'] as String? ?? '')
        .where((id) => id.isNotEmpty)
        .toList(),
    totalWeightKg: model.totalCargoKg ?? 0,
    totalVolumeM3: 0,
    distanceKm: model.distanceKm ?? 0,
    durationMin: ((model.estimatedDurationHours ?? 0) * 60).round(),
    expectedEarnings: model.estimatedTotalCost ?? 0,
    actualEarnings: model.actualTotalCost,
    status: switch (model.status) {
      'proposed' => TripStatus.upcoming,
      'accepted' => TripStatus.upcoming,
      'in_transit' => TripStatus.inProgress,
      'completed' => TripStatus.completed,
      'cancelled' => TripStatus.cancelled,
      _ => TripStatus.upcoming,
    },
    departure: parseDateTime(model.proposedAt, 'proposed_at') ?? DateTime.now(),
    stops: stops,
    vehicleLabel: vehicle['vehicle_type'] as String? ?? 'Vehicle',
    vehicleNumber: vehicle['vehicle_name'] as String? ?? '',
    capacityKg: parseDouble(vehicle['capacity_kg'], 'capacity_kg') ?? 0,
    capacityM3: parseDouble(vehicle['capacity_m3'], 'capacity_m3') ?? 0,
    notes: model.description ?? '',
  );
}

bool _isActiveTripStatus(String status) =>
    status == 'proposed' || status == 'accepted' || status == 'in_transit';

final Provider<List<ShipmentModel>> porterAvailableLoadsProvider =
    Provider<List<ShipmentModel>>(
      (Ref ref) => _freightStateSync(ref).availableLoads,
    );

final Provider<List<ShipmentModel>> porterOpportunitiesProvider =
    Provider<List<ShipmentModel>>((Ref ref) {
      final List<ShipmentModel> available = _freightStateSync(ref)
          .availableLoads;
      // Return up to 3 opportunities
      return available.take(3).toList();
    });

final Provider<List<TripModel>> porterTripsProvider = Provider<List<TripModel>>(
  (Ref ref) => _freightStateSync(ref).myTrips,
);

final Provider<List<TripModel>> porterUpcomingTripsProvider =
    Provider<List<TripModel>>(
      (Ref ref) =>
          _freightStateSync(ref).myTrips
              .where((TripModel trip) => _isActiveTripStatus(trip.status))
              .toList(),
    );

/// Returns completed trips as the rich demo [Trip] type for the earnings
/// screen.
final Provider<List<Trip>> porterCompletedTripsProvider = Provider<List<Trip>>(
  (Ref ref) =>
      _freightStateSync(ref).myTrips
          .where((TripModel trip) => trip.status == 'completed')
          .map(tripFromApi)
          .toList(),
);

final Provider<TripModel?> activeTripProvider = Provider<TripModel?>((Ref ref) {
  final FreightState state = _freightStateSync(ref);
  if (state.optimisedTripId != null) {
    final TripModel? optimised = state.tripById(state.optimisedTripId!);
    if (optimised != null && _isActiveTripStatus(optimised.status)) {
      return optimised;
    }
  }
  return _firstOrNull(
    state.myTrips.where((TripModel trip) => _isActiveTripStatus(trip.status)),
  );
});

/// Returns a trip by ID as the rich demo [Trip] type for screens that
/// need the full Trip object (route control, deviation alert, trip detail).
final ProviderFamily<Trip?, String> porterTripByIdProvider =
    Provider.family<Trip?, String>((Ref ref, String id) {
      final TripModel? model = _freightStateSync(ref).tripById(id);
      if (model == null) return null;
      return tripFromApi(model);
    });

final Provider<({double todayEarnings, int completedTrips, int utilisation})>
porterMetricsProvider =
    Provider<({double todayEarnings, int completedTrips, int utilisation})>((
      Ref ref,
    ) {
      final FreightState state = _freightStateSync(ref);
      final int completed = state.myTrips
          .where((TripModel t) => t.status == 'completed')
          .length;
      // Utilisation: total cargo vs estimated capacity (placeholder)
      return (todayEarnings: 0.0, completedTrips: completed, utilisation: 0);
    });

final Provider<List<AppNotification>> porterNotificationsProvider =
    Provider<List<AppNotification>>(
      (Ref ref) => _freightStateSync(ref).notificationsFor(UserRole.porter),
    );

final Provider<int> porterUnreadProvider = Provider<int>(
  (Ref ref) => _freightStateSync(ref).unreadCount,
);

// Return loads - now from API
/// Return-load proposals fetched from the backend
/// (GET /api/optimization/return-loads). Populated by the Find Return Cargo
/// button; empty until a scan runs. Proposals only — nothing is assigned
/// until the transporter explicitly accepts one.
final StateProvider<List<ReturnLoad>> returnLoadsProvider =
    StateProvider<List<ReturnLoad>>((Ref ref) => <ReturnLoad>[]);

/// Return loads accepted in this session (accepted on the backend, tracked
/// here only for the accepted list UI).
final StateProvider<List<ReturnLoad>> acceptedReturnLoadsProvider =
    StateProvider<List<ReturnLoad>>((Ref ref) => <ReturnLoad>[]);

/// Maps an API return-load proposal plus the matching shipment into the
/// return-load card model used by the screen.
ReturnLoad returnLoadFromApi(
  ReturnLoadProposal proposal,
  ShipmentModel? shipment,
) {
  return ReturnLoad(
    id: proposal.proposalId,
    supplier: shipment?.pickupLocation ?? 'Shipment ${proposal.shipmentId}',
    supplierType: 'farmer',
    cargoName: shipment?.goodsType ?? 'cargo',
    pickup: AppLocation.fromCoordinates(
      name: shipment?.pickupLocation ?? 'pickup',
      lat: shipment?.pickupLatitude ?? 0,
      lng: shipment?.pickupLongitude ?? 0,
    ),
    drop: AppLocation.fromCoordinates(
      name: shipment?.destination ?? 'delivery',
      lat: shipment?.destinationLatitude ?? 0,
      lng: shipment?.destinationLongitude ?? 0,
    ),
    weightKg: shipment?.quantityKg ?? 0,
    volumeM3: 0,
    earnings: proposal.estimatedRevenue,
    extraKm: proposal.additionalDistanceKm,
    extraMin: (proposal.additionalDurationHours * 60).round(),
    fitsCapacity: true,
    compatibility: 'Verified compatible by the optimization engine',
    badge: proposal.requiresTransporterAcceptance
        ? 'Requires your acceptance'
        : null,
    tripId: proposal.tripId,
  );
}

/// Fetches live return-load proposals from the backend and updates
/// [returnLoadsProvider]. Returns the mapped list.
Future<List<ReturnLoad>> fetchReturnLoads(Ref ref) async {
  final notifier = ref.read(freightProvider.notifier);
  final proposals = await notifier.loadReturnLoads();
  final shipments =
      ref.read(freightProvider).valueOrNull?.shipments ??
      const <ShipmentModel>[];
  final byId = <String, ShipmentModel>{
    for (final shipment in shipments) shipment.id: shipment,
  };
  final mapped = proposals
      .map((proposal) => returnLoadFromApi(proposal, byId[proposal.shipmentId]))
      .toList();
  ref.read(returnLoadsProvider.notifier).state = mapped;
  return mapped;
}

final Provider<double> projectedTourEarningsProvider = Provider<double>((
  Ref ref,
) {
  final TripModel? trip = ref.watch(activeTripProvider);
  // Projected earnings from API data
  return trip?.expectedEarnings ?? 0;
});

final Provider<bool> porterAvailabilityProvider = Provider<bool>((Ref ref) {
  return _freightStateSync(ref).vehicles
      .any((ApiVehicleModel vehicle) => vehicle.status == 'available');
});
