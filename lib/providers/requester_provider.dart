import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/freight_request_model.dart';
import '../models/notification_model.dart';
import '../models/porter_model.dart';
import '../models/user_model.dart';
import '../providers/freight_provider.dart';

final Provider<UserModel> currentRequesterProvider = Provider<UserModel>(
  (Ref ref) => ref.watch(freightProvider).currentRequester,
);

final Provider<List<FreightRequest>> requesterRequestsProvider = Provider<List<FreightRequest>>(
  (Ref ref) {
    // Map shipments from freight state to FreightRequest list
    final shipments = ref.watch(freightProvider).shipments;
    // Convert shipment models to freight requests where possible
    // For now, return empty list - screens will use API directly
    return <FreightRequest>[];
  },
);

final Provider<({int active, int completed, int saved})>
requesterMetricsProvider = Provider<({int active, int completed, int saved})>((Ref ref) {
  // Metrics now come from API data
  return (active: 0, completed: 0, saved: 0);
});

final Provider<FreightRequest?> activeDeliveryProvider = Provider<FreightRequest?>(
  (Ref ref) {
    // Check active shipments
    final shipments = ref.watch(freightProvider).shipments;
    for (final shipment in shipments) {
      if (shipment.status == ShipmentStatus.inTransit) {
        // Convert to FreightRequest if possible
        return FreightRequest(
          id: shipment.id,
          cargoName: shipment.goodsType,
          quantity: shipment.quantityKg,
          // ... other fields
        );
      }
    }
    for (final shipment in shipments) {
      if (shipment.status == ShipmentStatus.matched) {
        return FreightRequest(
          id: shipment.id,
          cargoName: shipment.goodsType,
        );
      }
    }
    return null;
  });

final Provider<List<FreightRequest>> poolingRequestsProvider = Provider<List<FreightRequest>>(
  (Ref ref) {
    final shipments = ref.watch(freightProvider).shipments;
    return <FreightRequest>[];
  });

final Provider<List<PorterModel>> nearbyPortersProvider = Provider<List<PorterModel>>(
  (Ref ref) {
    // Porters now come from auth state / API
    return <PorterModel>[];
  });

final Provider<List<AppNotification>> requesterNotificationsProvider =
    Provider<List<AppNotification>>(
      (Ref ref) => ref.watch(freightProvider).notificationsFor(UserRole.requester),
    );

final Provider<int> requesterUnreadProvider = Provider<int>(
  (Ref ref) => ref.watch(freightProvider).unreadCount(UserRole.requester),
);

final ProviderFamily<FreightRequest?, String> requesterRequestByIdProvider =
    Provider.family<FreightRequest?, String>((Ref ref, String id) {
      // Look up from shipments
      final shipment = ref.watch(freightProvider).shipmentById(id);
      return shipment; // Will need conversion
    });