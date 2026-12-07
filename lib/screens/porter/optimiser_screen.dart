import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../data/repositories/optimization_api_repository.dart';
import '../../models/freight_state.dart';
import '../../providers/freight_provider.dart';
import '../../models/app_location.dart';
import '../../widgets/route_map.dart';
import '../../widgets/pickers.dart';
import '../../l10n/l10n.dart';

/// Route planning screen: triggers the server-side QISA optimization and
/// displays the resulting trip proposals with route sequences, cost
/// allocations and unassigned shipments (with reasons).
///
/// Proposals are never confirmed here: acceptance happens explicitly from
/// the trip proposal card and only for the owning transporter.
class OptimiserScreen extends ConsumerStatefulWidget {
  const OptimiserScreen({super.key});

  @override
  ConsumerState<OptimiserScreen> createState() => _OptimiserScreenState();
}

class _OptimiserScreenState extends ConsumerState<OptimiserScreen> {
  bool _running = false;
  OptimizationRunResult? _lastRun;
  String? _error;
  final Map<String, TripProposalDetail> _details = <String, TripProposalDetail>{};

  Future<void> _runOptimization() async {
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final OptimizationRunResult result =
          await ref.read(freightProvider.notifier).runOptimization();
      final FreightState? freight = ref.read(freightProvider).valueOrNull;
      final List<TripModel> proposals = freight == null
          ? <TripModel>[]
          : freight.trips
              .where((TripModel trip) => trip.status == 'proposed')
              .toList();
      for (final TripModel trip in proposals) {
        try {
          _details[trip.id] =
              await ref.read(freightProvider.notifier).getProposalDetail(trip.id);
        } on Object {
          // Detail is optional enrichment; the card still renders from the
          // trip DTO if the detail call fails.
        }
      }
      if (mounted) {
        setState(() {
          _lastRun = result;
          _running = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = '$error';
          _running = false;
        });
      }
    }
  }

  Future<void> _accept(String tripId) async {
    try {
      await ref.read(freightProvider.notifier).acceptProposal(tripId);
      if (mounted) {
        showAppSnackBar(
          context,
          'Trip accepted — shipments are now booked on this route.',
          icon: Icons.check_circle_outline_rounded,
        );
        context.go('/porter/trips');
      }
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Acceptance failed: $error',
          icon: Icons.info_outline_rounded,
        );
      }
    }
  }

  Future<void> _reject(String tripId) async {
    try {
      await ref.read(freightProvider.notifier).rejectProposal(
            tripId,
            reason: 'Rejected from route planning screen',
          );
      if (mounted) {
        showAppSnackBar(
          context,
          'Proposal rejected — shipments released for re-optimization.',
          icon: Icons.undo_rounded,
        );
      }
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Rejection failed: $error',
          icon: Icons.info_outline_rounded,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final AsyncValue<FreightState> freight = ref.watch(freightProvider);
    final TextTheme text = Theme.of(context).textTheme;
    final FreightState? state = freight.valueOrNull;
    final List<TripModel> proposals = (state?.trips ?? const <TripModel>[])
        .where((TripModel trip) => trip.status == 'proposed')
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(l10n.opt_title)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: <Widget>[
            Text(
              'Quantum-inspired optimization',
              style: text.headlineSmall?.copyWith(fontSize: 21),
            ),
            const SizedBox(height: 4),
            Text(
              'Combines compatible pending shipments onto available vehicles '
              'with optimized pickup and delivery sequences. Proposals are '
              'created — nothing is confirmed automatically.',
              style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            if (_running)
              const Column(
                children: <Widget>[
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text(
                    'Running optimization… '
                    'combining shipments and sequencing routes.',
                  ),
                ],
              )
            else
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _runOptimization,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                  icon: const Icon(Icons.auto_awesome_rounded, size: 19),
                  label: const Text('Run optimization'),
                ),
              ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 12),
              _Banner(
                icon: Icons.error_outline_rounded,
                text: 'Optimization failed: $_error',
              ),
            ],
            if (_lastRun != null) ...<Widget>[
              const SizedBox(height: 16),
              _RunSummaryCard(result: _lastRun!),
            ],
            const SizedBox(height: 16),
            if (freight.isLoading && state == null)
              const Center(child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ))
            else if (proposals.isEmpty)
              _Banner(
                icon: Icons.inbox_outlined,
                text: _lastRun == null
                    ? 'No open proposals yet. Run optimization to combine '
                        'pending shipments into efficient trips.'
                    : 'No trip proposals were created for the current '
                        'shipments and vehicles.',
              )
            else
              for (final TripModel trip in proposals)
                _ProposalCard(
                  trip: trip,
                  detail: _details[trip.id],
                  onAccept: () => _accept(trip.id),
                  onReject: () => _reject(trip.id),
                ),
            if (_lastRun != null && _lastRun!.unassignedReasons.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Text('Unassigned shipments', style: text.titleMedium),
              const SizedBox(height: 4),
              for (final MapEntry<String, String> entry
                  in _lastRun!.unassignedReasons.entries)
                _Banner(
                  icon: Icons.inventory_2_outlined,
                  text: '${_shipmentLabel(state, entry.key)}: ${entry.value}',
                ),
            ],
          ],
        ),
      ),
    );
  }
}

