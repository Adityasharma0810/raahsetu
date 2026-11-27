import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock/mock_return_loads.dart';
import '../models/freight_request_model.dart';
import '../models/journey_plan.dart';
import '../models/notification_model.dart';
import '../models/porter_model.dart';
import '../models/return_load_model.dart';
import '../models/trip_model.dart';
import '../models/user_model.dart';
import 'freight_provider.dart';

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

final Provider<List<FreightRequest>> porterAvailableLoadsProvider =
    Provider<List<FreightRequest>>(
      (Ref ref) => ref.watch(freightProvider).availableLoads,
    );

final Provider<List<FreightRequest>> porterOpportunitiesProvider =
    Provider<List<FreightRequest>>((Ref ref) {
      final List<FreightRequest> available = ref
          .watch(freightProvider)
          .availableLoads;
      const List<String> curated = <String>['FR-2405', 'FR-2409', 'FR-2414'];
      final List<FreightRequest> preferred = available
          .where((FreightRequest request) => curated.contains(request.id))
          .toList();
      if (preferred.isNotEmpty) return preferred.take(3).toList();
      return available.take(3).toList();
    });

final Provider<List<Trip>> porterTripsProvider = Provider<List<Trip>>(
  (Ref ref) => ref.watch(freightProvider).porterTrips,
);

final Provider<List<Trip>> porterUpcomingTripsProvider = Provider<List<Trip>>(
  (Ref ref) => ref
      .watch(freightProvider)
      .porterTrips
      .where((Trip trip) => trip.status.isActive)
      .toList(),
);

final Provider<List<Trip>> porterCompletedTripsProvider = Provider<List<Trip>>(
  (Ref ref) => ref
      .watch(freightProvider)
      .porterTrips
      .where((Trip trip) => trip.status == TripStatus.completed)
      .toList(),
);

final Provider<Trip?> activeTripProvider = Provider<Trip?>((Ref ref) {
  final state = ref.watch(freightProvider);
  if (state.optimisedTripId != null) {
    final Trip? optimised = state.tripById(state.optimisedTripId!);
    if (optimised != null && optimised.status.isActive) return optimised;
  }
  return _firstOrNull(
    state.porterTrips.where(
      (Trip trip) =>
          trip.status.isActive && trip.porterId == state.currentPorterId,
    ),
  );
});

final ProviderFamily<Trip?, String> porterTripByIdProvider =
    Provider.family<Trip?, String>(
      (Ref ref, String id) => ref.watch(freightProvider).tripById(id),
    );

final Provider<({double todayEarnings, int completedTrips, int utilisation})>
porterMetricsProvider =
    Provider<({double todayEarnings, int completedTrips, int utilisation})>((
      Ref ref,
    ) {
      final state = ref.watch(freightProvider);
      final PorterModel porter = state.currentPorter;
      final int utilisation = state.journeyPlan.capacityKg <= 0
          ? 0
          : ((state.journeyPlan.bookedWeightKg / state.journeyPlan.capacityKg) *
                    100)
                .round();
      return (
        todayEarnings: 3850,
        completedTrips: porter.completedTrips,
        utilisation: utilisation,
      );
    });

final Provider<List<AppNotification>> porterNotificationsProvider =
    Provider<List<AppNotification>>(
      (Ref ref) => ref.watch(freightProvider).notificationsFor(UserRole.porter),
    );

final Provider<int> porterUnreadProvider = Provider<int>(
  (Ref ref) => ref.watch(freightProvider).unreadCount(UserRole.porter),
);

final Provider<List<ReturnLoad>> returnLoadsProvider =
    Provider<List<ReturnLoad>>((Ref ref) => MockReturnLoads.all);

final Provider<List<ReturnLoad>> acceptedReturnLoadsProvider =
    Provider<List<ReturnLoad>>((Ref ref) {
      final state = ref.watch(freightProvider);
      return MockReturnLoads.all
          .where(
            (ReturnLoad load) => state.acceptedReturnLoadIds.contains(load.id),
          )
          .toList();
    });

final Provider<double> projectedTourEarningsProvider = Provider<double>((
  Ref ref,
) {
  final Trip? trip = ref.watch(activeTripProvider);
  final List<ReturnLoad> accepted = ref.watch(acceptedReturnLoadsProvider);
  final double base = trip?.expectedEarnings ?? 0;
  return base +
      accepted.fold<double>(
        0,
        (double sum, ReturnLoad load) => sum + load.earnings,
      );
});

final Provider<bool> porterAvailabilityProvider = Provider<bool>(
  (Ref ref) => ref.watch(freightProvider).porterAvailable,
);
