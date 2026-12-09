import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/phone_actions.dart';
import '../../core/utils/trip_route_helper.dart';
import '../../core/api/error_mapper.dart';
import '../../l10n/l10n.dart';
import '../../models/trip_model.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

class DeviationAlertScreen extends ConsumerStatefulWidget {
  const DeviationAlertScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<DeviationAlertScreen> createState() =>
      _DeviationAlertScreenState();
}

class _DeviationAlertScreenState extends ConsumerState<DeviationAlertScreen> {
  String _reason = 'Traffic';
  bool _acknowledged = false;
  bool _resolving = false;
  String? _errorMessage;

  static const List<String> _reasons = <String>[
    'Traffic',
    'Road closure',
    'Driver error',
    'Unknown',
  ];

  String _reasonLabel(AppLocalizations l10n, String reason) {
    return switch (reason) {
      'Traffic' => l10n.dev_reasonTraffic,
      'Road closure' => l10n.dev_reasonRoadClosure,
      'Driver error' => l10n.dev_reasonDriverError,
      _ => l10n.dev_reasonUnknown,
    };
  }

  Future<void> _acceptDetour(Trip trip) async {
    final l10n = context.l10n;
    setState(() {
      _resolving = true;
      _errorMessage = null;
    });
    try {
      await ref.read(freightProvider.notifier).confirmReroute(
            trip.id,
            additionalKm: 4.2,
            additionalMinutes: 18,
            reason: _reason,
          );
    } catch (error) {
      if (mounted) {
        final String msg = friendlyErrorMessage(l10n, error);
        setState(() {
          _resolving = false;
          _errorMessage = msg;
        });
        showAppSnackBar(
          context,
          msg,
          icon: Icons.error_outline_rounded,
          iconColor: AppColors.error,
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _resolving = false;
      _acknowledged = true;
    });
    showAppSnackBar(
      context,
      l10n.dev_detourAccepted(tripRouteTitleFromTrip(l10n, trip)),
      icon: Icons.alt_route_rounded,
    );
  }

  void _returnToRoute() {
    setState(() => _acknowledged = true);
    showAppSnackBar(
      context,
      context.l10n.dev_liveNavNotConnected,
      icon: Icons.info_outline_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final Trip? trip = ref.watch(porterTripByIdProvider(widget.tripId));
    if (trip == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.dev_title)),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: ErrorState(
            title: l10n.dev_tripNotFound,
            message: l10n.dev_tripNotFoundMsg,
            onRetry: () => context.go('/porter/trips'),
          ),
        ),
      );
    }
    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.dev_headerTitle),
        actions: <Widget>[
          IconButton(
            tooltip: l10n.dev_tripDetails,
            onPressed: () => context.push('/porter/trips/${trip.id}'),
            icon: const Icon(Icons.receipt_long_outlined, size: 20),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
          children: <Widget>[
            AppCard(
              padding: const EdgeInsets.all(16),
              color: AppColors.errorLight,
              borderColor: const Color(0xFFF3D2D2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const IconBubble(
                    icon: Icons.warning_amber_rounded,
                    color: AppColors.error,
                    background: Colors.white,
                    size: 46,
                    iconSize: 23,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          l10n.dev_offRouteHeading,
                          style: text.titleMedium?.copyWith(
                            color: AppColors.error,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          l10n.dev_detectedDetails(
                            formatTime(DateTime.now()),
                            tripRouteTitleFromTrip(l10n, trip),
                          ),
                          style: text.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            AppCard(
              padding: const EdgeInsets.all(14),
              elevated: false,
              child: Row(
                children: <Widget>[
                  const IconBubble(
                    icon: Icons.route_rounded,
                    size: 42,
                    iconSize: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          l10n.dev_assignedDriver,
                          style: text.titleSmall?.copyWith(fontSize: 13.5),
                        ),
                        Text(
                          l10n.dev_tripStatusLine(
                            tripRouteTitleFromTrip(l10n, trip),
                            trip.status.label,
                          ),
                          style: text.labelSmall?.copyWith(
                            color: AppColors.textSecondary,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SectionHeader(
              title: l10n.dev_reportedReason,
              subtitle: l10n.dev_reasonSubtitle,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final String reason in _reasons)
                  ChoiceChip(
                    label: Text(_reasonLabel(l10n, reason)),
                    selected: _reason == reason,
                    onSelected: (_) => setState(() => _reason = reason),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            InfoBanner(
              message: l10n.dev_infoMessage,
              tone: BannerTone.warning,
              icon: Icons.info_outline_rounded,
            ),
            const SizedBox(height: 16),
            if (_errorMessage != null) ...<Widget>[
              InfoBanner(
                message: _errorMessage!,
                tone: BannerTone.error,
                icon: Icons.error_outline_rounded,
                actionLabel: l10n.retry,
                onAction: () => _acceptDetour(trip),
              ),
              const SizedBox(height: 12),
            ],
            if (!_acknowledged) ...<Widget>[
              FilledButton.icon(
                onPressed: () => _returnToRoute(),
                icon: const Icon(Icons.navigation_rounded, size: 19),
                label: Text(l10n.dev_instructReturn),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _resolving ? null : () => _acceptDetour(trip),
                icon: _resolving
                    ? const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.alt_route_rounded, size: 18),
                label: Text(
                  _resolving ? l10n.dev_recordingDetour : l10n.dev_acceptDetour,
                ),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => shareOnWhatsApp(
                  context,
                  message: l10n.dev_delayWhatsappMessage(
                    tripRouteTitleFromTrip(l10n, trip),
                    _reasonLabel(l10n, _reason),
                  ),
                ),
                icon: const Icon(Icons.share_outlined, size: 18),
                label: Text(l10n.dev_sendAlert),
              ),
            ] else ...<Widget>[
              InfoBanner(
                title: l10n.dev_handledTitle,
                message: l10n.dev_handledMessage,
                tone: BannerTone.success,
                icon: Icons.check_circle_outline_rounded,
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () =>
                    context.push('/porter/route-control/${trip.id}'),
                icon: const Icon(Icons.alt_route_rounded, size: 18),
                label: Text(l10n.dev_openRouteControl),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => context.push('/porter/trips/${trip.id}'),
                child: Text(l10n.dev_backToTrip),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              l10n.dev_noLiveTrackingNote,
              textAlign: TextAlign.center,
              style: text.labelSmall?.copyWith(
                color: AppColors.textMuted,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
