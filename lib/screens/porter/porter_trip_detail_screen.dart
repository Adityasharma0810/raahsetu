import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../models/app_location.dart';
import '../../models/freight_request_model.dart';
import '../../models/trip_model.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/route_map.dart';
import '../../widgets/timeline.dart';

class PorterTripDetailScreen extends ConsumerWidget {
  const PorterTripDetailScreen({super.key, required this.tripId});

  final String tripId;

  List<AppLocation> _route(Trip trip) {
    final List<AppLocation> route = <AppLocation>[];
    for (final AppLocation location in <AppLocation>[
      trip.start,
      ...trip.stops.map((TripStop stop) => stop.location),
      trip.end,
    ]) {
      if (route.isEmpty || route.last.id != location.id) route.add(location);
    }
    return route;
  }

  Future<void> _heal(BuildContext context, WidgetRef ref, Trip trip) async {
    final Trip? healed = ref
        .read(freightProvider.notifier)
        .selfHealTrip(trip.id);
    if (healed == null) {
      showAppSnackBar(
        context,
        'This trip cannot be re-optimised.',
        icon: Icons.error_outline_rounded,
        iconColor: AppColors.error,
      );
      return;
    }
    showAppSnackBar(
      context,
      'Remaining stops re-sequenced • ${formatDuration(healed.durationMin)} total.',
      icon: Icons.healing_rounded,
    );
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref, Trip trip) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Cancel ${trip.id}?',
      message: 'The trip will stop and its loads return to the open freight feed. Requesters are notified in the demo.',
      confirmLabel: 'Cancel trip',
      cancelLabel: 'Keep trip',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    ref.read(freightProvider.notifier).cancelTrip(trip.id);
    showAppSnackBar(
      context,
      '${trip.id} cancelled. Loads are back in the feed.',
      icon: Icons.cancel_outlined,
    );
    context.pop();
  }

  void _showCargo(BuildContext context, FreightRequest request, Trip trip) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (BuildContext sheetContext) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        request.cargoName,
                        style: Theme.of(sheetContext).textTheme.titleLarge,
                      ),
                    ),
                    StatusChip(status: request.status, dense: true),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${request.id} • ${request.requesterName}',
                  style: Theme.of(sheetContext).textTheme.bodySmall
                      ?.copyWith(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 12),
                RouteSummaryBar(
                  from: request.pickup,
                  to: request.delivery,
                  distanceKm: request.distanceKm,
                  durationMin: (request.distanceKm / 42 * 60).round() + 20,
                ),
                const SizedBox(height: 12),
                DetailRow(
                  label: 'Cargo',
                  value:
                      '${request.quantityLabel} • ${formatVolume(request.volumeM3)}',
                  icon: Icons.inventory_2_outlined,
                ),
                DetailRow(
                  label: 'Pickup window',
                  value: request.pickupWindow,
                  icon: Icons.schedule_rounded,
                ),
                DetailRow(
                  label: 'Deadline',
                  value: formatDateTime(request.deliveryDeadline),
                  icon: Icons.flag_outlined,
                ),
                DetailRow(
                  label: 'Handling',
                  value: request.specialHandling,
                  icon: Icons.info_outline_rounded,
                ),
                if (request.instructions.isNotEmpty)
                  DetailRow(
                    label: 'Instructions',
                    value: request.instructions,
                    icon: Icons.sticky_note_2_outlined,
                  ),
                const SizedBox(height: 10),
                InfoBanner(
                  message:
                      'Cargo is carried on ${trip.id}. The illustrative payout for this request is ${formatRupees(request.estimatedPrice)}.',
                  tone: BannerTone.success,
                  icon: Icons.currency_rupee_rounded,
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Trip? trip = ref.watch(porterTripByIdProvider(tripId));
    if (trip == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Trip details')),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: ErrorState(
            title: 'Trip not found',
            message: 'This trip is not in the shared demo state. Return to My Trips to choose another journey.',
            onRetry: () => context.go('/porter/trips'),
          ),
        ),
      );
    }
    final List<FreightRequest> requests = trip.requestIds
        .map((String id) => ref.watch(freightProvider).requestById(id))
        .whereType<FreightRequest>()
        .toList();
    final TextTheme text = Theme.of(context).textTheme;
    final bool active = trip.status.isActive;
    final List<AppLocation> route = _route(trip);
    final List<RouteMarker> markers = <RouteMarker>[
      for (final TripStop stop in trip.stops)
        RouteMarker(
          location: stop.location,
          kind: switch (stop.type) {
            StopType.start => RouteMarkerKind.start,
            StopType.pickup => RouteMarkerKind.pickup,
            StopType.delivery => RouteMarkerKind.delivery,
            StopType.end => RouteMarkerKind.end,
          },
          code: 'S${stop.sequence}',
          label: stop.location.town,
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(trip.id),
        actions: <Widget>[
          IconButton(
            tooltip: 'Copy trip ID',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: trip.id));
              showAppSnackBar(context, '${trip.id} copied.');
            },
            icon: const Icon(Icons.copy_rounded, size: 19),
          ),
          PopupMenuButton<String>(
            tooltip: 'Trip actions',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (String value) {
              switch (value) {
                case 'route':
                  context.push('/porter/route-control/${trip.id}');
                case 'deviation':
                  context.push('/porter/deviation/${trip.id}');
                case 'returns':
                  context.push('/porter/return-loads');
                case 'cancel':
                  _cancel(context, ref, trip);
              }
            },
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              if (active)
                const PopupMenuItem<String>(
                  value: 'route',
                  child: Text('Route control'),
                ),
              if (active)
                const PopupMenuItem<String>(
                  value: 'deviation',
                  child: Text('Simulate deviation'),
                ),
              const PopupMenuItem<String>(
                value: 'returns',
                child: Text('Return loads'),
              ),
              if (active)
                const PopupMenuItem<String>(
                  value: 'cancel',
                  child: Text(
                    'Cancel trip',
                    style: TextStyle(color: AppColors.error),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${trip.start.town} → ${trip.end.town}',
                      style: text.headlineSmall?.copyWith(fontSize: 21),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${trip.vehicleLabel} • ${trip.vehicleNumber} • ${trip.cargoCount} cargo',
                      style: text.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              SoftChip(
                label: trip.status.label,
                dense: true,
                icon: trip.status == TripStatus.completed
                    ? Icons.check_circle_outline_rounded
                    : Icons.local_shipping_outlined,
                foreground: trip.status == TripStatus.cancelled
                    ? AppColors.error
                    : trip.status == TripStatus.completed
                    ? AppColors.success
                    : AppColors.primary,
                background: trip.status == TripStatus.cancelled
                    ? AppColors.errorLight
                    : trip.status == TripStatus.completed
                    ? AppColors.successLight
                    : AppColors.softGreen,
              ),
            ],
          ),
          const SizedBox(height: 13),
          RouteMap(
            route: route,
            markers: markers,
            height: 205,
            progress: trip.status == TripStatus.inProgress ? 0.42 : null,
          ),
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.all(15),
            elevated: false,
            child: RouteSummaryBar(
              from: trip.start,
              to: trip.end,
              distanceKm: trip.distanceKm,
              durationMin: trip.durationMin,
            ),
          ),
          if (trip.needsReoptimisation) ...<Widget>[
            const SizedBox(height: 10),
            InfoBanner(
              title: 'Route needs self-healing',
              message: 'Cargo changed after a cancellation. Re-sequence the remaining stops while keeping completed stops fixed.',
              tone: BannerTone.warning,
              icon: Icons.healing_rounded,
              actionLabel: 'Re-optimise now',
              onAction: () => _heal(context, ref, trip),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(
                child: StatTile(
                  label: 'Earnings',
                  value: formatCompactRupees(trip.displayEarnings),
                  icon: Icons.currency_rupee_rounded,
                  helper: 'Illustrative',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: StatTile(
                  label: 'Distance',
                  value: '${trip.distanceKm.round()} km',
                  icon: Icons.straighten_rounded,
                  accent: AppColors.secondary,
                  background: AppColors.softBlue,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: StatTile(
                  label: 'Cargo',
                  value: '${trip.cargoCount}',
                  icon: Icons.inventory_2_outlined,
                  accent: AppColors.success,
                  background: AppColors.successLight,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AppCard(
            padding: const EdgeInsets.all(15),
            elevated: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.speed_rounded,
                      size: 18,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'Vehicle fill',
                        style: text.titleSmall?.copyWith(fontSize: 13.5),
                      ),
                    ),
                    Text(
                      trip.vehicleNumber,
                      style: text.labelSmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                MetricBar(
                  label: 'Weight utilisation',
                  valueLabel:
                      '${formatWeight(trip.totalWeightKg)} / ${formatWeight(trip.capacityKg)}',
                  fraction: trip.weightUtilisation,
                  helper:
                      '${(trip.weightUtilisation * 100).round()}% of legal demo capacity',
                ),
                const SizedBox(height: 12),
                MetricBar(
                  label: 'Volume utilisation',
                  valueLabel:
                      '${formatVolume(trip.totalVolumeM3)} / ${formatVolume(trip.capacityM3)}',
                  fraction: trip.volumeUtilisation,
                  color: AppColors.secondary,
                  helper:
                      '${(trip.volumeUtilisation * 100).round()}% of cargo body volume',
                ),
                const SizedBox(height: 8),
                Text(
                  'Departure ${formatDateTime(trip.departure)} • ${formatDuration(trip.durationMin)}',
                  style: text.labelSmall?.copyWith(
                    color: AppColors.textMuted,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const SectionHeader(
            title: 'Stop sequence',
            subtitle: 'Pickups before deliveries within the demo time budget',
          ),
          const SizedBox(height: 9),
          AppCard(
            padding: const EdgeInsets.all(15),
            elevated: false,
            child: TimelineList(
              dense: true,
              entries: <TimelineEntry>[
                for (final TripStop stop in trip.stops)
                  TimelineEntry(
                    title: stop.label,
                    subtitle: stop.cargoName,
                    meta: stop.scheduledAt == null
                        ? 'Illustrative stop'
                        : formatDateTime(stop.scheduledAt!),
                    tone: stop.type == StopType.pickup
                        ? TimelineTone.primary
                        : stop.type == StopType.delivery
                        ? TimelineTone.secondary
                        : TimelineTone.muted,
                    completed: stop.completed,
                    trailing: SoftChip(
                      label: 'S${stop.sequence}',
                      dense: true,
                      foreground: AppColors.textSecondary,
                      background: AppColors.softGrey,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          SectionHeader(
            title: 'Cargo on this trip',
            subtitle:
                '${requests.length} request${requests.length == 1 ? '' : 's'} in the shared demo',
          ),
          const SizedBox(height: 9),
          if (requests.isEmpty)
            const EmptyState(
              icon: Icons.inventory_2_outlined,
              title: 'No cargo attached',
              message: 'This trip has no request records in the demo state.',
              compact: true,
            )
          else
            for (final FreightRequest request in requests) ...<Widget>[
              AppCard(
                onTap: () => _showCargo(context, request, trip),
                padding: const EdgeInsets.all(13),
                elevated: false,
                child: Row(
                  children: <Widget>[
                    const IconBubble(
                      icon: Icons.inventory_2_outlined,
                      size: 38,
                      iconSize: 18,
                    ),
                    const SizedBox(width: 10),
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
                            '${request.id} • ${request.requesterBusiness}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.labelSmall?.copyWith(
                              color: AppColors.textSecondary,
                              fontSize: 10.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Text(
                          formatRupees(request.estimatedPrice),
                          style: text.labelMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                        Text(
                          formatWeight(request.weightKg),
                          style: text.labelSmall?.copyWith(
                            color: AppColors.textMuted,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: AppColors.textMuted,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 7),
            ],
          if (trip.notes.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            AppCard(
              padding: const EdgeInsets.all(14),
              color: AppColors.softCream,
              borderColor: const Color(0xFFF0E7D2),
              elevated: false,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Icon(
                    Icons.notes_rounded,
                    size: 18,
                    color: Color(0xFFA66B10),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      trip.notes,
                      style: text.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          if (active) ...<Widget>[
            FilledButton.icon(
              onPressed: () => context.push('/porter/route-control/${trip.id}'),
              icon: const Icon(Icons.alt_route_rounded, size: 19),
              label: const Text('Open dynamic route control'),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => context.push('/porter/return-loads'),
                    icon: const Icon(Icons.replay_rounded, size: 17),
                    label: const Text('Return loads'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () =>
                        context.push('/porter/deviation/${trip.id}'),
                    icon: const Icon(Icons.warning_amber_rounded, size: 17),
                    label: const Text('Deviation'),
                  ),
                ),
              ],
            ),
            if (trip.needsReoptimisation) ...<Widget>[
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: () => _heal(context, ref, trip),
                icon: const Icon(Icons.healing_rounded, size: 18),
                label: const Text('Self-heal remaining stops'),
              ),
            ],
            const SizedBox(height: 10),
            TextButton(
              onPressed: () => _cancel(context, ref, trip),
              style: TextButton.styleFrom(foregroundColor: AppColors.error),
              child: const Text('Cancel this trip'),
            ),
          ] else ...<Widget>[
            OutlinedButton.icon(
              onPressed: () => context.push('/porter/return-loads'),
              icon: const Icon(Icons.replay_rounded, size: 18),
              label: const Text('View return loads'),
            ),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
