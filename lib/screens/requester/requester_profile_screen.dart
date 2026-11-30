import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../models/freight_state.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/requester_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

class RequesterProfileScreen extends ConsumerWidget {
  const RequesterProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UserModel user = ref.watch(currentRequesterProvider);
    final List<ShipmentModel> shipments = ref.watch(requesterRequestsProvider);
    final int activeCount = shipments
        .where(
          (ShipmentModel s) =>
              s.statusEnum == ShipmentStatus.in_transit ||
              s.statusEnum == ShipmentStatus.booked,
        )
        .length;
    final int deliveredCount = shipments
        .where((ShipmentModel s) => s.statusEnum == ShipmentStatus.delivered)
        .length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Sign out',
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
                        : 'Requester',
                    style: Theme.of(context).textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            _ProfileSection(
              title: 'Personal Information',
              children: <Widget>[
                _ProfileRow(
                  icon: Icons.person_outlined,
                  label: 'Full Name',
                  value: user.name,
                ),
                _ProfileRow(
                  icon: Icons.phone_outlined,
                  label: 'Phone',
                  value: user.phone.isNotEmpty ? user.phone : 'Not provided',
                ),
                _ProfileRow(
                  icon: Icons.location_on_outlined,
                  label: 'Location',
                  value: user.location?.town ?? 'Not set',
                ),
              ],
            ),
            const SizedBox(height: 24),
            _ProfileSection(
              title: 'Shipments',
              children: <Widget>[
                _ProfileRow(
                  icon: Icons.inventory_2_outlined,
                  label: 'Total Shipments',
                  value: shipments.length.toString(),
                ),
                _ProfileRow(
                  icon: Icons.local_shipping_outlined,
                  label: 'Active',
                  value: activeCount.toString(),
                ),
                _ProfileRow(
                  icon: Icons.check_circle_outlined,
                  label: 'Delivered',
                  value: deliveredCount.toString(),
                ),
              ],
            ),
            const SizedBox(height: 24),
            _ProfileSection(
              title: 'Account',
              children: <Widget>[
                _ProfileRow(
                  icon: Icons.security_outlined,
                  label: 'Security',
                  value: '',
                  trailing: const Icon(Icons.arrow_forward_rounded),
                  onTap: () =>
                      showAppSnackBar(context, 'Security settings coming soon.'),
                ),
                _ProfileRow(
                  icon: Icons.info_outlined,
                  label: 'Terms & Conditions',
                  value: '',
                  trailing: const Icon(Icons.arrow_forward_rounded),
                  onTap: () =>
                      showAppSnackBar(context, 'Terms & Conditions coming soon.'),
                ),
                _ProfileRow(
                  icon: Icons.logout_outlined,
                  label: 'Sign Out',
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
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}
