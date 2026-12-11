import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/error_mapper.dart';
import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../data/repositories/optimization_api_repository.dart';
import '../../l10n/l10n.dart';
import '../../models/app_location.dart';
import '../../providers/freight_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/route_map.dart';
import '../../widgets/timeline.dart';

final _returnJourneyProvider = FutureProvider.autoDispose
    .family<ReturnJourneyProposal?, String>(
      (ref, tripId) =>
          ref.watch(freightProvider.notifier).getReturnJourney(tripId),
    );

class ReturnJourneyTab extends ConsumerStatefulWidget {
  const ReturnJourneyTab({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<ReturnJourneyTab> createState() => _ReturnJourneyTabState();
}

class _ReturnJourneyTabState extends ConsumerState<ReturnJourneyTab> {
  bool _accepting = false;

  Future<void> _accept(ReturnJourneyProposal proposal) async {
    setState(() => _accepting = true);
    try {
      await ref
          .read(freightProvider.notifier)
          .acceptReturnJourney(widget.tripId, proposal.shipmentIds);
      if (!mounted) return;
      ref.invalidate(_returnJourneyProvider(widget.tripId));
      showAppSnackBar(
        context,
        context.l10n.tripDetail_returnJourneyAdded,
        icon: Icons.check_circle_outline_rounded,
      );
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          friendlyErrorMessage(context.l10n, error),
          icon: Icons.error_outline_rounded,
          iconColor: AppColors.error,
        );
      }
    } finally {
      if (mounted) setState(() => _accepting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final AsyncValue<ReturnJourneyProposal?> journey = ref.watch(
      _returnJourneyProvider(widget.tripId),
    );
    return journey.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object error, StackTrace _) => ListView(
        padding: const EdgeInsets.all(20),
        children: <Widget>[
          InfoBanner(
            title: l10n.errorGeneric,
            message: friendlyErrorMessage(l10n, error),
            tone: BannerTone.error,
            actionLabel: l10n.retry,
            onAction: () =>
                ref.invalidate(_returnJourneyProvider(widget.tripId)),
          ),
        ],
      ),
      data: (ReturnJourneyProposal? proposal) {
        if (proposal == null) {
          return ListView(
            padding: const EdgeInsets.all(20),
            children: <Widget>[
              EmptyState(
                icon: Icons.route_outlined,
                title: l10n.tripDetail_returnJourneyTab,
                message: l10n.tripDetail_returnJourneyEmpty,
                compact: true,
              ),
              TextButton(
                onPressed: () =>
                    ref.invalidate(_returnJourneyProvider(widget.tripId)),
                child: Text(l10n.retry),
              ),
            ],
          );
        }
        return _journeyContent(context, proposal);
      },
    );
  }

