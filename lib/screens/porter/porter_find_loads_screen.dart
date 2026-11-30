import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../models/freight_state.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

class PorterFindLoadsScreen extends ConsumerStatefulWidget {
  const PorterFindLoadsScreen({super.key});

  @override
  ConsumerState<PorterFindLoadsScreen> createState() =>
      _PorterFindLoadsScreenState();
}

class _PorterFindLoadsScreenState extends ConsumerState<PorterFindLoadsScreen> {
  final TextEditingController _search = TextEditingController();
  final Set<String> _hiddenForSession = <String>{};
  String? _acceptingId;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _accept(ShipmentModel load) async {
    setState(() => _acceptingId = load.id);
    try {
      final String tripId = await ref.read(freightProvider.notifier).acceptOpportunity(load.id);
      if (!mounted) return;
      setState(() => _acceptingId = null);
      showAppSnackBar(context, 'Shipment accepted.');
      context.push('/porter/trips/$tripId');
    } catch (error) {
      if (!mounted) return;
      setState(() => _acceptingId = null);
      showAppSnackBar(context, 'Could not accept shipment: $error',
          icon: Icons.error_outline_rounded, iconColor: AppColors.error);
    }
  }

  void _skip(ShipmentModel load) {
    setState(() => _hiddenForSession.add(load.id));
    showAppSnackBar(
      context,
      'Shipment hidden for this session.',
      icon: Icons.visibility_off_outlined,
      actionLabel: 'Undo',
      onAction: () {
        if (mounted) setState(() => _hiddenForSession.remove(load.id));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<ShipmentModel> all = ref.watch(porterAvailableLoadsProvider);
    final freight = ref.watch(freightProvider);
    final Object? loadError = freight.hasError ? freight.error : null;
    final bool available = ref.watch(porterAvailabilityProvider);
    final String query = _search.text.trim().toLowerCase();
    final List<ShipmentModel> filtered = all
        .where(
          (ShipmentModel load) =>
              !_hiddenForSession.contains(load.id) &&
              (query.isEmpty ||
              load.goodsType.toLowerCase().contains(query) ||
              load.id.toLowerCase().contains(query) ||
              load.pickupLocation.toLowerCase().contains(query) ||
              load.destination.toLowerCase().contains(query)),
        )
        .toList();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            try {
              await ref.read(freightProvider.notifier).refresh();
              if (context.mounted) showAppSnackBar(context, 'Load board refreshed.');
            } catch (error) {
              if (context.mounted) showAppSnackBar(context, 'Refresh failed: $error');
            }
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[
              if (loadError != null) ...<Widget>[
                InfoBanner(
                  title: 'Live data unavailable',
                  message: '$loadError',
                  tone: BannerTone.error,
                  icon: Icons.cloud_off_outlined,
                ),
                const SizedBox(height: 12),
              ],
              PageIntro(
                eyebrow: 'Load board',
                title: 'Find loads',
                subtitle:
                    '${filtered.length} of ${all.length} available loads',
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
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: InfoBanner(
                    title: 'You are paused',
                    message:
                        'Existing trips continue, but new requests will not '
                        'be suggested. Turn availability back on from your '
                        'profile or dashboard.',
                    tone: BannerTone.warning,
                    icon: Icons.pause_circle_outline_rounded,
                  ),
                ),
              AppSearchField(
                controller: _search,
                hint: 'Search cargo or location',
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 14),
              if (filtered.isEmpty)
                EmptyState(
                  icon: Icons.search_off_rounded,
                  title: all.isEmpty
                      ? 'Your feed is empty'
                      : 'No loads match these filters',
                  message: all.isEmpty
                      ? 'No available loads at this time. '
                          'Check back later.'
                      : 'Clear the search to widen the results.',
                  actionLabel:
                      all.isEmpty ? 'Refresh load board' : 'Clear filters',
                  onAction: all.isEmpty
                      ? () async {
                          try {
                            await ref.read(freightProvider.notifier).refresh();
                          } catch (error) {
                            if (context.mounted) {
                              showAppSnackBar(
                                context,
                                'Refresh failed: $error',
                              );
                            }
                          }
                        }
                      : () {
                          setState(() {
                            _hiddenForSession.clear();
                            _search.clear();
                          });
                        },
                )
              else
                for (final ShipmentModel load in filtered) ...<Widget>[
                  _LoadCard(
                    load: load,
                    isAccepting: _acceptingId == load.id,
                    onAccept: () => _accept(load),
                    onSkip: () => _skip(load),
                  ),
                  const SizedBox(height: 9),
                ],
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _LoadCard extends StatelessWidget {
  const _LoadCard({
    required this.load,
    required this.isAccepting,
    required this.onAccept,
    required this.onSkip,
  });

  final ShipmentModel load;
  final bool isAccepting;
  final VoidCallback onAccept;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(14),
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
                      load.goodsType,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${load.pickupLocation} \u2192 ${load.destination}',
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
                label: load.status ?? 'pending',
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: <Widget>[
              SoftChip(
                label: '${load.quantityKg.round()} kg',
                icon: Icons.scale_outlined,
                dense: true,
                foreground: AppColors.textSecondary,
                background: AppColors.softGrey,
              ),
              if (load.urgency != null)
                SoftChip(
                  label: load.urgency!,
                  icon: Icons.priority_high_rounded,
                  dense: true,
                  foreground: AppColors.secondary,
                  background: AppColors.softBlue,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: onSkip,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                  ),
                  child: const Text('Not for me'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: isAccepting ? null : onAccept,
                  icon: isAccepting
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check_rounded, size: 16),
                  label: const Text('Accept'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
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
