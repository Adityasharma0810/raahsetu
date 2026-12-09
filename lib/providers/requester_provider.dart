import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_location.dart';
import '../models/freight_state.dart';
import '../models/notification_model.dart';
import '../models/user_model.dart';
import '../providers/freight_provider.dart';
import 'auth_provider.dart';

/// Returns the current FreightState synchronously, or a default empty state
/// while the async provider is loading.
FreightState _freightStateSync(Ref ref) {
  return ref.watch(freightProvider).valueOrNull ?? const FreightState();
}

final requesterShipmentStatusSyncProvider = Provider.autoDispose<void>((
  Ref ref,
) {
  final profile = ref.watch(authControllerProvider).valueOrNull;
  if (profile?.role != UserRole.requester) return;

  bool disposed = false;
  bool refreshing = false;
  bool refreshErrorReported = false;

  Future<void> refreshStatuses() async {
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
            library: 'requester shipment status sync',
            context: ErrorDescription(
              'while refreshing shipment statuses in the background',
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
    unawaited(refreshStatuses());
  });
  ref.onDispose(() {
    disposed = true;
    timer.cancel();
  });
});

final Provider<UserModel> currentRequesterProvider = Provider<UserModel>((
  Ref ref,
) {
  final profile = ref.watch(authControllerProvider).valueOrNull;
  final category = UserCategory.values
      .where((item) => item.name == profile?.category)
      .firstOrNull;
  final location =
      profile?.baseLatitude != null && profile?.baseLongitude != null
      ? AppLocation.fromCoordinates(
          name: profile!.baseLocationName ?? '',
          lat: profile.baseLatitude!,
          lng: profile.baseLongitude!,
        )
      : null;
  return UserModel(
    id: profile?.id ?? '',
    name: profile?.fullName ?? '',
    businessName: profile?.businessName ?? '',
    category: category ?? UserCategory.other,
    phone: profile?.phone ?? '',
    location: location,
    initials: (profile?.fullName ?? '').isEmpty
        ? ''
        : profile!.fullName[0].toUpperCase(),
    role: UserRole.requester,
  );
});

final Provider<List<ShipmentModel>> requesterRequestsProvider =
    Provider<List<ShipmentModel>>(
      (Ref ref) => _freightStateSync(ref).myShipments,
    );

final Provider<({int active, int completed, int saved})>
requesterMetricsProvider = Provider<({int active, int completed, int saved})>((
  Ref ref,
) {
  final List<ShipmentModel> shipments = _freightStateSync(ref).myShipments;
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
    Provider<ShipmentModel?>((Ref ref) {
      final List<ShipmentModel> shipments = _freightStateSync(ref).shipments;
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
    });

final Provider<List<ShipmentModel>> poolingRequestsProvider =
    Provider<List<ShipmentModel>>((Ref ref) {
      final List<ShipmentModel> shipments = _freightStateSync(ref).shipments;
      return shipments
          .where(
            (ShipmentModel s) =>
                s.statusEnum == ShipmentStatus.proposed ||
                s.statusEnum == ShipmentStatus.pending,
          )
          .toList();
    });

final Provider<List<AppNotification>> requesterNotificationsProvider =
    Provider<List<AppNotification>>(
      (Ref ref) => _freightStateSync(ref).notificationsFor(UserRole.requester),
    );

final Provider<int> requesterUnreadProvider = Provider<int>(
  (Ref ref) => _freightStateSync(ref).unreadCount,
);

final ProviderFamily<ShipmentModel?, String> requesterRequestByIdProvider =
    Provider.family<ShipmentModel?, String>((Ref ref, String id) {
      return _freightStateSync(ref).shipmentById(id);
    });
