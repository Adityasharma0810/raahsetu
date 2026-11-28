import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../models/freight_state.dart';
import '../../providers/freight_provider.dart';
import '../../providers/requester_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

enum _RequestFilter {
  all('All'),
  active('Active'),
  waiting('Waiting'),
  matched('Matched'),
  inTransit('In transit'),
  delivered('Delivered'),
  cancelled('Cancelled');

  const _RequestFilter(this.label);

  final String label;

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

  @override
  Widget build(BuildContext context) {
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
            showAppSnackBar(context, 'Requests refreshed from API.');
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[
              PageIntro(
                eyebrow: 'Requester workspace',
                title: 'My Requests',
                subtitle:
                    '${all.length} freight requests • $active active • $delivered delivered',
                trailing: IconButton(
                  tooltip: 'Post a freight request',
                  onPressed: () => context.push('/requester/post'),
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(42, 42),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 22),
                ),
              ),
              const SizedBox(height: 16),
              AppSearchField(
                controller: _search,
                hint: 'Search cargo, request ID or location',
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 34,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _RequestFilter.values.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (BuildContext context, int index) {
                    final _RequestFilter filter = _RequestFilter.values[index];
                    final bool selected = filter == _filter;
                    final int count = all.where(filter.matches).length;
                    return ChoiceChip(
                      label: Text(
                        filter == _RequestFilter.all
                            ? '${filter.label} ($count)'
                            : filter.label,
                      ),
                      selected: selected,
                      onSelected: (_) => setState(() => _filter = filter),
                      selectedColor: AppColors.softGreen,
                      backgroundColor: Colors.white,
                      side: BorderSide(
                        color: selected ? AppColors.primary : AppColors.border,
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
              ),
              const SizedBox(height: 16),
              if (filtered.isEmpty)
                EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No requests found',
                  message: query.isNotEmpty
                      ? 'No request matches "${_search.text.trim()}". Try another cargo name or location.'
                      : 'There are no requests in this filter yet.',
                  actionLabel: 'Clear filters',
                  onAction: () {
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
              const InfoBanner(
                message: 'Requests are loaded from the backend API. Connect to the backend to see your shipments.',
                tone: BannerTone.neutral,
                icon: Icons.cloud_outlined,
                title: 'Live data',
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
    final bool isActive = shipment.statusEnum == ShipmentStatus.in_transit ||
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
                label: shipment.status ?? 'pending',
                dense: true,
                foreground: isActive ? AppColors.primary : AppColors.textSecondary,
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
                label: '${shipment.quantityKg.round()} kg',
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
                const SoftChip(
                  label: 'Perishable',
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
                  onPressed: () => context.push(
                    '/requester/price/${shipment.id}',
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    textStyle: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(fontSize: 11.5),
                  ),
                  child: const Text('Price details'),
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
                  child: const Text('View details'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
