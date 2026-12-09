import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../l10n/l10n.dart';
import '../../models/freight_state.dart';
import '../../providers/freight_provider.dart';
import '../../providers/requester_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

enum _RequestFilter {
  all,
  active,
  waiting,
  matched,
  inTransit,
  delivered,
  cancelled;

  bool matches(ShipmentModel shipment) {
    switch (this) {
      case _RequestFilter.all:
        return true;
      case _RequestFilter.active:
        return shipment.statusEnum == ShipmentStatus.in_transit ||
            shipment.statusEnum == ShipmentStatus.booked ||
            shipment.statusEnum == ShipmentStatus.proposed ||
            shipment.statusEnum == ShipmentStatus.pending;
      case _RequestFilter.waiting:
        return shipment.statusEnum == ShipmentStatus.pending ||
            shipment.statusEnum == ShipmentStatus.waiting;
      case _RequestFilter.matched:
        return shipment.statusEnum == ShipmentStatus.booked ||
            shipment.statusEnum == ShipmentStatus.matched;
      case _RequestFilter.inTransit:
        return shipment.statusEnum == ShipmentStatus.in_transit;
      case _RequestFilter.delivered:
        return shipment.statusEnum == ShipmentStatus.delivered;
      case _RequestFilter.cancelled:
        return shipment.statusEnum == ShipmentStatus.cancelled;
    }
  }
}

class MyRequestsScreen extends ConsumerStatefulWidget {
  const MyRequestsScreen({super.key});

  @override
  ConsumerState<MyRequestsScreen> createState() => _MyRequestsScreenState();
}

