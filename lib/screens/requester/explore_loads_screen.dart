import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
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
                  const PageIntro(
                    eyebrow: 'Marketplace',
                    title: 'Explore Loads',
                    subtitle: 'Join a shared corridor or compare verified transporters near your route.',
                  ),
                  const SizedBox(height: 14),
                  AppSearchField(
                    controller: _search,
                    hint: 'Search cargo, route, porter or vehicle',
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
                      Text('Pooled loads (${pools.length})'),
                    ],
                  ),
                ),
                Tab(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      const Icon(Icons.local_shipping_outlined, size: 16),
                      const SizedBox(width: 6),
                      Text('Transporters (${porters.length})'),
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
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Join this pool?',
      message:
          'Your part-load will share the ${pool.pickupLocation} to ${pool.destination} corridor.',
      confirmLabel: 'Join pool',
      icon: Icons.groups_outlined,
    );
    if (!confirmed || !mounted) return;
    showAppSnackBar(
      context,
      'Pooling is not yet supported in the live backend.',
      icon: Icons.info_outline_rounded,
    );
  }

  Future<void> _assignPorter(PorterModel porter) async {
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
        'Post an open request before assigning a transporter.',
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
                  'Assign ${porter.name}',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  'Choose which open request should use this transporter.',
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
                                '${s.pickupLocation} → ${s.destination} • ${s.quantityKg.round()} kg',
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
      title: 'Assign ${porter.name}?',
      message:
          '${porter.vehicle.type.label} • ${porter.vehicle.registrationNumber} will be assigned to ${target.id}.',
      confirmLabel: 'Assign transporter',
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
        'Could not assign ${porter.name}: $error',
        icon: Icons.error_outline_rounded,
      );
      return;
    }
    if (!mounted) return;
    showAppSnackBar(context, '${porter.name} assigned to ${target.id}.');
    context.push('/requester/request/${target.id}');
  }

  Future<void> _showPorterSheet(PorterModel porter) async {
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
                    label: porter.isAvailable ? 'Available' : 'On trip',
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
                      label: 'Rating',
                      value: porter.rating.toStringAsFixed(1),
                      icon: Icons.star_outline_rounded,
                      accent: AppColors.warning,
                      background: AppColors.warningLight,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: 'Trips done',
                      value: '${porter.completedTrips}',
                      icon: Icons.check_circle_outline_rounded,
                      accent: AppColors.success,
                      background: AppColors.successLight,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: 'Experience',
                      value: '${porter.experienceYears} yrs',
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
                      label: 'Current location',
                      value: porter.currentLocation.shortLabel,
                      icon: Icons.location_on_outlined,
                    ),
                    DetailRow(
                      label: 'Free capacity',
                      value:
                          '${porter.availableSpaceKg.round()} kg • ${porter.vehicle.capacityM3} m³',
                      icon: Icons.inventory_2_outlined,
                    ),
                    DetailRow(
                      label: 'Body type',
                      value: porter.vehicle.bodyType,
                      icon: Icons.local_shipping_outlined,
                    ),
                    DetailRow(
                      label: 'Usual corridors',
                      value: porter.corridors.first,
                      icon: Icons.route_outlined,
                    ),
                    DetailRow(
                      label: 'Cargo accepted',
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
              const InfoBanner(
                message: 'Transporter profiles are loaded from the backend API. No real driver is contacted.',
                tone: BannerTone.neutral,
                icon: Icons.cloud_outlined,
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      child: const Text('Close'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _assignPorter(porter);
                      },
                      child: const Text('Assign to a load'),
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: <Widget>[
        const InfoBanner(
          title: 'Share the truck, split the cost',
          message: 'Pooled loads travel on a corridor already booked by another business. Your part-load is priced on weight and detour contribution.',
          tone: BannerTone.info,
          icon: Icons.groups_outlined,
        ),
        const SizedBox(height: 12),
        if (pools.isEmpty)
          EmptyState(
            icon: Icons.groups_outlined,
            title: 'No shared loads right now',
            message: query.isEmpty
                ? 'New pooled corridors will appear here when other businesses publish loads.'
                : 'No pooled load matches "$query".',
            actionLabel: query.isEmpty ? null : 'Clear search',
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
                            'Available to join',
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
                          child: const Text('Join pool'),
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: <Widget>[
        SizedBox(
          height: 32,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: <Widget>[
              _FilterPill(
                label: 'All transporters',
                selected: filter == 0,
                onTap: () => onFilterChanged(0),
              ),
              _FilterPill(
                label: '1,000 kg+ free',
                selected: filter == 1,
                onTap: () => onFilterChanged(1),
              ),
              _FilterPill(
                label: 'Within 30 min',
                selected: filter == 2,
                onTap: () => onFilterChanged(2),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (porters.isEmpty)
          const EmptyState(
            icon: Icons.search_off_rounded,
            title: 'No transporters match',
            message: 'Try clearing the search or choosing a different capacity filter.',
          )
        else
          ...porters.map(
            (PorterModel porter) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: PorterCard(
                porter: porter,
                onTap: () => onPorterTap(porter),
                fitNote: porter.availableSpaceKg >= 1000
                    ? 'Fits 1 t+'
                    : 'Part-load only',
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
                        child: const Text('View profile'),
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
                        child: const Text('Assign'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 4),
        const InfoBanner(
          message: 'Transporter profiles are loaded from the backend API.',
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
