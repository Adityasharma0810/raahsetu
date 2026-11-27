import 'user_model.dart';

enum NotificationKind {
  match,
  pooling,
  route,
  warning,
  delivery,
  earning,
  system,
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.role,
    required this.kind,
    required this.title,
    required this.message,
    required this.createdAt,
    this.isRead = false,
    this.requestId,
    this.tripId,
  });

  final String id;
  final UserRole role;
  final NotificationKind kind;
  final String title;
  final String message;
  final DateTime createdAt;
  final bool isRead;
  final String? requestId;
  final String? tripId;

  AppNotification copyWith({bool? isRead}) {
    return AppNotification(
      id: id,
      role: role,
      kind: kind,
      title: title,
      message: message,
      createdAt: createdAt,
      isRead: isRead ?? this.isRead,
      requestId: requestId,
      tripId: tripId,
    );
  }
}
