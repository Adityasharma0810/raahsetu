import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/api/error_mapper.dart';
import '../../l10n/l10n.dart';
import '../../models/freight_state.dart';
import '../../models/freight_request_model.dart';
import '../../models/porter_model.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../providers/requester_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/request_cards.dart';

class ExploreLoadsScreen extends ConsumerStatefulWidget {
  const ExploreLoadsScreen({super.key});

  @override
  ConsumerState<ExploreLoadsScreen> createState() => _ExploreLoadsScreenState();
}

class _ExploreLoadsScreenState extends ConsumerState<ExploreLoadsScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _search = TextEditingController();
  late final TabController _tabs;
  int _porterFilter = 0;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _tabs.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final String query = _search.text.trim().toLowerCase();
    final List<ShipmentModel> pools = ref
        .watch(poolingRequestsProvider)
        .where(
          (ShipmentModel s) =>
              query.isEmpty ||
              s.goodsType.toLowerCase().contains(query) ||
              s.pickupLocation.toLowerCase().contains(query) ||
              s.destination.toLowerCase().contains(query),
        )
        .toList();
    final List<PorterModel> porters = ref.watch(nearbyPortersProvider).where((
      PorterModel porter,
    ) {
      final bool searchMatch =
          query.isEmpty ||
          porter.name.toLowerCase().contains(query) ||
          porter.vehicle.type.label.toLowerCase().contains(query) ||
          porter.currentLocation.town.toLowerCase().contains(query) ||
          porter.vehicle.registrationNumber.toLowerCase().contains(query);
      if (!searchMatch) return false;
      if (_porterFilter == 1) return porter.availableSpaceKg >= 1000;
      if (_porterFilter == 2) return porter.etaMinutes <= 30;
      return true;
    }).toList();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  PageIntro(
                    eyebrow: l10n.reqDetail_marketplace,
                    title: l10n.reqDetail_exploreLoads,
                    subtitle: l10n.reqDetail_exploreSubtitle,
                  ),
                  const SizedBox(height: 14),
                  AppSearchField(
                    controller: _search,
                    hint: l10n.reqDetail_searchHint,
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            TabBar(
              controller: _tabs,
              tabs: <Widget>[
                Tab(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      const Icon(Icons.groups_outlined, size: 16),
                      const SizedBox(width: 6),
                      Text(l10n.reqDetail_pooledLoadsCount('${pools.length}')),
                    ],
                  ),
                ),
                Tab(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      const Icon(Icons.local_shipping_outlined, size: 16),
                      const SizedBox(width: 6),
                      Text(
                        l10n.reqDetail_transportersCount('${porters.length}'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 1),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: <Widget>[
                  _PooledLoadsTab(
                    pools: pools,
                    query: _search.text.trim(),
                    onJoin: _joinPool,
                    onClear: () {
                      _search.clear();
                      setState(() {});
                    },
                  ),
                  _PortersTab(
                    porters: porters,
                    filter: _porterFilter,
                    onFilterChanged: (int index) =>
                        setState(() => _porterFilter = index),
                    onPorterTap: _showPorterSheet,
                    onAssign: _assignPorter,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _joinPool(ShipmentModel pool) async {
    final l10n = context.l10n;
    final bool confirmed = await showConfirmDialog(
      context,
      title: l10n.reqDetail_joinPoolQuestion,
      message: l10n.reqDetail_joinPoolMessage(
        pool.pickupLocation,
        pool.destination,
      ),
      confirmLabel: l10n.reqDetail_joinPool,
      icon: Icons.groups_outlined,
    );
    if (!confirmed || !mounted) return;
    showAppSnackBar(
      context,
      l10n.reqDetail_poolingUnsupported,
      icon: Icons.info_outline_rounded,
    );
  }

  Future<void> _assignPorter(PorterModel porter) async {
    final l10n = context.l10n;
    final List<ShipmentModel> open = ref
        .read(requesterRequestsProvider)
        .where(
          (ShipmentModel s) =>
              s.statusEnum == ShipmentStatus.pending ||
              s.statusEnum == ShipmentStatus.proposed,
        )
        .toList();
    if (open.isEmpty) {
      showAppSnackBar(
        context,
        l10n.reqDetail_postRequestFirst,
        icon: Icons.info_outline_rounded,
      );
      return;
    }
    ShipmentModel? target;
    if (open.length == 1) {
      target = open.first;
    } else {
      target = await showModalBottomSheet<ShipmentModel>(
        context: context,
        useSafeArea: true,
        builder: (BuildContext sheetContext) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.reqDetail_assignPorterTitle(porter.name),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.reqDetail_chooseOpenRequest,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                ...open.map(
                  (ShipmentModel s) => AppCard(
                    onTap: () => Navigator.of(sheetContext).pop(s),
                    padding: const EdgeInsets.all(12),
                    elevated: false,
                    child: Row(
                      children: <Widget>[
                        IconBubble(
                          icon: Icons.inventory_2_outlined,
                          size: 34,
                          iconSize: 16,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                s.goodsType,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              Text(
                                l10n.reqDetail_routeWeightSummary(
                                  s.pickupLocation,
                                  s.destination,
                                  '${s.quantityKg.round()}',
                                ),
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(fontSize: 10.5),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: AppColors.textMuted,
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    }
    if (target == null || !mounted) return;
    final bool confirmed = await showConfirmDialog(
      context,
      title: l10n.reqDetail_assignPorterQuestion(porter.name),
      message: l10n.reqDetail_assignPorterConfirmMessage(
        porter.vehicle.type.label,
        porter.vehicle.registrationNumber,
        target.id,
      ),
      confirmLabel: l10n.reqDetail_assignTransporter,
      icon: Icons.handshake_outlined,
    );
    if (!confirmed || !mounted) return;
    try {
      await ref
          .read(freightProvider.notifier)
          .assignPorter(target.id, porter.id);
    } catch (error) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        friendlyErrorMessage(l10n, error),
        icon: Icons.error_outline_rounded,
      );
      return;
    }
    if (!mounted) return;
    showAppSnackBar(
      context,
      l10n.reqDetail_porterAssigned(porter.name, target.id),
    );
    context.push('/requester/request/${target.id}');
  }

  Future<void> _showPorterSheet(PorterModel porter) async {
    final l10n = context.l10n;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (BuildContext sheetContext) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  AvatarCircle(
                    name: porter.name,
                    initials: porter.initials,
                    size: 52,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          porter.name,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(
                          '${porter.vehicle.type.label} • ${porter.vehicle.registrationNumber}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  SoftChip(
                    label: porter.isAvailable
                        ? l10n.reqDetail_available
                        : l10n.reqDetail_onTrip,
                    dense: true,
                    foreground: porter.isAvailable
                        ? AppColors.success
                        : AppColors.textSecondary,
                    background: porter.isAvailable
                        ? AppColors.successLight
                        : AppColors.softGrey,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  Expanded(
                    child: StatTile(
                      label: l10n.reqDetail_rating,
                      value: porter.rating.toStringAsFixed(1),
                      icon: Icons.star_outline_rounded,
                      accent: AppColors.warning,
                      background: AppColors.warningLight,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: l10n.reqDetail_tripsDone,
                      value: '${porter.completedTrips}',
                      icon: Icons.check_circle_outline_rounded,
                      accent: AppColors.success,
                      background: AppColors.successLight,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: l10n.reqDetail_experience,
                      value: l10n.reqDetail_years('${porter.experienceYears}'),
                      icon: Icons.workspace_premium_outlined,
                      accent: AppColors.secondary,
                      background: AppColors.softBlue,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              AppCard(
                elevated: false,
                child: Column(
                  children: <Widget>[
                    DetailRow(
                      label: l10n.reqDetail_currentLocation,
                      value: porter.currentLocation.shortLabel,
                      icon: Icons.location_on_outlined,
                    ),
                    DetailRow(
                      label: l10n.reqDetail_freeCapacity,
                      value: l10n.reqDetail_capacitySummary(
                        '${porter.availableSpaceKg.round()}',
                        '${porter.vehicle.capacityM3}',
                      ),
                      icon: Icons.inventory_2_outlined,
                    ),
                    DetailRow(
                      label: l10n.reqDetail_bodyType,
                      value: porter.vehicle.bodyType,
                      icon: Icons.local_shipping_outlined,
                    ),
                    DetailRow(
                      label: l10n.reqDetail_usualCorridors,
                      value: porter.corridors.first,
                      icon: Icons.route_outlined,
                    ),
                    DetailRow(
                      label: l10n.reqDetail_cargoAccepted,
                      value: porter.acceptedCargo
                          .take(2)
                          .map((CargoCategory category) => category.label)
                          .join(', '),
                      icon: Icons.category_outlined,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              InfoBanner(
                message: l10n.reqDetail_porterProfilesApi,
                tone: BannerTone.neutral,
                icon: Icons.cloud_outlined,
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      child: Text(l10n.close),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _assignPorter(porter);
                      },
                      child: Text(l10n.reqDetail_assignToLoad),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PooledLoadsTab extends StatelessWidget {
  const _PooledLoadsTab({
    required this.pools,
    required this.query,
    required this.onJoin,
    required this.onClear,
  });

  final List<ShipmentModel> pools;
  final String query;
  final Future<void> Function(ShipmentModel) onJoin;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: <Widget>[
        InfoBanner(
          title: l10n.reqDetail_shareTruckTitle,
          message: l10n.reqDetail_shareTruckMessage,
          tone: BannerTone.info,
          icon: Icons.groups_outlined,
        ),
        const SizedBox(height: 12),
        if (pools.isEmpty)
          EmptyState(
            icon: Icons.groups_outlined,
            title: l10n.reqDetail_noSharedLoadsTitle,
            message: query.isEmpty
                ? l10n.reqDetail_noSharedLoadsMessage
                : l10n.reqDetail_noPooledMatch(query),
            actionLabel: query.isEmpty ? null : l10n.clearSearch,
            onAction: query.isEmpty ? null : onClear,
          )
        else
          ...pools.map(
            (ShipmentModel pool) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                onTap: () => context.push('/requester/request/${pool.id}'),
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
                                pool.goodsType,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                pool.id,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      fontSize: 10.5,
                                      color: AppColors.textSecondary,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        SoftChip(
                          label: pool.status ?? 'pending',
                          dense: true,
                          foreground: AppColors.textSecondary,
                          background: AppColors.softGrey,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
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
                            pool.pickupLocation,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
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
                            pool.destination,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            l10n.reqDetail_availableToJoin,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: AppColors.secondary,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () => onJoin(pool),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            textStyle: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(color: Colors.white, fontSize: 11.5),
                          ),
                          child: Text(l10n.reqDetail_joinPool),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _PortersTab extends StatelessWidget {
  const _PortersTab({
    required this.porters,
    required this.filter,
    required this.onFilterChanged,
    required this.onPorterTap,
    required this.onAssign,
  });

  final List<PorterModel> porters;
  final int filter;
  final ValueChanged<int> onFilterChanged;
  final ValueChanged<PorterModel> onPorterTap;
  final ValueChanged<PorterModel> onAssign;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: <Widget>[
        SizedBox(
          height: 32,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: <Widget>[
              _FilterPill(
                label: l10n.reqDetail_allTransporters,
                selected: filter == 0,
                onTap: () => onFilterChanged(0),
              ),
              _FilterPill(
                label: l10n.reqDetail_thousandKgFree,
                selected: filter == 1,
                onTap: () => onFilterChanged(1),
              ),
              _FilterPill(
                label: l10n.reqDetail_within30Min,
                selected: filter == 2,
                onTap: () => onFilterChanged(2),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (porters.isEmpty)
          EmptyState(
            icon: Icons.search_off_rounded,
            title: l10n.reqDetail_noTransportersMatchTitle,
            message: l10n.reqDetail_noTransportersMatchMessage,
          )
        else
          ...porters.map(
            (PorterModel porter) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: PorterCard(
                porter: porter,
                onTap: () => onPorterTap(porter),
                fitNote: porter.availableSpaceKg >= 1000
                    ? l10n.reqDetail_fitsTonPlus
                    : l10n.reqDetail_partLoadOnly,
                action: Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => onPorterTap(porter),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 38),
                          textStyle: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(fontSize: 11.5),
                        ),
                        child: Text(l10n.reqDetail_viewProfile),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => onAssign(porter),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 38),
                          textStyle: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(color: Colors.white, fontSize: 11.5),
                        ),
                        child: Text(l10n.reqDetail_assign),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 4),
        InfoBanner(
          message: l10n.reqDetail_porterProfilesApiShort,
          tone: BannerTone.neutral,
          icon: Icons.cloud_outlined,
        ),
      ],
    );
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
