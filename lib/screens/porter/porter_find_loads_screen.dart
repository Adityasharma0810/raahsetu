import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../models/freight_request_model.dart';
import '../../models/porter_model.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/request_cards.dart';
import '../../widgets/route_map.dart';

class PorterFindLoadsScreen extends ConsumerStatefulWidget {
  const PorterFindLoadsScreen({super.key});

  @override
  ConsumerState<PorterFindLoadsScreen> createState() =>
      _PorterFindLoadsScreenState();
}

class _PorterFindLoadsScreenState extends ConsumerState<PorterFindLoadsScreen> {
  final TextEditingController _search = TextEditingController();
  CargoCategory? _category;
  String? _acceptingId;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _accept(FreightRequest request) async {
    setState(() => _acceptingId = request.id);
    await simulateDelay(duration: const Duration(milliseconds: 550));
    if (!mounted) return;
    final String tripId = ref
        .read(freightProvider.notifier)
        .acceptOpportunity(request.id);
    setState(() => _acceptingId = null);
    if (tripId.isEmpty) {
      showAppSnackBar(
        context,
        'This load is no longer available.',
        icon: Icons.error_outline_rounded,
        iconColor: AppColors.error,
      );
      return;
    }
    showAppSnackBar(
      context,
      '${request.id} added to $tripId.',
      icon: Icons.check_circle_outline_rounded,
    );
    context.push('/porter/trips/$tripId');
  }

  void _skip(FreightRequest request) {
    ref.read(freightProvider.notifier).rejectLoad(request.id);
    showAppSnackBar(
      context,
      '${request.id} hidden from your feed.',
      icon: Icons.visibility_off_outlined,
      actionLabel: 'Undo',
      onAction: () {
        ref.read(freightProvider.notifier).resetRejectedLoads();
        if (mounted) setState(() {});
      },
    );
  }

