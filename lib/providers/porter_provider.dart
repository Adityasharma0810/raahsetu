import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/freight_request_model.dart';
import '../models/notification_model.dart';
import '../models/porter_model.dart';
import '../models/user_model.dart';
import '../models/trip_model.dart';
import '../models/return_load_model.dart';
import '../providers/freight_provider.dart';

T? _firstOrNull<T>(Iterable<T> items) {
  final Iterator<T> iterator = items.iterator;
  if (!iterator.moveNext()) return null;
  return iterator.current;
}

final Provider<PorterModel> currentPorterProvider = Provider<PorterModel>(
  (Ref ref) => ref.watch(freightProvider).currentPorter,
);

final Provider<JourneyPlan> journeyPlanProvider = Provider<JourneyPlan>(
  (Ref ref) => ref.watch(freightProvider).journeyPlan,
);

final Provider<List<ShipmentModel>> porterAvailableLoadsProvider = Provider<List<ShipmentModel>>(
  (Ref ref) => ref.watch(freightProvider).availableLoads,
);

final Provider<List<ShipmentModel>> porterOpportunitiesProvider = Provider<List<ShipmentModel>>(
  (Ref ref) {
    final List<ShipmentModel> available = ref.watch(freightProvider).availableLoads;
    // Return up to 3 opportunities
    return available.take(3).toList();
  });

final Provider<List<TripModel>> porterTripsProvider = Provider<List<TripModel>>(
  (Ref ref) => ref.watch(freightProvider).porterTrips,
);

final Provider<List<TripModel>> porterUpcomingTripsProvider = Provider<List<TripModel>>(
  (Ref ref) => ref
      .watch(freightProvider)
      .porterTrips
      .where((TripModel trip) => trip.status.isActive)
      .toList(),
);

final Provider<List<TripModel>> porterCompletedTripsProvider = Provider<List<TripModel>>(
  (Ref ref) => ref
      .watch(freightProvider)
      .porterTrips
      .where((TripModel trip) => trip.status == TripStatus.completed)
      .toList(),
);

final Provider<TripModel?> activeTripProvider = Provider<TripModel?>(
  (Ref ref) {
    final state = ref.watch(freightProvider);
    if (state.optimisedTripId != null) {
      final TripModel? optimised = state.tripById(state.optimisedTripId!);
      if (optimised != null && optimised.status.isActive) return optimised;
    }
    return _firstOrNull(
      state.porterTrips.where(
        (TripModel trip) =>
            trip.status.isActive && trip.porterId == state.currentPorterId,
      ),
    );
  });

final ProviderFamily<TripModel?, String> porterTripByIdProvider =
    Provider.family<TripModel?, String>(
      (Ref ref, String id) => ref.watch(freightProvider).tripById(id),
    );

final Provider<({double todayEarnings, int completedTrips, int utilisation})>
porterMetricsProvider = Provider<({double todayEarnings, int completedTrips, int utilisation})>(
  (Ref ref) {
    final state = ref.watch(freightProvider);
    final PorterModel porter = state.currentPorter;
    final int utilisation = state.journeyPlan.capacityKg <= 0
        ? 0
        : ((state.journeyPlan.bookedWeightKg / state.journeyPlan.capacityKg) * 100)
            .round();
    return (todayEarnings: porter.todayEarnings ?? 0, completedTrips: porter.completedTrips, utilisation: utilisation);
  });

final Provider<List<AppNotification>> porterNotificationsProvider = Provider<List<AppNotification>>(
  (Ref ref) => ref.watch(freightProvider).notificationsFor(UserRole.porter),
);

final Provider<int> porterUnreadProvider = Provider<int>(
  (Ref ref) => ref.watch(freightProvider).unreadCount(UserRole.porter),
);

// Return loads - now from API
final Provider<List<ReturnLoad>> returnLoadsProvider = Provider<List<ReturnLoad>>(
  (Ref ref) {
    // Load from API or return empty until backend supports it
    return <ReturnLoad>[];
  });

final Provider<List<ReturnLoad>> acceptedReturnLoadsProvider = Provider<List<ReturnLoad>>(
  (Ref ref) {
    final state = ref.watch(freightProvider);
    // Load accepted returns from API
    return <ReturnLoad>[];
  });

final Provider<double> projectedTourEarningsProvider = Provider<double>(
  (Ref ref) {
    final TripModel? trip = ref.watch(activeTripProvider);
    // Projected earnings from API data
    return trip?.expectedEarnings ?? 0;
  },
);

final Provider<bool> porterAvailabilityProvider = Provider<bool>(
  (Ref ref) => ref.watch(freightProvider).porterAvailable,
);