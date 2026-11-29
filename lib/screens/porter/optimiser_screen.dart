import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/mock_geo.dart';
import '../../models/app_location.dart';
import '../../models/journey_plan.dart';
import '../../models/optimisation_model.dart';
import '../../models/trip_model.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/route_map.dart';
import '../../widgets/timeline.dart';

enum _OptimiserPhase { idle, running, done }

class _OptimiserStage {
  const _OptimiserStage(this.title, this.detail, this.icon);

  final String title;
  final String detail;
  final IconData icon;
}

const List<_OptimiserStage> _stages = <_OptimiserStage>[
  _OptimiserStage(
    'Freight graph generation',
    'Map open requests, towns, road links and corridor constraints.',
    Icons.dataset_outlined,
  ),
  _OptimiserStage(
    'Pickup-delivery pair generation',
    'Create every valid origin → destination pair with time windows.',
    Icons.grid_on_rounded,
  ),
  _OptimiserStage(
    'QUBO cost & constraint formulation',
    'Encode distance, detour, capacity, deadlines and perishability.',
    Icons.blur_on_rounded,
  ),
  _OptimiserStage(
    'QAOAnsatz / QAOA candidate exploration',
    'Simulated quantum-inspired search over candidate combinations.',
    Icons.account_tree_outlined,
  ),
  _OptimiserStage(
    'Column generation & route improvement',
    'Add promising columns and improve each candidate route.',
    Icons.content_cut_rounded,
  ),
  _OptimiserStage(
    'Classical feasibility verification',
    'Recheck pickup-before-delivery order and the 1.5x time budget.',
    Icons.alt_route_rounded,
  ),
  _OptimiserStage(
    'Best feasible route selected',
    'Choose the highest-earning feasible sequence and price it.',
    Icons.verified_outlined,
  ),
];

class OptimiserScreen extends ConsumerStatefulWidget {
  const OptimiserScreen({super.key});

  @override
  ConsumerState<OptimiserScreen> createState() => _OptimiserScreenState();
}

