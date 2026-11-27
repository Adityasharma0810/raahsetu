import 'app_location.dart';
import 'freight_request_model.dart';
import 'journey_plan.dart';
import 'notification_model.dart';
import 'porter_model.dart';
import 'trip_model.dart';
import 'user_model.dart';

class FreightState {
  const FreightState({
    required this.users,
    required this.porters,
    required this.requests,
    required this.trips,
    required this.notifications,
    required this.journeyPlan,
    required this.currentRequesterId,
    required this.currentPorterId,
    required this.nextRequestNumber,
    required this.nextTripNumber,
    this.rejectedLoadIds = const <String>[],
    this.acceptedReturnLoadIds = const <String>[],
    this.porterAvailable = true,
    this.language = 'English',
    this.optimisedTripId,
  });

  final List<UserModel> users;
  final List<PorterModel> porters;
  final List<FreightRequest> requests;
  final List<Trip> trips;
  final List<AppNotification> notifications;
  final JourneyPlan journeyPlan;
  final String currentRequesterId;
  final String currentPorterId;
  final int nextRequestNumber;
  final int nextTripNumber;
  final List<String> rejectedLoadIds;
  final List<String> acceptedReturnLoadIds;
  final bool porterAvailable;
  final String language;
  final String? optimisedTripId;

  UserModel get currentRequester => users.firstWhere(
    (UserModel user) => user.id == currentRequesterId,
    orElse: () => users.first,
  );

  PorterModel get currentPorter => porters.firstWhere(
    (PorterModel porter) => porter.id == currentPorterId,
    orElse: () => porters.first,
  );

  List<FreightRequest> get requesterRequests {
    final List<FreightRequest> list =
        requests
            .where(
              (FreightRequest request) =>
                  request.requesterId == currentRequesterId,
            )
            .toList()
          ..sort(
            (FreightRequest a, FreightRequest b) =>
                b.createdAt.compareTo(a.createdAt),
          );
    return list;
  }

  List<FreightRequest> get availableLoads {
    final List<FreightRequest> list =
        requests
            .where(
              (FreightRequest request) =>
                  request.status.isOpenForPorter &&
                  !rejectedLoadIds.contains(request.id),
            )
            .toList()
          ..sort(
            (FreightRequest a, FreightRequest b) =>
                b.createdAt.compareTo(a.createdAt),
          );
    return list;
  }

  List<Trip> get porterTrips {
    final List<Trip> list =
        trips.where((Trip trip) => trip.porterId == currentPorterId).toList()
          ..sort((Trip a, Trip b) => a.departure.compareTo(b.departure));
    return list;
  }

  List<AppNotification> notificationsFor(UserRole role) {
    final List<AppNotification> list =
        notifications
            .where((AppNotification notification) => notification.role == role)
            .toList()
          ..sort(
            (AppNotification a, AppNotification b) =>
                b.createdAt.compareTo(a.createdAt),
          );
    return list;
  }

  int unreadCount(UserRole role) => notifications
      .where(
        (AppNotification notification) =>
            notification.role == role && !notification.isRead,
      )
      .length;

  FreightRequest? requestById(String id) {
    for (final FreightRequest request in requests) {
      if (request.id == id) return request;
    }
    return null;
  }

  Trip? tripById(String id) {
    for (final Trip trip in trips) {
      if (trip.id == id) return trip;
    }
    return null;
  }

  PorterModel? porterById(String id) {
    for (final PorterModel porter in porters) {
      if (porter.id == id) return porter;
    }
    return null;
  }

  AppLocation? locationById(String id) {
    for (final FreightRequest request in requests) {
      if (request.pickup.id == id) return request.pickup;
      if (request.delivery.id == id) return request.delivery;
    }
    if (journeyPlan.from.id == id) return journeyPlan.from;
    if (journeyPlan.to.id == id) return journeyPlan.to;
    return null;
  }

  FreightState copyWith({
    List<UserModel>? users,
    List<PorterModel>? porters,
    List<FreightRequest>? requests,
    List<Trip>? trips,
    List<AppNotification>? notifications,
    JourneyPlan? journeyPlan,
    String? currentRequesterId,
    String? currentPorterId,
    int? nextRequestNumber,
    int? nextTripNumber,
    List<String>? rejectedLoadIds,
    List<String>? acceptedReturnLoadIds,
    bool? porterAvailable,
    String? language,
    String? optimisedTripId,
  }) {
    return FreightState(
      users: users ?? this.users,
      porters: porters ?? this.porters,
      requests: requests ?? this.requests,
      trips: trips ?? this.trips,
      notifications: notifications ?? this.notifications,
      journeyPlan: journeyPlan ?? this.journeyPlan,
      currentRequesterId: currentRequesterId ?? this.currentRequesterId,
      currentPorterId: currentPorterId ?? this.currentPorterId,
      nextRequestNumber: nextRequestNumber ?? this.nextRequestNumber,
      nextTripNumber: nextTripNumber ?? this.nextTripNumber,
      rejectedLoadIds: rejectedLoadIds ?? this.rejectedLoadIds,
      acceptedReturnLoadIds:
          acceptedReturnLoadIds ?? this.acceptedReturnLoadIds,
      porterAvailable: porterAvailable ?? this.porterAvailable,
      language: language ?? this.language,
      optimisedTripId: optimisedTripId ?? this.optimisedTripId,
    );
  }
}
