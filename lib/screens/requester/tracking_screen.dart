import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../data/mock/mock_locations.dart';
import '../../models/app_location.dart';
import '../../models/freight_request_model.dart';
import '../../providers/requester_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/route_map.dart';
import '../../widgets/timeline.dart';

class TrackingScreen extends ConsumerStatefulWidget {
  const TrackingScreen({super.key, required this.requestId});

  final String requestId;

  @override
  ConsumerState<TrackingScreen> createState() => _TrackingScreenState();
}

class _TrackingScreenState extends ConsumerState<TrackingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _arrived = false;
  bool _deviation = false;

  static const double _deviationKm = 6;
  static const int _deviationMin = 18;

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(vsync: this, duration: const Duration(seconds: 18))
          ..addStatusListener((AnimationStatus status) {
            if (status == AnimationStatus.completed && mounted) {
              setState(() => _arrived = true);
            }
          });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _restart() {
    setState(() => _arrived = false);
    _controller.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final FreightRequest? request = ref.watch(
      requesterRequestByIdProvider(widget.requestId),
    );
    if (request == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Live tracking')),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: ErrorState(
            title: 'Shipment not found',
            message: 'This shipment is no longer available to track.',
            onRetry: () => context.go('/requester/requests'),
          ),
        ),
      );
    }
    final TextTheme text = Theme.of(context).textTheme;
    final List<AppLocation> route = _buildRoute(request);
    final double base = request.progress.clamp(0.08, 0.94);
    final bool assigned = request.isAssigned;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Live tracking'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Center(
              child: SoftChip(
                label: 'SIMULATED',
                dense: true,
                icon: Icons.science_outlined,
                foreground: AppColors.secondary,
                background: AppColors.softBlue,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Request details',
            onPressed: () => context.push('/requester/request/${request.id}'),
            icon: const Icon(Icons.open_in_new_rounded, size: 19),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      request.cargoName,
                      style: text.headlineSmall?.copyWith(fontSize: 21),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${request.id} • ${request.porterName ?? 'Transporter'}',
                      style: text.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusChip(
                status: _arrived ? RequestStatus.delivered : request.status,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 14),
          AnimatedBuilder(
            animation: _controller,
            builder: (BuildContext context, Widget? child) {
              final double progress = _arrived
                  ? 1
                  : (base + (1 - base) * _controller.value).clamp(0.0, 1.0);
              final double remainingKm = math.max(
                0,
                request.distanceKm * (1 - progress),
              );
              final int remainingMin = remainingKm <= 0
                  ? 0
                  : (remainingKm / 42 * 60).round() + 6;
              final DateTime eta = DateTime.now().add(
                Duration(minutes: remainingMin),
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Stack(
                    children: <Widget>[
                      RouteMap(
                        route: route,
                        height: 258,
                        progress: progress,
                        markers: _markers(request, route),
                        showLegend: false,
                      ),
                      Positioned(
                        left: 10,
                        top: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(100),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: _arrived
                                      ? AppColors.success
                                      : AppColors.error,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _arrived
                                    ? 'Simulated arrival'
                                    : 'Simulated live trip',
                                style: text.labelSmall?.copyWith(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  AppCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    _arrived
                                        ? 'Arrived at destination'
                                        : 'Arriving in ${formatDuration(remainingMin)}',
                                    style: text.titleSmall?.copyWith(
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _arrived
                                        ? '${request.delivery.name} • demo time ${formatTime(eta)}'
                                        : 'ETA ${formatTime(eta)} • ${remainingKm.toStringAsFixed(1)} km remaining',
                                    style: text.bodySmall?.copyWith(
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SoftChip(
                              label: '${(progress * 100).round()}%',
                              dense: true,
                              foreground: AppColors.primary,
                              background: AppColors.softGreen,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        ProgressBar(value: progress, height: 8),
                        const SizedBox(height: 7),
                        Row(
                          children: <Widget>[
                            Text(
                              request.pickup.town,
                              style: text.labelSmall?.copyWith(
                                fontSize: 9.5,
                                color: AppColors.textMuted,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              request.delivery.town,
                              style: text.labelSmall?.copyWith(
                                fontSize: 9.5,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _arrived ? _restart : null,
                  icon: const Icon(Icons.replay_rounded, size: 17),
                  label: Text(
                    _arrived ? 'Replay simulation' : 'Simulation running',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => showInfoDialog(
                    context,
                    title: 'Call ${request.porterName ?? 'transporter'}',
                    message:
                        'This is a simulated call action. RaahSetu does not place real calls in the demo.\n\nDriver: ${request.porterName ?? 'Demo porter'}\nVehicle: ${request.vehicleNumber ?? 'Not assigned'}',
                    icon: Icons.call_outlined,
                    buttonLabel: 'Close',
                  ),
                  icon: const Icon(Icons.call_outlined, size: 16),
                  label: const Text('Call driver'),
                ),
              ),
            ],
          ),
          if (_deviation && assigned && !_arrived) ...<Widget>[
            const SizedBox(height: 10),
            InfoBanner(
              title: 'You are deviating from the assigned route',
              message:
                  'The simulated truck moved ${(_deviationKm).toStringAsFixed(0)} km off the planned corridor. Additional ETA about ${_deviationMin + 12} min. The transporter has been alerted to rejoin the route.',
              tone: BannerTone.warning,
              icon: Icons.warning_amber_rounded,
              actionLabel: 'Dismiss',
              onAction: () => setState(() => _deviation = false),
            ),
          ],
          if (assigned && !_arrived) ...<Widget>[
            const SizedBox(height: 10),
            Center(
              child: TextButton.icon(
                onPressed: () => setState(() => _deviation = !_deviation),
                icon: const Icon(Icons.route_rounded, size: 16),
                label: Text(
                  _deviation
                      ? 'Restore planned route'
                      : 'Simulate route deviation',
                ),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.textSecondary,
                  textStyle: text.labelMedium,
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.local_shipping_outlined,
                      size: 18,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 6),
                    Text('Trip details', style: text.titleSmall),
                  ],
                ),
                const SizedBox(height: 8),
                DetailRow(
                  label: 'Transporter',
                  value: request.porterName ?? 'Not assigned',
                  icon: Icons.person_outline_rounded,
                ),
                DetailRow(
                  label: 'Vehicle',
                  value: assigned
                      ? '${request.vehicleType ?? 'Vehicle'} • ${request.vehicleNumber ?? ''}'
                      : 'Assigned after matching',
                  icon: Icons.local_shipping_outlined,
                ),
                DetailRow(
                  label: 'Route',
                  value: '${request.pickup.town} → ${request.delivery.town}',
                  icon: Icons.route_outlined,
                ),
                DetailRow(
                  label: 'Road distance',
                  value: '${request.distanceKm.round()} km (illustrative)',
                  icon: Icons.straighten_rounded,
                ),
                DetailRow(
                  label: 'Pickup window',
                  value:
                      '${formatDate(request.pickupDate)} • ${request.pickupWindow}',
                  icon: Icons.event_outlined,
                ),
                DetailRow(
                  label: 'Delivery deadline',
                  value: formatDateTime(request.deliveryDeadline),
                  icon: Icons.timer_outlined,
                ),
                if (!assigned)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: InfoBanner(
                      message: 'No transporter is assigned yet, so this is a preview simulation. Assign a porter to make the trip live in the demo state.',
                      tone: BannerTone.warning,
                      icon: Icons.info_outline_rounded,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.timeline_rounded,
                      size: 18,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 6),
                    Text('Checkpoints', style: text.titleSmall),
                  ],
                ),
                const SizedBox(height: 12),
                AnimatedBuilder(
                  animation: _controller,
                  builder: (BuildContext context, Widget? child) {
                    final double progress = _arrived
                        ? 1
                        : (base + (1 - base) * _controller.value).clamp(
                            0.0,
                            1.0,
                          );
                    return TimelineList(
                      entries: <TimelineEntry>[
                        TimelineEntry(
                          title: 'Request published',
                          subtitle:
                              '${request.requesterName} • ${relativeTime(request.createdAt)}',
                          meta: 'Done',
                          tone: TimelineTone.success,
                          completed: true,
                        ),
                        TimelineEntry(
                          title: 'Cargo picked up',
                          subtitle:
                              '${request.pickup.name} • simulated load completed',
                          meta: 'Done',
                          tone: TimelineTone.success,
                          completed: progress >= 0.1,
                        ),
                        TimelineEntry(
                          title: 'In transit',
                          subtitle: progress >= 1
                              ? 'Demo trip reached ${request.delivery.town}.'
                              : 'Moving along the illustrative corridor.',
                          meta: progress >= 1 ? 'Done' : 'Live',
                          tone: TimelineTone.secondary,
                          completed: progress >= 1,
                        ),
                        TimelineEntry(
                          title: 'Delivered',
                          subtitle: progress >= 1
                              ? 'Simulated proof of delivery generated for ${request.delivery.town}.'
                              : 'Pending • deadline ${formatDateTime(request.deliveryDeadline)}',
                          meta: progress >= 1 ? 'Done' : 'Next',
                          tone: progress >= 1
                              ? TimelineTone.success
                              : TimelineTone.muted,
                          completed: progress >= 1,
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(
                      ClipboardData(
                        text:
                            'RaahSetu demo tracking link for ${request.id}: raahsetu://track/${request.id}',
                      ),
                    );
                    showAppSnackBar(
                      context,
                      'Demo tracking link copied. It is not a real web link.',
                      icon: Icons.link_rounded,
                    );
                  },
                  icon: const Icon(Icons.share_outlined, size: 17),
                  label: const Text('Share link'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _reportIssue(request),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                    side: const BorderSide(color: AppColors.error),
                  ),
                  icon: const Icon(Icons.report_outlined, size: 17),
                  label: const Text('Report issue'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const InfoBanner(
            title: 'About this simulation',
            message: 'The truck marker is animated with a local timer. No GPS, maps, network or real transporter data is used. Refreshing or restarting the app restores the demo state.',
            tone: BannerTone.neutral,
            icon: Icons.science_outlined,
          ),
        ],
      ),
    );
  }

  Future<void> _reportIssue(FreightRequest request) async {
    final String? issue = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (BuildContext sheetContext) {
        final List<MapEntry<IconData, String>> issues =
            <MapEntry<IconData, String>>[
              const MapEntry<IconData, String>(
                Icons.schedule_rounded,
                'Driver is delayed',
              ),
              const MapEntry<IconData, String>(
                Icons.location_off_outlined,
                'Truck appears off route',
              ),
              const MapEntry<IconData, String>(
                Icons.inventory_2_outlined,
                'Cargo looks damaged',
              ),
              const MapEntry<IconData, String>(
                Icons.call_outlined,
                'Cannot reach driver',
              ),
              const MapEntry<IconData, String>(
                Icons.more_horiz_rounded,
                'Other issue',
              ),
            ];
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Report an issue',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 4),
              Text(
                'Demo only — nothing is sent to a real support team.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              ...issues.map(
                (MapEntry<IconData, String> issue) => ListTile(
                  onTap: () => Navigator.of(sheetContext).pop(issue.value),
                  leading: Icon(issue.key, color: AppColors.textSecondary),
                  title: Text(issue.value),
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
    if (issue == null || !mounted) return;
    showAppSnackBar(
      context,
      '“$issue” noted for ${request.id}. This demo does not contact support.',
      icon: Icons.check_circle_outline_rounded,
    );
  }

  List<AppLocation> _buildRoute(FreightRequest request) {
    final double midX = (request.pickup.mapX + request.delivery.mapX) / 2;
    final double midY = (request.pickup.mapY + request.delivery.mapY) / 2;
    AppLocation? waypoint;
    double best = 0.3;
    for (final AppLocation location in MockLocations.all) {
      if (location.id == request.pickup.id ||
          location.id == request.delivery.id) {
        continue;
      }
      final double dx = location.mapX - midX;
      final double dy = location.mapY - midY;
      final double distance = math.sqrt(dx * dx + dy * dy);
      if (distance < best) {
        best = distance;
        waypoint = location;
      }
    }
    if (waypoint == null) {
      return <AppLocation>[request.pickup, request.delivery];
    }
    return <AppLocation>[request.pickup, waypoint, request.delivery];
  }

  List<RouteMarker> _markers(FreightRequest request, List<AppLocation> route) {
    return <RouteMarker>[
      RouteMarker(
        location: request.pickup,
        kind: RouteMarkerKind.start,
        label: request.pickup.town,
      ),
      for (int i = 1; i < route.length - 1; i++)
        RouteMarker(
          location: route[i],
          kind: RouteMarkerKind.waypoint,
          label: route[i].town,
        ),
      RouteMarker(
        location: request.delivery,
        kind: RouteMarkerKind.end,
        label: request.delivery.town,
      ),
    ];
  }
}
