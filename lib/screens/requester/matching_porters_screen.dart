import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../models/app_location.dart';
import '../../models/freight_state.dart';
import '../../models/porter_model.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../providers/requester_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/request_cards.dart';
import '../../widgets/route_map.dart';

class MatchingPortersScreen extends ConsumerStatefulWidget {
  const MatchingPortersScreen({super.key, required this.requestId});

  final String requestId;

  @override
  ConsumerState<MatchingPortersScreen> createState() =>
      _MatchingPortersScreenState();
}

class _MatchingPortersScreenState
    extends ConsumerState<MatchingPortersScreen> {
  int _filter = 0;
  bool _assigning = false;

  @override
  Widget build(BuildContext context) {
    final ShipmentModel? shipment = ref.watch(
      requesterRequestByIdProvider(widget.requestId),
    );
    if (shipment == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Matching transporters')),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: ErrorState(
            title: 'Request not found',
            message: 'This request is no longer available for matching.',
            onRetry: () => context.go('/requester/requests'),
          ),
        ),
      );
    }
    final TextTheme text = Theme.of(context).textTheme;
    final List<PorterModel> porters = ref.watch(nearbyPortersProvider).where((
      PorterModel porter,
    ) {
      if (_filter == 1) {
        return porter.availableSpaceKg >= shipment.quantityKg;
      }
      return true;
    }).toList();
    if (_filter == 2) {
      porters.sort(
        (PorterModel a, PorterModel b) => a.etaMinutes.compareTo(b.etaMinutes),
      );
    }
    final int fitting = ref
        .watch(nearbyPortersProvider)
        .where(
          (PorterModel porter) =>
              porter.availableSpaceKg >= shipment.quantityKg,
        )
        .length;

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

    return Scaffold(
      appBar: AppBar(
        title: const Text('Matching transporters'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Request details',
            onPressed: () =>
                context.push('/requester/request/${shipment.id}'),
            icon: const Icon(Icons.open_in_new_rounded, size: 19),
          ),
        ],
      ),
      body: Stack(
        children: <Widget>[
          ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 26),
            children: <Widget>[
              AppCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            shipment.goodsType,
                            style: text.titleSmall,
                          ),
                        ),
                        SoftChip(
                          label: shipment.status ?? 'pending',
                          dense: true,
                          foreground: AppColors.textSecondary,
                          background: AppColors.softGrey,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    RouteSummaryBar(
                      from: pickup,
                      to: delivery,
                      distanceKm: 0,
                      durationMin: 0,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: <Widget>[
                        SoftChip(
                          label: '${shipment.quantityKg.round()} kg',
                          icon: Icons.scale_outlined,
                          dense: true,
                          foreground: AppColors.textSecondary,
                          background: AppColors.softGrey,
                        ),
                        SoftChip(
                          label: shipment.pickupTime,
                          icon: Icons.event_outlined,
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
              InfoBanner(
                title: '$fitting transporters fit this load',
                message: 'Capacity and ETA are calculated from API data. Assigning a transporter updates both dashboards instantly.',
                tone: fitting > 0 ? BannerTone.info : BannerTone.warning,
                icon: Icons.verified_user_outlined,
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Nearby transporters',
                      style: text.titleMedium,
                    ),
                  ),
                  SoftChip(
                    label: '${porters.length} shown',
                    dense: true,
                    foreground: AppColors.textSecondary,
                    background: AppColors.softGrey,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 32,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: <Widget>[
                    _FilterPill(
                      label: 'Best overall',
                      selected: _filter == 0,
                      onTap: () => setState(() => _filter = 0),
                    ),
                    _FilterPill(
                      label: 'Fits capacity',
                      selected: _filter == 1,
                      onTap: () => setState(() => _filter = 1),
                    ),
                    _FilterPill(
                      label: 'Nearest first',
                      selected: _filter == 2,
                      onTap: () => setState(() => _filter = 2),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              if (porters.isEmpty)
                EmptyState(
                  icon: Icons.local_shipping_outlined,
                  title: 'No transporter fits yet',
                  message:
                      'No nearby vehicle can take ${shipment.quantityKg.round()} kg right now. Try the best-overall filter.',
                  actionLabel: 'Show all transporters',
                  onAction: () => setState(() => _filter = 0),
                )
              else
                ...porters.map((PorterModel porter) {
                  final bool fits =
                      porter.availableSpaceKg >= shipment.quantityKg;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: PorterCard(
                      porter: porter,
                      fitNote: fits ? 'Fits this load' : 'Capacity short',
                      action: Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  formatRupees(0),
                                  style: text.titleSmall?.copyWith(
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  'Illustrative load value',
                                  style: text.labelSmall?.copyWith(
                                    fontSize: 9.5,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          FilledButton(
                            onPressed: fits
                                ? () => _assign(shipment, porter)
                                : null,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 40),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              textStyle: text.labelLarge?.copyWith(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                            child: Text(fits ? 'Assign' : 'Too small'),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              const SizedBox(height: 4),
              const InfoBanner(
                message: 'Ratings, ETAs and "verified" badges are illustrative. No real transporter is contacted and no payment is collected.',
                tone: BannerTone.neutral,
                icon: Icons.science_outlined,
                title: 'Demo matching',
              ),
            ],
          ),
          if (_assigning)
            Positioned.fill(
              child: ColoredBox(
                color: AppColors.textPrimary.withValues(alpha: 0.2),
                child: Center(
                  child: AppCard(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                        const SizedBox(height: 12),
                        Text('Assigning transporter…', style: text.titleSmall),
                        const SizedBox(height: 3),
                        Text(
                          'Syncing the requester and porter dashboards.',
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _assign(ShipmentModel shipment, PorterModel porter) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Assign ${porter.name}?',
      message:
          '${porter.vehicle.type.label} • ${porter.vehicle.registrationNumber} will handle ${shipment.id} from ${shipment.pickupLocation} to ${shipment.destination}.',
      confirmLabel: 'Confirm assignment',
      icon: Icons.handshake_outlined,
    );
    if (!confirmed || !mounted) return;
    setState(() => _assigning = true);
    await simulateDelay(duration: const Duration(milliseconds: 700));
    if (!mounted) return;
    try {
      await ref
          .read(freightProvider.notifier)
          .assignPorter(shipment.id, porter.id);
    } catch (error) {
      if (!mounted) return;
      setState(() => _assigning = false);
      showAppSnackBar(
        context,
        'Could not assign ${porter.name}: $error',
        icon: Icons.error_outline_rounded,
      );
      return;
    }
    if (!mounted) return;
    setState(() => _assigning = false);
    showAppSnackBar(
      context,
      '${porter.name} assigned to ${shipment.id}.',
    );
    context.pushReplacement('/requester/request/${shipment.id}');
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? AppColors.softGreen : Colors.white,
            borderRadius: BorderRadius.circular(100),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
            ),
          ),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: selected ? AppColors.primary : AppColors.textSecondary,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
