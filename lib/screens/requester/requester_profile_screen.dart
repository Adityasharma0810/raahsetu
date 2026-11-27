import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../models/user_model.dart';
import '../../providers/app_providers.dart';
import '../../providers/freight_provider.dart';
import '../../providers/requester_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

class RequesterProfileScreen extends ConsumerWidget {
  const RequesterProfileScreen({super.key});

  Future<void> _switchRole(BuildContext context, WidgetRef ref) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Switch to porter mode?',
      message: 'You will enter the transporter workspace with Mohan Gowda. Your requests and demo data stay shared.',
      confirmLabel: 'Switch role',
      icon: Icons.swap_horiz_rounded,
    );
    if (!confirmed || !context.mounted) return;
    ref.read(roleProvider.notifier).setRole(UserRole.porter);
    context.go('/porter/home');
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
    context.go('/requester/home');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UserModel user = ref.watch(currentRequesterProvider);
    final ({int active, int completed, int saved}) metrics = ref.watch(
      requesterMetricsProvider,
    );
    final int unread = ref.watch(requesterUnreadProvider);
    final String language = ref.watch(freightProvider).language;
    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: AppSpacing.screen,
          children: <Widget>[
            PageIntro(
              eyebrow: 'Requester account',
              title: 'Profile',
              subtitle: 'Business identity, preferences and demo controls.',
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
                        name: user.name,
                        initials: user.initials,
                        size: 62,
                        badge: Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            color: AppColors.success,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: const Icon(
                            Icons.check_rounded,
                            size: 11,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              user.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.titleLarge,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              user.businessName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 7),
                            Wrap(
                              spacing: 5,
                              runSpacing: 5,
                              children: <Widget>[
                                SoftChip(
                                  label: user.category.label,
                                  icon: Icons.storefront_outlined,
                                  dense: true,
                                ),
                                const SoftChip(
                                  label: 'Verified demo account',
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
                    value: user.phone,
                    icon: Icons.phone_outlined,
                  ),
                  DetailRow(
                    label: 'Primary location',
                    value: user.location.town,
                    icon: Icons.location_on_outlined,
                  ),
                  DetailRow(
                    label: 'Member since',
                    value: 'Jan 2024',
                    icon: Icons.calendar_month_outlined,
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
                          onPressed: () => context.push('/notifications'),
                          icon: const Icon(
                            Icons.notifications_none_rounded,
                            size: 18,
                          ),
                          label: const Text('Alerts'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Expanded(
                  child: StatTile(
                    label: 'Active requests',
                    value: '${metrics.active}',
                    icon: Icons.local_shipping_outlined,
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
                    label: 'Shared savings',
                    value: formatCompactRupees(metrics.saved),
                    icon: Icons.savings_outlined,
                    accent: AppColors.secondary,
                    background: AppColors.softBlue,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const SectionHeader(
              title: 'Preferences',
              subtitle: 'Everything here updates the shared demo state.',
            ),
            const SizedBox(height: 9),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              elevated: false,
              child: Column(
                children: <Widget>[
                  ActionTile(
                    icon: Icons.person_outline_rounded,
                    title: 'Edit business profile',
                    subtitle: 'Name, category, phone and base location',
                    onTap: () => context.push('/profile/edit'),
                  ),
                  const Divider(height: 1),
                  ActionTile(
                    icon: Icons.notifications_none_rounded,
                    title: 'Notifications',
                    subtitle: 'Matching, pooling and delivery updates',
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
                    title: 'Switch to porter mode',
                    subtitle: 'Open the transporter workspace as Mohan Gowda',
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
                    title: 'How RaahSetu works',
                    subtitle: 'A two-minute walkthrough of the demo',
                    onTap: () => showInfoDialog(
                      context,
                      title: 'How RaahSetu works',
                      message: 'Post a freight request, compare transporters, watch a simulated pickup and review a transparent price breakdown. Switch to porter mode to build a journey, run the QCG-DPD optimiser and manage return loads. All data is local and illustrative.',
                      icon: Icons.route_rounded,
                    ),
                  ),
                  const Divider(height: 1),
                  ActionTile(
                    icon: Icons.shield_outlined,
                    title: 'Privacy in this demo',
                    subtitle: 'No account, GPS, payment or network calls',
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
