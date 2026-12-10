import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/mock_geo.dart';
import '../../core/utils/locations.dart';
import '../../core/utils/trip_route_helper.dart';
import '../../core/api/error_mapper.dart';
import '../../l10n/l10n.dart';
import '../../models/app_location.dart';
import '../../models/trip_model.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/route_map.dart';

enum _Incident {
  blockage(Icons.block_rounded, 8.4, 22),
  failure(Icons.car_repair_rounded, 14.0, 35),
  collapse(Icons.dangerous_rounded, 58.0, 130);

  const _Incident(this.icon, this.extraKm, this.extraMin);

  final IconData icon;
  final double extraKm;
  final int extraMin;

  String localizedLabel(AppLocalizations l10n) => switch (this) {
    _Incident.blockage => l10n.rc_incidentRoadBlock,
    _Incident.failure => l10n.rc_incidentDriver,
    _Incident.collapse => l10n.rc_incidentBridge,
  };

  String localizedMessage(AppLocalizations l10n) => switch (this) {
    _Incident.blockage => l10n.rc_incidentRoadBlockDesc,
    _Incident.failure => l10n.rc_incidentDriverDesc,
    _Incident.collapse => l10n.rc_incidentBridgeDesc,
  };
}

class RouteControlScreen extends ConsumerStatefulWidget {
  const RouteControlScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<RouteControlScreen> createState() => _RouteControlScreenState();
}

class _RouteControlScreenState extends ConsumerState<RouteControlScreen> {
  _Incident _incident = _Incident.blockage;
  bool _active = false;
  bool _confirmed = false;
  bool _applying = false;
  String? _errorMessage;

