import '../../models/freight_state.dart';
import 'mock_journey.dart';
import 'mock_notifications.dart';
import 'mock_porters.dart';
import 'mock_requests.dart';
import 'mock_trips.dart';
import 'mock_users.dart';

/// Central demonstration data. Both dashboards read from this single state.
abstract final class MockData {
  static FreightState buildState() {
    return FreightState(
      users: MockUsers.all,
      porters: MockPorters.all,
      requests: MockRequests.all,
      trips: MockTrips.all,
      notifications: MockNotifications.all,
      journeyPlan: MockJourney.plan,
      currentRequesterId: 'u-aditya',
      currentPorterId: 'p-mohan',
      nextRequestNumber: 2421,
      nextTripNumber: 3104,
    );
  }
}
