import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/mock_geo.dart';
import '../../core/utils/locations.dart';
import '../../models/app_location.dart';
import '../../models/trip_model.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/route_map.dart';

enum _Incident {
  blockage(
    'Road blockage',
    Icons.block_rounded,
    8.4,
    22,
    'A tree fall and utility works have closed the Doddaballapur cross-road. The demo route is rerouted via Nelamangala.',
  ),
  failure(
    'Driver failure',
    Icons.car_repair_rounded,
    14.0,
    35,
    'The assigned driver reports a vehicle issue near Nelamangala. A handover and a revised corridor are required.',
  ),
  collapse(
    'Bridge collapse',
    Icons.dangerous_rounded,
    58.0,
    130,
    'A major culvert on the corridor has collapsed. The only detour adds far more time than the journey budget allows.',
  );

  const _Incident(
    this.label,
    this.icon,
    this.extraKm,
    this.extraMin,
    this.message,
  );

  final String label;
  final IconData icon;
  final double extraKm;
  final int extraMin;
  final String message;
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

  Future<void> _confirm(Trip trip) async {
    setState(() => _applying = true);
    await simulateDelay(duration: const Duration(milliseconds: 700));
    if (!mounted) return;
    try {
      await ref.read(freightProvider.notifier).confirmReroute(
          trip.id,
          additionalKm: _incident.extraKm,
          additionalMinutes: _incident.extraMin,
        );
    } catch (error) {
      if (mounted) {
        setState(() => _applying = false);
        showAppSnackBar(context, 'Could not update route: $error');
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
      'Alternative route confirmed • +${_incident.extraKm.toStringAsFixed(0)} km, +${_incident.extraMin} min.',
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
      'Live route monitoring is not connected.',
      icon: Icons.info_outline_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final Trip? trip = ref.watch(porterTripByIdProvider(widget.tripId));
    if (trip == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Route control')),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: ErrorState(
            title: 'Trip not found',
            message: 'Route control needs an active trip from the shared demo state.',
            onRetry: () => context.go('/porter/trips'),
          ),
        ),
      );
    }
    final TextTheme text = Theme.of(context).textTheme;
    final List<AppLocation> route = MockGeo.uniqueLocations(<AppLocation>[
      trip.start,
      ...trip.stops.map((TripStop stop) => stop.location),
      trip.end,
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
        title: const Text('Dynamic route control'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Trip details',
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
                        '${trip.id} • ${trip.vehicleNumber} • ${formatDuration(trip.durationMin)}',
                        style: text.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                SoftChip(
                  label: _confirmed
                      ? 'Rerouted'
                      : _active
                      ? 'Incident'
                      : 'Monitoring',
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
                  location: trip.end,
                  kind: RouteMarkerKind.end,
                  code: 'B',
                  label: trip.end.town,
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
                title: 'Corridor monitoring is on',
                message: 'This demo can inject a blockage, a driver failure or a bridge collapse into the active trip. You will see the impact before confirming a new route.',
                tone: BannerTone.info,
                icon: Icons.radar_rounded,
              ),
              const SizedBox(height: 14),
              const SectionHeader(
                title: 'Simulate an incident',
                subtitle: 'Both scenarios update the shared trip state',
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
                              incident.label,
                              style: text.titleSmall?.copyWith(fontSize: 13.5),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '+${incident.extraKm.toStringAsFixed(0)} km • +${incident.extraMin} min alternative',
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
                label: const Text('Open driver deviation alert'),
              ),
            ] else if (_active && !_confirmed) ...<Widget>[
              InfoBanner(
                title: '${_incident.label} detected',
                message: _incident.message,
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
                      'Impact if rerouted',
                      style: text.titleSmall?.copyWith(fontSize: 13.5),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _Impact(
                            label: 'Distance',
                            value: '${newDistance.round()} km',
                            helper:
                                '+${_incident.extraKm.toStringAsFixed(0)} km',
                          ),
                        ),
                        Expanded(
                          child: _Impact(
                            label: 'Duration',
                            value: formatDuration(newDuration),
                            helper: '+${_incident.extraMin} min',
                          ),
                        ),
                        Expanded(
                          child: _Impact(
                            label: 'Time budget',
                            value: formatDuration(budgetMin),
                            helper: '1.5 x direct ETA',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 11),
                    const Divider(height: 1),
                    const SizedBox(height: 9),
                    Text(
                      'Alternative: ${trip.start.town} → Nelamangala → Doddaballapur → ${trip.end.town}. Delivery windows are rechecked before confirmation.',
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
              if (infeasible) ...<Widget>[
                InfoBanner(
                  title: 'No feasible route found',
                  message:
                      'The alternative takes ${formatDuration(newDuration)}, which exceeds the ${formatDuration(budgetMin)} journey-time budget (1.5 x direct ETA). Delivery deadlines can no longer all be met, so RaahSetu refuses the plan instead of silently accepting it. Keep the current route and reschedule the affected stops.',
                  tone: BannerTone.error,
                  icon: Icons.block_rounded,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _applying ? null : _keepCurrent,
                    icon: const Icon(Icons.visibility_outlined, size: 18),
                    label: const Text('Keep current route'),
                  ),
                ),
              ] else ...<Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _applying ? null : _keepCurrent,
                        child: const Text('Keep current'),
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
                          _applying ? 'Applying…' : 'Accept alternative',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              Text(
                'The dashed line is the proposed detour. It is illustrative and not a live road closure.',
                textAlign: TextAlign.center,
                style: text.labelSmall?.copyWith(
                  color: AppColors.textMuted,
                  height: 1.5,
                ),
              ),
            ] else ...<Widget>[
              InfoBanner(
                title: 'Alternative route confirmed',
                message:
                    '${trip.id} now uses the revised corridor. Updated distance: ${trip.distanceKm.round()} km • ${formatDuration(trip.durationMin)}. The requester dashboard reflects the change.',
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
                      label: const Text('Reset scenario'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () =>
                          context.push('/porter/deviation/${trip.id}'),
                      icon: const Icon(Icons.warning_amber_rounded, size: 18),
                      label: const Text('Deviation alert'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => context.push('/porter/trips/${trip.id}'),
                child: const Text('Back to trip details'),
              ),
            ],
            const SizedBox(height: 14),
            Text(
              'Route control is a deterministic demo. No GPS, traffic feed or external routing service is contacted.',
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
