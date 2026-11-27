import '../../models/notification_model.dart';
import '../../models/user_model.dart';

abstract final class MockNotifications {
  static final DateTime _now = DateTime.now();

  static AppNotification _n({
    required String id,
    required UserRole role,
    required NotificationKind kind,
    required String title,
    required String message,
    required int minutesAgo,
    bool read = false,
    String? requestId,
    String? tripId,
  }) {
    return AppNotification(
      id: id,
      role: role,
      kind: kind,
      title: title,
      message: message,
      createdAt: _now.subtract(Duration(minutes: minutesAgo)),
      isRead: read,
      requestId: requestId,
      tripId: tripId,
    );
  }

  static final List<AppNotification> all = <AppNotification>[
    _n(
      id: 'N-R-01',
      role: UserRole.requester,
      kind: NotificationKind.match,
      title: 'Your request has been matched',
      message: 'Imran Pasha accepted FR-2407 and is on the way to your pickup point.',
      minutesAgo: 18,
      requestId: 'FR-2407',
    ),
    _n(
      id: 'N-R-02',
      role: UserRole.requester,
      kind: NotificationKind.pooling,
      title: 'Another business joined your shared trip',
      message:
          'FR-2413 now has 2 partners. Your pooling discount is locked at 15%.',
      minutesAgo: 52,
      requestId: 'FR-2413',
    ),
    _n(
      id: 'N-R-03',
      role: UserRole.requester,
      kind: NotificationKind.delivery,
      title: 'Your delivery is approaching',
      message: 'FR-2407 is 11 km away. Estimated arrival at Bengaluru APMC is in 25 minutes.',
      minutesAgo: 95,
      requestId: 'FR-2407',
    ),
    _n(
      id: 'N-R-04',
      role: UserRole.requester,
      kind: NotificationKind.route,
      title: 'Price updated for a pooled request',
      message: 'A nearby consignment joined your corridor. FR-2413 is now ₹792 cheaper than a dedicated trip.',
      minutesAgo: 180,
      read: true,
      requestId: 'FR-2413',
    ),
    _n(
      id: 'N-R-05',
      role: UserRole.requester,
      kind: NotificationKind.delivery,
      title: 'Delivery completed',
      message: 'FR-2419 was delivered by Mohan Gowda. Your proof-of-delivery receipt is ready.',
      minutesAgo: 1440 * 4,
      read: true,
      requestId: 'FR-2419',
    ),
    _n(
      id: 'N-R-06',
      role: UserRole.requester,
      kind: NotificationKind.match,
      title: 'Transporter assigned',
      message:
          'Imran Pasha • KA 05 TM 9134 will handle your cotton bale shipment.',
      minutesAgo: 300,
      read: true,
      requestId: 'FR-2407',
    ),
    _n(
      id: 'N-R-07',
      role: UserRole.requester,
      kind: NotificationKind.pooling,
      title: 'Pooling suggestion near you',
      message: 'A Hoskote FPO load is travelling on your Doddaballapur corridor. Save up to 18%.',
      minutesAgo: 480,
      requestId: 'FR-2402',
    ),
    _n(
      id: 'N-R-08',
      role: UserRole.requester,
      kind: NotificationKind.system,
      title: 'Welcome to RaahSetu',
      message: 'Post your first freight request to see live demo pricing and pooled options.',
      minutesAgo: 2880,
      read: true,
    ),
    _n(
      id: 'N-P-01',
      role: UserRole.porter,
      kind: NotificationKind.match,
      title: 'New load on your route',
      message: 'A 600 kg FMCG consignment from Tumakuru to Hoskote fits your next journey.',
      minutesAgo: 12,
      requestId: 'FR-2405',
    ),
    _n(
      id: 'N-P-02',
      role: UserRole.porter,
      kind: NotificationKind.earning,
      title: 'Return cargo opportunity found',
      message:
          '3 return loads near Hoskote could add up to ₹5,450 to your tour.',
      minutesAgo: 35,
    ),
    _n(
      id: 'N-P-03',
      role: UserRole.porter,
      kind: NotificationKind.warning,
      title: 'Road blockage detected on NH-75',
      message: 'A simulated closure near Devanahalli may affect TR-3103. Open route control to review.',
      minutesAgo: 70,
      tripId: 'TR-3103',
    ),
    _n(
      id: 'N-P-04',
      role: UserRole.porter,
      kind: NotificationKind.route,
      title: 'Route optimisation completed',
      message:
          'QCG-DPD found a feasible 3-load plan with 74% weight utilisation.',
      minutesAgo: 150,
      read: true,
    ),
    _n(
      id: 'N-P-05',
      role: UserRole.porter,
      kind: NotificationKind.warning,
      title: 'Driver deviation warning resolved',
      message:
          'The simulated truck rejoined the planned route. ETA impact cleared.',
      minutesAgo: 240,
      read: true,
    ),
    _n(
      id: 'N-P-06',
      role: UserRole.porter,
      kind: NotificationKind.delivery,
      title: 'Delivery deadline approaching',
      message: 'FR-2415 must reach Tumakuru by 6:00 PM tomorrow. Current plan is on time.',
      minutesAgo: 320,
      requestId: 'FR-2415',
    ),
    _n(
      id: 'N-P-07',
      role: UserRole.porter,
      kind: NotificationKind.match,
      title: 'New trip assignment',
      message:
          'TR-3103 has been added to your upcoming trips for tomorrow morning.',
      minutesAgo: 1440,
      read: true,
      tripId: 'TR-3103',
    ),
    _n(
      id: 'N-P-08',
      role: UserRole.porter,
      kind: NotificationKind.earning,
      title: 'Weekly earnings summary ready',
      message: 'You completed 6 trips this week. Open Earnings for the illustrative breakdown.',
      minutesAgo: 1440 * 2,
      read: true,
    ),
  ];
}
