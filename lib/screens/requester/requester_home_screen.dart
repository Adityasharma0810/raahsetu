import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../l10n/l10n.dart';
import '../../models/freight_state.dart';
import '../../models/user_model.dart';
import '../../providers/freight_provider.dart';
import '../../providers/requester_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

class RequesterHomeScreen extends ConsumerWidget {
  const RequesterHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UserModel requester = ref.watch(currentRequesterProvider);
    final freight = ref.watch(freightProvider);
    final List<ShipmentModel> shipments = freight.valueOrNull?.shipments ?? const [];
    final ({int active, int completed, int saved}) metrics =
        _calculateMetrics(shipments);
    final TextTheme text = Theme.of(context).textTheme;
    final l10n = context.l10n;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            try {
              await ref.read(freightProvider.notifier).refresh();
              if (context.mounted) showAppSnackBar(context, l10n.reqHome_dashboardRefreshed);
            } catch (error) {
              if (context.mounted) {
                showAppSnackBar(
                  context,
                  l10n.reqHome_refreshFailed('$error'),
                );
              }
            }
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[
              if (freight.hasError) ...<Widget>[
                InfoBanner(
                  title: l10n.reqHome_liveDataUnavailable,
                  message: '${freight.error}',
                  tone: BannerTone.error,
                  icon: Icons.cloud_off_outlined,
                ),
                const SizedBox(height: 12),
              ],
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Text(
                              '${greetingFor(DateTime.now())},',
                              style: text.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                            SoftChip(
                              label: l10n.reqHome_requester,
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
                    tooltip: l10n.reqHome_notifications,
                    onPressed: () => context.push('/notifications'),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: AppColors.border),
                      minimumSize: const Size(42, 42),
                    ),
                    icon: Badge(
                      isLabelVisible: ref.watch(requesterUnreadProvider) > 0,
                      label: Text('${ref.watch(requesterUnreadProvider)}'),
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
                activeLoads: metrics.active,
                onPost: () => context.push('/requester/post'),
                onExplore: () => context.go('/requester/explore'),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: StatTile(
                      label: l10n.reqHome_activeShipments,
                      value: '${metrics.active}',
                      icon: Icons.local_shipping_outlined,
                      accent: AppColors.primary,
                      background: AppColors.softGreen,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: l10n.reqHome_delivered,
                      value: '${metrics.completed}',
                      icon: Icons.check_circle_outline_rounded,
                      accent: AppColors.success,
                      background: AppColors.successLight,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: l10n.reqHome_saved,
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
                title: metrics.active == 0
                    ? l10n.reqHome_yourShipments
                    : l10n.reqHome_activeShipments,
                subtitle: metrics.active == 0
                    ? l10n.reqHome_postLoadToStart
                    : l10n.reqHome_viewActiveShipments,
                actionLabel: metrics.active > 0 ? l10n.reqHome_track : null,
              ),
              const SizedBox(height: 10),
              metrics.active > 0
                  ? _ActiveShipmentCard(
                      shipment: shipments.isNotEmpty ? shipments.first : null,
                      onDetails: shipments.isNotEmpty
                          ? () => context.push(
                                '/requester/request/${shipments.first.id}',
                              )
                          : () {},
                    )
                  : EmptyState(
                      icon: Icons.inventory_2_outlined,
                      title: l10n.reqHome_noActiveShipment,
                      message: l10n.reqHome_nextShipmentAppears,
                      compact: true,
                    ),
              const SizedBox(height: 22),
              SectionHeader(
                title: l10n.reqHome_quickActions,
                subtitle: l10n.reqHome_quickActionsSubtitle,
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
                    title: l10n.reqHome_postRequest,
                    subtitle: l10n.reqHome_fourSimpleSteps,
                    onTap: () => context.push('/requester/post'),
                  ),
                  _QuickAction(
                    icon: Icons.explore_outlined,
                    title: l10n.reqHome_exploreShipments,
                    subtitle: l10n.reqHome_comparePrices,
                    onTap: () => context.go('/requester/explore'),
                    accent: AppColors.secondary,
                    background: AppColors.softBlue,
                  ),
                  _QuickAction(
                    icon: Icons.receipt_long_outlined,
                    title: l10n.reqHome_priceBreakdown,
                    subtitle: l10n.reqHome_knowEveryRupee,
                    onTap: () {
                      if (shipments.isEmpty) {
                        showAppSnackBar(
                          context,
                          l10n.reqHome_postShipmentForBreakdown,
                          icon: Icons.info_outline_rounded,
                        );
                        return;
                      }
                      context.push('/requester/price/${shipments.first.id}');
                    },
                  ),
                  _QuickAction(
                    icon: Icons.handshake_outlined,
                    title: l10n.reqHome_findTransporters,
                    subtitle: l10n.reqHome_compareAndAssign,
                    onTap: () {
                      final ShipmentModel? openShipment = shipments
                          .cast<ShipmentModel?>()
                          .firstWhere(
                            (ShipmentModel? s) =>
                                s?.statusEnum == ShipmentStatus.proposed,
                            orElse: () => null,
                          );
                      if (openShipment == null) {
                        showAppSnackBar(
                          context,
                          l10n.reqHome_allHaveTransporters,
                          icon: Icons.info_outline_rounded,
                        );
                        return;
                      }
                      context.push('/requester/matches/${openShipment.id}');
                    },
                    accent: AppColors.secondary,
                    background: AppColors.softBlue,
                  ),
                ],
              ),
              const SizedBox(height: 22),
              SectionHeader(
                title: l10n.reqHome_availableShipments,
                subtitle: l10n.reqHome_availableShipmentsSubtitle,
              ),
              const SizedBox(height: 10),
              shipments.isEmpty
                  ? EmptyState(
                      icon: Icons.inventory_2_outlined,
                      title: l10n.reqHome_noShipmentsYet,
                      message: l10n.reqHome_shipmentsAppearHere,
                      compact: true,
                    )
                  : Column(
                      children: shipments
                          .map(
                            (ShipmentModel shipment) => Padding(
                              padding: const EdgeInsets.only(bottom: 9),
                              child: _ShipmentListCard(
                                shipment: shipment,
                                onDetails: () => context.push(
                                  '/requester/request/${shipment.id}',
                                ),
                                onCancel: () =>
                                    _cancelShipment(context, ref, shipment),
                              ),
                            ),
                          )
                          .toList(),
                    ),
              const SizedBox(height: 16),
              InfoBanner(
                message: l10n.reqHome_shipmentDataLive,
                tone: BannerTone.neutral,
                title: l10n.reqHome_liveData,
                icon: Icons.cloud_sync_outlined,
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  ({int active, int completed, int saved}) _calculateMetrics(
    List<ShipmentModel> shipments,
  ) {
    int active = 0;
    int completed = 0;
    int saved = 0;

    for (final ShipmentModel s in shipments) {
      if (s.statusEnum == ShipmentStatus.in_transit ||
          s.statusEnum == ShipmentStatus.booked) {
        active++;
      }
      if (s.statusEnum == ShipmentStatus.delivered) {
        completed++;
      }
      if (s.quantityKg > 0) {
        saved += (s.quantityKg * 10).round();
      }
    }

    return (active: active, completed: completed, saved: saved);
  }

  Future<void> _cancelShipment(
    BuildContext context,
    WidgetRef ref,
    ShipmentModel shipment,
  ) async {
    final l10n = context.l10n;
    final bool confirmed = await showConfirmDialog(
      context,
      title: l10n.reqHome_cancelShipment,
      message: l10n.reqHome_cancelShipmentMessage,
      confirmLabel: l10n.reqHome_cancelShipment,
      icon: Icons.delete_outlined,
    );
    if (!confirmed || !context.mounted) return;
    // TODO: Implement backend cancel endpoint
    if (!context.mounted) return;
    showAppSnackBar(context, l10n.reqHome_shipmentCancellationRequested);
    await ref.read(freightProvider.notifier).refresh();
  }
}

// ---------------------------------------------------------------------------
// Private sub-widgets
// ---------------------------------------------------------------------------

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
    final l10n = context.l10n;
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
                          l10n.reqHome_activeShipmentCount(activeLoads),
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
                l10n.reqHome_heroTitle,
                style: text.headlineMedium?.copyWith(
                  color: Colors.white,
                  fontSize: 24,
                  height: 1.14,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                l10n.reqHome_heroSubtitle,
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
                  label: Text(l10n.reqHome_postFreightRequest),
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
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(l10n.reqHome_exploreShipments),
                      const SizedBox(width: 4),
                      const Icon(Icons.arrow_forward_rounded, size: 14),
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
    required this.shipment,
    required this.onDetails,
  });

  final ShipmentModel? shipment;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final l10n = context.l10n;

    if (shipment == null) {
      return const SizedBox.shrink();
    }

    return AppCard(
      padding: const EdgeInsets.all(15),
      elevated: false,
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
                      shipment!.goodsType,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${shipment!.pickupLocation} \u2192 ${shipment!.destination}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SoftChip(
                label: shipment!.status ?? 'pending',
                dense: true,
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
                  child: Text(l10n.reqHome_details),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ShipmentListCard extends StatelessWidget {
  const _ShipmentListCard({
    required this.shipment,
    required this.onDetails,
    required this.onCancel,
  });

  final ShipmentModel shipment;
  final VoidCallback onDetails;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return AppCard(
      onTap: onDetails,
      padding: const EdgeInsets.all(14),
      elevated: false,
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  shipment.goodsType,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  '${shipment.pickupLocation} \u2192 ${shipment.destination}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall
                      ?.copyWith(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SoftChip(
            label: shipment.status ?? 'pending',
            dense: true,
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