  Widget _journeyContent(BuildContext context, ReturnJourneyProposal proposal) {
    final l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final AppLocation? origin = proposal.origin;
    final AppLocation? destination = proposal.destination;
    final List<AppLocation> route =
        <AppLocation>[
          ?origin,
          ...proposal.stops.map((ReturnJourneyStop stop) => stop.location),
          ?destination,
        ].fold<List<AppLocation>>(<AppLocation>[], (
          List<AppLocation> result,
          AppLocation location,
        ) {
          if (result.isEmpty || result.last.id != location.id) {
            result.add(location);
          }
          return result;
        });
    final Map<String, String> cargoByShipment = <String, String>{
      for (final ProposalShipment shipment in proposal.shipments)
        shipment.shipmentId: shipment.goodsType,
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      children: <Widget>[
        Text(
          l10n.tripDetail_returnJourneyTab,
          style: text.headlineSmall?.copyWith(fontSize: 21),
        ),
        if (origin != null && destination != null) ...<Widget>[
          const SizedBox(height: 3),
          Text(
            '${origin.town} → ${destination.town}',
            style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
          ),
        ],
        const SizedBox(height: 12),
        InfoBanner(
          message: proposal.requiresAcceptance
              ? l10n.tripDetail_returnJourneyOptional
              : l10n.tripDetail_returnJourneyAdded,
          tone: proposal.requiresAcceptance
              ? BannerTone.info
              : BannerTone.success,
          icon: proposal.requiresAcceptance
              ? Icons.info_outline_rounded
              : Icons.check_circle_outline_rounded,
        ),
        if (route.length > 1) ...<Widget>[
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.all(10),
            elevated: false,
            child: RouteMap(
              route: route,
              markers: <RouteMarker>[
                if (origin != null)
                  RouteMarker(
                    location: origin,
                    kind: RouteMarkerKind.start,
                    code: 'B',
                    label: origin.town,
                  ),
                for (final ReturnJourneyStop stop in proposal.stops)
                  RouteMarker(
                    location: stop.location,
                    kind: stop.stopType == 'pickup'
                        ? RouteMarkerKind.pickup
                        : RouteMarkerKind.delivery,
                    code: 'R${stop.sequence}',
                    label: stop.location.town,
                  ),
                if (destination != null)
                  RouteMarker(
                    location: destination,
                    kind: RouteMarkerKind.end,
                    code: 'A',
                    label: destination.town,
                  ),
              ],
              height: 205,
            ),
          ),
        ],
        if (proposal.estimatedDistanceKm != null ||
            proposal.estimatedProfit != null) ...<Widget>[
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              if (proposal.estimatedDistanceKm != null)
                Expanded(
                  child: StatTile(
                    label: l10n.tripDetail_distance,
                    value: '${proposal.estimatedDistanceKm!.round()} km',
                    icon: Icons.straighten_rounded,
                    accent: AppColors.secondary,
                    background: AppColors.softBlue,
                  ),
                ),
              if (proposal.estimatedDistanceKm != null &&
                  proposal.estimatedProfit != null)
                const SizedBox(width: 8),
              if (proposal.estimatedProfit != null)
                Expanded(
                  child: StatTile(
                    label: l10n.tripDetail_returnJourneyProfit,
                    value: formatCompactRupees(proposal.estimatedProfit!),
                    icon: Icons.currency_rupee_rounded,
                    accent: AppColors.success,
                    background: AppColors.successLight,
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        SectionHeader(
          title: l10n.tripDetail_returnJourneyStops,
          subtitle:
              '${proposal.shipments.length} loads • pickup and delivery order',
        ),
        const SizedBox(height: 9),
        AppCard(
          padding: const EdgeInsets.all(15),
          elevated: false,
          child: TimelineList(
            dense: true,
            entries: <TimelineEntry>[
              for (final ReturnJourneyStop stop in proposal.stops)
                TimelineEntry(
                  title:
                      '${stop.stopType == 'pickup' ? l10n.tripDetail_pickupStop : l10n.tripDetail_deliveryStop}: '
                      '${stop.location.town}',
                  subtitle: cargoByShipment[stop.shipmentId],
                  meta: stop.plannedArrival == null
                      ? l10n.tripDetail_scheduledStop
                      : formatDateTime(stop.plannedArrival!),
                  tone: stop.stopType == 'pickup'
                      ? TimelineTone.primary
                      : TimelineTone.secondary,
                  trailing: SoftChip(
                    label: 'R${stop.sequence}',
                    dense: true,
                    foreground: AppColors.textSecondary,
                    background: AppColors.softGrey,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        for (final ProposalShipment shipment in proposal.shipments)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppCard(
              padding: const EdgeInsets.all(13),
              elevated: false,
              child: Row(
                children: <Widget>[
                  const Icon(
                    Icons.inventory_2_outlined,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(shipment.goodsType, style: text.titleSmall),
                        Text(
                          '${shipment.pickupLocation} → ${shipment.destination}',
                          style: text.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    formatWeight(shipment.quantityKg),
                    style: text.labelMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (proposal.requiresAcceptance) ...<Widget>[
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _accepting ? null : () => _accept(proposal),
            icon: _accepting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check_rounded),
            label: Text(l10n.tripDetail_returnJourneyAccept),
          ),
        ],
      ],
    );
  }
}