String _shipmentLabel(FreightState? state, String shipmentId) {
  final ShipmentModel? shipment = state?.shipments
      .where((ShipmentModel candidate) => candidate.id == shipmentId)
      .firstOrNull;
  return shipment?.pickupLocation ?? 'Shipment ${shipmentId.substring(0, 8)}';
}

class _RunSummaryCard extends StatelessWidget {
  const _RunSummaryCard({required this.result});

  final OptimizationRunResult result;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(Icons.task_alt_rounded, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Run ${result.status} • ${result.algorithmName}'
                    '${result.algorithmVersion == null ? '' : ' (${result.algorithmVersion})'}',
                    style: text.titleSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${result.tripsCreated} trip(s) proposed • '
              '${result.shipmentsAssigned} shipment(s) assigned • '
              '${result.shipmentsUnassigned} unassigned'
              '${result.executionTimeMs == null ? '' : ' • ${result.executionTimeMs} ms'}',
              style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProposalCard extends StatelessWidget {
  const _ProposalCard({
    required this.trip,
    required this.detail,
    required this.onAccept,
    required this.onReject,
  });

  final TripModel trip;
  final TripProposalDetail? detail;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final List<ProposalStop> stops = detail?.stops ?? const <ProposalStop>[];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(Icons.local_shipping_rounded, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Trip proposal • ${trip.totalCargoKg?.round() ?? '?'} kg total',
                    style: text.titleSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${trip.distanceKm?.round() ?? '?'} km • '
              '${_durationLabel(trip.estimatedDurationHours)} • '
              'est. cost ${formatRupees(trip.estimatedTotalCost ?? 0)}'
              '${_utilizationLabel()}',
              style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
            if (stops.length >= 2) ...<Widget>[
              const SizedBox(height: 10),
              RouteMap(
                route: stops
                    .map((ProposalStop stop) => AppLocation.fromCoordinates(
                          name: stop.locationName,
                          lat: stop.latitude,
                          lng: stop.longitude,
                        ))
                    .toList(),
                markers: stops
                    .map((ProposalStop stop) => RouteMarker(
                          location: AppLocation.fromCoordinates(
                            name: stop.locationName,
                            lat: stop.latitude,
                            lng: stop.longitude,
                          ),
                          kind: stop.stopType == 'pickup'
                              ? RouteMarkerKind.pickup
                              : RouteMarkerKind.delivery,
                          label: stop.locationName,
                        ))
                    .toList(),
                height: 180,
              ),
              const SizedBox(height: 2),
              Text(
                'Stop order from the optimization engine — indicative map, '
                'not turn-by-turn navigation.',
                style: text.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
            if (stops.isNotEmpty) ...<Widget>[
              const SizedBox(height: 10),
              Text('Pickup & delivery sequence', style: text.labelLarge),
              const SizedBox(height: 4),
              for (final ProposalStop stop in stops)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 26,
                        child: Text('${stop.stopSequence}.',
                            style: text.bodySmall),
                      ),
                      Icon(
                        stop.stopType == 'pickup'
                            ? Icons.outbound_rounded
                            : Icons.move_down_rounded,
                        size: 14,
                        color: stop.stopType == 'pickup'
                            ? Colors.green
                            : Colors.deepOrange,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${stop.stopType == 'pickup' ? 'Pickup' : 'Delivery'} • '
                          '${stop.locationName}',
                          style: text.bodySmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            if (detail != null && detail!.allocations.isNotEmpty) ...<Widget>[
              const SizedBox(height: 10),
              Text('Cost allocation per shipment', style: text.labelLarge),
              const SizedBox(height: 4),
              for (final ProposalAllocation allocation in detail!.allocations)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          _shipmentLabelShort(allocation.shipmentId),
                          style: text.bodySmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        formatRupees(allocation.estimatedAmount ?? 0),
                        style: text.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onReject,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    label: const Text('Reject'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onAccept,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Accept'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Vehicle utilization for this proposal: total cargo vs vehicle capacity
  /// (capacity comes from the embedded vehicle row when present).
  String _utilizationLabel() {
    final Map<String, dynamic>? vehicle = trip.vehicle;
    final double? capacityKg = vehicle == null
        ? null
        : (vehicle['capacity_kg'] as num?)?.toDouble();
    final double? cargoKg = trip.totalCargoKg;
    if (capacityKg == null ||
        cargoKg == null ||
        capacityKg <= 0 ||
        cargoKg < 0) {
      return '';
    }
    final int percent = (cargoKg / capacityKg * 100).round();
    return ' • ${cargoKg.round()}/$capacityKg kg ($percent% utilized)';
  }

  String _durationLabel(double? hours) {
    if (hours == null) return 'duration ?';
    final int minutes = (hours * 60).round();
    if (minutes < 60) return '$minutes min';
    return '${(minutes / 60).toStringAsFixed(1)} h';
  }

  String _shipmentLabelShort(String shipmentId) =>
      'Shipment ${shipmentId.length > 8 ? shipmentId.substring(0, 8) : shipmentId}';
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
  }
}
