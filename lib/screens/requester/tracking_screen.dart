import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/phone_actions.dart';
import '../../core/utils/trip_route_helper.dart';
import '../../l10n/l10n.dart';
import '../../models/app_location.dart';
import '../../models/freight_state.dart';
import '../../providers/porter_provider.dart';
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
    final l10n = context.l10n;
    final ShipmentModel? shipment = ref.watch(
      requesterRequestByIdProvider(widget.requestId),
    );
    if (shipment == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.reqDetail_liveTracking)),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: ErrorState(
            title: l10n.reqDetail_shipmentNotFoundTitle,
            message: l10n.reqDetail_shipmentNotTrackable,
            onRetry: () => context.go('/requester/requests'),
          ),
        ),
      );
    }

    final AppLocation pickup = AppLocation.fromCoordinates(
      name: shipment.pickupLocation,
      lat: shipment.pickupLatitude,
      lng: shipment.pickupLongitude,
    );
    final AppLocation delivery = AppLocation.fromCoordinates(
      name: shipment.destination,
      lat: shipment.destinationLatitude,
      lng: shipment.destinationLongitude,
    );

    final TextTheme text = Theme.of(context).textTheme;
    final List<AppLocation> route = <AppLocation>[pickup, delivery];
    const double base = 0.2;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.reqDetail_liveTracking),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Center(
              child: SoftChip(
                label: l10n.reqDetail_simulated,
                dense: true,
                icon: Icons.science_outlined,
                foreground: AppColors.secondary,
                background: AppColors.softBlue,
              ),
            ),
          ),
          IconButton(
            tooltip: l10n.reqDetail_requestDetails,
            onPressed: () =>
                context.push('/requester/request/${shipment.id}'),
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
                      shipment.goodsType,
                      style: text.headlineSmall?.copyWith(fontSize: 21),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${localizeLocationName(l10n, shipment.pickupLocation)} → ${localizeLocationName(l10n, shipment.destination)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SoftChip(
                label: _arrived ? 'delivered' : (shipment.status ?? 'pending'),
                dense: true,
                foreground: _arrived ? AppColors.success : AppColors.textSecondary,
                background: _arrived ? AppColors.successLight : AppColors.softGrey,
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
              final double remainingKm = math.max(0, 50 * (1 - progress));
              final int remainingMin = remainingKm <= 0
                  ? 0
                  : (remainingKm / 42 * 60).round() + 6;
              final DateTime eta = DateTime.now().add(
                Duration(minutes: remainingMin),
              );
              final String normalizedStatus =
                  (shipment.status ?? 'pending').toLowerCase();
              final bool hasVehicleProgress = _arrived ||
                  normalizedStatus == 'in_transit' ||
                  normalizedStatus == 'in_progress' ||
                  normalizedStatus == 'matched' ||
                  normalizedStatus == 'accepted';
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Stack(
                    children: <Widget>[
                      RouteMap(
                        route: route,
                        height: 258,
                        progress: hasVehicleProgress ? progress : null,
                        markers: <RouteMarker>[
                          RouteMarker(
                            location: pickup,
                            kind: RouteMarkerKind.start,
                            label: pickup.town,
                          ),
                          RouteMarker(
                            location: delivery,
                            kind: RouteMarkerKind.end,
                            label: delivery.town,
                          ),
                        ],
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
                                    ? l10n.reqDetail_simulatedArrival
                                    : l10n.reqDetail_simulatedLiveTrip,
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
                                        ? l10n.reqDetail_arrivedAtDestination
                                        : l10n.reqDetail_arrivingIn(
                                            formatDuration(remainingMin),
                                          ),
                                    style: text.titleSmall?.copyWith(
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _arrived
                                        ? l10n.reqDetail_arrivedDetails(
                                            delivery.name,
                                            formatTime(eta),
                                          )
                                        : l10n.reqDetail_etaDetails(
                                            formatTime(eta),
                                            remainingKm.toStringAsFixed(1),
                                          ),
                                    style: text.bodySmall?.copyWith(
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SoftChip(
                              label: l10n.reqDetail_progressPercent(
                                '${(progress * 100).round()}',
                              ),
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
                              pickup.town,
                              style: text.labelSmall?.copyWith(
                                fontSize: 9.5,
                                color: AppColors.textMuted,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              delivery.town,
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
                    _arrived
                        ? l10n.reqDetail_replaySimulation
                        : l10n.reqDetail_simulationRunning,
                  ),
                ),
              ),
              if (hasValidPhone(
                ref.watch(nearbyPortersProvider).firstOrNull?.phone,
              )) ...<Widget>[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => launchPhoneCall(
                      context,
                      ref.read(nearbyPortersProvider).first.phone,
                    ),
                    icon: const Icon(Icons.call_outlined, size: 16),
                    label: Text(l10n.phone_callDriver),
                  ),
                ),
              ],
            ],
          ),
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
                    Text(l10n.reqDetail_tripDetails, style: text.titleSmall),
                  ],
                ),
                const SizedBox(height: 8),
                DetailRow(
                  label: l10n.reqDetail_goods,
                  value: shipment.goodsType,
                  icon: Icons.inventory_2_outlined,
                ),
                DetailRow(
                  label: l10n.reqDetail_route,
                  value: '${pickup.town} → ${delivery.town}',
                  icon: Icons.route_outlined,
                ),
                DetailRow(
                  label: l10n.reqDetail_pickupTime,
                  value: shipment.pickupTime,
                  icon: Icons.event_outlined,
                ),
                DetailRow(
                  label: l10n.reqDetail_deliveryDeadline,
                  value: shipment.deliveryDeadline,
                  icon: Icons.timer_outlined,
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
                    Text(l10n.reqDetail_checkpoints, style: text.titleSmall),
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
                          title: l10n.reqDetail_timelineRequestPublished,
                          subtitle: l10n.reqDetail_timelineShipperPosted,
                          meta: l10n.done,
                          tone: TimelineTone.success,
                          completed: true,
                        ),
                        TimelineEntry(
                          title: l10n.reqDetail_timelineCargoPickedUp,
                          subtitle: l10n.reqDetail_pickupSimulated(pickup.name),
                          meta: l10n.done,
                          tone: TimelineTone.success,
                          completed: progress >= 0.1,
                        ),
                        TimelineEntry(
                          title: l10n.reqDetail_timelineInTransit,
                          subtitle: progress >= 1
                              ? l10n.reqDetail_demoTripReached(delivery.town)
                              : l10n.reqDetail_movingAlongCorridor,
                          meta: progress >= 1
                              ? l10n.done
                              : l10n.reqDetail_live,
                          tone: TimelineTone.secondary,
                          completed: progress >= 1,
                        ),
                        TimelineEntry(
                          title: l10n.reqDetail_delivered,
                          subtitle: progress >= 1
                              ? l10n.reqDetail_simulatedProofGenerated(
                                  delivery.town,
                                )
                              : l10n.reqDetail_pendingDeadline(
                                  shipment.deliveryDeadline,
                                ),
                          meta: progress >= 1
                              ? l10n.done
                              : l10n.reqDetail_next,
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
                  onPressed: () => shareOnWhatsApp(
                    context,
                    message: l10n.phone_whatsappLoadMessage(
                      shipment.id,
                      shipment.goodsType,
                      shipment.quantityKg.round(),
                      shipment.pickupLocation,
                      shipment.destination,
                    ),
                  ),
                  icon: const Icon(Icons.share_outlined, size: 17),
                  label: Text(l10n.phone_shareWhatsApp),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _reportIssue(shipment),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                    side: const BorderSide(color: AppColors.error),
                  ),
                  icon: const Icon(Icons.report_outlined, size: 17),
                  label: Text(l10n.reqDetail_reportIssue),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          InfoBanner(
            title: l10n.reqDetail_aboutSimulationTitle,
            message: l10n.reqDetail_aboutSimulationMessage,
            tone: BannerTone.neutral,
            icon: Icons.science_outlined,
          ),
        ],
      ),
    );
  }

  Future<void> _reportIssue(ShipmentModel shipment) async {
    final l10n = context.l10n;
    final String? issue = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (BuildContext sheetContext) {
        final List<MapEntry<IconData, String>> issues =
            <MapEntry<IconData, String>>[
              MapEntry<IconData, String>(
                Icons.schedule_rounded,
                l10n.reqDetail_issueDriverDelayed,
              ),
              MapEntry<IconData, String>(
                Icons.location_off_outlined,
                l10n.reqDetail_issueOffRoute,
              ),
              MapEntry<IconData, String>(
                Icons.inventory_2_outlined,
                l10n.reqDetail_issueCargoDamaged,
              ),
              MapEntry<IconData, String>(
                Icons.call_outlined,
                l10n.reqDetail_issueCannotReachDriver,
              ),
              MapEntry<IconData, String>(
                Icons.more_horiz_rounded,
                l10n.reqDetail_issueOther,
              ),
            ];
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l10n.reqDetail_reportAnIssue,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 4),
              Text(
                l10n.reqDetail_reportIssueDemoMessage,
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
      l10n.reqDetail_issueNoted(issue, shipment.id),
      icon: Icons.check_circle_outline_rounded,
    );
  }
}
