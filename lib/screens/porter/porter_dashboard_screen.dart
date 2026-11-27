import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/mock_geo.dart';
import '../../models/freight_request_model.dart';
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

class _JourneyFact extends StatelessWidget {
  const _JourneyFact({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: const Color(0xFFD8E9F2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 12, color: AppColors.secondary),
              const SizedBox(width: 3),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelSmall?.copyWith(
                    fontSize: 9.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.labelMedium?.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _OpportunityCard extends StatelessWidget {
  const _OpportunityCard({
    required this.request,
    required this.journey,
    required this.onAccept,
    required this.onReject,
  });

  final FreightRequest request;
  final JourneyPlan journey;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final double detour = MockGeo.detourKm(request, journey);
    final double earnings = request.estimatedPrice * 0.82;
    final bool fitsTime =
        journey.directDurationMin + detour / 35 * 60 <= journey.maxDurationMin;
    final bool fitsWeight = request.weightKg <= journey.availableWeightKg;
    final bool fits = fitsTime && fitsWeight;

    return AppCard(
      padding: const EdgeInsets.all(14),
      elevated: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      request.cargoName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall?.copyWith(fontSize: 13.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${request.pickup.town} → ${request.delivery.town}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(
                        fontSize: 10.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              SoftChip(
                label: fits ? 'Fits route' : 'Tight fit',
                dense: true,
                icon: fits
                    ? Icons.check_circle_outline_rounded
                    : Icons.warning_amber_rounded,
                foreground: fits ? AppColors.success : const Color(0xFFA66B10),
                background: fits
                    ? AppColors.successLight
                    : AppColors.warningLight,
              ),
            ],
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: <Widget>[
              SoftChip(
                label: detour < 1
                    ? 'On route'
                    : '${detour.round()} km off route',
                icon: Icons.alt_route_rounded,
                dense: true,
                foreground: AppColors.secondary,
                background: AppColors.softBlue,
              ),
              SoftChip(
                label: formatWeight(request.weightKg),
                icon: Icons.scale_outlined,
                dense: true,
              ),
              SoftChip(
                label: '₹${formatIndianNumber(earnings.round())} est.',
                icon: Icons.trending_up_rounded,
                dense: true,
                foreground: AppColors.primary,
                background: AppColors.softGreen,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: onReject,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    textStyle: text.labelLarge?.copyWith(fontSize: 11.5),
                  ),
                  child: const Text('Reject'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: onAccept,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    textStyle: text.labelLarge?.copyWith(
                      fontSize: 11.5,
                      color: Colors.white,
                    ),
                  ),
                  child: const Text('Accept'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class PorterDashboardScreen extends ConsumerWidget {
  const PorterDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PorterModel porter = ref.watch(currentPorterProvider);
    final ({double todayEarnings, int completedTrips, int utilisation})
    metrics = ref.watch(porterMetricsProvider);
    final Trip? activeTrip = ref.watch(activeTripProvider);
    final JourneyPlan journey = ref.watch(journeyPlanProvider);
    final List<FreightRequest> loads = ref.watch(porterAvailableLoadsProvider);
    final List<FreightRequest> opportunities = ref.watch(
      porterOpportunitiesProvider,
    );
    final int unread = ref.watch(porterUnreadProvider);
    final bool available = ref.watch(porterAvailabilityProvider);
    final int acceptedReturns = ref.watch(acceptedReturnLoadsProvider).length;
    final double projected = ref.watch(projectedTourEarningsProvider);
    final bool optimised =
        ref.watch(freightProvider).optimisedTripId == activeTrip?.id;
    final TextTheme text = Theme.of(context).textTheme;
    final String firstName = porter.name.split(' ').first;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            await simulateDelay(duration: const Duration(milliseconds: 600));
            if (!context.mounted) return;
            showAppSnackBar(context, 'Porter dashboard refreshed.');
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[
              PageIntro(
                eyebrow: 'Porter workspace',
                title: '${greetingFor(DateTime.now())}, $firstName',
                subtitle:
                    '${porter.vehicle.type.label} • ${porter.vehicle.registrationNumber} • ${porter.currentLocation.town}',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    IconButton(
                      tooltip: 'Notifications',
                      onPressed: () => context.push('/notifications'),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white,
                        side: const BorderSide(color: AppColors.border),
                        minimumSize: const Size(40, 40),
                      ),
                      icon: Badge.count(
                        count: unread,
                        isLabelVisible: unread > 0,
                        backgroundColor: AppColors.error,
                        child: const Icon(
                          Icons.notifications_none_rounded,
                          size: 20,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: () => context.go('/porter/profile'),
                      child: AvatarCircle(
                        name: porter.name,
                        initials: porter.initials,
                        size: 40,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              AppCard(
                padding: const EdgeInsets.all(14),
                elevated: false,
                color: available ? Colors.white : AppColors.softGrey,
                child: Row(
                  children: <Widget>[
                    IconBubble(
                      icon: available
                          ? Icons.wifi_tethering_rounded
                          : Icons.pause_circle_outline_rounded,
                      color: available
                          ? AppColors.success
                          : AppColors.textSecondary,
                      background: available
                          ? AppColors.successLight
                          : AppColors.softGrey,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            available
                                ? 'Available for loads'
                                : 'Paused for new loads',
                            style: text.titleSmall?.copyWith(fontSize: 13.5),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            available
                                ? 'Your corridor is visible to requesters.'
                                : 'Existing trips stay active while paused.',
                            style: text.bodySmall?.copyWith(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: available,
                      onChanged: (bool value) {
                        ref
                            .read(freightProvider.notifier)
                            .setPorterAvailability(value);
                        showAppSnackBar(
                          context,
                          value
                              ? 'You are visible to requesters again.'
                              : 'New load suggestions paused.',
                          icon: value
                              ? Icons.wifi_tethering_rounded
                              : Icons.pause_circle_outline_rounded,
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const SectionHeader(
                title: 'Your Next Journey',
                subtitle: 'The corridor the optimiser will fill with freight.',
              ),
              const SizedBox(height: 10),
              AppCard(
                padding: const EdgeInsets.all(15),
                elevated: false,
                color: AppColors.softBlue.withValues(alpha: 0.55),
                borderColor: const Color(0xFFD8E9F2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.route_outlined,
                          size: 18,
                          color: AppColors.secondary,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            '${journey.from.town} → ${journey.to.town}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall?.copyWith(
                              fontSize: 14,
                              color: AppColors.secondary,
                            ),
                          ),
                        ),
                        SoftChip(
                          label: todayLabel(journey.departure),
                          dense: true,
                          foreground: AppColors.secondary,
                          background: Colors.white,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    RouteSummaryBar(
                      from: journey.from,
                      to: journey.to,
                      distanceKm: journey.directDistanceKm,
                      durationMin: journey.directDurationMin,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _JourneyFact(
                            label: 'Direct ETA',
                            value: formatDuration(journey.directDurationMin),
                            icon: Icons.schedule_rounded,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _JourneyFact(
                            label: 'Capacity',
                            value: formatWeight(journey.capacityKg),
                            icon: Icons.scale_outlined,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _JourneyFact(
                            label: 'Booked',
                            value: formatWeight(journey.bookedWeightKg),
                            icon: Icons.inventory_2_outlined,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Journey-time budget: ${formatDuration(journey.maxDurationMin)} '
                      '(1.5 × direct ETA) • max detour ${journey.maxDetourKm.round()} km',
                      style: text.bodySmall?.copyWith(
                        fontSize: 10.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () =>
                                context.push('/porter/journey-setup'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 40),
                              backgroundColor: Colors.white,
                              side: const BorderSide(
                                color: Color(0xFFD8E9F2),
                              ),
                            ),
                            child: const Text('Journey setup'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            onPressed: () => context.push('/porter/optimiser'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 40),
                            ),
                            child: const Text('Plan My Journey'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SectionHeader(
                title: 'AI Freight Opportunities',
                subtitle:
                    'Illustrative loads that fit your corridor, capacity and time budget.',
                actionLabel: 'See all',
                onAction: () => context.go('/porter/find'),
              ),
              const SizedBox(height: 10),
              if (opportunities.isEmpty)
                EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No matching loads right now',
                  message:
                      'Open Find Loads to browse every open request on your corridor.',
                  actionLabel: 'Find loads',
                  onAction: () => context.go('/porter/find'),
                  compact: true,
                )
              else
                ...opportunities.take(2).map(
                  (FreightRequest request) => Padding(
                    padding: const EdgeInsets.only(bottom: 9),
                    child: _OpportunityCard(
                      request: request,
                      journey: journey,
                      onAccept: () {
                        final String tripId = ref
                            .read(freightProvider.notifier)
                            .acceptOpportunity(request.id);
                        if (tripId.isEmpty) {
                          showAppSnackBar(
                            context,
                            'This load is no longer available.',
                            icon: Icons.error_outline_rounded,
                            iconColor: AppColors.error,
                          );
                          return;
                        }
                        showAppSnackBar(
                          context,
                          '${request.id} added to trip $tripId.',
                          icon: Icons.check_circle_outline_rounded,
                        );
                        context.push('/porter/trips/$tripId');
                      },
                      onReject: () {
                        ref
                            .read(freightProvider.notifier)
                            .rejectLoad(request.id);
                        showAppSnackBar(
                          context,
                          '${request.id} removed from suggestions.',
                          icon: Icons.visibility_off_outlined,
                          actionLabel: 'Undo',
                          onAction: () =>
                              ref
                                  .read(freightProvider.notifier)
                                  .resetRejectedLoads(),
                        );
                      },
                    ),
                  ),
                ),
              const SizedBox(height: 18),
              SectionHeader(
                title: 'Active trip',
                subtitle: activeTrip == null
                    ? 'No journey is running right now'
                    : '${activeTrip.cargoCount} cargo • ${activeTrip.requestIds.join(', ')}',
                actionLabel: 'All trips',
                onAction: () => context.go('/porter/trips'),
              ),
              const SizedBox(height: 9),
              if (activeTrip == null)
                EmptyState(
                  icon: Icons.local_shipping_outlined,
                  title: 'No active trip',
                  message: 'Set your journey corridor and run the optimiser to fill empty kilometres with matched loads.',
                  actionLabel: 'Plan a journey',
                  onAction: () => context.push('/porter/journey-setup'),
                )
              else ...<Widget>[
                TripCard(
                  trip: activeTrip,
                  onTap: () => context.push('/porter/trips/${activeTrip.id}'),
                  trailing: SoftChip(
                    label: optimised ? 'Optimised' : 'Accepted',
                    dense: true,
                    icon: optimised
                        ? Icons.auto_awesome_rounded
                        : Icons.check_circle_outline_rounded,
                    foreground: AppColors.primary,
                    background: AppColors.softGreen,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => context.push(
                          '/porter/route-control/${activeTrip.id}',
                        ),
                        icon: const Icon(Icons.alt_route_rounded, size: 17),
                        label: const Text('Route control'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 42),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => context.push('/porter/return-loads'),
                        icon: const Icon(Icons.replay_rounded, size: 17),
                        label: const Text('Return loads'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 42),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    IconButton(
                      tooltip: 'Driver deviation alert',
                      onPressed: () =>
                          context.push('/porter/deviation/${activeTrip.id}'),
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.warningLight,
                        foregroundColor: const Color(0xFFA66B10),
                        minimumSize: const Size(42, 42),
                      ),
                      icon: const Icon(Icons.warning_amber_rounded, size: 20),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: <Widget>[
                  Expanded(
                    child: StatTile(
                      label: 'Today',
                      value: formatCompactRupees(metrics.todayEarnings),
                      icon: Icons.currency_rupee_rounded,
                      helper: 'Illustrative payout',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: 'Trips',
                      value: '${metrics.completedTrips}',
                      icon: Icons.check_circle_outline_rounded,
                      accent: AppColors.success,
                      background: AppColors.successLight,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: 'Fill rate',
                      value: '${metrics.utilisation}%',
                      icon: Icons.donut_large_rounded,
                      accent: AppColors.secondary,
                      background: AppColors.softBlue,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const SectionHeader(
                title: 'Quick actions',
                subtitle: 'Build, fill and protect your journey',
              ),
              const SizedBox(height: 9),
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final double width = (constraints.maxWidth - 10) / 2;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: <Widget>[
                      _QuickAction(
                        width: width,
                        icon: Icons.edit_road_rounded,
                        title: 'Journey setup',
                        subtitle: 'Corridor, vehicle and limits',
                        onTap: () => context.push('/porter/journey-setup'),
                      ),
                      _QuickAction(
                        width: width,
                        icon: Icons.auto_awesome_rounded,
                        title: 'QCG-DPD optimiser',
                        subtitle: '7-stage route simulation',
                        accent: AppColors.secondary,
                        background: AppColors.softBlue,
                        onTap: () => context.push('/porter/optimiser'),
                      ),
                      _QuickAction(
                        width: width,
                        icon: Icons.replay_rounded,
                        title: 'Return loads',
                        subtitle: acceptedReturns == 0
                            ? 'Fill the home leg'
                            : '$acceptedReturns attached',
                        accent: AppColors.success,
                        background: AppColors.successLight,
                        onTap: () => context.push('/porter/return-loads'),
                      ),
                      _QuickAction(
                        width: width,
                        icon: Icons.search_rounded,
                        title: 'Find loads',
                        subtitle: '${loads.length} open on your corridor',
                        onTap: () => context.go('/porter/find'),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 20),
              SectionHeader(
                title: 'Loads on your corridor',
                subtitle: opportunities.isEmpty
                    ? 'No open loads match your corridor right now'
                    : '${opportunities.length} curated opportunities',
                actionLabel: 'See all',
                onAction: () => context.go('/porter/find'),
              ),
              const SizedBox(height: 9),
              if (opportunities.isEmpty)
                const EmptyState(
                  icon: Icons.inbox_outlined,
                  title: 'Corridor is clear',
                  message: 'New requesters will appear here. Try resetting the demo from your profile if you skipped every load.',
                  compact: true,
                )
              else
                for (final FreightRequest request in opportunities.take(
                  2,
                )) ...<Widget>[
                  FreightRequestCard(
                    request: request,
                    compact: true,
                    showRequester: true,
                    onTap: () => context.go('/porter/find'),
                  ),
                  const SizedBox(height: 8),
                ],
              const SizedBox(height: 6),
              InfoBanner(
                title: 'Return journey autopilot',
                message: acceptedReturns == 0
                    ? 'Attach a return load after your delivery to earn on the empty home leg. Projected tour earnings: ${formatRupees(projected)}.'
                    : '$acceptedReturns return load${acceptedReturns == 1 ? '' : 's'} attached. Projected tour earnings: ${formatRupees(projected)}.',
                tone: BannerTone.success,
                icon: Icons.replay_circle_filled_rounded,
                actionLabel: 'View return loads',
                onAction: () => context.push('/porter/return-loads'),
              ),
              const SizedBox(height: 20),
              const SectionHeader(
                title: 'Today’s plan',
                subtitle: 'Illustrative schedule from the shared demo state',
              ),
              const SizedBox(height: 9),
              AppCard(
                padding: const EdgeInsets.all(15),
                elevated: false,
                child: TimelineList(
                  dense: true,
                  entries: activeTrip == null
                      ? <TimelineEntry>[
                          TimelineEntry(
                            title: 'Depart ${journey.from.town}',
                            subtitle:
                                '${formatDateTime(journey.departure)} • ${journey.vehicleType.label}',
                            meta: 'Journey setup',
                            tone: TimelineTone.primary,
                            completed: false,
                          ),
                          TimelineEntry(
                            title: 'Arrive ${journey.to.town}',
                            subtitle:
                                'Direct ${journey.directDistanceKm.round()} km • ${formatDuration(journey.directDurationMin)}',
                            meta: 'Before optimisation',
                            tone: TimelineTone.secondary,
                          ),
                          const TimelineEntry(
                            title: 'Scan for return loads',
                            subtitle: 'Autopilot checks the reverse corridor after delivery',
                            meta: 'Return journey',
                            tone: TimelineTone.success,
                          ),
                        ]
                      : <TimelineEntry>[
                          for (final TripStop stop in activeTrip.stops.take(4))
                            TimelineEntry(
                              title: stop.label,
                              subtitle: stop.cargoName,
                              meta: stop.scheduledAt == null
                                  ? null
                                  : formatTime(stop.scheduledAt!),
                              tone: stop.type == StopType.pickup
                                  ? TimelineTone.primary
                                  : stop.type == StopType.delivery
                                  ? TimelineTone.secondary
                                  : TimelineTone.muted,
                              completed: stop.completed,
                            ),
                        ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'All distances, prices, earnings and route positions are illustrative mock values. '
                'No live GPS or payment service is connected.',
                textAlign: TextAlign.center,
                style: text.labelSmall?.copyWith(
                  color: AppColors.textMuted,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.width,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.accent = AppColors.primary,
    this.background = AppColors.softGreen,
  });

  final double width;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color accent;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return SizedBox(
      width: width,
      child: AppCard(
        onTap: onTap,
        padding: const EdgeInsets.all(13),
        elevated: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            IconBubble(
              icon: icon,
              color: accent,
              background: background,
              size: 36,
              iconSize: 18,
            ),
            const SizedBox(height: 9),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.titleSmall?.copyWith(fontSize: 12.5),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.labelSmall?.copyWith(
                fontSize: 10,
                height: 1.35,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