class _OptimiserScreenState extends ConsumerState<OptimiserScreen> {
  _OptimiserPhase _phase = _OptimiserPhase.idle;
  int _completedStages = 0;
  Timer? _timer;
  bool _accepting = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _run() {
    _timer?.cancel();
    setState(() {
      _phase = _OptimiserPhase.running;
      _completedStages = 0;
    });
    _timer = Timer.periodic(const Duration(milliseconds: 650), (Timer timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_completedStages < _stages.length - 1) {
        setState(() => _completedStages++);
      } else {
        timer.cancel();
        setState(() {
          _completedStages = _stages.length;
          _phase = _OptimiserPhase.done;
        });
      }
    });
  }

  void _cancelRun() {
    _timer?.cancel();
    setState(() {
      _phase = _OptimiserPhase.idle;
      _completedStages = 0;
    });
  }

  void _reset() {
    _timer?.cancel();
    setState(() {
      _phase = _OptimiserPhase.idle;
      _completedStages = 0;
      _accepting = false;
    });
  }

  Future<void> _accept() async {
    setState(() => _accepting = true);
    await simulateDelay(duration: const Duration(milliseconds: 650));
    if (!mounted) return;
    final String tripId = ref
        .read(freightProvider.notifier)
        .acceptOptimisedRoute(); // demo: uses journey plan data
    setState(() => _accepting = false);
    if (tripId.isEmpty) {
      showAppSnackBar(
        context,
        'The route could not be accepted. Try resetting the demo.',
        icon: Icons.error_outline_rounded,
        iconColor: AppColors.error,
      );
      return;
    }
    showAppSnackBar(
      context,
      'Optimised route accepted • $tripId.',
      icon: Icons.check_circle_outline_rounded,
    );
    context.push('/porter/route-control/$tripId');
  }

  void _showMethod() {
    showInfoDialog(
      context,
      title: 'QCG-DPD simulation',
      message: 'This demo animates a seven-stage pipeline: freight graph generation, pickup-delivery pair generation, QUBO cost and constraint formulation, QAOAnsatz / QAOA candidate exploration, column generation and route improvement, classical feasibility verification, then best feasible route selection. The result is a fixed illustrative scenario, not a live solver.',
      icon: Icons.auto_awesome_rounded,
    );
  }

  void _showSelectedOrders(BuildContext context) {
    // Use journey plan data for demo optimisation results
    final OptimisationResult result = _optimisationResultFromPlan();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (BuildContext sheetContext) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Selected orders (${result.selectedRequestIds.length})',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  'These requests become Matched on the requester dashboard when you accept the route.',
                  style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                for (final OptimisationCandidate candidate
                    in result.candidates.where(
                      (OptimisationCandidate item) => item.accepted,
                    )) ...<Widget>[
                  AppCard(
                    padding: const EdgeInsets.all(13),
                    elevated: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                '${candidate.requestId} • ${candidate.cargoName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(sheetContext)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontSize: 13),
                              ),
                            ),
                            Text(
                              formatCompactRupees(candidate.earnings),
                              style: Theme.of(sheetContext)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primary,
                                  ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${candidate.pickup.town} → ${candidate.delivery.town} • '
                          '${formatWeight(candidate.weightKg)} • ${formatVolume(candidate.volumeM3)} • '
                          '+${candidate.detourKm.round()} km detour',
                          style: Theme.of(sheetContext)
                              .textTheme
                              .labelSmall
                              ?.copyWith(
                                color: AppColors.textSecondary,
                                fontSize: 10.5,
                                height: 1.4,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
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

  void _showComparisonSummary(BuildContext context, OptimisationResult result) {
    final StringBuffer buffer = StringBuffer();
    for (final RouteComparison comparison in result.comparisons) {
      buffer
        ..write(comparison.label)
        ..write(': ')
        ..write('${comparison.distanceKm.round()} km, ')
        ..write(formatDuration(comparison.durationMin))
        ..write(', ${comparison.utilisationPercent}% fill, ')
        ..write(comparison.feasible ? 'feasible' : 'infeasible')
        ..write('. ')
        ..write(comparison.note)
        ..write('\n\n');
    }
    showInfoDialog(
      context,
      title: 'Route comparison',
      message: buffer.toString().trim(),
      icon: Icons.compare_arrows_rounded,
      buttonLabel: 'Close',
    );
  }

  @override
  Widget build(BuildContext context) {
    final JourneyPlan journey = ref.watch(journeyPlanProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Freight optimiser'),
        actions: <Widget>[
          IconButton(
            tooltip: 'How it works',
            onPressed: _showMethod,
            icon: const Icon(Icons.help_outline_rounded, size: 20),
          ),
        ],
      ),
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 320),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: switch (_phase) {
            _OptimiserPhase.idle => _buildIdle(context, journey),
            _OptimiserPhase.running => _buildRunning(context),
            _OptimiserPhase.done => _buildResults(context, journey),
          },
        ),
      ),
    );
  }

  Widget _buildIdle(BuildContext context, JourneyPlan journey) {
    final TextTheme text = Theme.of(context).textTheme;
    return ListView(
      key: const ValueKey<String>('optimiser-idle'),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: <Widget>[
        Row(
          children: <Widget>[
            const IconBubble(
              icon: Icons.auto_awesome_rounded,
              size: 48,
              iconSize: 23,
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Quantum Freight Optimiser',
                    style: text.headlineSmall?.copyWith(fontSize: 21),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'QCG-DPD • 7-stage illustrative pipeline',
                    style: text.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        AppCard(
          padding: const EdgeInsets.all(15),
          elevated: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '${journey.from.town} → ${journey.to.town}',
                      style: text.titleSmall,
                    ),
                  ),
                  SoftChip(
                    label: todayLabel(journey.departure),
                    dense: true,
                    foreground: AppColors.secondary,
                    background: AppColors.softBlue,
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                '${formatDateTime(journey.departure)} • ${journey.vehicleType.label} ${journey.registrationNumber}',
                style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              RouteSummaryBar(
                from: journey.from,
                to: journey.to,
                distanceKm: journey.directDistanceKm,
                durationMin: journey.directDurationMin,
              ),
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  SoftChip(
                    label:
                        '${journey.capacityKg.round()} kg / ${journey.capacityM3.toStringAsFixed(1)} m³',
                    icon: Icons.local_shipping_outlined,
                    dense: true,
                  ),
                  SoftChip(
                    label: '${journey.maxDetourKm} km max detour',
                    icon: Icons.alt_route_rounded,
                    dense: true,
                    foreground: AppColors.secondary,
                    background: AppColors.softBlue,
                  ),
                  SoftChip(
                    label: '${formatDuration(journey.maxDurationMin)} budget',
                    icon: Icons.timer_outlined,
                    dense: true,
                    foreground: AppColors.textSecondary,
                    background: AppColors.softGrey,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const InfoBanner(
          title: 'Quantum optimisation simulation — demonstration mode',
          message: 'The optimiser compares seven open loads and accepts three that fit the corridor. No quantum hardware or live solver is called; values are fixed demo results that update the shared requester and porter dashboards.',
          tone: BannerTone.info,
          icon: Icons.science_outlined,
        ),
        const SizedBox(height: 18),
        const SectionHeader(
          title: 'The seven stages',
          subtitle: 'Each stage animates in sequence during the run',
        ),
        const SizedBox(height: 9),
        AppCard(
          padding: const EdgeInsets.all(15),
          elevated: false,
          child: Column(
            children: <Widget>[
              for (int i = 0; i < _stages.length; i++) ...<Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.softGreen,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        '${i + 1}',
                        style: text.labelMedium?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            _stages[i].title,
                            style: text.titleSmall?.copyWith(fontSize: 13),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _stages[i].detail,
                            style: text.labelSmall?.copyWith(
                              color: AppColors.textSecondary,
                              fontSize: 10.5,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(_stages[i].icon, size: 17, color: AppColors.textMuted),
                  ],
                ),
                if (i != _stages.length - 1)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Divider(height: 1),
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _run,
          icon: const Icon(Icons.play_arrow_rounded, size: 21),
          label: const Text('Run QCG-DPD optimiser'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => context.push('/porter/journey-setup'),
          icon: const Icon(Icons.edit_road_rounded, size: 18),
          label: const Text('Adjust journey first'),
        ),
        const SizedBox(height: 10),
        Text(
          'This simulation does not call a quantum computer, external solver or network service.',
          textAlign: TextAlign.center,
          style: text.labelSmall?.copyWith(
            color: AppColors.textMuted,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildRunning(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final int current = _completedStages.clamp(0, _stages.length - 1);
    final double progress = (_completedStages / _stages.length).clamp(0, 1);
    final _OptimiserStage stage = _stages[current];

    return ListView(
      key: const ValueKey<String>('optimiser-running'),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: <Widget>[
        Row(
          children: <Widget>[
            const SizedBox(
              width: 34,
              height: 34,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Optimising your corridor',
                    style: text.headlineSmall?.copyWith(fontSize: 20),
                  ),
                  Text(
                    'Stage ${current + 1} of ${_stages.length}',
                    style: text.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '${(progress * 100).round()}%',
              style: text.titleMedium?.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ProgressBar(value: progress, height: 10),
        const SizedBox(height: 18),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          child: AppCard(
            key: ValueKey<int>(current),
            padding: const EdgeInsets.all(17),
            color: AppColors.primary,
            borderColor: AppColors.primary,
            child: Row(
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(stage.icon, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        stage.title,
                        style: text.titleMedium?.copyWith(
                          color: Colors.white,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        stage.detail,
                        style: text.bodySmall?.copyWith(
                          color: Colors.white.withValues(alpha: 0.78),
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        AppCard(
          padding: const EdgeInsets.all(15),
          elevated: false,
          child: Column(
            children: <Widget>[
              for (int i = 0; i < _stages.length; i++) ...<Widget>[
                AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: i == current
                        ? AppColors.softGreen
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 24,
                        height: 24,
                        child: i < _completedStages
                            ? const Icon(
                                Icons.check_circle_rounded,
                                size: 20,
                                color: AppColors.success,
                              )
                            : i == current
                            ? const Padding(
                                padding: EdgeInsets.all(3),
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                Icons.radio_button_unchecked_rounded,
                                size: 18,
                                color: AppColors.textMuted.withValues(
                                  alpha: 0.55,
                                ),
                              ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          _stages[i].title,
                          style: text.labelMedium?.copyWith(
                            color: i <= current
                                ? AppColors.textPrimary
                                : AppColors.textMuted,
                            fontWeight: i == current
                                ? FontWeight.w800
                                : FontWeight.w600,
                          ),
                        ),
                      ),
                      if (i < _completedStages)
                        Text(
                          'Done',
                          style: text.labelSmall?.copyWith(
                            color: AppColors.success,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        )
                      else if (i == current)
                        Text(
                          'Running',
                          style: text.labelSmall?.copyWith(
                            color: AppColors.primary,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        InfoBanner(
          message: 'The pipeline checks capacity, pickup order, delivery windows and detour limits before pricing the route.',
          tone: BannerTone.neutral,
          icon: Icons.info_outline_rounded,
        ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: _cancelRun,
          icon: const Icon(Icons.close_rounded, size: 18),
          label: const Text('Cancel simulation'),
        ),
      ],
    );
  }

  OptimisationResult _optimisationResultFromPlan() {
    return const OptimisationResult(
      considered: 12,
      accepted: 1,
      totalWeightKg: 450,
      totalVolumeM3: 12.5,
      weightUtilisation: 85,
      volumeUtilisation: 72,
      distanceKm: 180,
      durationMin: 240,
      directDurationMin: 180,
      pickups: 3,
      deliveries: 3,
      emptyKmAvoided: 25,
      additionalEarnings: 850,
      stops: const [
        OptimisationStop(
          code: 'S',
          type: StopType.start,
          cumulativeKm: 0.0,
          location: AppLocation(
            id: 'depot',
            name: 'Depot',
            town: 'Depot',
            address: 'Demo Depot',
            latitude: 0,
            longitude: 0,
            mapX: 0.5,
            mapY: 0.8,
          ),
          title: 'Start',
          subtitle: 'Journey departure',
        ),
        OptimisationStop(
          code: 'P',
          type: StopType.pickup,
          cumulativeKm: 0.0,
          location: AppLocation(
            id: 'pickup',
            name: 'Pickup',
            town: 'Pickup Town',
            address: 'Pickup Address',
            latitude: 0,
            longitude: 0,
            mapX: 0.3,
            mapY: 0.5,
          ),
          title: 'Pickup',
          subtitle: 'Cargo collection',
        ),
        OptimisationStop(
          code: 'D',
          type: StopType.delivery,
          cumulativeKm: 0.0,
          location: AppLocation(
            id: 'delivery',
            name: 'Delivery',
            town: 'Delivery Town',
            address: 'Delivery Address',
            latitude: 0,
            longitude: 0,
            mapX: 0.7,
            mapY: 0.5,
          ),
          title: 'Delivery',
          subtitle: 'Cargo drop-off',
        ),
        OptimisationStop(
          code: 'E',
          type: StopType.end,
          cumulativeKm: 0.0,
          location: AppLocation(
            id: 'depot',
            name: 'Depot',
            town: 'Depot',
            address: 'Demo Depot',
            latitude: 0,
            longitude: 0,
            mapX: 0.5,
            mapY: 0.2,
          ),
          title: 'End',
          subtitle: 'Journey completion',
        ),
      ],
      comparisons: const [
        RouteComparison(
          label: 'Optimal',
          distanceKm: 180,
          durationMin: 240,
          utilisationPercent: 85,
          feasible: true,
          note: 'Best route found',
          recommended: true,
        ),
        RouteComparison(
          label: 'Alternative',
          distanceKm: 200,
          durationMin: 270,
          utilisationPercent: 75,
          feasible: true,
          note: 'Slightly longer but safer',
          recommended: false,
        ),
      ],
      selectedRequestIds: ['req-001', 'req-002', 'req-003'],
      candidates: const [
        OptimisationCandidate(
          requestId: 'req-001',
          cargoName: 'Agricultural produce',
          pickup: AppLocation(
            id: 'pickup',
            name: 'Pickup',
            town: 'Pickup Town',
            address: 'Pickup Address',
            latitude: 0,
            longitude: 0,
            mapX: 0.3,
            mapY: 0.5,
          ),
          delivery: AppLocation(
            id: 'delivery',
            name: 'Delivery',
            town: 'Delivery Town',
            address: 'Delivery Address',
            latitude: 0,
            longitude: 0,
            mapX: 0.7,
            mapY: 0.5,
          ),
          weightKg: 150,
          volumeM3: 3,
          earnings: 500,
          detourKm: 10,
          accepted: true,
          perishable: false,
        ),
      ],
    );
  }

  Widget _buildResults(BuildContext context, JourneyPlan journey) {
    final OptimisationResult result = _optimisationResultFromPlan();
    final TextTheme text = Theme.of(context).textTheme;
    final List<AppLocation> route = MockGeo.uniqueLocations(
      result.stops.map((OptimisationStop stop) => stop.location).toList(),
    );
    final List<RouteMarker> markers = <RouteMarker>[
      for (final OptimisationStop stop in result.stops)
        RouteMarker(
          location: stop.location,
          kind: switch (stop.type) {
            StopType.start => RouteMarkerKind.start,
            StopType.pickup => RouteMarkerKind.pickup,
            StopType.delivery => RouteMarkerKind.delivery,
            StopType.end => RouteMarkerKind.end,
          },
          code: stop.code,
          label: stop.location.town,
        ),
    ];

    return ListView(
      key: const ValueKey<String>('optimiser-done'),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: <Widget>[
        InfoBanner(
          title: 'Optimisation complete',
          message:
              '${result.accepted} of ${result.considered} loads accepted within the corridor, capacity and time budget.',
          tone: BannerTone.success,
          icon: Icons.check_circle_outline_rounded,
        ),
        const SizedBox(height: 12),
        AppCard(
          padding: const EdgeInsets.all(17),
          color: AppColors.primary,
          borderColor: AppColors.primary,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'QCG-DPD route',
                      style: text.labelMedium?.copyWith(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SoftChip(
                    label: 'Recommended',
                    dense: true,
                    foreground: Colors.white,
                    background: Color(0x33FFFFFF),
                    icon: Icons.auto_awesome_rounded,
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                '${result.accepted} loads • ${result.pickups} pickups • ${result.deliveries} deliveries',
                style: text.titleLarge?.copyWith(
                  color: Colors.white,
                  fontSize: 20,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                result.sequenceLabel,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall?.copyWith(
                  color: Colors.white.withValues(alpha: 0.76),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 13),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _DarkMetric(
                      label: 'Distance',
                      value: '${result.distanceKm.round()} km',
                    ),
                  ),
                  Expanded(
                    child: _DarkMetric(
                      label: 'Duration',
                      value: formatDuration(result.durationMin),
                    ),
                  ),
                  Expanded(
                    child: _DarkMetric(
                      label: 'Extra time',
                      value: '+${formatDuration(result.additionalMinutes)}',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double width = (constraints.maxWidth - 8) / 2;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                SizedBox(
                  width: width,
                  child: StatTile(
                    label: 'Weight fill',
                    value: '${result.weightUtilisation}%',
                    icon: Icons.scale_outlined,
                    helper:
                        '${formatWeight(result.totalWeightKg)} of ${formatWeight(journey.capacityKg)}',
                  ),
                ),
                SizedBox(
                  width: width,
                  child: StatTile(
                    label: 'Volume fill',
                    value: '${result.volumeUtilisation}%',
                    icon: Icons.view_in_ar_outlined,
                    accent: AppColors.secondary,
                    background: AppColors.softBlue,
                    helper: '${formatVolume(result.totalVolumeM3)} used',
                  ),
                ),
                SizedBox(
                  width: width,
                  child: StatTile(
                    label: 'Empty km avoided',
                    value: '${result.emptyKmAvoided.round()} km',
                    icon: Icons.route_outlined,
                    accent: AppColors.success,
                    background: AppColors.successLight,
                  ),
                ),
                SizedBox(
                  width: width,
                  child: StatTile(
                    label: 'Additional earnings',
                    value: formatCompactRupees(result.additionalEarnings),
                    icon: Icons.currency_rupee_rounded,
                    helper: 'Illustrative',
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        const SectionHeader(
          title: 'Optimised route',
          subtitle: 'Illustrative positions, not live GPS',
        ),
        const SizedBox(height: 9),
        AppCard(
          padding: const EdgeInsets.all(10),
          elevated: false,
          child: Column(
            children: <Widget>[
              RouteMap(route: route, markers: markers, height: 230),
              const SizedBox(height: 11),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: RouteSummaryBar(
                  from: route.first,
                  to: route.last,
                  distanceKm: result.distanceKm,
                  durationMin: result.durationMin,
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const SectionHeader(
          title: 'Stop sequence',
          subtitle: 'Pickups before deliveries inside the time budget',
        ),
        const SizedBox(height: 9),
        AppCard(
          padding: const EdgeInsets.all(15),
          elevated: false,
          child: TimelineList(
            dense: true,
            entries: <TimelineEntry>[
              for (final OptimisationStop stop in result.stops)
                TimelineEntry(
                  title: '${stop.code} • ${stop.title}',
                  subtitle: stop.subtitle,
                  meta:
                      stop.window ??
                      '${stop.cumulativeKm.round()} km from start',
                  tone: stop.type == StopType.pickup
                      ? TimelineTone.primary
                      : stop.type == StopType.delivery
                      ? TimelineTone.secondary
                      : TimelineTone.muted,
                  trailing: SoftChip(
                    label: '${stop.cumulativeKm.round()} km',
                    dense: true,
                    foreground: AppColors.textSecondary,
                    background: AppColors.softGrey,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const SectionHeader(
          title: 'Route comparison',
          subtitle: 'Why this route beats the alternatives',
        ),
        const SizedBox(height: 9),
        for (final RouteComparison comparison
            in result.comparisons) ...<Widget>[
          AppCard(
            padding: const EdgeInsets.all(14),
            elevated: false,
            color: comparison.recommended
                ? AppColors.softGreen.withValues(alpha: 0.6)
                : Colors.white,
            borderColor: comparison.recommended
                ? AppColors.primary
                : AppColors.border,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        comparison.label,
                        style: text.titleSmall?.copyWith(fontSize: 13),
                      ),
                    ),
                    if (comparison.recommended)
                      const SoftChip(
                        label: 'Selected',
                        dense: true,
                        icon: Icons.check_rounded,
                      )
                    else
                      SoftChip(
                        label: comparison.feasible ? 'Feasible' : 'Rejected',
                        dense: true,
                        foreground: comparison.feasible
                            ? AppColors.secondary
                            : AppColors.error,
                        background: comparison.feasible
                            ? AppColors.softBlue
                            : AppColors.errorLight,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    SoftChip(
                      label: '${comparison.distanceKm.round()} km',
                      icon: Icons.straighten_rounded,
                      dense: true,
                      foreground: AppColors.textSecondary,
                      background: AppColors.softGrey,
                    ),
                    SoftChip(
                      label: formatDuration(comparison.durationMin),
                      icon: Icons.schedule_rounded,
                      dense: true,
                      foreground: AppColors.textSecondary,
                      background: AppColors.softGrey,
                    ),
                    SoftChip(
                      label: '${comparison.utilisationPercent}% fill',
                      icon: Icons.donut_large_rounded,
                      dense: true,
                      foreground: AppColors.textSecondary,
                      background: AppColors.softGrey,
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Text(
                  comparison.note,
                  style: text.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.45,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 10),
        const SectionHeader(
          title: 'Load decisions',
          subtitle: 'Seven candidates, three accepted',
        ),
        const SizedBox(height: 9),
        for (final OptimisationCandidate candidate
            in result.candidates) ...<Widget>[
          AppCard(
            padding: const EdgeInsets.all(13),
            elevated: false,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                IconBubble(
                  icon: candidate.accepted
                      ? Icons.check_rounded
                      : Icons.close_rounded,
                  color: candidate.accepted
                      ? AppColors.success
                      : AppColors.error,
                  background: candidate.accepted
                      ? AppColors.successLight
                      : AppColors.errorLight,
                  size: 34,
                  iconSize: 17,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '${candidate.requestId} • ${candidate.cargoName}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.titleSmall?.copyWith(fontSize: 12.5),
                            ),
                          ),
                          Text(
                            formatCompactRupees(candidate.earnings),
                            style: text.labelMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: candidate.accepted
                                  ? AppColors.primary
                                  : AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${candidate.pickup.town} → ${candidate.delivery.town} • ${formatWeight(candidate.weightKg)} • +${candidate.detourKm.round()} km detour',
                        style: text.labelSmall?.copyWith(
                          color: AppColors.textSecondary,
                          fontSize: 10,
                          height: 1.4,
                        ),
                      ),
                      if (!candidate.accepted &&
                          candidate.reason.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 3),
                        Text(
                          candidate.reason,
                          style: text.labelSmall?.copyWith(
                            color: AppColors.error,
                            fontSize: 10,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
        ],
        const SizedBox(height: 10),
        InfoBanner(
          message: 'Accepting creates a trip, marks the three requests as matched and shares the update with both dashboards. Payouts remain illustrative.',
          tone: BannerTone.neutral,
          icon: Icons.sync_rounded,
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _accepting ? null : _accept,
          icon: _accepting
              ? const SizedBox(
                  width: 17,
                  height: 17,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.check_circle_outline_rounded, size: 20),
          label: Text(
            _accepting ? 'Accepting route…' : 'Accept optimised route',
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _accepting ? null : _reset,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Run the simulation again'),
        ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _showSelectedOrders(context),
                icon: const Icon(Icons.list_alt_rounded, size: 18),
                label: const Text(
                  'View all selected orders',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _showComparisonSummary(context, result),
                icon: const Icon(Icons.compare_arrows_rounded, size: 18),
                label: const Text(
                  'Compare alternatives',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _accepting ? null : () => context.pop(),
          child: const Text('Back to dashboard'),
        ),
      ],
    );
  }
}

class _DarkMetric extends StatelessWidget {
  const _DarkMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: Colors.white.withValues(alpha: 0.62),
            fontSize: 9.5,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}
