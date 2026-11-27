import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../models/porter_model.dart';
import '../../models/freight_request_model.dart';
import '../../models/user_model.dart';
import '../../providers/app_providers.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

class PorterProfileScreen extends ConsumerWidget {
  const PorterProfileScreen({super.key});

  Future<void> _switchRole(BuildContext context, WidgetRef ref) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Switch to requester mode?',
      message: 'You will enter the requester workspace as Aditya Rao. Requests and trips stay shared in the demo.',
      confirmLabel: 'Switch role',
      icon: Icons.swap_horiz_rounded,
    );
    if (!confirmed || !context.mounted) return;
    ref.read(roleProvider.notifier).setRole(UserRole.requester);
    context.go('/requester/home');
  }

  Future<void> _chooseLanguage(
    BuildContext context,
    WidgetRef ref,
    String current,
  ) async {
    final String? selected = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        return SimpleDialog(
          title: const Text('App language'),
          children: <Widget>[
            for (final String language in <String>[
              'English',
              'ಕನ್ನಡ',
              'हिन्दी',
            ])
              SimpleDialogOption(
                onPressed: () => Navigator.of(dialogContext).pop(language),
                child: Row(
                  children: <Widget>[
                    Expanded(child: Text(language)),
                    if (language == current)
                      const Icon(
                        Icons.check_circle_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
    if (selected == null || !context.mounted) return;
    ref.read(freightProvider.notifier).setLanguage(selected);
    showAppSnackBar(
      context,
      'Language set to $selected. Demo labels remain in English.',
      icon: Icons.translate_rounded,
    );
  }

  Future<void> _resetDemo(BuildContext context, WidgetRef ref) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Reset demo data?',
      message: 'All requests, trips, notifications and profile edits return to their original demo values.',
      confirmLabel: 'Reset demo',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    ref.read(freightProvider.notifier).resetDemo();
    showAppSnackBar(context, 'Demo data restored.');
    context.go('/porter/home');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PorterModel porter = ref.watch(currentPorterProvider);
    final ({double todayEarnings, int completedTrips, int utilisation})
    metrics = ref.watch(porterMetricsProvider);
    final int unread = ref.watch(porterUnreadProvider);
    final bool available = ref.watch(porterAvailabilityProvider);
    final String language = ref.watch(freightProvider).language;
    final int returnLoads = ref.watch(acceptedReturnLoadsProvider).length;
    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: AppSpacing.screen,
          children: <Widget>[
            PageIntro(
              eyebrow: 'Porter account',
              title: 'Profile',
              subtitle: 'Vehicle, availability and demo controls.',
              trailing: IconButton(
                tooltip: 'Notifications',
                onPressed: () => context.push('/notifications'),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white,
                  side: const BorderSide(color: AppColors.border),
                  minimumSize: const Size(42, 42),
                ),
                icon: Badge.count(
                  count: unread,
                  isLabelVisible: unread > 0,
                  backgroundColor: AppColors.error,
                  child: const Icon(Icons.notifications_none_rounded, size: 21),
                ),
              ),
            ),
            const SizedBox(height: 18),
            AppCard(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      AvatarCircle(
                        name: porter.name,
                        initials: porter.initials,
                        size: 62,
                        badge: Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            color: available
                                ? AppColors.success
                                : AppColors.textMuted,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                        ),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              porter.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.titleLarge,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${porter.experienceYears} years • ${porter.completedTrips} completed trips',
                              style: text.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 7),
                            Wrap(
                              spacing: 5,
                              runSpacing: 5,
                              children: <Widget>[
                                SoftChip(
                                  label:
                                      '${porter.rating.toStringAsFixed(1)} rating',
                                  icon: Icons.star_rounded,
                                  dense: true,
                                  foreground: const Color(0xFFA66B10),
                                  background: AppColors.warningLight,
                                ),
                                const SoftChip(
                                  label: 'Verified transporter',
                                  icon: Icons.verified_outlined,
                                  dense: true,
                                  foreground: AppColors.secondary,
                                  background: AppColors.softBlue,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Divider(height: 1),
                  const SizedBox(height: 4),
                  DetailRow(
                    label: 'Phone',
                    value: porter.phone,
                    icon: Icons.phone_outlined,
                  ),
                  DetailRow(
                    label: 'Current location',
                    value: porter.currentLocation.town,
                    icon: Icons.location_on_outlined,
                  ),
                  DetailRow(
                    label: 'Corridors',
                    value: porter.corridors.join(' • '),
                    icon: Icons.route_outlined,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => context.push('/profile/edit'),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Edit profile'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () =>
                              context.push('/porter/journey-setup'),
                          icon: const Icon(Icons.route_outlined, size: 18),
                          label: const Text('Journey'),
                        ),
                      ),
                    ],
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
                  IconBubble(
                    icon: available
                        ? Icons.wifi_tethering_rounded
                        : Icons.pause_circle_outline_rounded,
                    color: available
                        ? AppColors.success
                        : AppColors.textSecondary,
                    background: available
                        ? AppColors.successLight
                        : AppColors.softGrey,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          available ? 'Available for loads' : 'Paused',
                          style: text.titleSmall?.copyWith(fontSize: 13.5),
                        ),
                        Text(
                          available
                              ? 'Requesters can see your corridor.'
                              : 'Existing trips remain active.',
                          style: text.bodySmall?.copyWith(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: available,
                    onChanged: (bool value) {
                      ref
                          .read(freightProvider.notifier)
                          .setPorterAvailability(value);
                      showAppSnackBar(
                        context,
                        value
                            ? 'Availability turned on.'
                            : 'Availability paused.',
                        icon: value
                            ? Icons.wifi_tethering_rounded
                            : Icons.pause_circle_outline_rounded,
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: StatTile(
                    label: 'Today',
                    value: formatCompactRupees(metrics.todayEarnings),
                    icon: Icons.currency_rupee_rounded,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StatTile(
                    label: 'Completed',
                    value: '${metrics.completedTrips}',
                    icon: Icons.check_circle_outline_rounded,
                    accent: AppColors.success,
                    background: AppColors.successLight,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StatTile(
                    label: 'Fill rate',
                    value: '${metrics.utilisation}%',
                    icon: Icons.donut_large_rounded,
                    accent: AppColors.secondary,
                    background: AppColors.softBlue,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            SectionHeader(
              title: 'Vehicle',
              subtitle:
                  '${porter.vehicle.bodyType} • ${porter.vehicle.dimensions}',
              actionLabel: 'Edit',
              onAction: () => context.push('/profile/edit'),
            ),
            const SizedBox(height: 9),
            AppCard(
              padding: const EdgeInsets.all(15),
              elevated: false,
              child: Column(
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const IconBubble(
                        icon: Icons.local_shipping_outlined,
                        size: 42,
                        iconSize: 20,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              porter.vehicle.type.label,
                              style: text.titleSmall,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${porter.vehicle.registrationNumber} • ${porter.vehicle.fuelType}',
                              style: text.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SoftChip(
                        label: '${porter.capacityKg.round()} kg',
                        dense: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  MetricBar(
                    label: 'Booked capacity',
                    valueLabel:
                        '${formatWeight(ref.watch(freightProvider).journeyPlan.bookedWeightKg)} / ${formatWeight(porter.capacityKg)}',
                    fraction: ref
                        .watch(freightProvider)
                        .journeyPlan
                        .weightUtilisation,
                    helper: 'Updated when you accept an optimised route',
                  ),
                  const SizedBox(height: 9),
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: <Widget>[
                      for (final String corridor in porter.corridors)
                        SoftChip(
                          label: corridor,
                          icon: Icons.alt_route_rounded,
                          dense: true,
                          foreground: AppColors.textSecondary,
                          background: AppColors.softGrey,
                        ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: <Widget>[
                      for (final CargoCategory cargo in porter.acceptedCargo)
                        SoftChip(
                          label: cargo.label,
                          icon: Icons.category_outlined,
                          dense: true,
                          foreground: AppColors.primary,
                          background: AppColors.softGreen,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const SectionHeader(
              title: 'Preferences',
              subtitle: 'Shared demo state updates both dashboards.',
            ),
            const SizedBox(height: 9),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              elevated: false,
              child: Column(
                children: <Widget>[
                  ActionTile(
                    icon: Icons.person_outline_rounded,
                    title: 'Edit porter profile',
                    subtitle: 'Name, phone, vehicle and capacity',
                    onTap: () => context.push('/profile/edit'),
                  ),
                  const Divider(height: 1),
                  ActionTile(
                    icon: Icons.notifications_none_rounded,
                    title: 'Notifications',
                    subtitle: 'Matching, route and payout updates',
                    trailing: unread > 0
                        ? SoftChip(
                            label: '$unread new',
                            dense: true,
                            foreground: AppColors.error,
                            background: AppColors.errorLight,
                          )
                        : const SoftChip(
                            label: 'All read',
                            dense: true,
                            foreground: AppColors.success,
                            background: AppColors.successLight,
                          ),
                    onTap: () => context.push('/notifications'),
                  ),
                  const Divider(height: 1),
                  ActionTile(
                    icon: Icons.route_outlined,
                    title: 'Journey setup',
                    subtitle: 'Corridor, departure and detour limits',
                    onTap: () => context.push('/porter/journey-setup'),
                  ),
                  const Divider(height: 1),
                  ActionTile(
                    icon: Icons.replay_rounded,
                    title: 'Return loads',
                    subtitle: returnLoads == 0
                        ? 'No return cargo attached'
                        : '$returnLoads return load${returnLoads == 1 ? '' : 's'} attached',
                    trailing: const Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: AppColors.textMuted,
                    ),
                    onTap: () => context.push('/porter/return-loads'),
                  ),
                  const Divider(height: 1),
                  ActionTile(
                    icon: Icons.translate_rounded,
                    title: 'App language',
                    subtitle: language,
                    trailing: const Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: AppColors.textMuted,
                    ),
                    onTap: () => _chooseLanguage(context, ref, language),
                  ),
                  const Divider(height: 1),
                  ActionTile(
                    icon: Icons.swap_horiz_rounded,
                    title: 'Switch to requester mode',
                    subtitle: 'Open the requester workspace as Aditya Rao',
                    iconColor: AppColors.secondary,
                    iconBackground: AppColors.softBlue,
                    onTap: () => _switchRole(context, ref),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const SectionHeader(title: 'Demo & support'),
            const SizedBox(height: 9),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              elevated: false,
              child: Column(
                children: <Widget>[
                  ActionTile(
                    icon: Icons.help_outline_rounded,
                    title: 'How the optimiser works',
                    subtitle: 'QCG-DPD stages and demo limits',
                    onTap: () => showInfoDialog(
                      context,
                      title: 'QCG-DPD in this demo',
                      message: 'The optimiser is a scripted simulation with seven animated stages: freight graph generation, pickup-delivery pair generation, QUBO cost and constraint formulation, QAOAnsatz / QAOA candidate exploration, column generation and route improvement, classical feasibility verification, then best feasible route selection. Results are fixed illustrative values, not a live solver.',
                      icon: Icons.auto_awesome_rounded,
                    ),
                  ),
                  const Divider(height: 1),
                  ActionTile(
                    icon: Icons.shield_outlined,
                    title: 'Privacy in this demo',
                    subtitle: 'No GPS, payments or network calls',
                    onTap: () => showInfoDialog(
                      context,
                      title: 'Privacy',
                      message: 'This build runs entirely on your device with in-memory mock data. It does not request location permission, contact a server, process payments or store personal information outside the app session.',
                      icon: Icons.lock_outline_rounded,
                    ),
                  ),
                  const Divider(height: 1),
                  ActionTile(
                    icon: Icons.restart_alt_rounded,
                    title: 'Reset demo data',
                    subtitle: 'Restore all mock requests, trips and alerts',
                    iconColor: AppColors.error,
                    iconBackground: AppColors.errorLight,
                    onTap: () => _resetDemo(context, ref),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Center(
              child: Text(
                'RaahSetu demo • v1.0.0 • Illustrative data only',
                style: text.labelSmall?.copyWith(color: AppColors.textMuted),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
