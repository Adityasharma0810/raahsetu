import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../models/trip_model.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/request_cards.dart';

enum _TripFilter {
  all('All'),
  upcoming('Upcoming'),
  inProgress('In progress'),
  completed('Completed'),
  cancelled('Cancelled');

  const _TripFilter(this.label);

  final String label;

  bool matches(Trip trip) {
    switch (this) {
      case _TripFilter.all:
        return true;
      case _TripFilter.upcoming:
        return trip.status == TripStatus.upcoming;
      case _TripFilter.inProgress:
        return trip.status == TripStatus.inProgress;
      case _TripFilter.completed:
        return trip.status == TripStatus.completed;
      case _TripFilter.cancelled:
        return trip.status == TripStatus.cancelled;
    }
  }
}

class PorterTripsScreen extends ConsumerStatefulWidget {
  const PorterTripsScreen({super.key});

  @override
  ConsumerState<PorterTripsScreen> createState() => _PorterTripsScreenState();
}

class _PorterTripsScreenState extends ConsumerState<PorterTripsScreen> {
  _TripFilter _filter = _TripFilter.all;

  void _heal(Trip trip) {
    final Trip? healed = ref
        .read(freightProvider.notifier)
        .selfHealTrip(trip.id);
    if (healed == null) {
      showAppSnackBar(
        context,
        'This trip can no longer be re-optimised.',
        icon: Icons.error_outline_rounded,
        iconColor: AppColors.error,
      );
      return;
    }
    showAppSnackBar(
      context,
      '${trip.id} re-sequenced for ${healed.stops.length} stops.',
      icon: Icons.healing_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Trip> all = ref.watch(porterTripsProvider);
    final List<Trip> visible = all
        .where(_filter.matches)
        .toList(growable: false);
    final int upcoming = all
        .where((Trip trip) => trip.status == TripStatus.upcoming)
        .length;
    final int completed = all
        .where((Trip trip) => trip.status == TripStatus.completed)
        .length;
    final List<Trip> healing = all
        .where((Trip trip) => trip.needsReoptimisation && trip.status.isActive)
        .toList();
    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            await simulateDelay(duration: const Duration(milliseconds: 550));
            if (!context.mounted) return;
            showAppSnackBar(context, 'Trips refreshed from demo state.');
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[
              PageIntro(
                eyebrow: 'Porter workspace',
                title: 'My trips',
                subtitle:
                    '$upcoming upcoming • $completed completed • ${all.length} total',
                trailing: IconButton(
                  tooltip: 'Plan a journey',
                  onPressed: () => context.push('/porter/journey-setup'),
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(42, 42),
                  ),
                  icon: const Icon(Icons.add_road_rounded, size: 21),
                ),
              ),
              const SizedBox(height: 14),
              if (healing.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InfoBanner(
                    title: '${healing.length} trip needs self-healing',
                    message: 'Cargo changed after a cancellation. Re-sequence the remaining stops without disturbing completed ones.',
                    tone: BannerTone.warning,
                    icon: Icons.healing_rounded,
                    actionLabel: 'Heal ${healing.first.id}',
                    onAction: () => _heal(healing.first),
                  ),
                ),
              SizedBox(
                height: 34,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: <Widget>[
                    for (final _TripFilter filter
                        in _TripFilter.values) ...<Widget>[
                      ChoiceChip(
                        label: Text(
                          filter == _TripFilter.all
                              ? '${filter.label} (${all.length})'
                              : filter.label,
                        ),
                        selected: _filter == filter,
                        onSelected: (_) => setState(() => _filter = filter),
                      ),
                      if (filter != _TripFilter.values.last)
                        const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (visible.isEmpty)
                EmptyState(
                  icon: Icons.route_outlined,
                  title: all.isEmpty
                      ? 'No trips yet'
                      : 'Nothing in this filter',
                  message: all.isEmpty
                      ? 'Accept a load or run the QCG-DPD optimiser to create your first multi-load trip.'
                      : 'Choose another status to see trips from the shared demo state.',
                  actionLabel: all.isEmpty ? 'Find loads' : 'Show all',
                  onAction: all.isEmpty
                      ? () => context.go('/porter/find')
                      : () => setState(() => _filter = _TripFilter.all),
                )
              else
                for (final Trip trip in visible) ...<Widget>[
                  TripCard(
                    trip: trip,
                    onTap: () => context.push('/porter/trips/${trip.id}'),
                  ),
                  if (trip.needsReoptimisation &&
                      trip.status.isActive) ...<Widget>[
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      onPressed: () => _heal(trip),
                      icon: const Icon(Icons.healing_rounded, size: 17),
                      label: const Text('Run self-healing re-optimisation'),
                    ),
                  ],
                  const SizedBox(height: 9),
                ],
              const SizedBox(height: 8),
              AppCard(
                padding: const EdgeInsets.all(14),
                elevated: false,
                color: AppColors.softGreen.withValues(alpha: 0.55),
                borderColor: const Color(0xFFD6E8DD),
                child: Row(
                  children: <Widget>[
                    const IconBubble(
                      icon: Icons.auto_awesome_rounded,
                      size: 38,
                      iconSize: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Build a full corridor in one run: the optimiser can combine up to three loads within your time and detour budget.',
                        style: text.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                          height: 1.45,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => context.push('/porter/optimiser'),
                      child: const Text('Optimise'),
                    ),
                  ],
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
