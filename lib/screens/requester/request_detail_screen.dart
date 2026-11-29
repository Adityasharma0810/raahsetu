import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../models/app_location.dart';
import '../../models/freight_request_model.dart';
import '../../models/freight_state.dart';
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
    final ShipmentModel? shipment = ref
        .watch(freightProvider)
        .valueOrNull
        ?.shipmentById(requestId);
    if (shipment == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Request details')),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: ErrorState(
            title: 'Request not found',
            message: 'This request may have been removed or is not yet loaded. Return to My Requests to choose another one.',
            onRetry: () => context.go('/requester/requests'),
          ),
        ),
      );
    }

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

    final bool canEdit = shipment.statusEnum == ShipmentStatus.pending ||
        shipment.statusEnum == ShipmentStatus.proposed;
    final bool canCancel = shipment.statusEnum != ShipmentStatus.delivered &&
        shipment.statusEnum != ShipmentStatus.cancelled;
    final bool isCancelled = shipment.statusEnum == ShipmentStatus.cancelled;
    final bool isDelivered = shipment.statusEnum == ShipmentStatus.delivered;
    final bool isActive = shipment.statusEnum.isActive;

    final PriceBreakdown priceBreakdown = PriceBreakdown.illustrative(
      distanceKm: 0,
      weightKg: shipment.quantityKg,
      pooled: false,
    );

    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(shipment.id),
        actions: <Widget>[
          IconButton(
            tooltip: 'Copy request ID',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: shipment.id));
              showAppSnackBar(context, '${shipment.id} copied to clipboard.');
            },
            icon: const Icon(Icons.copy_rounded, size: 19),
          ),
          PopupMenuButton<String>(
            tooltip: 'Request actions',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (String value) {
              switch (value) {
                case 'edit':
                  context.push('/requester/request/${shipment.id}/edit');
                case 'price':
                  context.push('/requester/price/${shipment.id}');
                case 'cancel':
                  _cancel(context, ref, shipment);
                case 'matches':
                  context.push('/requester/matches/${shipment.id}');
              }
            },
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              if (canEdit)
                const PopupMenuItem<String>(
                  value: 'edit',
                  child: Text('Edit request'),
                ),
              const PopupMenuItem<String>(
                value: 'price',
                child: Text('Price breakdown'),
              ),
              if (shipment.statusEnum.isOpenForPorter)
                const PopupMenuItem<String>(
                  value: 'matches',
                  child: Text('Find transporters'),
                ),
              if (canCancel)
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
                      shipment.goodsType,
                      style: text.headlineSmall?.copyWith(fontSize: 22),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${shipment.shipperId} • posted ${shipment.createdAt != null ? relativeTime(DateTime.tryParse(shipment.createdAt!) ?? DateTime.now()) : 'recently'}',
                      style: text.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SoftChip(
                label: shipment.status ?? 'pending',
                dense: false,
                foreground: isActive ? AppColors.primary : AppColors.textSecondary,
                background: isActive ? AppColors.softGreen : AppColors.softGrey,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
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
              SoftChip(
                label: '${shipment.quantityKg.round()} kg',
                icon: Icons.scale_outlined,
                dense: true,
                foreground: AppColors.textSecondary,
                background: AppColors.softGrey,
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (isCancelled)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: InfoBanner(
                title: 'This request was cancelled',
                message: 'No charges apply. You can post a new request with the same route at any time.',
                tone: BannerTone.error,
                icon: Icons.block_rounded,
              ),
            ),
          if (isDelivered)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: InfoBanner(
                title: 'Delivered',
                message: 'The cargo has been delivered to its destination.',
                tone: BannerTone.success,
                icon: Icons.check_circle_outline_rounded,
              ),
            ),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: <Widget>[
                RouteMap(
                  route: <AppLocation>[pickup, delivery],
                  height: 150,
                  showLegend: false,
                  markers: <RouteMarker>[
                    RouteMarker(
                      location: pickup,
                      kind: RouteMarkerKind.start,
                      label: pickup.town,
                    ),
                    RouteMarker(
                      location: delivery,
                      kind: RouteMarkerKind.end,
                      label: delivery.town,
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
              ],
            ),
          ),
          const SizedBox(height: 10),
          _DetailSection(
            title: 'Shipment timeline',
            icon: Icons.timeline_rounded,
            child: _StatusTimeline(shipment: shipment),
          ),
          const SizedBox(height: 10),
          _DetailSection(
            title: 'Cargo details',
            icon: Icons.inventory_2_outlined,
            child: Column(
              children: <Widget>[
                DetailRow(
                  label: 'Goods type',
                  value: shipment.goodsType,
                  icon: Icons.category_outlined,
                ),
                DetailRow(
                  label: 'Weight',
                  value: '${shipment.quantityKg.round()} kg',
                  icon: Icons.scale_outlined,
                ),
                if (shipment.urgency != null)
                  DetailRow(
                    label: 'Urgency',
                    value: shipment.urgency!,
                    icon: Icons.priority_high_rounded,
                  ),
                if (shipment.vehiclePreference != null)
                  DetailRow(
                    label: 'Vehicle preference',
                    value: shipment.vehiclePreference!,
                    icon: Icons.local_shipping_outlined,
                  ),
                if (shipment.additionalNotes != null &&
                    shipment.additionalNotes!.isNotEmpty)
                  DetailRow(
                    label: 'Notes',
                    value: shipment.additionalNotes!,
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
                  value: shipment.pickupLocation,
                  icon: Icons.trip_origin_rounded,
                ),
                DetailRow(
                  label: 'Destination',
                  value: shipment.destination,
                  icon: Icons.location_on_outlined,
                ),
                DetailRow(
                  label: 'Pickup time',
                  value: shipment.pickupTime,
                  icon: Icons.event_outlined,
                ),
                DetailRow(
                  label: 'Delivery deadline',
                  value: shipment.deliveryDeadline,
                  icon: Icons.timer_outlined,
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
                      formatRupees(priceBreakdown.total),
                      style: text.titleLarge?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Illustrative estimate based on weight',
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
                          'Understand how weight shapes this estimate.',
                          style: text.labelSmall?.copyWith(
                            color: AppColors.primary,
                            fontSize: 10.5,
                            height: 1.4,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            context.push('/requester/price/${shipment.id}'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 28),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                        ),
                        child: const Text(
                          'Details',
                          style: TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _Actions(
            shipment: shipment,
            canEdit: canEdit,
            canCancel: canCancel,
            onEdit: () =>
                context.push('/requester/request/${shipment.id}/edit'),
            onCancel: () => _cancel(context, ref, shipment),
            onMatches: () =>
                context.push('/requester/matches/${shipment.id}'),
            onTrack: () =>
                context.push('/requester/tracking/${shipment.id}'),
          ),
          const SizedBox(height: 12),
          const InfoBanner(
            message: 'Request statuses are loaded from the backend API. Connect to the backend to see live status updates.',
            tone: BannerTone.neutral,
            icon: Icons.cloud_outlined,
            title: 'Live data',
          ),
        ],
      ),
    );
  }

  Future<void> _cancel(
    BuildContext context,
    WidgetRef ref,
    ShipmentModel shipment,
  ) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Cancel ${shipment.id}?',
      message: 'The request will be removed from the porter feed.',
      confirmLabel: 'Cancel request',
      cancelLabel: 'Keep request',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(freightProvider.notifier).cancelRequest(shipment.id);
      if (!context.mounted) return;
      showAppSnackBar(context, 'Shipment cancelled.', icon: Icons.check_circle_outline_rounded);
    } catch (error) {
      if (context.mounted) showAppSnackBar(context, 'Could not cancel shipment: $error');
    }
  }
}

