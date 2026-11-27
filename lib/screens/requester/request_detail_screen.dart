import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../models/app_location.dart';
import '../../models/freight_request_model.dart';
import '../../models/porter_model.dart';
import '../../providers/freight_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/route_map.dart';
import '../../widgets/timeline.dart';

class RequestDetailScreen extends ConsumerWidget {
  const RequestDetailScreen({super.key, required this.requestId});

  final String requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FreightRequest? request = ref
        .watch(freightProvider)
        .requestById(requestId);
    if (request == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Request details')),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: ErrorState(
            title: 'Request not found',
            message: 'This request may have been removed. Return to My Requests to choose another one.',
            onRetry: () => context.go('/requester/requests'),
          ),
        ),
      );
    }
    final PorterModel? porter = request.porterId == null
        ? null
        : ref.watch(freightProvider).porterById(request.porterId!);
    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(request.id),
        actions: <Widget>[
          IconButton(
            tooltip: 'Copy request ID',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: request.id));
              showAppSnackBar(context, '${request.id} copied to clipboard.');
            },
            icon: const Icon(Icons.copy_rounded, size: 19),
          ),
          PopupMenuButton<String>(
            tooltip: 'Request actions',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (String value) {
              switch (value) {
                case 'edit':
                  context.push('/requester/request/${request.id}/edit');
                case 'price':
                  context.push('/requester/price/${request.id}');
                case 'cancel':
                  _cancel(context, ref, request);
                case 'matches':
                  context.push('/requester/matches/${request.id}');
              }
            },
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              if (request.canEdit)
                const PopupMenuItem<String>(
                  value: 'edit',
                  child: Text('Edit request'),
                ),
              const PopupMenuItem<String>(
                value: 'price',
                child: Text('Price breakdown'),
              ),
              if (request.status.isOpenForPorter)
                const PopupMenuItem<String>(
                  value: 'matches',
                  child: Text('Find transporters'),
                ),
              if (request.canCancel)
                const PopupMenuItem<String>(
                  value: 'cancel',
                  child: Text(
                    'Cancel request',
                    style: TextStyle(color: AppColors.error),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      request.cargoName,
                      style: text.headlineSmall?.copyWith(fontSize: 22),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${request.requesterBusiness} • posted ${relativeTime(request.createdAt)}',
                      style: text.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusChip(status: request.status),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              UrgencyChip(urgency: request.urgency),
              if (request.isShared)
                SoftChip(
                  label: request.poolId ?? 'Shared load',
                  icon: Icons.groups_outlined,
                  dense: true,
                  foreground: AppColors.secondary,
                  background: AppColors.softBlue,
                ),
              if (request.isPerishable)
                const SoftChip(
                  label: 'Perishable',
                  icon: Icons.eco_outlined,
                  dense: true,
                  foreground: AppColors.success,
                  background: AppColors.successLight,
                ),
              SoftChip(
                label: '${request.distanceKm.round()} km',
                icon: Icons.straighten_rounded,
                dense: true,
                foreground: AppColors.textSecondary,
                background: AppColors.softGrey,
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (request.status == RequestStatus.cancelled)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: InfoBanner(
                title: 'This request was cancelled',
                message: 'No charges apply in this demo. You can post a new request with the same route at any time.',
                tone: BannerTone.error,
                icon: Icons.block_rounded,
              ),
            ),
          if (request.status == RequestStatus.delivered)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: InfoBanner(
                title: 'Delivered',
                message: 'The simulated proof of delivery is available below. All timestamps are demo values.',
                tone: BannerTone.success,
                icon: Icons.check_circle_outline_rounded,
              ),
            ),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: <Widget>[
                RouteMap(
                  route: <AppLocation>[request.pickup, request.delivery],
                  height: 150,
                  showLegend: false,
                  progress: request.isAssigned
                      ? request.progress.clamp(0.05, 0.98)
                      : null,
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
                RouteSummaryBar(
                  from: request.pickup,
                  to: request.delivery,
                  distanceKm: request.distanceKm,
                  durationMin: (request.distanceKm / 42 * 60).round() + 20,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (request.isAssigned) ...<Widget>[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(
                        Icons.local_shipping_outlined,
                        size: 18,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 6),
                      Text('Assigned transporter', style: text.titleSmall),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      AvatarCircle(
                        name: porter?.name ?? request.porterName ?? 'Porter',
                        initials: porter?.initials,
                        size: 46,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              porter?.name ?? request.porterName ?? 'Porter',
                              style: text.titleSmall,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${request.vehicleType ?? 'Vehicle'} • ${request.vehicleNumber ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodySmall?.copyWith(fontSize: 10.5),
                            ),
                            if (porter != null) ...<Widget>[
                              const SizedBox(height: 3),
                              Row(
                                children: <Widget>[
                                  const Icon(
                                    Icons.star_rounded,
                                    size: 12,
                                    color: AppColors.warning,
                                  ),
                                  Text(
                                    ' ${porter.rating.toStringAsFixed(1)} • ${porter.completedTrips} trips',
                                    style: text.labelSmall?.copyWith(
                                      fontSize: 9.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Call transporter (simulated)',
                        onPressed: () => showInfoDialog(
                          context,
                          title: 'Call ${porter?.name ?? request.porterName}',
                          message:
                              'Phone calls are simulated in this demo. The transporter number on file is ${porter?.phone ?? 'not available'}.\n\nNo real call will be placed.',
                          icon: Icons.call_outlined,
                          buttonLabel: 'Close',
                        ),
                        style: IconButton.styleFrom(
                          backgroundColor: AppColors.softGreen,
                          foregroundColor: AppColors.primary,
                        ),
                        icon: const Icon(Icons.call_outlined, size: 18),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () =>
                              context.push('/requester/price/${request.id}'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 40),
                          ),
                          child: const Text('Price breakdown'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed: () =>
                              context.push('/requester/tracking/${request.id}'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 40),
                          ),
                          child: const Text('Track shipment'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          _DetailSection(
            title: 'Shipment timeline',
            icon: Icons.timeline_rounded,
            child: _StatusTimeline(request: request),
          ),
          const SizedBox(height: 10),
          _DetailSection(
            title: 'Cargo details',
            icon: Icons.inventory_2_outlined,
            child: Column(
              children: <Widget>[
                DetailRow(
                  label: 'Category',
                  value: request.category.label,
                  icon: Icons.category_outlined,
                ),
                DetailRow(
                  label: 'Quantity',
                  value:
                      '${request.quantityLabel} • ${formatWeight(request.weightKg)}',
                  icon: Icons.scale_outlined,
                ),
                DetailRow(
                  label: 'Volume',
                  value: formatVolume(request.volumeM3),
                  icon: Icons.view_in_ar_outlined,
                ),
                DetailRow(
                  label: 'Handling',
                  value: request.specialHandling,
                  icon: Icons.spa_outlined,
                ),
                DetailRow(
                  label: 'Vehicle preference',
                  value: request.vehiclePreference,
                  icon: Icons.local_shipping_outlined,
                ),
                if (request.isPerishable) ...<Widget>[
                  DetailRow(
                    label: 'Harvest / packing',
                    value: request.harvestTime ?? 'Not specified',
                    icon: Icons.agriculture_outlined,
                  ),
                  DetailRow(
                    label: 'Shelf life',
                    value: '${request.shelfLifeHours ?? 0} hours',
                    icon: Icons.eco_outlined,
                  ),
                  DetailRow(
                    label: 'Max transit',
                    value: '${request.maxTransitHours ?? 0} hours',
                    icon: Icons.timer_outlined,
                  ),
                ],
                if (request.instructions.isNotEmpty)
                  DetailRow(
                    label: 'Instructions',
                    value: request.instructions,
                    icon: Icons.notes_rounded,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _DetailSection(
            title: 'Pickup & delivery',
            icon: Icons.route_outlined,
            child: Column(
              children: <Widget>[
                DetailRow(
                  label: 'Pickup',
                  value: request.pickup.shortLabel,
                  icon: Icons.trip_origin_rounded,
                ),
                DetailRow(
                  label: 'Pickup address',
                  value: request.pickup.address,
                  icon: Icons.place_outlined,
                ),
                DetailRow(
                  label: 'Delivery',
                  value: request.delivery.shortLabel,
                  icon: Icons.location_on_outlined,
                ),
                DetailRow(
                  label: 'Delivery address',
                  value: request.delivery.address,
                  icon: Icons.place_outlined,
                ),
                DetailRow(
                  label: 'Pickup date',
                  value:
                      '${formatDate(request.pickupDate)} • ${request.pickupWindow}',
                  icon: Icons.event_outlined,
                ),
                DetailRow(
                  label: 'Delivery deadline',
                  value: formatDateTime(request.deliveryDeadline),
                  icon: Icons.timer_outlined,
                ),
                DetailRow(
                  label: 'Flexible pickup',
                  value: request.flexiblePickup
                      ? 'Yes • up to ${request.maxWaitingHours} h wait'
                      : 'No',
                  icon: Icons.update_rounded,
                ),
                DetailRow(
                  label: 'Distance',
                  value: '${request.distanceKm.round()} km illustrative',
                  icon: Icons.straighten_rounded,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.receipt_long_outlined,
                      size: 18,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text('Price estimate', style: text.titleSmall),
                    ),
                    Text(
                      formatRupees(request.estimatedPrice),
                      style: text.titleLarge?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  request.isShared
                      ? 'Shared estimate • saving ${formatRupees(request.savedAmount)} vs dedicated'
                      : 'Dedicated-trip illustrative estimate',
                  style: text.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                    fontSize: 10.5,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.softGreen,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: <Widget>[
                      const Icon(
                        Icons.help_outline_rounded,
                        size: 16,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          'Understand how distance, weight and pooling shape this amount.',
                          style: text.labelSmall?.copyWith(
                            color: AppColors.primary,
                            fontSize: 10.5,
                            height: 1.4,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            context.push('/requester/price/${request.id}'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 28),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                        ),
                        child: const Text(
                          'Why?',
                          style: TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                ),
                if (request.budget != null) ...<Widget>[
                  const SizedBox(height: 8),
                  DetailRow(
                    label: 'Your target budget',
                    value: formatRupees(request.budget!),
                    icon: Icons.flag_outlined,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          _Actions(
            request: request,
            onEdit: () => context.push('/requester/request/${request.id}/edit'),
            onCancel: () => _cancel(context, ref, request),
            onMatches: () => context.push('/requester/matches/${request.id}'),
            onTrack: () => context.push('/requester/tracking/${request.id}'),
            onReceipt: () => showInfoDialog(
              context,
              title: 'Proof of delivery',
              message:
                  '${request.id} was marked delivered in this demo.\n\nPorter: ${request.porterName ?? 'Demo transporter'}\nVehicle: ${request.vehicleNumber ?? 'KA 00 XX 0000'}\nAmount: ${formatRupees(request.estimatedPrice)}\n\nThis is a simulated receipt, not a legal document.',
              icon: Icons.receipt_long_outlined,
              buttonLabel: 'Close receipt',
            ),
          ),
          const SizedBox(height: 12),
          const InfoBanner(
            message: 'Request statuses, transporter assignments and delivery receipts are simulated in memory. Restarting the app restores the sample state.',
            tone: BannerTone.neutral,
            icon: Icons.science_outlined,
            title: 'Demo notice',
          ),
        ],
      ),
    );
  }

  Future<void> _cancel(
    BuildContext context,
    WidgetRef ref,
    FreightRequest request,
  ) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Cancel ${request.id}?',
      message: 'The request will be removed from the porter feed. Any active demo trip carrying this cargo will offer a self-healing route.',
      confirmLabel: 'Cancel request',
      cancelLabel: 'Keep request',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    final bool result = ref
        .read(freightProvider.notifier)
        .cancelRequest(request.id);
    if (!context.mounted) return;
    showAppSnackBar(
      context,
      result
          ? '${request.id} cancelled.'
          : 'This request can no longer be cancelled.',
      icon: result ? Icons.check_circle_outline_rounded : Icons.info_outline,
    );
  }
}

class _StatusTimeline extends StatelessWidget {
  const _StatusTimeline({required this.request});

  final FreightRequest request;

  @override
  Widget build(BuildContext context) {
    final bool cancelled = request.status == RequestStatus.cancelled;
    final bool delivered = request.status == RequestStatus.delivered;
    final bool inTransit =
        request.status == RequestStatus.inTransit || delivered;
    final bool matched = request.isAssigned || inTransit;
    final List<TimelineEntry> entries = <TimelineEntry>[
      TimelineEntry(
        title: 'Request published',
        subtitle:
            '${request.requesterName} posted this load • ${relativeTime(request.createdAt)}',
        meta: formatDateShort(request.createdAt),
        tone: TimelineTone.success,
        completed: true,
      ),
      TimelineEntry(
        title: matched ? 'Transporter matched' : 'Waiting for a transporter',
        subtitle: matched
            ? '${request.porterName ?? 'Transporter'} • ${request.vehicleNumber ?? 'vehicle assigned'}'
            : 'Your request is visible to porters on this corridor.',
        meta: matched ? 'Done' : 'Open',
        tone: matched ? TimelineTone.primary : TimelineTone.warning,
        completed: matched,
      ),
      TimelineEntry(
        title: inTransit ? 'Cargo in transit' : 'Pickup scheduled',
        subtitle: inTransit
            ? 'Simulated live progress: ${(request.progress * 100).round()}%.'
            : '${formatDate(request.pickupDate)} • ${request.pickupWindow}',
        meta: inTransit ? 'Live' : 'Next',
        tone: inTransit ? TimelineTone.secondary : TimelineTone.muted,
        completed: inTransit,
      ),
      TimelineEntry(
        title: delivered ? 'Delivered' : 'Delivery deadline',
        subtitle: delivered
            ? 'Delivered to ${request.delivery.name}.'
            : 'Due ${formatDateTime(request.deliveryDeadline)}.',
        meta: delivered ? 'Done' : formatDateShort(request.deliveryDeadline),
        tone: delivered ? TimelineTone.success : TimelineTone.muted,
        completed: delivered,
      ),
      if (cancelled)
        TimelineEntry(
          title: 'Request cancelled',
          subtitle:
              'Cancelled by the requester. No charges apply in this demo.',
          meta: 'Closed',
          tone: TimelineTone.error,
          completed: true,
        ),
    ];
    return TimelineList(entries: entries);
  }
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({
    required this.title,
    required this.icon,
    required this.child,
  });

  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 18, color: AppColors.primary),
              const SizedBox(width: 6),
              Text(title, style: Theme.of(context).textTheme.titleSmall),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.request,
    required this.onEdit,
    required this.onCancel,
    required this.onMatches,
    required this.onTrack,
    required this.onReceipt,
  });

  final FreightRequest request;
  final VoidCallback onEdit;
  final VoidCallback onCancel;
  final VoidCallback onMatches;
  final VoidCallback onTrack;
  final VoidCallback onReceipt;

  @override
  Widget build(BuildContext context) {
    final List<Widget> actions = <Widget>[];
    if (request.canEdit) {
      actions.add(
        OutlinedButton.icon(
          onPressed: onEdit,
          icon: const Icon(Icons.edit_outlined, size: 17),
          label: const Text('Edit request'),
        ),
      );
    }
    if (request.status.isOpenForPorter) {
      actions.add(
        FilledButton.icon(
          onPressed: onMatches,
          icon: const Icon(Icons.handshake_outlined, size: 17),
          label: const Text('Find transporters'),
        ),
      );
    }
    if (request.isAssigned && request.status.isActive) {
      actions.add(
        FilledButton.icon(
          onPressed: onTrack,
          icon: const Icon(Icons.near_me_outlined, size: 17),
          label: const Text('Track shipment'),
        ),
      );
    }
    if (request.status == RequestStatus.delivered) {
      actions.add(
        FilledButton.icon(
          onPressed: onReceipt,
          icon: const Icon(Icons.receipt_long_outlined, size: 17),
          label: const Text('View receipt'),
        ),
      );
    }
    if (request.canCancel) {
      actions.add(
        OutlinedButton.icon(
          onPressed: onCancel,
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.error,
            side: const BorderSide(color: AppColors.error),
          ),
          icon: const Icon(Icons.close_rounded, size: 17),
          label: const Text('Cancel request'),
        ),
      );
    }
    if (actions.isEmpty) {
      return const InfoBanner(
        message: 'This request is closed. Its details remain available for your records.',
        tone: BannerTone.neutral,
        icon: Icons.lock_outline_rounded,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (int i = 0; i < actions.length; i++) ...<Widget>[
          actions[i],
          if (i != actions.length - 1) const SizedBox(height: 8),
        ],
      ],
    );
  }
}
