import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../l10n/l10n.dart';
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
    final l10n = context.l10n;

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            try {
              await ref.read(freightProvider.notifier).refresh();
              if (context.mounted) {
                showAppSnackBar(context, l10n.porterHome_dashboardRefreshed);
              }
            } catch (error) {
              if (context.mounted) {
                showAppSnackBar(
                  context,
                  l10n.porterHome_refreshFailed('$error'),
                );
              }
            }
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[
              if (freight.hasError) ...<Widget>[
                InfoBanner(
                  title: l10n.porterHome_liveDataUnavailable,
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
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Text(
                              l10n.porterHome_helloPorter,
                              style: text.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                            SoftChip(
                              label: l10n.porterHome_rolePorter,
                              dense: true,
                              icon: Icons.directions_car_outlined,
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.porterHome_readyForTrips,
                          style: text.headlineSmall?.copyWith(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.porterHome_notifications,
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
                      label: l10n.porterHome_earningsToday,
                      value: formatRupees(metrics.todayEarnings),
                      icon: Icons.monetization_on_outlined,
                      accent: AppColors.success,
                      background: AppColors.successLight,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: l10n.porterHome_completedTrips,
                      value: '${metrics.completedTrips}',
                      icon: Icons.check_circle_outline_rounded,
                      accent: AppColors.success,
                      background: AppColors.successLight,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: l10n.porterHome_utilisation,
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
                title: l10n.porterHome_upcomingTrips,
                subtitle: l10n.porterHome_upcomingTripsSubtitle,
                actionLabel: upcomingTrips.isNotEmpty
                    ? l10n.porterHome_viewAll
                    : null,
              ),
              const SizedBox(height: 10),
              upcomingTrips.isEmpty
                  ? EmptyState(
                      icon: Icons.schedule_outlined,
                      title: l10n.porterHome_noUpcomingTrips,
                      message: l10n.porterHome_noUpcomingTripsMessage,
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
              SectionHeader(
                title: l10n.porterHome_availableLoads,
                subtitle: l10n.porterHome_availableLoadsSubtitle,
              ),
              const SizedBox(height: 10),
              availableLoads.isEmpty
                  ? EmptyState(
                      icon: Icons.inbox_outlined,
                      title: l10n.porterHome_noAvailableLoads,
                      message: l10n.porterHome_noAvailableLoadsMessage,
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
              InfoBanner(
                message: l10n.porterHome_liveDataMessage,
                tone: BannerTone.neutral,
                title: l10n.porterHome_liveDataTitle,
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
    final l10n = context.l10n;
    final bool confirmed = await showConfirmDialog(
      context,
      title: l10n.porterHome_acceptShipment,
      message: l10n.porterHome_acceptShipmentMessage(
        load.goodsType,
        load.pickupLocation,
        load.destination,
      ),
      confirmLabel: l10n.porterHome_accept,
      icon: Icons.check_circle,
    );
    if (!confirmed || !context.mounted) return;

    try {
      final tripId = await ref.read(freightProvider.notifier).acceptOpportunity(load.id);
      if (!context.mounted) return;
      showAppSnackBar(context, l10n.porterHome_shipmentAccepted);
      context.push('/porter/trips/$tripId');
    } catch (error) {
      if (context.mounted) {
        showAppSnackBar(
          context,
          l10n.porterHome_acceptShipmentFailed('$error'),
        );
      }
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
    final l10n = context.l10n;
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
                          l10n.porterHome_completedCount(completedTrips),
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
                l10n.porterHome_yourJourneyToday,
                style: text.headlineMedium?.copyWith(
                  color: AppColors.primary,
                  fontSize: 24,
                  height: 1.14,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                l10n.porterHome_earnByMovingLoads,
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
                  label: Text(l10n.porterHome_startNewTrip),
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
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(l10n.porterHome_viewAllTrips),
                      const SizedBox(width: 4),
                      const Icon(Icons.arrow_forward_rounded, size: 14),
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
    final l10n = context.l10n;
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
                  l10n.porterHome_tripStatus(trip.status),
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
    final l10n = context.l10n;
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
                      l10n.porterHome_loadSummary(
                        load.goodsType,
                        load.quantityKg.round(),
                      ),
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
                  child: Text(l10n.porterHome_accept),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () {},
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 42),
                  ),
                  child: Text(l10n.porterHome_details),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
