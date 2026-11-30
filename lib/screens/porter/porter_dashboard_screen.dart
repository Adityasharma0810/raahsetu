import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../models/freight_state.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

class PorterDashboardScreen extends ConsumerWidget {
  const PorterDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<ShipmentModel> availableLoads =
        ref.watch(porterAvailableLoadsProvider);
    final freight = ref.watch(freightProvider);
    final List<TripModel> upcomingTrips =
        ref.watch(porterUpcomingTripsProvider);
    final ({
      double todayEarnings,
      int completedTrips,
      int utilisation,
    }) metrics = ref.watch(porterMetricsProvider);
    final int unread = ref.watch(porterUnreadProvider);
    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            try {
              await ref.read(freightProvider.notifier).refresh();
              if (context.mounted) showAppSnackBar(context, 'Dashboard refreshed.');
            } catch (error) {
              if (context.mounted) showAppSnackBar(context, 'Refresh failed: $error');
            }
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[
              if (freight.hasError) ...<Widget>[
                InfoBanner(
                  title: 'Live data unavailable',
                  message: '${freight.error}',
                  tone: BannerTone.error,
                  icon: Icons.cloud_off_outlined,
                ),
                const SizedBox(height: 12),
              ],
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Text(
                              'Hello, Porter',
                              style: text.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            const SoftChip(
                              label: 'Porter',
                              dense: true,
                              icon: Icons.directions_car_outlined,
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Ready for trips',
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
                      isLabelVisible: unread > 0,
                      label: Text('$unread'),
                      child: const Icon(
                        Icons.notifications_none_rounded,
                        size: 20,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () => context.go('/porter/profile'),
                    child: const AvatarCircle(
                      name: 'Porter',
                      initials: 'P',
                      size: 42,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _PorterHero(
                todayEarnings: metrics.todayEarnings,
                completedTrips: metrics.completedTrips,
                utilisation: metrics.utilisation,
                onNewTrip: () => context.push('/porter/journey-setup'),
                onViewAllTrips: () => context.go('/porter/trips'),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: StatTile(
                      label: 'Earnings today',
                      value: formatRupees(metrics.todayEarnings),
                      icon: Icons.monetization_on_outlined,
                      accent: AppColors.success,
                      background: AppColors.successLight,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: 'Completed trips',
                      value: '${metrics.completedTrips}',
                      icon: Icons.check_circle_outline_rounded,
                      accent: AppColors.success,
                      background: AppColors.successLight,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: 'Utilisation',
                      value: '${metrics.utilisation}%',
                      icon: Icons.widgets_outlined,
                      accent: AppColors.secondary,
                      background: AppColors.softBlue,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              SectionHeader(
                title: 'Upcoming trips',
                subtitle: 'Trips assigned and in progress.',
                actionLabel: upcomingTrips.isNotEmpty ? 'View all' : null,
              ),
              const SizedBox(height: 10),
              upcomingTrips.isEmpty
                  ? const EmptyState(
                      icon: Icons.schedule_outlined,
                      title: 'No upcoming trips',
                      message:
                          'Trips will appear here once you accept assignments.',
                      compact: true,
                    )
                  : Column(
                      children: upcomingTrips
                          .map(
                            (TripModel trip) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _TripSummaryCard(
                                trip: trip,
                                onTap: () =>
                                    context.push('/porter/trips/${trip.id}'),
                              ),
                            ),
                          )
                          .toList(),
                    ),
              const SizedBox(height: 22),
              const SectionHeader(
                title: 'Available loads',
                subtitle:
                    'Shipments posted by requesters looking for porters.',
              ),
              const SizedBox(height: 10),
              availableLoads.isEmpty
                  ? const EmptyState(
                      icon: Icons.inbox_outlined,
                      title: 'No available loads',
                      message: 'Loads matching your route will appear here.',
                      compact: true,
                    )
                  : Column(
                      children: availableLoads
                          .map(
                            (ShipmentModel load) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _AvailableLoadCard(
                                load: load,
                                onAccept: () =>
                                    _acceptLoad(context, ref, load),
                              ),
                            ),
                          )
                          .toList(),
                    ),
              const SizedBox(height: 16),
              const InfoBanner(
                message:
                    'Load and trip data is loaded from the backend API. '
                    'Values are live.',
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

  Future<void> _acceptLoad(
    BuildContext context,
    WidgetRef ref,
    ShipmentModel load,
  ) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Accept shipment',
      message:
          'Accept this shipment: ${load.goodsType} from '
          '${load.pickupLocation} to ${load.destination}?',
      confirmLabel: 'Accept',
      icon: Icons.check_circle,
    );
    if (!confirmed || !context.mounted) return;

    try {
      final tripId = await ref.read(freightProvider.notifier).acceptOpportunity(load.id);
      if (!context.mounted) return;
      showAppSnackBar(context, 'Shipment accepted.');
      context.push('/porter/trips/$tripId');
    } catch (error) {
      if (context.mounted) showAppSnackBar(context, 'Could not accept shipment: $error');
    }
  }
}

class _PorterHero extends StatelessWidget {
  const _PorterHero({
    required this.todayEarnings,
    required this.completedTrips,
    required this.utilisation,
    required this.onNewTrip,
    required this.onViewAllTrips,
  });

  final double todayEarnings;
  final int completedTrips;
  final int utilisation;
  final VoidCallback onNewTrip;
  final VoidCallback onViewAllTrips;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFFE4F2E8), AppColors.primary],
        ),
        borderRadius: BorderRadius.circular(AppRadius.xl),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.18),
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
                          '$completedTrips completed',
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
                'Your journey today',
                style: text.headlineMedium?.copyWith(
                  color: AppColors.primary,
                  fontSize: 24,
                  height: 1.14,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Earn by moving loads along your route.',
                style: text.bodySmall?.copyWith(
                  color: AppColors.primary.withValues(alpha: 0.82),
                  height: 1.45,
                  fontSize: 11.5,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: onNewTrip,
                  style: OutlinedButton.styleFrom(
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
                  label: const Text('Start New Trip'),
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onViewAllTrips,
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
                      Text('View all trips'),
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

class _TripSummaryCard extends StatelessWidget {
  const _TripSummaryCard({required this.trip, required this.onTap});

  final TripModel trip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return AppCard(
      onTap: onTap,
      elevated: false,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  trip.id,
                  style: text.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  'Status: ${trip.status}',
                  style: text.bodySmall
                      ?.copyWith(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            color: AppColors.textMuted,
          ),
        ],
      ),
    );
  }
}

class _AvailableLoadCard extends StatelessWidget {
  const _AvailableLoadCard({required this.load, required this.onAccept});

  final ShipmentModel load;
  final VoidCallback onAccept;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(15),
      elevated: false,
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
                      'Load: ${load.goodsType} (${load.quantityKg.round()} kg)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${load.pickupLocation} \u2192 ${load.destination}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SoftChip(
                label: load.status ?? 'pending',
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton(
                  onPressed: onAccept,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    textStyle: text.labelLarge?.copyWith(fontSize: 12),
                  ),
                  child: const Text('Accept'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () {},
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 42),
                  ),
                  child: const Text('Details'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
