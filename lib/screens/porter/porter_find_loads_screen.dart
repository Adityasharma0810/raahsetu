import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/api/error_mapper.dart';
import '../../l10n/l10n.dart';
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
    final l10n = context.l10n;
    setState(() => _acceptingId = load.id);
    try {
      final String tripId = await ref.read(freightProvider.notifier).acceptOpportunity(load.id);
      if (!mounted) return;
      setState(() => _acceptingId = null);
      showAppSnackBar(context, l10n.porterHome_shipmentAccepted);
      context.push('/porter/trips/$tripId');
    } catch (error) {
      if (!mounted) return;
      setState(() => _acceptingId = null);
      showAppSnackBar(context, friendlyErrorMessage(l10n, error),
          icon: Icons.error_outline_rounded, iconColor: AppColors.error);
    }
  }

  void _skip(ShipmentModel load) {
    final l10n = context.l10n;
    setState(() => _hiddenForSession.add(load.id));
    showAppSnackBar(
      context,
      l10n.findLoads_hiddenSession,
      icon: Icons.visibility_off_outlined,
      actionLabel: l10n.findLoads_undo,
      onAction: () {
        if (mounted) setState(() => _hiddenForSession.remove(load.id));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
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
              if (context.mounted) {
                showAppSnackBar(context, l10n.findLoads_boardRefreshed);
              }
            } catch (error) {
              if (context.mounted) {
                showAppSnackBar(context, friendlyErrorMessage(l10n, error));
              }
            }
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[
              if (loadError != null) ...<Widget>[
                InfoBanner(
                  title: l10n.porterHome_liveDataUnavailable,
                  message: friendlyErrorMessage(l10n, loadError),
                  tone: BannerTone.error,
                  icon: Icons.cloud_off_outlined,
                  actionLabel: l10n.retry,
                  onAction: () => ref.read(freightProvider.notifier).refresh(),
                ),
                const SizedBox(height: 12),
              ],
              PageIntro(
                eyebrow: l10n.findLoads_eyebrow,
                title: l10n.findLoads_title,
                subtitle: l10n.findLoads_availableCount(
                  filtered.length,
                  all.length,
                ),
                leadingIcon: Icons.local_shipping_rounded,
                trailing: IconButton(
                  tooltip: l10n.porterHome_returnLoads,
                  onPressed: () => context.push('/porter/return-loads'),
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.softBlue,
                    foregroundColor: AppColors.secondary,
                    minimumSize: const Size(48, 48),
                  ),
                  icon: const Icon(Icons.replay_rounded, size: 21),
                ),
              ),
              const SizedBox(height: 14),
              if (!available)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InfoBanner(
                    title: l10n.findLoads_pausedTitle,
                    message: l10n.findLoads_pausedMessage,
                    tone: BannerTone.warning,
                    icon: Icons.pause_circle_outline_rounded,
                  ),
                ),
              AppSearchField(
                controller: _search,
                hint: l10n.findLoads_searchHint,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 14),
              if (filtered.isEmpty)
                EmptyState(
                  icon: Icons.search_off_rounded,
                  title: all.isEmpty
                      ? l10n.findLoads_feedEmpty
                      : l10n.findLoads_noMatch,
                  message: all.isEmpty
                      ? l10n.findLoads_feedEmptyMsg
                      : l10n.findLoads_noMatchMsg,
                  actionLabel: all.isEmpty
                      ? l10n.findLoads_refreshBoard
                      : l10n.findLoads_clearFilters,
                  onAction: all.isEmpty
                      ? () async {
                          try {
                            await ref.read(freightProvider.notifier).refresh();
                          } catch (error) {
                            if (context.mounted) {
                              showAppSnackBar(
                                context,
                                friendlyErrorMessage(l10n, error),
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
    final l10n = context.l10n;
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
              StatusChip(
                status: requestStatusFromApi(load.status),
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
                    minimumSize: const Size(48, 48),
                  ),
                  child: Text(l10n.findLoads_notForMe),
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
                  label: Text(l10n.porterHome_accept),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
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