class _MyRequestsScreenState extends ConsumerState<MyRequestsScreen> {
  final TextEditingController _search = TextEditingController();
  _RequestFilter _filter = _RequestFilter.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _filterLabel(_RequestFilter filter) {
    final l10n = context.l10n;
    return switch (filter) {
      _RequestFilter.all => l10n.reqHome_filterAll,
      _RequestFilter.active => l10n.active,
      _RequestFilter.waiting => l10n.reqHome_filterWaiting,
      _RequestFilter.matched => l10n.reqHome_filterMatched,
      _RequestFilter.inTransit => l10n.reqHome_filterInTransit,
      _RequestFilter.delivered => l10n.reqHome_delivered,
      _RequestFilter.cancelled => l10n.reqHome_filterCancelled,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    ref.watch(requesterShipmentStatusSyncProvider);
    final List<ShipmentModel> all = ref.watch(requesterRequestsProvider);
    final String query = _search.text.trim().toLowerCase();
    final List<ShipmentModel> filtered = all
        .where(_filter.matches)
        .where(
          (ShipmentModel shipment) =>
              query.isEmpty ||
              shipment.goodsType.toLowerCase().contains(query) ||
              shipment.id.toLowerCase().contains(query) ||
              shipment.pickupLocation.toLowerCase().contains(query) ||
              shipment.destination.toLowerCase().contains(query),
        )
        .toList();
    final int active = all
        .where(
          (ShipmentModel s) =>
              s.statusEnum == ShipmentStatus.in_transit ||
              s.statusEnum == ShipmentStatus.booked,
        )
        .length;
    final int delivered = all
        .where((ShipmentModel s) => s.statusEnum == ShipmentStatus.delivered)
        .length;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            await ref.read(freightProvider.notifier).refresh();
            if (!context.mounted) return;
            showAppSnackBar(context, l10n.reqHome_requestsRefreshed);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[
              PageIntro(
                eyebrow: l10n.reqHome_requesterWorkspace,
                title: l10n.reqHome_myRequests,
                subtitle: l10n.reqHome_requestsSummary(
                  all.length,
                  active,
                  delivered,
                ),
                leadingIcon: Icons.inventory_2_rounded,
                trailing: IconButton(
                  tooltip: l10n.reqHome_postFreightRequestTooltip,
                  onPressed: () => context.push('/requester/post'),
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(48, 48),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 22),
                ),
              ),
              const SizedBox(height: 16),
              AppSearchField(
                controller: _search,
                hint: l10n.reqHome_searchCargoHint,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    for (
                      int i = 0;
                      i < _RequestFilter.values.length;
                      i++
                    ) ...<Widget>[
                      Builder(
                        builder: (BuildContext context) {
                          final _RequestFilter filter =
                              _RequestFilter.values[i];
                          final bool selected = filter == _filter;
                          final int count = all.where(filter.matches).length;
                          return ChoiceChip(
                            label: Text(
                              filter == _RequestFilter.all
                                  ? '${_filterLabel(filter)} ($count)'
                                  : _filterLabel(filter),
                            ),
                            selected: selected,
                            onSelected: (_) => setState(() => _filter = filter),
                            selectedColor: AppColors.softGreen,
                            backgroundColor: Colors.white,
                            side: BorderSide(
                              color: selected
                                  ? AppColors.primary
                                  : AppColors.border,
                            ),
                            labelStyle: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: selected
                                      ? AppColors.primary
                                      : AppColors.textSecondary,
                                  fontWeight: selected
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                ),
                            showCheckmark: false,
                          );
                        },
                      ),
                      if (i < _RequestFilter.values.length - 1)
                        const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (filtered.isEmpty)
                EmptyState(
                  icon: all.isEmpty
                      ? Icons.local_shipping_outlined
                      : Icons.search_off_rounded,
                  title: l10n.reqHome_noRequestsFound,
                  message: query.isNotEmpty
                      ? l10n.reqHome_noRequestMatches(_search.text.trim())
                      : l10n.reqHome_noRequestsInFilter,
                  actionLabel: all.isEmpty
                      ? l10n.reqHome_postFreightRequestTooltip
                      : l10n.reqHome_clearFilters,
                  onAction: all.isEmpty
                      ? () => context.push('/requester/post')
                      : () {
                          _search.clear();
                          setState(() => _filter = _RequestFilter.all);
                        },
                )
              else
                ...filtered.map(
                  (ShipmentModel shipment) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _ShipmentCard(
                      shipment: shipment,
                      onTap: () =>
                          context.push('/requester/request/${shipment.id}'),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              InfoBanner(
                message: l10n.reqHome_requestsLoadedFromApi,
                tone: BannerTone.neutral,
                icon: Icons.cloud_outlined,
                title: l10n.reqHome_liveData,
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShipmentCard extends StatelessWidget {
  const _ShipmentCard({required this.shipment, required this.onTap});

  final ShipmentModel shipment;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final l10n = context.l10n;
    final bool isActive =
        shipment.statusEnum == ShipmentStatus.in_transit ||
        shipment.statusEnum == ShipmentStatus.booked;
    return AppCard(
      onTap: onTap,
      elevated: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      shipment.goodsType,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall?.copyWith(fontSize: 14.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      shipment.id,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(
                        fontSize: 10.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SoftChip(
                label: shipmentStatusLabel(l10n, shipment.status),
                dense: true,
                foreground: isActive
                    ? AppColors.primary
                    : AppColors.textSecondary,
                background: isActive ? AppColors.softGreen : AppColors.softGrey,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              const Icon(
                Icons.trip_origin_rounded,
                size: 13,
                color: AppColors.success,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  shipment.pickupLocation,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Icon(
                  Icons.arrow_right_alt_rounded,
                  size: 18,
                  color: AppColors.textMuted,
                ),
              ),
              Expanded(
                child: Text(
                  shipment.destination,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: text.labelMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              const Icon(
                Icons.location_on_rounded,
                size: 13,
                color: AppColors.primary,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: <Widget>[
              SoftChip(
                label: l10n.reqHome_weightKg(
                  shipment.quantityKg.round().toString(),
                ),
                icon: Icons.scale_outlined,
                dense: true,
                foreground: AppColors.textSecondary,
                background: AppColors.softGrey,
              ),
              if (shipment.urgency != null)
                SoftChip(
                  label: shipment.urgency!,
                  icon: Icons.priority_high_rounded,
                  dense: true,
                  foreground: AppColors.textSecondary,
                  background: AppColors.softGrey,
                ),
              if (shipment.isPerishable == true)
                SoftChip(
                  label: l10n.perishable,
                  icon: Icons.eco_outlined,
                  dense: true,
                  foreground: AppColors.success,
                  background: AppColors.successLight,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: () =>
                      context.push('/requester/price/${shipment.id}'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    textStyle: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(fontSize: 11.5),
                  ),
                  child: Text(l10n.reqHome_priceDetails),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: FilledButton(
                  onPressed: onTap,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    textStyle: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(color: Colors.white, fontSize: 11.5),
                  ),
                  child: Text(l10n.viewDetails),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