class _StatusTimeline extends StatelessWidget {
  const _StatusTimeline({required this.shipment});

  final ShipmentModel shipment;

  @override
  Widget build(BuildContext context) {
    final ShipmentStatus status = shipment.statusEnum;
    final bool cancelled = status == ShipmentStatus.cancelled;
    final bool delivered = status == ShipmentStatus.delivered;
    final bool inTransit = status == ShipmentStatus.in_transit;
    final bool booked = status == ShipmentStatus.booked || inTransit || delivered;

    final List<TimelineEntry> entries = <TimelineEntry>[
      TimelineEntry(
        title: 'Request published',
        subtitle: 'Shipper posted this load',
        meta: shipment.createdAt != null
            ? formatDateShort(
                DateTime.tryParse(shipment.createdAt!) ?? DateTime.now(),
              )
            : 'Done',
        tone: TimelineTone.success,
        completed: true,
      ),
      TimelineEntry(
        title: booked ? 'Transporter matched' : 'Waiting for a transporter',
        subtitle: booked
            ? 'Transporter assigned to this shipment'
            : 'Your request is visible to porters on this corridor.',
        meta: booked ? 'Done' : 'Open',
        tone: booked ? TimelineTone.primary : TimelineTone.warning,
        completed: booked,
      ),
      TimelineEntry(
        title: inTransit || delivered ? 'Cargo in transit' : 'Pickup scheduled',
        subtitle: inTransit
            ? 'Cargo is currently being transported.'
            : delivered
            ? 'Cargo was transported successfully.'
            : 'Waiting for pickup at ${shipment.pickupLocation}.',
        meta: inTransit ? 'Live' : delivered ? 'Done' : 'Next',
        tone: inTransit || delivered
            ? TimelineTone.secondary
            : TimelineTone.muted,
        completed: inTransit || delivered,
      ),
      TimelineEntry(
        title: delivered ? 'Delivered' : 'Delivery deadline',
        subtitle: delivered
            ? 'Delivered to ${shipment.destination}.'
            : 'Due ${shipment.deliveryDeadline}.',
        meta: delivered ? 'Done' : 'Pending',
        tone: delivered ? TimelineTone.success : TimelineTone.muted,
        completed: delivered,
      ),
      if (cancelled)
        const TimelineEntry(
          title: 'Request cancelled',
          subtitle: 'Cancelled by the requester.',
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
    required this.shipment,
    required this.canEdit,
    required this.canCancel,
    required this.onEdit,
    required this.onCancel,
    required this.onMatches,
    required this.onTrack,
  });

  final ShipmentModel shipment;
  final bool canEdit;
  final bool canCancel;
  final VoidCallback onEdit;
  final VoidCallback onCancel;
  final VoidCallback onMatches;
  final VoidCallback onTrack;

  @override
  Widget build(BuildContext context) {
    final List<Widget> actions = <Widget>[];
    if (canEdit) {
      actions.add(
        OutlinedButton.icon(
          onPressed: onEdit,
          icon: const Icon(Icons.edit_outlined, size: 17),
          label: const Text('Edit request'),
        ),
      );
    }
    if (shipment.statusEnum.isOpenForPorter) {
      actions.add(
        FilledButton.icon(
          onPressed: onMatches,
          icon: const Icon(Icons.handshake_outlined, size: 17),
          label: const Text('Find transporters'),
        ),
      );
    }
    if (shipment.statusEnum.isActive) {
      actions.add(
        FilledButton.icon(
          onPressed: onTrack,
          icon: const Icon(Icons.near_me_outlined, size: 17),
          label: const Text('Track shipment'),
        ),
      );
    }
    if (shipment.statusEnum == ShipmentStatus.delivered) {
      actions.add(
        FilledButton.icon(
          onPressed: () => showInfoDialog(
            context,
            title: 'Proof of delivery',
            message: '${shipment.id} has been marked as delivered.',
            icon: Icons.receipt_long_outlined,
            buttonLabel: 'Close',
          ),
          icon: const Icon(Icons.receipt_long_outlined, size: 17),
          label: const Text('View receipt'),
        ),
      );
    }
    if (canCancel) {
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