  Future<void> _confirm(Trip trip) async {
    final l10n = context.l10n;
    setState(() {
      _applying = true;
      _errorMessage = null;
    });
    try {
      await ref
          .read(freightProvider.notifier)
          .confirmReroute(
            trip.id,
            additionalKm: _incident.extraKm,
            additionalMinutes: _incident.extraMin,
            reason: _incident.localizedLabel(l10n),
          );
    } catch (error) {
      if (mounted) {
        final String msg = friendlyErrorMessage(l10n, error);
        setState(() {
          _applying = false;
          _errorMessage = msg;
        });
        showAppSnackBar(
          context,
          msg,
          icon: Icons.error_outline_rounded,
          iconColor: AppColors.error,
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _applying = false;
      _confirmed = true;
    });
    showAppSnackBar(
      context,
      l10n.rc_confirmedSnack(
        _incident.extraKm.toStringAsFixed(0),
        _incident.extraMin,
      ),
      icon: Icons.alt_route_rounded,
    );
  }

  void _keepCurrent() {
    setState(() {
      _active = false;
      _confirmed = false;
    });
    showAppSnackBar(
      context,
      context.l10n.rc_liveNotConnected,
      icon: Icons.info_outline_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final Trip? trip = ref.watch(porterTripByIdProvider(widget.tripId));
    if (trip == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.rc_title)),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: ErrorState(
            title: l10n.dev_tripNotFound,
            message: l10n.rc_tripNotFoundMsg,
            onRetry: () => context.go('/porter/trips'),
          ),
        ),
      );
    }
    final TextTheme text = Theme.of(context).textTheme;
    final bool hasReturnLeg = trip.stops.any(
      (TripStop stop) => stop.isReturnLeg,
    );
    final List<AppLocation> route = MockGeo.uniqueLocations(<AppLocation>[
      trip.start,
      ...trip.stops.map((TripStop stop) => stop.location),
      hasReturnLeg ? trip.start : trip.end,
    ]);
    final List<AppLocation> alternative = MockGeo.uniqueLocations(<AppLocation>[
      trip.start,
      Locations.nelamangala,
      Locations.doddaballapur,
      trip.end,
    ]);
    final double newDistance = trip.distanceKm + _incident.extraKm;
    final int newDuration = trip.durationMin + _incident.extraMin;
    final int budgetMin =
        (MockGeo.directDurationMin(trip.start, trip.end) * 1.5).round();
    final bool infeasible = newDuration > budgetMin;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.rc_dynamicTitle),
        actions: <Widget>[
          IconButton(
            tooltip: l10n.dev_tripDetails,
            onPressed: () => context.push('/porter/trips/${trip.id}'),
            icon: const Icon(Icons.receipt_long_outlined, size: 20),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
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
                      const SizedBox(height: 2),
                      Text(
                        '${trip.vehicleNumber} • ${formatDuration(trip.durationMin)}',
                        style: text.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                SoftChip(
                  label: _confirmed
                      ? l10n.rc_rerouted
                      : _active
                      ? l10n.rc_incident
                      : l10n.rc_monitoring,
                  dense: true,
                  icon: _confirmed
                      ? Icons.check_circle_outline_rounded
                      : _active
                      ? Icons.warning_amber_rounded
                      : Icons.radar_rounded,
                  foreground: _confirmed
                      ? AppColors.success
                      : _active
                      ? AppColors.error
                      : AppColors.secondary,
                  background: _confirmed
                      ? AppColors.successLight
                      : _active
                      ? AppColors.errorLight
                      : AppColors.softBlue,
                ),
              ],
            ),
            const SizedBox(height: 12),
            RouteMap(
              route: route,
              markers: <RouteMarker>[
                RouteMarker(
                  location: trip.start,
                  kind: RouteMarkerKind.start,
                  code: 'A',
                  label: trip.start.town,
                ),
                for (final TripStop stop in trip.stops)
                  RouteMarker(
                    location: stop.location,
                    kind: stop.type == StopType.pickup
                        ? RouteMarkerKind.pickup
                        : stop.type == StopType.delivery
                        ? RouteMarkerKind.delivery
                        : RouteMarkerKind.waypoint,
                    code: 'S${stop.sequence}',
                    label: stop.location.town,
                  ),
                RouteMarker(
                  location: hasReturnLeg ? trip.start : trip.end,
                  kind: RouteMarkerKind.end,
                  code: hasReturnLeg ? 'A' : 'B',
                  label: hasReturnLeg ? trip.start.town : trip.end.town,
                ),
              ],
              height: 220,
              blockedSegmentIndex: _active && !_confirmed ? 1 : null,
              alternativeRoute: _active && !_confirmed ? alternative : null,
              progress: _confirmed ? 0.55 : 0.3,
            ),
            const SizedBox(height: 12),
            if (!_active && !_confirmed) ...<Widget>[
              InfoBanner(
                title: l10n.rc_monitoringOn,
                message: l10n.rc_monitoringDesc,
                tone: BannerTone.info,
                icon: Icons.radar_rounded,
              ),
              const SizedBox(height: 14),
              SectionHeader(
                title: l10n.rc_checkIssue,
                subtitle: l10n.rc_checkIssueSub,
              ),
              const SizedBox(height: 9),
              for (final _Incident incident in _Incident.values) ...<Widget>[
                AppCard(
                  onTap: () => setState(() {
                    _incident = incident;
                    _active = true;
                    _confirmed = false;
                  }),
                  padding: const EdgeInsets.all(14),
                  elevated: false,
                  child: Row(
                    children: <Widget>[
                      IconBubble(
                        icon: incident.icon,
                        color: incident == _Incident.blockage
                            ? AppColors.error
                            : const Color(0xFFA66B10),
                        background: incident == _Incident.blockage
                            ? AppColors.errorLight
                            : AppColors.warningLight,
                        size: 38,
                        iconSize: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              incident.localizedLabel(l10n),
                              style: text.titleSmall?.copyWith(fontSize: 13.5),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              l10n.rc_altSummary(
                                incident.extraKm.toStringAsFixed(0),
                                incident.extraMin,
                              ),
                              style: text.labelSmall?.copyWith(
                                color: AppColors.textSecondary,
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.play_circle_outline_rounded,
                        color: AppColors.primary,
                        size: 22,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              OutlinedButton.icon(
                onPressed: () => context.push('/porter/deviation/${trip.id}'),
                icon: const Icon(Icons.warning_amber_rounded, size: 18),
                label: Text(l10n.rc_openAlert),
              ),
            ] else if (_active && !_confirmed) ...<Widget>[
              InfoBanner(
                title: l10n.rc_detected(_incident.localizedLabel(l10n)),
                message: _incident.localizedMessage(l10n),
                tone: BannerTone.error,
                icon: _incident.icon,
              ),
              const SizedBox(height: 12),
              AppCard(
                padding: const EdgeInsets.all(15),
                elevated: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.rc_impactTitle,
                      style: text.titleSmall?.copyWith(fontSize: 13.5),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _Impact(
                            label: l10n.tripDetail_distance,
                            value: l10n.js_kmLabel(newDistance.round()),
                            helper:
                                '+${_incident.extraKm.toStringAsFixed(0)} km',
                          ),
                        ),
                        Expanded(
                          child: _Impact(
                            label: l10n.rc_duration,
                            value: formatDuration(newDuration),
                            helper: '+${_incident.extraMin} min',
                          ),
                        ),
                        Expanded(
                          child: _Impact(
                            label: l10n.rc_timeBudget,
                            value: formatDuration(budgetMin),
                            helper: l10n.rc_budgetFormula,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 11),
                    const Divider(height: 1),
                    const SizedBox(height: 9),
                    Text(
                      l10n.rc_altRouteLine(trip.start.town, trip.end.town),
                      style: text.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                        height: 1.45,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (_errorMessage != null) ...<Widget>[
                InfoBanner(
                  message: _errorMessage!,
                  tone: BannerTone.error,
                  icon: Icons.error_outline_rounded,
                  actionLabel: l10n.retry,
                  onAction: () => _confirm(trip),
                ),
                const SizedBox(height: 12),
              ],
              if (infeasible) ...<Widget>[
                InfoBanner(
                  title: l10n.rc_noFeasibleRoute,
                  message: l10n.rc_noFeasibleDesc(
                    formatDuration(newDuration),
                    formatDuration(budgetMin),
                  ),
                  tone: BannerTone.error,
                  icon: Icons.block_rounded,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _applying ? null : _keepCurrent,
                    icon: const Icon(Icons.visibility_outlined, size: 18),
                    label: Text(l10n.rc_keepCurrentRoute),
                  ),
                ),
              ] else ...<Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _applying ? null : _keepCurrent,
                        child: Text(l10n.rc_keepCurrent),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed: _applying ? null : () => _confirm(trip),
                        icon: _applying
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.alt_route_rounded, size: 18),
                        label: Text(
                          _applying ? l10n.rc_applying : l10n.rc_acceptAlt,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              Text(
                l10n.rc_dashedLineNote,
                textAlign: TextAlign.center,
                style: text.labelSmall?.copyWith(
                  color: AppColors.textMuted,
                  height: 1.5,
                ),
              ),
            ] else ...<Widget>[
              InfoBanner(
                title: l10n.rc_confirmedTitle,
                message: l10n.rc_confirmedMsg(
                  tripRouteTitleFromTrip(l10n, trip),
                  trip.distanceKm.round(),
                  formatDuration(trip.durationMin),
                ),
                tone: BannerTone.success,
                icon: Icons.check_circle_outline_rounded,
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
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => setState(() {
                        _active = false;
                        _confirmed = false;
                      }),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(l10n.rc_resetScenario),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () =>
                          context.push('/porter/deviation/${trip.id}'),
                      icon: const Icon(Icons.warning_amber_rounded, size: 18),
                      label: Text(l10n.rc_deviationAlert),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => context.push('/porter/trips/${trip.id}'),
                child: Text(l10n.rc_backToDetails),
              ),
            ],
            const SizedBox(height: 14),
            Text(
              l10n.rc_liveNotConnected,
              textAlign: TextAlign.center,
              style: text.labelSmall?.copyWith(
                color: AppColors.textMuted,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Impact extends StatelessWidget {
  const _Impact({
    required this.label,
    required this.value,
    required this.helper,
  });

  final String label;
  final String value;
  final String helper;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: text.labelSmall?.copyWith(
            fontSize: 9.5,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.titleSmall?.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          helper,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.labelSmall?.copyWith(
            fontSize: 9,
            color: AppColors.textMuted,
          ),
        ),
      ],
    );
  }
}
