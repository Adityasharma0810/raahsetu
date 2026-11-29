import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../models/notification_model.dart';
import '../../models/user_model.dart';
import '../../providers/app_providers.dart';
import '../../providers/freight_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

enum _NotificationFilter {
  all('All'),
  unread('Unread');

  const _NotificationFilter(this.label);

  final String label;
}

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key, this.role, this.showBack = true});

  /// When omitted, the active demo role is used.
  final UserRole? role;

  /// Bottom-tab versions render without a back arrow.
  final bool showBack;

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  _NotificationFilter _filter = _NotificationFilter.all;

  void _open(AppNotification notification, UserRole role) {
    ref.read(freightProvider.notifier).markNotificationRead(notification.id);
    if (notification.requestId != null && role == UserRole.requester) {
      context.push('/requester/request/${notification.requestId}');
      return;
    }
    if (notification.tripId != null) {
      context.push('/porter/trips/${notification.tripId}');
      return;
    }
    if (notification.requestId != null && role == UserRole.porter) {
      context.go('/porter/find');
      return;
    }
    showInfoDialog(
      context,
      title: notification.title,
      message: notification.message,
      icon: Icons.notifications_none_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final UserRole role = widget.role ?? ref.watch(roleProvider);
    final List<AppNotification> all =
        ref.watch(freightProvider).valueOrNull?.notificationsFor(role) ??
        const <AppNotification>[];
    final int unread = all.where((AppNotification item) => !item.isRead).length;
    final List<AppNotification> visible = _filter == _NotificationFilter.unread
        ? all.where((AppNotification item) => !item.isRead).toList()
        : all;
    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: widget.showBack
          ? AppBar(
              title: Text(
                role == UserRole.porter
                    ? 'Porter notifications'
                    : 'Requester notifications',
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: unread == 0
                      ? null
                      : () {
                          ref
                              .read(freightProvider.notifier)
                              .markAllNotificationsRead(role);
                          showAppSnackBar(
                            context,
                            'All ${role == UserRole.porter ? 'porter' : 'requester'} alerts marked as read.',
                            icon: Icons.done_all_rounded,
                          );
                        },
                  child: const Text('Mark all read'),
                ),
              ],
            )
          : null,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            await simulateDelay(duration: const Duration(milliseconds: 550));
            if (!context.mounted) return;
            setState(() => _filter = _NotificationFilter.all);
            showAppSnackBar(context, 'Notifications refreshed.');
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: widget.showBack
                ? const EdgeInsets.fromLTRB(20, 4, 20, 28)
                : AppSpacing.screen,
            children: <Widget>[
              if (!widget.showBack)
                PageIntro(
                  eyebrow: role == UserRole.porter
                      ? 'Porter workspace'
                      : 'Requester workspace',
                  title: 'Notifications',
                  subtitle: unread == 0
                      ? 'You are all caught up.'
                      : '$unread unread update${unread == 1 ? '' : 's'} across your demo activity.',
                  trailing: TextButton(
                    onPressed: unread == 0
                        ? null
                        : () {
                            ref
                                .read(freightProvider.notifier)
                                .markAllNotificationsRead(role);
                            showAppSnackBar(
                              context,
                              'All alerts marked as read.',
                              icon: Icons.done_all_rounded,
                            );
                          },
                    child: const Text('Mark all'),
                  ),
                ),
              if (!widget.showBack) const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        for (final _NotificationFilter filter
                            in _NotificationFilter.values)
                          ChoiceChip(
                            label: Text(
                              filter == _NotificationFilter.all
                                  ? 'All (${all.length})'
                                  : 'Unread ($unread)',
                            ),
                            selected: _filter == filter,
                            onSelected: (_) => setState(() => _filter = filter),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  SoftChip(
                    label: role == UserRole.porter ? 'Porter' : 'Requester',
                    icon: role == UserRole.porter
                        ? Icons.local_shipping_outlined
                        : Icons.storefront_outlined,
                    dense: true,
                    foreground: AppColors.secondary,
                    background: AppColors.softBlue,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (visible.isEmpty)
                EmptyState(
                  icon: unread == 0
                      ? Icons.notifications_off_outlined
                      : Icons.mark_email_read_outlined,
                  title: unread == 0
                      ? 'No new notifications'
                      : 'Nothing in this filter',
                  message: unread == 0
                      ? 'Matching, pooling, route and payment updates will appear here as you use the demo.'
                      : 'Switch back to All to see notifications you have already read.',
                  actionLabel: _filter == _NotificationFilter.unread
                      ? 'Show all'
                      : null,
                  onAction: _filter == _NotificationFilter.unread
                      ? () => setState(() => _filter = _NotificationFilter.all)
                      : null,
                )
              else
                ...List<Widget>.generate(visible.length, (int index) {
                  final AppNotification notification = visible[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _NotificationTile(
                      notification: notification,
                      onTap: () => _open(notification, role),
                    ),
                  );
                }),
              const SizedBox(height: 8),
              if (all.isNotEmpty)
                Text(
                  'Notifications are generated locally by the demo repository. '
                  'No push service is connected.',
                  textAlign: TextAlign.center,
                  style: text.labelSmall?.copyWith(
                    color: AppColors.textMuted,
                    height: 1.5,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({required this.notification, required this.onTap});

  final AppNotification notification;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final bool unread = !notification.isRead;
    return AppCard(
      onTap: onTap,
      elevated: false,
      padding: const EdgeInsets.all(13),
      color: unread ? AppColors.softGreen.withValues(alpha: 0.5) : Colors.white,
      borderColor: unread ? const Color(0xFFD5E8DC) : AppColors.border,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          NotificationIcon(kind: notification.kind, size: 40),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        notification.title,
                        style: text.titleSmall?.copyWith(
                          fontSize: 13.5,
                          fontWeight: unread
                              ? FontWeight.w800
                              : FontWeight.w700,
                        ),
                      ),
                    ),
                    if (unread) ...<Widget>[
                      const SizedBox(width: 6),
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  notification.message,
                  style: text.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    Text(
                      relativeTime(notification.createdAt),
                      style: text.labelSmall?.copyWith(
                        fontSize: 10,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      unread ? 'Tap to open' : 'Read',
                      style: text.labelSmall?.copyWith(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: unread ? AppColors.primary : AppColors.textMuted,
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: AppColors.textMuted,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
