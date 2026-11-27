import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/mock_geo.dart';
import '../../data/mock/mock_locations.dart';
import '../../models/app_location.dart';
import '../../models/porter_model.dart';
import '../../models/trip_model.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/route_map.dart';

class DeviationAlertScreen extends ConsumerStatefulWidget {
  const DeviationAlertScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<DeviationAlertScreen> createState() =>
      _DeviationAlertScreenState();
}

class _DeviationAlertScreenState extends ConsumerState<DeviationAlertScreen> {
  String _reason = 'Traffic';
  bool _acknowledged = false;
  bool _resolving = false;

  static const List<String> _reasons = <String>[
    'Traffic',
    'Road closure',
    'Driver error',
    'Unknown',
  ];

  Future<void> _acceptDetour(Trip trip) async {
    setState(() => _resolving = true);
    await simulateDelay(duration: const Duration(milliseconds: 600));
    if (!mounted) return;
    ref
        .read(freightProvider.notifier)
        .confirmReroute(trip.id, additionalKm: 4.2, additionalMinutes: 18);
    setState(() {
      _resolving = false;
      _acknowledged = true;
    });
    showAppSnackBar(
      context,
      'Detour accepted • +4.2 km, +18 min recorded on ${trip.id}.',
      icon: Icons.alt_route_rounded,
    );
    context.pop();
  }

  void _callDriver(PorterModel porter) {
    showInfoDialog(
      context,
      title: 'Call ${porter.name}',
      message:
          'Demo call to ${porter.phone}. No phone call is placed and no contact data leaves the app.',
      icon: Icons.call_outlined,
      buttonLabel: 'Close',
    );
  }

  void _returnToRoute() {
    setState(() => _acknowledged = true);
    showAppSnackBar(
      context,
      'Return-to-route instruction sent to the driver (simulated).',
      icon: Icons.navigation_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final Trip? trip = ref.watch(porterTripByIdProvider(widget.tripId));
    final PorterModel porter = ref.watch(currentPorterProvider);
    if (trip == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Deviation alert')),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: ErrorState(
            title: 'Trip not found',
            message: 'Deviation alerts need an active trip. Return to My Trips to choose one.',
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

    return Scaffold(
      appBar: AppBar(
        title: const Text('Driver deviation alert'),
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
            AppCard(
              padding: const EdgeInsets.all(16),
              color: AppColors.errorLight,
              borderColor: const Color(0xFFF3D2D2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const IconBubble(
                    icon: Icons.warning_amber_rounded,
                    color: AppColors.error,
                    background: Colors.white,
                    size: 46,
                    iconSize: 23,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Driver is 4.2 km off the planned route',
                          style: text.titleMedium?.copyWith(
                            color: AppColors.error,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Detected near Nelamangala at ${formatTime(DateTime.now())}. Estimated delay: 18 min. Trip ${trip.id}.',
                          style: text.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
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
                RouteMarker(
                  location: MockLocations.nelamangala,
                  kind: RouteMarkerKind.waypoint,
                  code: '!',
                  label: 'Current position',
                ),
                RouteMarker(
                  location: trip.end,
                  kind: RouteMarkerKind.end,
                  code: 'B',
                  label: trip.end.town,
                ),
              ],
              height: 220,
              progress: 0.44,
            ),
            const SizedBox(height: 12),
            AppCard(
              padding: const EdgeInsets.all(14),
              elevated: false,
              child: Row(
                children: <Widget>[
                  AvatarCircle(
                    name: porter.name,
                    initials: porter.initials,
                    size: 42,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          porter.name,
                          style: text.titleSmall?.copyWith(fontSize: 13.5),
                        ),
                        Text(
                          '${porter.vehicle.type.label} • ${porter.vehicle.registrationNumber}',
                          style: text.labelSmall?.copyWith(
                            color: AppColors.textSecondary,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Call driver',
                    onPressed: () => _callDriver(porter),
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.softGreen,
                      foregroundColor: AppColors.primary,
                      minimumSize: const Size(40, 40),
                    ),
                    icon: const Icon(Icons.call_outlined, size: 19),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const SectionHeader(
              title: 'Reported reason',
              subtitle: 'Used in the demo route review',
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final String reason in _reasons)
                  ChoiceChip(
                    label: Text(reason),
                    selected: _reason == reason,
                    onSelected: (_) => setState(() => _reason = reason),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            InfoBanner(
              message: 'The driver remains on the current road until you either return them to the plan or accept the detour. Confirming the detour updates the trip distance, duration and porter notifications.',
              tone: BannerTone.warning,
              icon: Icons.info_outline_rounded,
            ),
            const SizedBox(height: 16),
            if (!_acknowledged) ...<Widget>[
              FilledButton.icon(
                onPressed: () => _returnToRoute(),
                icon: const Icon(Icons.navigation_rounded, size: 19),
                label: const Text('Instruct driver to return'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _resolving ? null : () => _acceptDetour(trip),
                icon: _resolving
                    ? const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.alt_route_rounded, size: 18),
                label: Text(
                  _resolving ? 'Recording detour…' : 'Accept detour & re-route',
                ),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => showAppSnackBar(
                  context,
                  'Alert sent to ${porter.name} (simulated).',
                  icon: Icons.sms_outlined,
                ),
                icon: const Icon(Icons.sms_outlined, size: 18),
                label: const Text('Send an alert to the driver'),
              ),
            ] else ...<Widget>[
              InfoBanner(
                title: 'Deviation handled',
                message: 'The alert has been acknowledged and the trip reflects the latest instruction. Open route control to review the alternative corridor.',
                tone: BannerTone.success,
                icon: Icons.check_circle_outline_rounded,
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () =>
                    context.push('/porter/route-control/${trip.id}'),
                icon: const Icon(Icons.alt_route_rounded, size: 18),
                label: const Text('Open route control'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => context.push('/porter/trips/${trip.id}'),
                child: const Text('Back to trip'),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              'This is a scripted safety alert. No live driver tracking, SMS or phone service is connected.',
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
