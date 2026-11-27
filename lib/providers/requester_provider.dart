import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/freight_request_model.dart';
import '../models/notification_model.dart';
import '../models/porter_model.dart';
import '../models/user_model.dart';
import 'freight_provider.dart';

final Provider<UserModel> currentRequesterProvider = Provider<UserModel>(
  (Ref ref) => ref.watch(freightProvider).currentRequester,
);

final Provider<List<FreightRequest>> requesterRequestsProvider =
    Provider<List<FreightRequest>>(
      (Ref ref) => ref.watch(freightProvider).requesterRequests,
    );

final Provider<({int active, int completed, int saved})>
requesterMetricsProvider = Provider<({int active, int completed, int saved})>((
  Ref ref,
) {
  final List<FreightRequest> requests = ref
      .watch(freightProvider)
      .requesterRequests;
  final int active = requests
      .where((FreightRequest request) => request.status.isActive)
      .length;
  final int completed = requests
      .where(
        (FreightRequest request) => request.status == RequestStatus.delivered,
      )
      .length;
  final int saved = requests
      .where(
        (FreightRequest request) =>
            request.allowPooling && request.status != RequestStatus.cancelled,
      )
      .fold<int>(
        0,
        (int sum, FreightRequest request) => sum + request.priceBreakdown.saved,
      );
  return (active: active, completed: completed, saved: saved);
});

final Provider<FreightRequest?> activeDeliveryProvider =
    Provider<FreightRequest?>((Ref ref) {
      final List<FreightRequest> requests = ref
          .watch(freightProvider)
          .requesterRequests;
      for (final FreightRequest request in requests) {
        if (request.status == RequestStatus.inTransit) return request;
      }
      for (final FreightRequest request in requests) {
        if (request.status == RequestStatus.matched) return request;
      }
      return null;
    });

final Provider<List<FreightRequest>> poolingRequestsProvider =
    Provider<List<FreightRequest>>((Ref ref) {
      final state = ref.watch(freightProvider);
      return state.requests
          .where(
            (FreightRequest request) =>
                request.allowPooling &&
                request.status == RequestStatus.pooling &&
                request.requesterId != state.currentRequesterId,
          )
          .toList();
    });

final Provider<List<PorterModel>> nearbyPortersProvider =
    Provider<List<PorterModel>>((Ref ref) {
      final List<PorterModel> porters =
          ref
              .watch(freightProvider)
              .porters
              .where((PorterModel porter) => porter.isAvailable)
              .toList()
            ..sort(
              (PorterModel a, PorterModel b) =>
                  a.etaMinutes.compareTo(b.etaMinutes),
            );
      return porters;
    });

final Provider<List<AppNotification>> requesterNotificationsProvider =
    Provider<List<AppNotification>>(
      (Ref ref) =>
          ref.watch(freightProvider).notificationsFor(UserRole.requester),
    );

final Provider<int> requesterUnreadProvider = Provider<int>(
  (Ref ref) => ref.watch(freightProvider).unreadCount(UserRole.requester),
);

final ProviderFamily<FreightRequest?, String> requesterRequestByIdProvider =
    Provider.family<FreightRequest?, String>((Ref ref, String id) {
      return ref.watch(freightProvider).requestById(id);
    });
