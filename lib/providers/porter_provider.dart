import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/locations.dart';
import '../models/app_location.dart';
import '../models/freight_state.dart';
import '../models/journey_plan.dart';
import '../models/notification_model.dart';
import '../models/porter_model.dart';
import '../models/return_load_model.dart';
import '../models/trip_model.dart';
import '../models/user_model.dart';
import '../models/vehicle_model.dart';
import '../providers/freight_provider.dart';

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
  preferredRoute: 'Fastest route',
  cargoCompatibility: 'General cargo',
  directDistanceKm: 48,
  directDurationMin: 72,
  maxDetourKm: 25,
);

/// The porter's current journey plan. Serves the journey setup and
/// optimiser screens; not yet persisted to the backend.
final StateProvider<JourneyPlan> journeyPlanProvider =
    StateProvider<JourneyPlan>((Ref ref) => kDefaultJourneyPlan);

/// The current porter as a [UserModel] placeholder until the backend
/// profile endpoint is wired into the porter UI.
final Provider<UserModel> currentPorterProvider = Provider<UserModel>(
  (Ref ref) => UserModel(
    id: 'porter',
    name: 'Porter',
    businessName: 'Porter',
    category: UserCategory.other,
    phone: '',
    location: Locations.bengaluru,
    initials: 'P',
    role: UserRole.porter,
  ),
);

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
  return Trip(
    id: model.id,
    porterId: model.vehicleId,
    start: Locations.tumakuru,
    end: Locations.nelamangala,
    requestIds: <String>[],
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
    departure: DateTime.tryParse(model.proposedAt ?? '') ?? DateTime.now(),
    stops: <TripStop>[
      TripStop(
        id: '${model.id}-S1',
        sequence: 1,
        type: StopType.start,
        location: Locations.tumakuru,
        label: 'Start',
      ),
      TripStop(
        id: '${model.id}-S2',
        sequence: 2,
        type: StopType.end,
        location: Locations.nelamangala,
        label: 'End',
      ),
    ],
    vehicleLabel: 'Mini truck',
    vehicleNumber: 'KA-01-1234',
    capacityKg: 5000,
    capacityM3: 10,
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
    Provider<List<ShipmentModel>>(
  (Ref ref) {
    final List<ShipmentModel> available =
        _freightStateSync(ref).availableLoads;
    // Return up to 3 opportunities
    return available.take(3).toList();
  },
);

final Provider<List<TripModel>> porterTripsProvider =
    Provider<List<TripModel>>(
  (Ref ref) => _freightStateSync(ref).myTrips,
);

final Provider<List<TripModel>> porterUpcomingTripsProvider =
    Provider<List<TripModel>>(
  (Ref ref) => _freightStateSync(ref)
      .myTrips
      .where((TripModel trip) => _isActiveTripStatus(trip.status))
      .toList(),
);

/// Returns completed trips as the rich demo [Trip] type for the earnings
/// screen.
final Provider<List<Trip>> porterCompletedTripsProvider =
    Provider<List<Trip>>(
  (Ref ref) => _freightStateSync(ref)
      .myTrips
      .where((TripModel trip) => trip.status == 'completed')
      .map(tripFromApi)
      .toList(),
);

final Provider<TripModel?> activeTripProvider = Provider<TripModel?>(
  (Ref ref) {
    final FreightState state = _freightStateSync(ref);
    if (state.optimisedTripId != null) {
      final TripModel? optimised = state.tripById(state.optimisedTripId!);
      if (optimised != null && _isActiveTripStatus(optimised.status)) {
        return optimised;
      }
    }
    return _firstOrNull(
      state.myTrips.where(
        (TripModel trip) => _isActiveTripStatus(trip.status),
      ),
    );
  },
);

/// Returns a trip by ID as the rich demo [Trip] type for screens that
/// need the full Trip object (route control, deviation alert, trip detail).
final ProviderFamily<Trip?, String> porterTripByIdProvider =
    Provider.family<Trip?, String>(
  (Ref ref, String id) {
    final TripModel? model = _freightStateSync(ref).tripById(id);
    if (model == null) return null;
    return tripFromApi(model);
  },
);

final Provider<({double todayEarnings, int completedTrips, int utilisation})>
    porterMetricsProvider = Provider<
        ({double todayEarnings, int completedTrips, int utilisation})>(
  (Ref ref) {
    final FreightState state = _freightStateSync(ref);
    final int completed = state.myTrips
        .where((TripModel t) => t.status == 'completed')
        .length;
    // Utilisation: total cargo vs estimated capacity (placeholder)
    return (
      todayEarnings: 0.0,
      completedTrips: completed,
      utilisation: 0,
    );
  },
);

final Provider<List<AppNotification>> porterNotificationsProvider =
    Provider<List<AppNotification>>(
  (Ref ref) =>
      _freightStateSync(ref).notificationsFor(UserRole.porter),
);

final Provider<int> porterUnreadProvider = Provider<int>(
  (Ref ref) => _freightStateSync(ref).unreadCount,
);

// Return loads - now from API
final Provider<List<ReturnLoad>> returnLoadsProvider =
    Provider<List<ReturnLoad>>(
  (Ref ref) {
    // Load from API or return empty until backend supports it
    return <ReturnLoad>[];
  },
);

final Provider<List<ReturnLoad>> acceptedReturnLoadsProvider =
    Provider<List<ReturnLoad>>(
  (Ref ref) {
    // Load accepted returns from API
    return <ReturnLoad>[];
  },
);

final Provider<double> projectedTourEarningsProvider = Provider<double>(
  (Ref ref) {
    final TripModel? trip = ref.watch(activeTripProvider);
    // Projected earnings from API data
    return trip?.expectedEarnings ?? 0;
  },
);

final Provider<bool> porterAvailabilityProvider = Provider<bool>(
  (Ref ref) {
    // Default to true until backend profile endpoint is available
    return true;
  },
);
