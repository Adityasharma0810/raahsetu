import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/locations.dart';
import '../models/app_location.dart';
import '../models/freight_state.dart';
import '../models/notification_model.dart';
import '../models/user_model.dart';
import '../providers/freight_provider.dart';

/// Returns the current FreightState synchronously, or a default empty state
/// while the async provider is loading.
FreightState _freightStateSync(Ref ref) {
  return ref.watch(freightProvider).valueOrNull ?? const FreightState();
}

/// A placeholder UserModel returned when no authenticated user data is
/// available from the API yet.
UserModel _placeholderUser(String? id) => UserModel(
      id: id ?? 'guest',
      name: 'User',
      businessName: '',
      category: UserCategory.other,
      phone: '',
      location: Locations.bengaluru,
      initials: 'U',
    );

final Provider<UserModel> currentRequesterProvider = Provider<UserModel>(
  (Ref ref) {
    final FreightState state = _freightStateSync(ref);
    if (state.currentRequesterId != null) {
      final UserModel? found = state.userById(state.currentRequesterId!);
      if (found != null) return found;
    }
    return _placeholderUser(state.currentRequesterId);
  },
);

final Provider<List<ShipmentModel>> requesterRequestsProvider =
    Provider<List<ShipmentModel>>(
  (Ref ref) => _freightStateSync(ref).myShipments,
);

final Provider<({int active, int completed, int saved})>
    requesterMetricsProvider =
    Provider<({int active, int completed, int saved})>((Ref ref) {
  final List<ShipmentModel> shipments =
      _freightStateSync(ref).myShipments;
  int active = 0;
  int completed = 0;
  int saved = 0;
  for (final ShipmentModel s in shipments) {
    if (s.statusEnum == ShipmentStatus.in_transit ||
        s.statusEnum == ShipmentStatus.booked) {
      active++;
    }
    if (s.statusEnum == ShipmentStatus.delivered) {
      completed++;
    }
    if (s.quantityKg > 0) {
      saved += (s.quantityKg * 10).round();
    }
  }
  return (active: active, completed: completed, saved: saved);
});

final Provider<ShipmentModel?> activeDeliveryProvider =
    Provider<ShipmentModel?>(
  (Ref ref) {
    final List<ShipmentModel> shipments =
        _freightStateSync(ref).shipments;
    for (final ShipmentModel shipment in shipments) {
      if (shipment.statusEnum == ShipmentStatus.in_transit) {
        return shipment;
      }
    }
    for (final ShipmentModel shipment in shipments) {
      if (shipment.statusEnum == ShipmentStatus.booked) {
        return shipment;
      }
    }
    return null;
  },
);

final Provider<List<ShipmentModel>> poolingRequestsProvider =
    Provider<List<ShipmentModel>>(
  (Ref ref) {
    final List<ShipmentModel> shipments =
        _freightStateSync(ref).shipments;
    return shipments
        .where((ShipmentModel s) =>
            s.statusEnum == ShipmentStatus.proposed ||
            s.statusEnum == ShipmentStatus.pending)
        .toList();
  },
);

final Provider<List<AppNotification>> requesterNotificationsProvider =
    Provider<List<AppNotification>>(
  (Ref ref) =>
      _freightStateSync(ref).notificationsFor(UserRole.requester),
);

final Provider<int> requesterUnreadProvider = Provider<int>(
  (Ref ref) => _freightStateSync(ref).unreadCount,
);

final ProviderFamily<ShipmentModel?, String> requesterRequestByIdProvider =
    Provider.family<ShipmentModel?, String>((Ref ref, String id) {
  return _freightStateSync(ref).shipmentById(id);
});