  void _showDetails(FreightRequest request) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (BuildContext sheetContext) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            4,
            20,
            20 + MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        request.cargoName,
                        style: Theme.of(sheetContext).textTheme.titleLarge,
                      ),
                    ),
                    StatusChip(status: request.status, dense: true),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${request.id} • ${request.requesterBusiness}',
                  style: Theme.of(sheetContext).textTheme.bodySmall
                      ?.copyWith(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 14),
                RouteSummaryBar(
                  from: request.pickup,
                  to: request.delivery,
                  distanceKm: request.distanceKm,
                  durationMin: (request.distanceKm / 42 * 60).round() + 20,
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    SoftChip(
                      label: request.quantityLabel,
                      icon: Icons.scale_outlined,
                      dense: true,
                      foreground: AppColors.textSecondary,
                      background: AppColors.softGrey,
                    ),
                    SoftChip(
                      label: formatVolume(request.volumeM3),
                      icon: Icons.view_in_ar_outlined,
                      dense: true,
                      foreground: AppColors.textSecondary,
                      background: AppColors.softGrey,
                    ),
                    UrgencyChip(urgency: request.urgency),
                    if (request.isPerishable)
                      const SoftChip(
                        label: 'Perishable',
                        icon: Icons.eco_outlined,
                        dense: true,
                        foreground: AppColors.success,
                        background: AppColors.successLight,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1),
                DetailRow(
                  label: 'Pickup window',
                  value:
                      '${todayLabel(request.pickupDate)} • ${request.pickupWindow}',
                  icon: Icons.schedule_rounded,
                ),
                DetailRow(
                  label: 'Delivery deadline',
                  value: formatDateTime(request.deliveryDeadline),
                  icon: Icons.flag_outlined,
                ),
                DetailRow(
                  label: 'Vehicle preference',
                  value: request.vehiclePreference,
                  icon: Icons.local_shipping_outlined,
                ),
                DetailRow(
                  label: 'Budget',
                  value: request.budget == null
                      ? 'Open estimate'
                      : formatRupees(request.budget!),
                  icon: Icons.currency_rupee_rounded,
                ),
                DetailRow(
                  label: 'Special handling',
                  value: request.specialHandling,
                  icon: Icons.inventory_2_outlined,
                ),
                if (request.instructions.isNotEmpty)
                  DetailRow(
                    label: 'Instructions',
                    value: request.instructions,
                    icon: Icons.sticky_note_2_outlined,
                  ),
                const SizedBox(height: 10),
                AppCard(
                  padding: const EdgeInsets.all(13),
                  color: AppColors.softGreen,
                  borderColor: const Color(0xFFD6E8DD),
                  elevated: false,
                  child: Row(
                    children: <Widget>[
                      const Icon(
                        Icons.currency_rupee_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Illustrative payout ${formatRupees(request.estimatedPrice)}',
                          style: Theme.of(sheetContext).textTheme.titleSmall
                              ?.copyWith(
                                color: AppColors.primary,
                                fontSize: 13.5,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          _skip(request);
                        },
                        child: const Text('Not for me'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: _acceptingId == null
                            ? () {
                                Navigator.of(sheetContext).pop();
                                _accept(request);
                              }
                            : null,
                        child: const Text('Accept load'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final PorterModel porter = ref.watch(currentPorterProvider);
    final List<FreightRequest> all = ref.watch(porterAvailableLoadsProvider);
    final bool available = ref.watch(porterAvailabilityProvider);
    final String query = _search.text.trim().toLowerCase();
    final List<FreightRequest> filtered = all
        .where(
          (FreightRequest request) =>
              _category == null || request.category == _category,
        )
        .where(
          (FreightRequest request) =>
              query.isEmpty ||
              request.cargoName.toLowerCase().contains(query) ||
              request.id.toLowerCase().contains(query) ||
              request.pickup.town.toLowerCase().contains(query) ||
              request.delivery.town.toLowerCase().contains(query) ||
              request.requesterBusiness.toLowerCase().contains(query),
        )
        .toList();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            await simulateDelay(duration: const Duration(milliseconds: 600));
            if (!context.mounted) return;
            setState(() {});
            showAppSnackBar(context, 'Load board refreshed.');
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[
              PageIntro(
                eyebrow: 'Load board',
                title: 'Find loads',
                subtitle:
                    '${filtered.length} of ${all.length} open loads • ${porter.vehicle.type.label} ${porter.vehicle.registrationNumber}',
                trailing: IconButton(
                  tooltip: 'Return loads',
                  onPressed: () => context.push('/porter/return-loads'),
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.softBlue,
                    foregroundColor: AppColors.secondary,
                    minimumSize: const Size(42, 42),
                  ),
                  icon: const Icon(Icons.replay_rounded, size: 21),
                ),
              ),
              const SizedBox(height: 14),
              if (!available)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InfoBanner(
                    title: 'You are paused',
                    message: 'Existing trips continue, but new requests will not be suggested. Turn availability back on from your profile or dashboard.',
                    tone: BannerTone.warning,
                    icon: Icons.pause_circle_outline_rounded,
                    actionLabel: 'Manage availability',
                    onAction: () => context.go('/porter/profile'),
                  ),
                ),
              AppSearchField(
                controller: _search,
                hint: 'Search cargo, town or requester',
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 34,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: <Widget>[
                    ChoiceChip(
                      label: const Text('All cargo'),
                      selected: _category == null,
                      onSelected: (_) => setState(() => _category = null),
                    ),
                    for (final CargoCategory category
                        in CargoCategory.values) ...<Widget>[
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: Text(category.label),
                        selected: _category == category,
                        onSelected: (_) => setState(() => _category = category),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 13),
              InfoBanner(
                message:
                    'Illustrative payouts already include the shared-route discount for pooled loads. Capacity is checked against your ${porter.capacityKg.round()} kg / ${porter.capacityM3.toStringAsFixed(1)} m³ vehicle.',
                tone: BannerTone.info,
                icon: Icons.info_outline_rounded,
              ),
              const SizedBox(height: 14),
              if (filtered.isEmpty)
                EmptyState(
                  icon: Icons.search_off_rounded,
                  title: all.isEmpty
                      ? 'Your feed is empty'
                      : 'No loads match these filters',
                  message: all.isEmpty
                      ? 'You may have skipped every open load. Restore the feed to see the demo requests again.'
                      : 'Clear the search or choose another cargo category to widen the results.',
                  actionLabel: all.isEmpty
                      ? 'Restore load feed'
                      : 'Clear filters',
                  onAction: all.isEmpty
                      ? () {
                          ref
                              .read(freightProvider.notifier)
                              .resetRejectedLoads();
                          setState(() {});
                          showAppSnackBar(
                            context,
                            'Open loads restored.',
                            icon: Icons.restore_rounded,
                          );
                        }
                      : () {
                          _search.clear();
                          setState(() => _category = null);
                        },
                )
              else
                for (final FreightRequest request in filtered) ...<Widget>[
                  FreightRequestCard(
                    request: request,
                    showRequester: true,
                    onTap: () => _showDetails(request),
                    footer: Row(
                      children: <Widget>[
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => _showDetails(request),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 40),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            child: const Text('Details'),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _acceptingId == null
                                ? () => _accept(request)
                                : null,
                            icon: _acceptingId == request.id
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.add_rounded, size: 17),
                            label: Text(
                              _acceptingId == request.id ? 'Adding…' : 'Accept',
                            ),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 40),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: 'Skip this load',
                          onPressed: _acceptingId == null
                              ? () => _skip(request)
                              : null,
                          style: IconButton.styleFrom(
                            minimumSize: const Size(38, 38),
                            foregroundColor: AppColors.textSecondary,
                          ),
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 9),
                ],
              const SizedBox(height: 6),
              Text(
                'Accepting a load creates a real trip in the shared demo state and updates the requester’s dashboard.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: AppColors.textMuted, height: 1.5),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}
