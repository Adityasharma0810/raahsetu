import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../l10n/l10n.dart';
import '../../models/freight_state.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/locale_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/language_setting.dart';
import '../../widgets/pickers.dart';

class PorterProfileScreen extends ConsumerWidget {
  const PorterProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final UserModel user = ref.watch(currentPorterProvider);
    final List<TripModel> trips = ref.watch(porterTripsProvider);
    final int completedCount =
        trips.where((TripModel t) => t.status == 'completed').length;
    final int activeCount = trips
        .where(
          (TripModel t) =>
              t.status == 'in_transit' ||
              t.status == 'accepted' ||
              t.status == 'proposed',
        )
        .length;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.navProfile),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: l10n.signOut,
            onPressed: () async {
              await ref.read(authControllerProvider.notifier).signOut();
              if (!context.mounted) return;
              context.go('/welcome');
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: AppSpacing.screen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Center(
              child: Column(
                children: <Widget>[
                  AvatarCircle(
                    name: user.name,
                    initials: user.initials,
                    size: 80,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    user.name,
                    style: Theme.of(context).textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    user.businessName.isNotEmpty
                        ? user.businessName
                        : l10n.welcomePorterTitle,
                    style: Theme.of(context).textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            _ProfileSection(
              title: l10n.personalInformation,
              children: <Widget>[
                _ProfileRow(
                  icon: Icons.person_outlined,
                  label: l10n.fullName,
                  value: user.name,
                ),
                _ProfileRow(
                  icon: Icons.phone_outlined,
                  label: l10n.phoneOptional,
                  value: user.phone.isNotEmpty ? user.phone : l10n.notProvided,
                ),
                _ProfileRow(
                  icon: Icons.location_on_outlined,
                  label: l10n.selectLocationTitle,
                  value: user.location?.localizedName(l10n) ?? l10n.notSet,
                ),
              ],
            ),
            const SizedBox(height: 24),
            _ProfileSection(
              title: l10n.trips,
              children: <Widget>[
                _ProfileRow(
                  icon: Icons.local_shipping_outlined,
                  label: l10n.totalTrips,
                  value: trips.length.toString(),
                ),
                _ProfileRow(
                  icon: Icons.check_circle_outlined,
                  label: l10n.statusDelivered,
                  value: completedCount.toString(),
                ),
                _ProfileRow(
                  icon: Icons.schedule_outlined,
                  label: l10n.active,
                  value: activeCount.toString(),
                ),
              ],
            ),
            const SizedBox(height: 24),
            _ProfileSection(
              title: l10n.account,
              children: <Widget>[
                _ProfileRow(
                  icon: Icons.language_rounded,
                  label: l10n.profileLanguage,
                  value: LanguageSettingTile.languageName(
                    ref.watch(localeProvider)?.languageCode ?? 'kn',
                    l10n,
                  ),
                  trailing: const Icon(Icons.arrow_forward_rounded),
                  onTap: () => showLanguageSheet(context, ref),
                ),
                _ProfileRow(
                  icon: Icons.security_outlined,
                  label: l10n.security,
                  value: '',
                  trailing: const Icon(Icons.arrow_forward_rounded),
                  onTap: () =>
                      showAppSnackBar(context, l10n.securityComingSoon),
                ),
                _ProfileRow(
                  icon: Icons.info_outlined,
                  label: l10n.termsConditions,
                  value: '',
                  trailing: const Icon(Icons.arrow_forward_rounded),
                  onTap: () =>
                      showAppSnackBar(context, l10n.termsComingSoon),
                ),
                _ProfileRow(
                  icon: Icons.logout_outlined,
                  label: l10n.signOut,
                  value: '',
                  trailing: const Icon(Icons.logout),
                  onTap: () async {
                    await ref.read(authControllerProvider.notifier).signOut();
                    if (!context.mounted) return;
                    context.go('/welcome');
                  },
                  textColor: AppColors.error,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileSection extends StatelessWidget {
  const _ProfileSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            title,
            style: text.titleSmall?.copyWith(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        ...children,
      ],
    );
  }
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
    this.textColor,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;
  final Color? textColor;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 20, color: AppColors.textSecondary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    label,
                    style: text.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                      fontSize: 10,
                    ),
                  ),
                  if (value.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      value,
                      style: text.bodyLarge?.copyWith(
                        color: textColor ?? AppColors.textPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}
