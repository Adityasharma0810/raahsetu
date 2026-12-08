import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/utils/trip_route_helper.dart';
import '../../l10n/l10n.dart';
import '../../models/freight_state.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

enum _TripFilter {
  all,
  active,
  completed,
  cancelled;

  String localizedLabel(AppLocalizations l10n) => switch (this) {
        _TripFilter.all => l10n.trips_filterAll,
        _TripFilter.active => l10n.trips_filterActive,
        _TripFilter.completed => l10n.trips_filterCompleted,
        _TripFilter.cancelled => l10n.trips_filterCancelled,
      };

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
    showAppSnackBar(
      context,
      context.l10n.opt_notConnected,
      icon: Icons.info_outline_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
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
            showAppSnackBar(context, l10n.trips_refreshed);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[
              PageIntro(
                eyebrow: l10n.trips_eyebrow,
                title: l10n.trips_title,
                subtitle: l10n.trips_summary(active, completed, all.length),
                leadingIcon: Icons.route_rounded,
                trailing: IconButton(
                  tooltip: l10n.porterHome_planAJourney,
                  onPressed: () => context.push('/porter/journey-setup'),
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(48, 48),
                  ),
                  icon: const Icon(Icons.add_road_rounded, size: 21),
                ),
              ),
              const SizedBox(height: 14),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    for (final _TripFilter filter
                        in _TripFilter.values) ...<Widget>[
                      ChoiceChip(
                        label: Text(
                          filter == _TripFilter.all
                              ? '${filter.localizedLabel(l10n)} (${all.length})'
                              : filter.localizedLabel(l10n),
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
                      ? l10n.trips_noTripsYet
                      : l10n.trips_nothingInFilter,
                  message: all.isEmpty
                      ? l10n.trips_acceptFirstLoad
                      : l10n.trips_chooseAnotherFilter,
                  actionLabel: all.isEmpty
                      ? l10n.findLoads_title
                      : l10n.trips_showAll,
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
                        l10n.trips_combineLoadsNote,
                        style: text.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                          height: 1.45,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => context.push('/porter/optimiser'),
                      child: Text(l10n.trips_planRoute),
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

  static String _statusLabel(AppLocalizations l10n, String status) {
    switch (status) {
      case 'proposed':
        return l10n.trips_statusProposed;
      case 'accepted':
        return l10n.trips_statusAccepted;
      case 'in_transit':
        return l10n.trips_statusInProgress;
      case 'completed':
        return l10n.trips_statusCompleted;
      case 'cancelled':
        return l10n.trips_statusCancelled;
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
    final l10n = context.l10n;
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
                  formatTripRouteTitle(l10n, trip.stops),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SoftChip(
                label: _statusLabel(l10n, trip.status),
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
