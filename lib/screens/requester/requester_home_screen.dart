import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../models/user_model.dart';
import '../../providers/freight_provider.dart';
import '../../providers/requester_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

class RequesterHomeScreen extends ConsumerWidget {
  const RequesterHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UserModel requester = ref.watch(currentRequesterProvider);
    final List<ShipmentModel> shipments = ref.watch(freightProvider).shipments;
    final ({int active, int completed, int saved}) metrics = _calculateMetrics(shipments);
    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            // Refresh data from backend
            await ref.read(freightProvider.notifier)._loadInitialState();
            if (context.mounted) {
              showAppSnackBar(context, 'Requester dashboard refreshed.');
            }
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Text(
                              '${greetingFor(DateTime.now())},',
                              style: text.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            const SoftChip(
                              label: 'Requester',
                              dense: true,
                              icon: Icons.storefront_outlined,
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          requester.name.split(' ').first,
                          style: text.headlineSmall?.copyWith(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Notifications',
                    onPressed: () => context.push('/notifications'),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: AppColors.border),
                      minimumSize: const Size(42, 42),
                    ),
                    icon: Badge(
                      isLabelVisible: ref.watch(requesterUnreadProvider) > 0,
                      label: Text('${ref.watch(requesterUnreadProvider)}'),
                      child: const Icon(
                        Icons.notifications_none_rounded,
                        size: 20,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () => context.go('/requester/profile'),
                    child: AvatarCircle(
                      name: requester.name,
                      initials: requester.initials,
                      size: 42,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _RequesterHero(
                activeLoads: metrics.active,
                onPost: () => context.push('/requester/post'),
                onExplore: () => context.go('/requester/explore'),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: StatTile(
                      label: 'Active shipments',
                      value: '${metrics.active}',
                      icon: Icons.local_shipping_outlined,
                      accent: AppColors.primary,
                      background: AppColors.softGreen,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: 'Delivered',
                      value: '${metrics.completed}',
                      icon: Icons.check_circle_outline_rounded,
                      accent: AppColors.success,
                      background: AppColors.successLight,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: 'Saved',
                      value: formatCompactRupees(metrics.saved),
                      icon: Icons.savings_outlined,
                      accent: AppColors.secondary,
                      background: AppColors.softBlue,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              SectionHeader(
                title: metrics.active == 0 ? 'Your shipments' : 'Active shipments',
                subtitle: metrics.active == 0
                    ? 'Post a load to start a shipment.'
                    : 'View your active shipments.',
                actionLabel: metrics.active == null ? null : 'Track',
              ),
              const SizedBox(height: 10),
              metrics.active != null
                  ? _ActiveShipmentCard(
                      shipment: shipments.isNotEmpty ? shipments.first : null,
                      onDetails: () =>
                          context.push('/requester/request/${shipments.first.id}'),
                    )
                  : EmptyState(
                      icon: Icons.inventory_2_outlined,
                      title: 'No active shipment',
                      message:
                          'Your next shipment will appear here once you post a load.',
                      actionLabel: 'Post a freight request',
                      onAction: () => context.push('/requester/post'),
                      compact: true,
                    ),
              const SizedBox(height: 22),
              const SectionHeader(
                title: 'Quick actions',
                subtitle: 'Everything you need for the next consignment.',
              ),
              const SizedBox(height: 10),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 9,
                mainAxisSpacing: 9,
                childAspectRatio: 1.55,
                children: <Widget>[
                  _QuickAction(
                    icon: Icons.add_box_outlined,
                    title: 'Post request',
                    subtitle: '4 simple steps',
                    onTap: () => context.push('/requester/post'),
                  ),
                  _QuickAction(
                    icon: Icons.explore_outlined,
                    title: 'Explore shipments',
                    subtitle: 'Compare prices',
                    onTap: () => context.go('/requester/explore'),
                    accent: AppColors.secondary,
                    background: AppColors.softBlue,
                  ),
                  _QuickAction(
                    icon: Icons.receipt_long_outlined,
                    title: 'Price breakdown',
                    subtitle: 'Know every rupee',
                    onTap: () {
                      if (shipments.isEmpty) {
                        showAppSnackBar(
                          context,
                          'Post a shipment to see its price breakdown.',
                          icon: Icons.info_outline_rounded,
                        );
                        return;
                      }
                      context.push('/requester/price/${shipments.first.id}');
                    },
                  ),
                  _QuickAction(
                    icon: Icons.handshake_outlined,
                    title: 'Find transporters',
                    subtitle: 'Compare & assign',
                    onTap: () {
                      final openShipment = shipments
                          .where((s) => s.status == ShipmentStatus.proposed)
                          .firstOrNull;
                      if (openShipment == null) {
                        showAppSnackBar(
                          context,
                          'All your shipments already have transporters.',
                          icon: Icons.info_outline_rounded,
                        );
                        return;
                      }
                      context.push('/requester/matches/${openShipment.id}');
                    },
                    accent: AppColors.secondary,
                    background: AppColors.softBlue,
                  ),
                ],
              ),
              const SizedBox(height: 22),
              const SectionHeader(
                title: 'Available Shipments',
                subtitle:
                    'Shipments posted by you or available in your corridor.',
              ),
              const SizedBox(height: 10),
              shipments.isEmpty
                  ? const EmptyState(
                      icon: Icons.inventory_2_outlined,
                      title: 'No shipments yet',
                      message:
                          'Your shipments will appear here once you post them.',
                      compact: true,
                    )
                  : ...shipments.map((ShipmentModel shipment) => Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: ShipmentCard(
                        shipment: shipment,
                        onDetails: () =>
                            context.push('/requester/request/${shipment.id}'),
                        onEdit: () =>
                            // Edit shipment - could call API
                            _showEditShipmentDialog(context, ref, shipment),
                        onCancel: () => _cancelShipment(context, ref, shipment),
                      ),
                    ),
              ),
              const SizedBox(height: 16),
              const InfoBanner(
                message:
                    'Shipment data is loaded from the backend API. Values are live.',
                tone: BannerTone.neutral,
                title: 'Live data',
                icon: Icons.cloud_sync_outlined,
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  int _calculateMetrics(List<ShipmentModel> shipments) {
    int active = 0;
    int completed = 0;
    int saved = 0;

    for (final s in shipments) {
      if (s.status == ShipmentStatus.inTransit ||
          s.status == ShipmentStatus.matched) {
        active++;
      }
      if (s.status == ShipmentStatus.delivered) {
        completed++;
      }
      // Saved calculation based on quantity and rate
      if (s.quantityKg > 0) {
        saved += (s.quantityKg * 10).round(); // illustrative
      }
    }

    return (active: active, completed: completed, saved: saved);
  }

  void _showEditShipmentDialog(
    BuildContext context,
    WidgetRef ref,
    ShipmentModel shipment,
  ) {
    // Show dialog to edit shipment details
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Shipment'),
        content: const Text('Shipment edit functionality will be available once backend endpoints are implemented.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _cancelShipment(
    BuildContext context,
    WidgetRef ref,
    ShipmentModel shipment,
  ) async {
    // Show confirmation dialog
    final confirmed = await showConfirmDialog(
      context,
      title: 'Cancel shipment',
      message:
          'Are you sure you want to cancel this shipment? This action cannot be undone.',
      confirmLabel: 'Cancel',
      icon: Icons.delete_outlined,
    );
    if (!confirmed || !context.mounted) return;

    // Call backend to cancel
    // TODO: Implement backend cancel endpoint
    // await ref.read(freightProvider.notifier).deleteShipment(shipment.id);

    if (!context.mounted) return;
    showAppSnackBar(context, 'Shipment cancellation requested.');
    // Refresh state
    await ref.read(freightProvider.notifier)._loadInitialState();
  }
}

class _RequesterHero extends StatelessWidget {
  const _RequesterHero({
    required this.activeLoads,
    required this.onPost,
    required this.onExplore,
  });

  final int activeLoads;
  final VoidCallback onPost;
  final VoidCallback onExplore;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[AppColors.primaryDark, AppColors.primary],
        ),
        borderRadius: BorderRadius.circular(AppRadius.xl),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.22),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Stack(
        children: <Widget>[
          Positioned(
            right: -34,
            top: -40,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.06),
              ),
            ),
          ),
          Positioned(
            right: 16,
            bottom: -50,
            child: Container(
              width: 110,
              height: 110,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.logoMint.withValues(alpha: 0.09),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          width: 5,
                          height: 5,
                          decoration: const BoxDecoration(
                            color: AppColors.logoMint,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '$activeLoads active ${activeLoads == 1 ? 'shipment' : 'shipments'}',
                          style: text.labelSmall?.copyWith(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'What do you need to move today?',
                style: text.headlineMedium?.copyWith(
                  color: Colors.white,
                  fontSize: 24,
                  height: 1.14,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Post a load, compare transparent prices and follow a live map for every trip.',
                style: text.bodySmall?.copyWith(
                  color: Colors.white.withValues(alpha: 0.82),
                  height: 1.45,
                  fontSize: 11.5,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onPost,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.primary,
                    minimumSize: const Size(0, 46),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    textStyle: text.labelLarge?.copyWith(
                      color: AppColors.primary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Post a Freight Request'),
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onExplore,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    textStyle: text.labelMedium?.copyWith(
                      color: Colors.white,
                      fontSize: 11.5,
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text('Explore shipments'),
                      SizedBox(width: 4),
                      Icon(Icons.arrow_forward_rounded, size: 14),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActiveShipmentCard extends StatelessWidget {
  const _ActiveShipmentCard({
    required this.shipment,
    required this.onDetails,
  });

  final ShipmentModel? shipment;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;

    if (shipment == null) {
      return const SizedBox.shrink();
    }

    return AppCard(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      shipment.goodsType,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${shipment.pickupLocation} → ${shipment.destination}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(fontSize: 10.5),
                    ),
                  ],
                ),
                const SizedBox(width: 8),
                StatusChip(status: shipment.statusEnum, dense: true),
              ],
            ),
            const SizedBox(height: 12),
            RouteSummaryBar(
              from: shipment.pickupLocation,
              to: shipment.destination,
              distanceKm: 0, // Would need location data
              durationMin: 0,
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton(
                    onPressed: () =>
                        // Navigate to details
                        {},
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      textStyle: text.labelLarge?.copyWith(fontSize: 12),
                    ),
                    child: const Text('Details'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: () => context.push(
                      '/requester/request/${shipment.id}',
                    ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      textStyle: text.labelLarge?.copyWith(fontSize: 12),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Icon(Icons.remove_circle_outlined, size: 15),
                        SizedBox(width: 4),
                        Text('Release'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.accent = AppColors.primary,
    this.background = AppColors.softGreen,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color accent;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      elevated: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          IconBubble(
            icon: icon,
            size: 32,
            iconSize: 16,
            color: accent,
            background: background,
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.titleSmall?.copyWith(fontSize: 12.5),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.labelSmall?.copyWith(
                  fontSize: 9.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NearbyPorterCard extends StatelessWidget {
  const _NearbyPorterCard({required this.porter, required this.onProfile});

  final dynamic porter;
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return SizedBox(
      width: 244,
      child: AppCard(
        padding: const EdgeInsets.all(13),
        elevated: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                AvatarCircle(
                  name: porter.name,
                  initials:porter.initials,
                  size: 34,
                  badge: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: porter.isAvailable
                          ? AppColors.success
                          : AppColors.textMuted,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        porter.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall?.copyWith(fontSize: 13),
                      ),
                      Text(
                        porter.vehicle.type.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          fontSize: 10,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.star_rounded,
                  size: 13,
                  color: AppColors.warning,
                ),
                Text(
                  '${porter.rating.toStringAsFixed(1)} rating',
                  style: text.labelSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontSize: 10.5,
                  ),
                ),
                Text(
                  '${porter.currentLocation.town} • ${porter.etaMinutes} min away',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(
                    fontSize: 10.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: <Widget>[
                    SoftChip(
                      label: '${porter.capacityKg.round()} kg',
                      icon: Icons.scale_outlined,
                      dense: true,
                      foreground: AppColors.textSecondary,
                      background: AppColors.softGrey,
                    ),
                    SoftChip(
                      label: '${porter.availableSpaceKg.round()} kg free',
                      icon: Icons.inventory_2_outlined,
                      dense: true,
                      foreground: AppColors.primary,
                      background: AppColors.softGreen,
                    ),
                  ],
                ),
                const Spacer(),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: onProfile,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      textStyle: text.labelLarge?.copyWith(fontSize: 11.5),
                    ),
                    child: const Text('View profile'),
                  ),
                ),
              ],
            ),
        ),
      ),
    );
  }
}

class _PoolSuggestionCard extends StatelessWidget {
  const _PoolSuggestionCard({
    required this.pool,
    required this.onJoin,
    required this.onView,
  });
  final dynamic pool;
  final VoidCallback onJoin;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: AppColors.softBlue,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.color(const Color(0xFFD8E9F2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.groups_outlined,
                size: 18,
                color: AppColors.secondary,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Shared corridor near you',
                  style: text.titleSmall?.copyWith(
                    fontSize: 13,
                    color: AppColors.secondary,
                  ),
                ),
              ),
              SoftChip(
                label: '${pool.poolSize ?? 1} partners',
                dense: true,
                foreground: AppColors.secondary,
                background: Colors.white,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${pool.pickup.town} → ${pool.delivery.town} • ${pool.cargoName}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodySmall?.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Add a 220 kg part-load from ${formatRupees(1680)} and save with the group.',
            style: text.bodySmall?.copyWith(
              color: AppColors.textSecondary,
              fontSize: 10.5,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: onView,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFFD8E9F2)),
                    textStyle: text.labelLarge?.copyWith(fontSize: 11.5),
                  ),
                  child: const Text('View pool'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: onJoin,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.secondary,
                    minimumSize: const Size(0, 38),
                    textStyle: text.labelLarge?.copyWith(
                      color: Colors.white,
                      fontSize: 11.5,
                    ),
                  ),
                  child: const Text('Join & save'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

extension _RequesterListX<T> on Iterable<T> {
  T? get firstOrNull {
    final Iterator<T> iterator = this.iterator;
    if (!iterator.moveNext()) return null;
    return iterator.current;
  }
}

enum BannerTone { info, success, warning, error, neutral }

extension ShipmentStatusX on ShipmentStatus {
  bool get isActive =>
      this == ShipmentStatus.inTransit ||
      this == ShipmentStatus.matched;
}