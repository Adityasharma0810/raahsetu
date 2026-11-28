import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../models/freight_state.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

enum _TripFilter {
  all('All'),
  active('Active'),
  completed('Completed'),
  cancelled('Cancelled');

  const _TripFilter(this.label);

  final String label;

  bool matches(TripModel trip) {
    switch (this) {
      case _TripFilter.all:
        return true;
      case _TripFilter.active:
        return trip.status == 'proposed' ||
            trip.status == 'accepted' ||
            trip.status == 'in_transit';
      case _TripFilter.completed:
        return trip.status == 'completed';
      case _TripFilter.cancelled:
        return trip.status == 'cancelled';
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

  void _selfHeal(TripModel trip) {
    // selfHealTrip returns dynamic null placeholder - show feedback
    ref.read(freightProvider.notifier).selfHealTrip(trip.id);
    showAppSnackBar(
      context,
      'Self-heal requested for ${trip.id}.',
      icon: Icons.healing_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<TripModel> all = ref.watch(porterTripsProvider);
    final List<TripModel> visible =
        all.where(_filter.matches).toList(growable: false);
    final int active = all
        .where((TripModel t) =>
            t.status == 'proposed' ||
            t.status == 'accepted' ||
            t.status == 'in_transit')
        .length;
    final int completed =
        all.where((TripModel t) => t.status == 'completed').length;
    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            await ref.read(freightProvider.notifier).refresh();
            if (!context.mounted) return;
            showAppSnackBar(context, 'Trips refreshed.');
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[
              PageIntro(
                eyebrow: 'Porter workspace',
                title: 'My trips',
                subtitle:
                    '$active active • $completed completed • ${all.length} total',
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
                  title: all.isEmpty ? 'No trips yet' : 'Nothing in this filter',
                  message: all.isEmpty
                      ? 'Accept a load to create your first trip.'
                      : 'Choose another filter to see trips.',
                  actionLabel: all.isEmpty ? 'Find loads' : 'Show all',
                  onAction: all.isEmpty
                      ? () => context.go('/porter/find')
                      : () => setState(() => _filter = _TripFilter.all),
                )
              else
                for (final TripModel trip in visible) ...<Widget>[
                  _TripModelCard(
                    trip: trip,
                    onTap: () => context.push('/porter/trips/${trip.id}'),
                    onSelfHeal: () => _selfHeal(trip),
                  ),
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
                        'Build a full corridor in one run: the optimiser can '
                        'combine up to three loads within your time and detour '
                        'budget.',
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

class _TripModelCard extends StatelessWidget {
  const _TripModelCard({
    required this.trip,
    this.onTap,
    this.onSelfHeal,
  });

  final TripModel trip;
  final VoidCallback? onTap;
  final VoidCallback? onSelfHeal;

  static String _statusLabel(String status) {
    switch (status) {
      case 'proposed':
        return 'Proposed';
      case 'accepted':
        return 'Accepted';
      case 'in_transit':
        return 'In progress';
      case 'completed':
        return 'Completed';
      case 'cancelled':
        return 'Cancelled';
      default:
        return status;
    }
  }

  static Color _statusColor(String status) {
    switch (status) {
      case 'proposed':
      case 'accepted':
        return AppColors.secondary;
      case 'in_transit':
        return AppColors.primary;
      case 'completed':
        return AppColors.success;
      case 'cancelled':
        return AppColors.error;
      default:
        return AppColors.textMuted;
    }
  }

  static Color _statusBackground(String status) {
    switch (status) {
      case 'proposed':
      case 'accepted':
        return AppColors.softBlue;
      case 'in_transit':
        return AppColors.softGreen;
      case 'completed':
        return AppColors.successLight;
      case 'cancelled':
        return AppColors.errorLight;
      default:
        return AppColors.softGrey;
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return AppCard(
      onTap: onTap,
      elevated: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  trip.id,
                  style: text.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.textSecondary,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
              SoftChip(
                label: _statusLabel(trip.status),
                dense: true,
                foreground: _statusColor(trip.status),
                background: _statusBackground(trip.status),
                icon: trip.status == 'completed'
                    ? Icons.check_circle_outline_rounded
                    : Icons.local_shipping_outlined,
              ),
            ],
          ),
          if (trip.description != null && trip.description!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              trip.description!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.bodySmall
                  ?.copyWith(color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: <Widget>[
              if (trip.distanceKm != null)
                _InfoChip(
                  icon: Icons.route_outlined,
                  label: '${trip.distanceKm!.toStringAsFixed(1)} km',
                ),
              if (trip.totalCargoKg != null)
                _InfoChip(
                  icon: Icons.scale_outlined,
                  label: '${trip.totalCargoKg!.round()} kg',
                ),
              if (trip.estimatedTotalCost != null)
                _InfoChip(
                  icon: Icons.currency_rupee_rounded,
                  label:
                      '\u20B9${trip.estimatedTotalCost!.toStringAsFixed(0)}',
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return SoftChip(
      label: label,
      icon: icon,
      dense: true,
      foreground: AppColors.textSecondary,
      background: AppColors.softGrey,
    );
  }
}
