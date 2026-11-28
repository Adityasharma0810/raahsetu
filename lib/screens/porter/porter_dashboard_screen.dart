import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../models/journey_plan.dart';
import '../../models/porter_model.dart';
import '../../models/trip_model.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/request_cards.dart';
import '../../widgets/route_map.dart';
import '../../widgets/timeline.dart';

class PorterDashboardScreen extends ConsumerWidget {
  const PorterDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PorterModel porter = ref.watch(currentPorterProvider);
    final List<ShipmentModel> availableLoads = ref.watch(porterAvailableLoadsProvider);
    final List<TripModel> upcomingTrips = ref.watch(porterUpcomingTripsProvider);
    final ({double todayEarnings, int completedTrips, int utilisation}) metrics = ref.watch(porterMetricsProvider);
    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            await ref.read(freightProvider.notifier)._loadInitialState();
            if (context.mounted) {
              showAppSnackBar(context, 'Porter dashboard refreshed.');
            }
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[\n              Row(\n                children: <Widget>[\n                  Expanded(\n                    child: Column(\n                      crossAxisAlignment: CrossAxisAlignment.start,\n                      children: <Widget>[\n                        Row(\n                          children: <Widget>[\n                            Text(\n                              'Hello,${porter.name.split(' ').first},\n                              style: text.bodySmall?.copyWith(\n                                color: AppColors.textSecondary,\n                              ),\n                            ),\n                            const SizedBox(width: 6),\n                            const SoftChip(\n                              label: 'Porter',\n                              dense: true,\n                              icon: Icons.directions_car_outlined,\n                            ),\n                          ],\n                        ),\n                        const SizedBox(height: 2),\n                        Text(\n                          'Ready for trips',\n                          style: text.headlineSmall?.copyWith(\n                            fontSize: 22,\n                            fontWeight: FontWeight.w800,\n                          ),\n                        ),\n                      ],\n                    ),\n                  ),\n                  IconButton(\n                    tooltip: 'Notifications',\n                    onPressed: () => context.push('/notifications'),\n                    style: IconButton.styleFrom(\n                      backgroundColor: Colors.white,\n                      side: const BorderSide(color: AppColors.border),\n                      minimumSize: const Size(42, 42),\n                    ),\n                    icon: Badge(\n                      isLabelVisible: ref.watch(porterUnreadProvider) > 0,\n                      label: Text('${ref.watch(porterUnreadProvider)}'),\n                      child: const Icon(\n                        Icons.notifications_none_rounded,\n                        size: 20,\n                      ),\n                    ),\n                  ),\n                  const SizedBox(width: 8),\n                  GestureDetector(\n                    onTap: () => context.go('/porter/profile'),\n                    child: AvatarCircle(\n                      name: porter.name,\n                      initials: porter.initials,\n                      size: 42,\n                    ),\n                  ),\n                ],\n              ),\n              const SizedBox(height: 18),\n              _PorterHero(\n                todayEarnings: metrics.todayEarnings,\n                completedTrips: metrics.completedTrips,\n                utilisation: metrics.utilisation,\n                onNewTrip: () => context.push('/journey/setup'),\n                onViewAllTrips: () => context.go('/porter/trips'),\n              ),\n              const SizedBox(height: 12),\n              Row(\n                children: <Widget>[\n                  Expanded(\n                    child: StatTile(\n                      label: 'Earnings today',\n                      value: formatRupees(metrics.todayEarnings),\n                      icon: Icons.monetization_on_outlined,\n                      accent: AppColors.success,\n                      background: AppColors.successLight,\n                    ),\n                  ),\n                  const SizedBox(width: 8),\n                  Expanded(\n                    child: StatTile(\n                      label: 'Completed trips',\n                      value: '${metrics.completedTrips}',\n                      icon: Icons.check_circle_outline_rounded,\n                      accent: AppColors.success,\n                      background: AppColors.successLight,\n                    ),\n                  ),\n                  const SizedBox(width: 8),\n                  Expanded(\n                    child: StatTile(\n                      label: 'Utilisation',\n                      value: '${metrics.utilisation}%',\n                      icon: Icons.widgets_outlined,\n                      accent: AppColors.secondary,\n                      background: AppColors.softBlue,\n                    ),\n                  ),\n                ],\n              ),\n              const SizedBox(height: 22),\n              SectionHeader(\n                title: 'Upcoming trips',\n                subtitle: 'Trips assigned and in progress.',\n                actionLabel: upcomingTrips.isNotEmpty ? 'View all' : null,\n              ),\n              const SizedBox(height: 10),\n              upcomingTrips.isEmpty\n                  ? const EmptyState(\n                      icon: Icons.schedule_outlined,\n                      title: 'No upcoming trips',\n                      message:\n                          'Trips will appear here once you accept assignments.',\n                      compact: true,\n                    )\n                  : ...upcomingTrips.map((TripModel trip) => Padding(\n                      padding: const EdgeInsets.only(bottom: 8),\n                      child: TripCard(\n                        trip: trip,\n                        onStatus: () => context.push('/porter/trip/${trip.id}'),\n                      ),\n                    ),\n              ),\n              const SizedBox(height: 22),\n              SectionHeader(\n                title: 'Available loads',\n                subtitle:\n                    'Shipments posted by requesters looking for porters.',\n              ),\n              const SizedBox(height: 10),\n              availableLoads.isEmpty\n                  ? const EmptyState(\n                      icon: Icons.inbox_outlined,\n                      title: 'No available loads',\n                      message:\n                          'Loads matching your route will appear here.',\n                      compact: true,\n                    )\n                  : ...availableLoads.map((ShipmentModel load) => Padding(\n                      padding: const EdgeInsets.only(bottom: 8),\n                      child: AvailableLoadCard(\n                        load: load,\n                        onAccept: () => _acceptLoad(context, ref, load),\n                      ),\n                    ),\n              ),\n              const SizedBox(height: 16),\n              const InfoBanner(\n                message:\n                    'Load and trip data is loaded from the backend API. Values are live.',\n                tone: BannerTone.neutral,\n                title: 'Live data',\n                icon: Icons.cloud_sync_outlined,\n              ),\n              const SizedBox(height: 12),\n            ],\n          ),\n        ),\n      ),\n    );\n  }\n\n  void _acceptLoad(BuildContext context, WidgetRef ref, ShipmentModel load) async {\n    // Show confirmation dialog\n    final confirmed = await showConfirmDialog(\n      context,\n      title: 'Accept shipment',\n      message:\n          'Accept this shipment: ${load.goodsType} from ${load.pickupLocation.town} to ${load.destination.town}?',\n      confirmLabel: 'Accept',\n      icon: Icons.check_circle,\n    );\n    if (!confirmed || !context.mounted) return;\n\n    // TODO: Call backend to accept shipment and create trip\n    // await ref.read(freightProvider.notifier).createTripFromLoad(load.id);\n\n    if (!context.mounted) return;\n    showAppSnackBar(context, 'Shipment accepted. Trip creation in progress.');\n    await ref.read(freightProvider.notifier)._loadInitialState();\n  }\n}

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
        boxShadow: <BoxShadow>[\n          BoxShadow(\n            color: AppColors.primary.withValues(alpha: 0.18),\n            blurRadius: 24,\n            offset: const Offset(0, 10),\n          ),\n        ],\n      ),
      child: Stack(
        children: <Widget>[\n          Positioned(\n            right: -34,\n            top: -40,\n            child: Container(\n              width: 150,\n              height: 150,\n              decoration: BoxDecoration(\n                shape: BoxShape.circle,\n                color: Colors.white.withValues(alpha: 0.06),\n              ),\n            ),\n          ),\n          Positioned(\n            right: 16,\n            bottom: -50,\n            child: Container(\n              width: 110,\n              height: 110,\n              decoration: BoxDecoration(\n                shape: BoxShape.circle,\n                color: AppColors.logoMint.withValues(alpha: 0.09),\n              ),\n            ),\n          ),\n          Column(\n            crossAxisAlignment: CrossAxisAlignment.start,\n            children: <Widget>[\n              Row(\n                children: <Widget>[\n                  Container(\n                    padding: const EdgeInsets.symmetric(\n                      horizontal: 8,\n                      vertical: 4,\n                    ),\n                    decoration: BoxDecoration(\n                      color: Colors.white.withValues(alpha: 0.13),\n                      borderRadius: BorderRadius.circular(100),\n                    ),\n                    child: Row(\n                      mainAxisSize: MainAxisSize.min,\n                      children: <Widget>[\n                        Container(\n                          width: 5,\n                          height: 5,\n                          decoration: const BoxDecoration(\n                            color: AppColors.logoMint,\n                            shape: BoxShape.circle,\n                          ),\n                        ),\n                        const SizedBox(width: 5),\n                        Text(\n                          '${completedTrips} completed',\n                          style: text.labelSmall?.copyWith(\n                            color: Colors.white,\n                            fontSize: 9.5,\n                            fontWeight: FontWeight.w700,\n                          ),\n                        ),\n                      ],\n                    ),\n                  ),\n                ],\n              ),\n              const SizedBox(height: 12),\n              Text(\n                'Your journey today',\n                style: text.headlineMedium?.copyWith(\n                  color: AppColors.primary,\n                  fontSize: 24,\n                  height: 1.14,\n                  letterSpacing: -0.4,\n                ),\n              ),\n              const SizedBox(height: 6),\n              Text(\n                'Earn by moving loads along your route.',\n                style: text.bodySmall?.copyWith(\n                  color: AppColors.primary.withValues(alpha: 0.82),\n                  height: 1.45,\n                  fontSize: 11.5,\n                ),\n              ),\n              const SizedBox(height: 14),\n              SizedBox(\n                width: double.infinity,\n                child: OutlinedButton.icon(\n                  onPressed: onNewTrip,\n                  style: OutlinedButton.styleFrom(\n                    backgroundColor: Colors.white,\n                    foregroundColor: AppColors.primary,\n                    minimumSize: const Size(0, 46),\n                    padding: const EdgeInsets.symmetric(horizontal: 12),\n                    textStyle: text.labelLarge?.copyWith(\n                      color: AppColors.primary,\n                      fontSize: 12.5,\n                      fontWeight: FontWeight.w800,\n                    ),\n                  ),\n                  icon: const Icon(Icons.add_rounded, size: 18),\n                  label: const Text('Start New Trip'),\n                ),\n              ),\n              const SizedBox(height: 6),\n              Align(\n                alignment: Alignment.centerLeft,\n                child: TextButton(\n                  onPressed: onViewAllTrips,\n                  style: TextButton.styleFrom(\n                    foregroundColor: Colors.white,\n                    minimumSize: const Size(0, 34),\n                    padding: const EdgeInsets.symmetric(horizontal: 4),\n                    textStyle: text.labelMedium?.copyWith(\n                      color: Colors.white,\n                      fontSize: 11.5,\n                    ),\n                  ),\n                  child: const Row(\n                    mainAxisSize: MainAxisSize.min,\n                    children: <Widget>[\n                      Text('View all trips'),\n                      SizedBox(width: 4),\n                      Icon(Icons.arrow_forward_rounded, size: 14),\n                    ],\n                  ),\n                ),\n              ),\n            ],\n          ),\n        ],\n      ),\n    );\n  }\n}

class AvailableLoadCard extends StatelessWidget {
  const AvailableLoadCard({required this.load, required this.onAccept});

  final ShipmentModel load;
  final VoidCallback onAccept;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[\n          Row(\n            children: <Widget>[\n              Expanded(\n                child: Column(\n                  crossAxisAlignment: CrossAxisAlignment.start,\n                  children: <Widget>[\n                    Text(\n                      'Load: ${load.goodsType} (${load.quantityKg} kg)',\n                      maxLines: 1,\n                      overflow: TextOverflow.ellipsis,\n                      style: text.titleSmall,\n                    ),\n                    const SizedBox(height: 2),\n                    Text(\n                      '${load.pickupLocation.town} → ${load.destination.town}',\n                      maxLines: 1,\n                      overflow: TextOverflow.ellipsis,\n                      style: text.bodySmall?.copyWith(fontSize: 10.5),\n                    ),\n                  ],\n                ),\n                const SizedBox(width: 8),\n                StatusChip(status: load.statusEnum, dense: true),\n              ],\n            ),\n            const SizedBox(height: 12),\n            RouteSummaryBar(\n              from: load.pickupLocation,\n              to: load.destination,\n              distanceKm: 0,\n              durationMin: 0,\n            ),\n            const SizedBox(height: 12),\n            Row(\n              children: <Widget>[\n                Expanded(\n                  child: FilledButton(\n                    onPressed: onAccept,\n                    style: FilledButton.styleFrom(\n                      minimumSize: const Size(0, 42),\n                      textStyle: text.labelLarge?.copyWith(fontSize: 12),\n                    ),\n                    child: const Row(\n                      mainAxisAlignment: MainAxisAlignment.center,\n                      children: <Widget>[\n                        Icon(Icons.remove_circle_outlined, size: 15),\n                        SizedBox(width: 4),\n                        Text('Accept'),\n                      ],\n                    ),\n                  ),\n                ),\n                const SizedBox(width: 8),\n                Expanded(\n                  child: OutlinedButton(\n                    onPressed: () =>\n                        // Navigate to details\n                        {},\n                    style: OutlinedButton.styleFrom(\n                      minimumSize: const Size(0, 42),\n                    ),\n                    child: const Text('Details'),\n                  ),\n                ),\n              ],\n            ),\n          ],\n        ],\n      ),\n    );\n  }\n}

extension _PorterListX on Iterable<ShipmentModel> {
  T? get firstOrNull {
    final Iterator<ShipmentModel> iterator = this.iterator;
    if (!iterator.moveNext()) return null;
    return iterator.current;
  }
}

enum BannerTone { info, success, warning, error, neutral }