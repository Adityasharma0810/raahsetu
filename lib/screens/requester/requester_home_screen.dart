import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../models/app_location.dart';
import '../../models/freight_request_model.dart';
import '../../models/porter_model.dart';
import '../../models/user_model.dart';
import '../../providers/freight_provider.dart';
import '../../providers/requester_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/request_cards.dart';
import '../../widgets/route_map.dart';

class RequesterHomeScreen extends ConsumerWidget {
  const RequesterHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UserModel requester = ref.watch(currentRequesterProvider);
    final List<FreightRequest> requests = ref.watch(requesterRequestsProvider);
    final ({int active, int completed, int saved}) metrics = ref.watch(
      requesterMetricsProvider,
    );
    final FreightRequest? active = ref.watch(activeDeliveryProvider);
    final List<FreightRequest> pools = ref.watch(poolingRequestsProvider);
    final List<PorterModel> porters = ref.watch(nearbyPortersProvider);
    final int unread = ref.watch(requesterUnreadProvider);
    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            await Future<void>.delayed(const Duration(milliseconds: 650));
            if (context.mounted) {
              showAppSnackBar(context, 'Requester dashboard refreshed.');
            }
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Text(
                              '${greetingFor(DateTime.now())},',
                              style: text.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            const SoftChip(
                              label: 'Requester',
                              dense: true,
                              icon: Icons.storefront_outlined,
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          requester.name.split(' ').first,
                          style: text.headlineSmall?.copyWith(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Notifications',
                    onPressed: () => context.push('/notifications'),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: AppColors.border),
                      minimumSize: const Size(42, 42),
                    ),
                    icon: Badge(
                      isLabelVisible: unread > 0,
                      label: Text('$unread'),
                      child: const Icon(
                        Icons.notifications_none_rounded,
                        size: 20,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () => context.go('/requester/profile'),
                    child: AvatarCircle(
                      name: requester.name,
                      initials: requester.initials,
                      size: 42,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _RequesterHero(
                activeLoads: requests
                    .where((FreightRequest request) => request.status.isActive)
                    .length,
                onPost: () => context.push('/requester/post'),
                onExplore: () => context.go('/requester/explore'),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: StatTile(
                      label: 'Active loads',
                      value: '${metrics.active}',
                      icon: Icons.local_shipping_outlined,
                      accent: AppColors.primary,
                      background: AppColors.softGreen,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: 'Delivered',
                      value: '${metrics.completed}',
                      icon: Icons.check_circle_outline_rounded,
                      accent: AppColors.success,
                      background: AppColors.successLight,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: 'Pooled savings',
                      value: formatCompactRupees(metrics.saved),
                      icon: Icons.savings_outlined,
                      accent: AppColors.secondary,
                      background: AppColors.softBlue,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              SectionHeader(
                title: active == null ? 'Your shipments' : 'On the move now',
                subtitle: active == null
                    ? 'Post a load to start a simulated live trip.'
                    : 'A simulated view of your current shipment.',
                actionLabel: active == null ? null : 'Track',
                onAction: active == null
                    ? null
                    : () => context.push('/requester/tracking/${active.id}'),
              ),
              const SizedBox(height: 10),
              if (active != null)
                _ActiveShipmentCard(
                  request: active,
                  onTrack: () =>
                      context.push('/requester/tracking/${active.id}'),
                  onDetails: () =>
                      context.push('/requester/request/${active.id}'),
                )
              else
                EmptyState(
                  icon: Icons.inventory_2_outlined,
                  title: 'No active shipment',
                  message: 'Your next load will appear here with a simulated live map and ETA.',
                  actionLabel: 'Post a freight request',
                  onAction: () => context.push('/requester/post'),
                  compact: true,
                ),
              const SizedBox(height: 22),
              const SectionHeader(
                title: 'Quick actions',
                subtitle: 'Everything you need for the next consignment.',
              ),
              const SizedBox(height: 10),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 9,
                mainAxisSpacing: 9,
                childAspectRatio: 1.55,
                children: <Widget>[
                  _QuickAction(
                    icon: Icons.add_box_outlined,
                    title: 'Post request',
                    subtitle: '4 simple steps',
                    onTap: () => context.push('/requester/post'),
                  ),
                  _QuickAction(
                    icon: Icons.explore_outlined,
                    title: 'Explore loads',
                    subtitle: 'Pool & save',
                    onTap: () => context.go('/requester/explore'),
                    accent: AppColors.secondary,
                    background: AppColors.softBlue,
                  ),
                  _QuickAction(
                    icon: Icons.receipt_long_outlined,
                    title: 'Price breakdown',
                    subtitle: 'Know every rupee',
                    onTap: () {
                      if (requests.isEmpty) {
                        showAppSnackBar(
                          context,
                          'Post a request to see its price breakdown.',
                          icon: Icons.info_outline_rounded,
                        );
                        return;
                      }
                      context.push('/requester/price/${requests.first.id}');
                    },
                  ),
                  _QuickAction(
                    icon: Icons.handshake_outlined,
                    title: 'Find transporters',
                    subtitle: 'Compare & assign',
                    onTap: () {
                      final FreightRequest? open = requests
                          .where(
                            (FreightRequest request) =>
                                request.status.isOpenForPorter,
                          )
                          .firstOrNull;
                      if (open == null) {
                        showAppSnackBar(
                          context,
                          'All your open requests already have transporters.',
                          icon: Icons.info_outline_rounded,
                        );
                        return;
                      }
                      context.push('/requester/matches/${open.id}');
                    },
                    accent: AppColors.secondary,
                    background: AppColors.softBlue,
                  ),
                ],
              ),
              const SizedBox(height: 22),
              const SectionHeader(
                title: 'Available Nearby Transport',
                subtitle:
                    'Porters with free space close to your pickup point. All ETA values are simulated.',
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 196,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: porters.length,
                  separatorBuilder: (BuildContext context, int index) =>
                      const SizedBox(width: 9),
                  itemBuilder: (BuildContext context, int index) =>
                      _NearbyPorterCard(
                        porter: porters[index],
                        onProfile: () =>
                            _showPorterProfile(context, ref, porters[index]),
                      ),
                ),
              ),
              const SizedBox(height: 22),
              const SectionHeader(
                title: 'Smart Load Pooling',
                subtitle:
                    'Nearby requests on the same corridor can travel together — each party pays only its own weight and route share.',
              ),
              const SizedBox(height: 10),
              if (pools.isEmpty)
                const EmptyState(
                  icon: Icons.groups_outlined,
                  title: 'No pools on your corridor yet',
                  message:
                      'Enable pooling when you post a request and RaahSetu will look for partners travelling the same way.',
                  compact: true,
                )
              else ...<Widget>[
                for (final FreightRequest pool in pools.take(2))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 9),
                    child: _PoolSuggestionCard(
                      pool: pool,
                      onJoin: () => _joinPool(context, ref, pool),
                      onView: () =>
                          context.push('/requester/request/${pool.id}'),
                    ),
                  ),
              ],
              const SizedBox(height: 22),
              SectionHeader(
                title: 'Recent requests',
                subtitle: 'Tap a request to view its details.',
                actionLabel: 'View all',
                onAction: () => context.go('/requester/requests'),
              ),
              const SizedBox(height: 10),
              if (requests.isEmpty)
                const EmptyState(
                  icon: Icons.receipt_long_outlined,
                  title: 'No requests yet',
                  message: 'Your first freight request will appear here as soon as you publish it.',
                )
              else
                ...requests
                    .take(2)
                    .map(
                      (FreightRequest request) => Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: FreightRequestCard(
                          request: request,
                          onTap: () =>
                              context.push('/requester/request/${request.id}'),
                        ),
                      ),
                    ),
              if (pools.isNotEmpty) ...<Widget>[
                const SizedBox(height: 2),
                Center(
                  child: TextButton.icon(
                    onPressed: () => _joinPool(context, ref, pools.first),
                    icon: const Icon(Icons.groups_outlined, size: 16),
                    label: Text(
                      'Combine with a nearby ${pools.first.cargoName} load',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              const InfoBanner(
                message: 'All locations, prices and live-tracking values in RaahSetu are illustrative demonstration data. No real GPS or payment is used.',
                tone: BannerTone.neutral,
                title: 'Demo environment',
                icon: Icons.science_outlined,
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showPorterProfile(
    BuildContext context,
    WidgetRef ref,
    PorterModel porter,
  ) async {
    final FreightRequest? open = ref
        .read(requesterRequestsProvider)
        .where((FreightRequest request) => request.status.isOpenForPorter)
        .firstOrNull;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              porter.name,
              style: Theme.of(sheetContext).textTheme.titleLarge,
            ),
            const SizedBox(height: 3),
            Text(
              '${porter.vehicle.type.label} • ${porter.vehicle.registrationNumber} • ${porter.currentLocation.town}',
              style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                SoftChip(
                  label: '${porter.rating.toStringAsFixed(1)} rating',
                  icon: Icons.star_rounded,
                  dense: true,
                  foreground: AppColors.warning,
                  background: AppColors.warningLight,
                ),
                SoftChip(
                  label: '${porter.vehicle.capacityKg.round()} kg capacity',
                  icon: Icons.scale_outlined,
                  dense: true,
                ),
                SoftChip(
                  label: '${porter.availableSpaceKg.round()} kg free',
                  icon: Icons.inventory_2_outlined,
                  dense: true,
                  foreground: AppColors.primary,
                  background: AppColors.softGreen,
                ),
                SoftChip(
                  label: '${porter.etaMinutes} min away',
                  icon: Icons.near_me_outlined,
                  dense: true,
                  foreground: AppColors.secondary,
                  background: AppColors.softBlue,
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'Corridors: ${porter.corridors.take(3).join(' • ')}',
              style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  if (open == null) {
                    showAppSnackBar(
                      context,
                      'Post a request first, then compare matching transporters.',
                      icon: Icons.info_outline_rounded,
                    );
                    return;
                  }
                  context.push('/requester/matches/${open.id}');
                },
                icon: const Icon(Icons.handshake_outlined, size: 18),
                label: Text(
                  open == null
                      ? 'Post a request to book'
                      : 'Assign to ${open.id}',
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                'Contact and booking actions are simulated in this demo.',
                style: Theme.of(sheetContext).textTheme.labelSmall?.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _joinPool(
    BuildContext context,
    WidgetRef ref,
    FreightRequest pool,
  ) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Join this shared load?',
      message:
          'A 220 kg part-load will be added to the ${pool.pickup.town} → ${pool.delivery.town} pool. The estimate is illustrative and can be cancelled before pickup.',
      confirmLabel: 'Join pool',
      icon: Icons.groups_outlined,
    );
    if (!confirmed || !context.mounted) return;
    final FreightRequest? joined = ref
        .read(freightProvider.notifier)
        .joinPool(pool.id);
    if (!context.mounted) return;
    if (joined == null) {
      showAppSnackBar(
        context,
        'You already have an active load in this pool.',
        icon: Icons.info_outline_rounded,
      );
      return;
    }
    showAppSnackBar(
      context,
      'Joined ${pool.poolId}. Estimated saving ${formatRupees(joined.savedAmount)}.',
    );
    context.push('/requester/request/${joined.id}');
  }
}

class _RequesterHero extends StatelessWidget {
  const _RequesterHero({
    required this.activeLoads,
    required this.onPost,
    required this.onExplore,
  });

  final int activeLoads;
  final VoidCallback onPost;
  final VoidCallback onExplore;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[AppColors.primaryDark, AppColors.primary],
        ),
        borderRadius: BorderRadius.circular(AppRadius.xl),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.22),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Stack(
        children: <Widget>[
          Positioned(
            right: -34,
            top: -40,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.06),
              ),
            ),
          ),
          Positioned(
            right: 16,
            bottom: -50,
            child: Container(
              width: 110,
              height: 110,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.logoMint.withValues(alpha: 0.09),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          width: 5,
                          height: 5,
                          decoration: const BoxDecoration(
                            color: AppColors.logoMint,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '$activeLoads active ${activeLoads == 1 ? 'load' : 'loads'}',
                          style: text.labelSmall?.copyWith(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'What do you need to move today?',
                style: text.headlineMedium?.copyWith(
                  color: Colors.white,
                  fontSize: 24,
                  height: 1.14,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Post a load, compare transparent prices and follow a simulated live map for every trip.',
                style: text.bodySmall?.copyWith(
                  color: Colors.white.withValues(alpha: 0.82),
                  height: 1.45,
                  fontSize: 11.5,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onPost,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.primary,
                    minimumSize: const Size(0, 46),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    textStyle: text.labelLarge?.copyWith(
                      color: AppColors.primary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Post a Freight Request'),
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onExplore,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    textStyle: text.labelMedium?.copyWith(
                      color: Colors.white,
                      fontSize: 11.5,
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text('Explore loads'),
                      SizedBox(width: 4),
                      Icon(Icons.arrow_forward_rounded, size: 14),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActiveShipmentCard extends StatelessWidget {
  const _ActiveShipmentCard({
    required this.request,
    required this.onTrack,
    required this.onDetails,
  });

  final FreightRequest request;
  final VoidCallback onTrack;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      request.cargoName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${request.porterName ?? 'Transporter'} • ${request.vehicleNumber ?? 'Vehicle assigned'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusChip(status: request.status, dense: true),
            ],
          ),
          const SizedBox(height: 12),
          RouteSummaryBar(
            from: request.pickup,
            to: request.delivery,
            distanceKm: request.distanceKm,
            durationMin: (request.distanceKm / 42 * 60).round() + 20,
          ),
          const SizedBox(height: 12),
          RouteMap(
            route: <AppLocation>[request.pickup, request.delivery],
            height: 118,
            showLegend: false,
            progress: request.progress.clamp(0.08, 0.95),
            markers: <RouteMarker>[
              RouteMarker(
                location: request.pickup,
                kind: RouteMarkerKind.start,
                label: request.pickup.town,
              ),
              RouteMarker(
                location: request.delivery,
                kind: RouteMarkerKind.end,
                label: request.delivery.town,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Simulated progress',
                      style: text.labelSmall?.copyWith(
                        color: AppColors.textMuted,
                        fontSize: 9.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    ProgressBar(value: request.progress),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '${(request.progress * 100).round()}%',
                style: text.titleSmall?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: onDetails,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    textStyle: text.labelLarge?.copyWith(fontSize: 12),
                  ),
                  child: const Text('Details'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: onTrack,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    textStyle: text.labelLarge?.copyWith(
                      color: Colors.white,
                      fontSize: 12,
                    ),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Icon(Icons.near_me_outlined, size: 15),
                      SizedBox(width: 4),
                      Text('Track'),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.accent = AppColors.primary,
    this.background = AppColors.softGreen,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color accent;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      elevated: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          IconBubble(
            icon: icon,
            size: 32,
            iconSize: 16,
            color: accent,
            background: background,
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.titleSmall?.copyWith(fontSize: 12.5),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.labelSmall?.copyWith(
                  fontSize: 9.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NearbyPorterCard extends StatelessWidget {
  const _NearbyPorterCard({required this.porter, required this.onProfile});

  final PorterModel porter;
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return SizedBox(
      width: 244,
      child: AppCard(
        padding: const EdgeInsets.all(13),
        elevated: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                AvatarCircle(
                  name: porter.name,
                  initials: porter.initials,
                  size: 34,
                  badge: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: porter.isAvailable
                          ? AppColors.success
                          : AppColors.textMuted,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        porter.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall?.copyWith(fontSize: 13),
                      ),
                      Text(
                        porter.vehicle.type.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          fontSize: 10,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.star_rounded,
                  size: 13,
                  color: AppColors.warning,
                ),
                Text(
                  porter.rating.toStringAsFixed(1),
                  style: text.labelSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${porter.currentLocation.town} • ${porter.etaMinutes} min away',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodySmall?.copyWith(
                fontSize: 10.5,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 7),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: <Widget>[
                SoftChip(
                  label: '${porter.capacityKg.round()} kg',
                  icon: Icons.scale_outlined,
                  dense: true,
                  foreground: AppColors.textSecondary,
                  background: AppColors.softGrey,
                ),
                SoftChip(
                  label: '${porter.availableSpaceKg.round()} kg free',
                  icon: Icons.inventory_2_outlined,
                  dense: true,
                  foreground: AppColors.primary,
                  background: AppColors.softGreen,
                ),
              ],
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: onProfile,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  textStyle: text.labelLarge?.copyWith(fontSize: 11.5),
                ),
                child: const Text('View profile'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PoolSuggestionCard extends StatelessWidget {
  const _PoolSuggestionCard({
    required this.pool,
    required this.onJoin,
    required this.onView,
  });
  final FreightRequest pool;
  final VoidCallback onJoin;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: AppColors.softBlue,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: const Color(0xFFD8E9F2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.groups_outlined,
                size: 18,
                color: AppColors.secondary,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Shared corridor near you',
                  style: text.titleSmall?.copyWith(
                    fontSize: 13,
                    color: AppColors.secondary,
                  ),
                ),
              ),
              SoftChip(
                label: '${pool.poolSize ?? 1} partners',
                dense: true,
                foreground: AppColors.secondary,
                background: Colors.white,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${pool.pickup.town} → ${pool.delivery.town} • ${pool.cargoName}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodySmall?.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Add a 220 kg part-load from ${formatRupees(1680)} and save with the group.',
            style: text.bodySmall?.copyWith(
              color: AppColors.textSecondary,
              fontSize: 10.5,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: onView,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFFD8E9F2)),
                    textStyle: text.labelLarge?.copyWith(fontSize: 11.5),
                  ),
                  child: const Text('View pool'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: onJoin,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.secondary,
                    minimumSize: const Size(0, 38),
                    textStyle: text.labelLarge?.copyWith(
                      color: Colors.white,
                      fontSize: 11.5,
                    ),
                  ),
                  child: const Text('Join & save'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

extension _RequesterListX<T> on Iterable<T> {
  T? get firstOrNull {
    final Iterator<T> iterator = this.iterator;
    if (!iterator.moveNext()) return null;
    return iterator.current;
  }
}
