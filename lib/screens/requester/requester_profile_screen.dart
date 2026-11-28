import 'package:flutter/material.dart';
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UserModel user = ref.watch(currentRequesterProvider);
    final shipmentCount = ref.watch(freightProvider).shipments.length;
    final bool isEditing = ref.watch(editProfileProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        actions: [
          // Logout button
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Sign out',
            onPressed: () async {
              await ref.read(authControllerProvider.notifier).signOut();
              if (!context.mounted) return;
              if (!mounted) return;
              context.go('/auth/login');
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: AppSpacing.screen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // User avatar and details
            Center(
              child: Column(
                children: <Widget>[
                  const AvatarCircle(
                    name: 'Requester',
                    initials: 'AR',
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

            // Profile sections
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
                  value: user.phone ?? 'Not provided',
                ),
                _ProfileRow(
                  icon: Icons.location_on_outlined,
                  label: 'Location',
                  value: user.location.town,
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
                  value: shipmentCount.toString(),
                ),
                _ProfileRow(
                  icon: Icons.history_outlined,
                  label: 'Active',
                  value: '${ref.watch(freightProvider).shipments.where((s) => s.status == ShipmentStatus.inTransit || s.status == ShipmentStatus.matched).length}',
                ),
                _ProfileRow(
                  icon: Icons.check_circle_outlined,
                  label: 'Delivered',
                  value: '${ref.watch(freightProvider).shipments.where((s) => s.status == ShipmentStatus.delivered).length}',
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Account actions
            _ProfileSection(
              title: 'Account',
              children: <Widget>[
                _ProfileRow(
                  icon: Icons.security_outlined,
                  label: 'Security',
                  trailing: const Icon(Icons.arrow_forward_rounded),
                  onTap: () {
                    // Security settings
                    showAppSnackBar(context, 'Security settings coming soon.');
                  },
                ),
                _ProfileRow(
                  icon: Icons.info_outlined,
                  label: 'Terms & Conditions',
                  trailing: const Icon(Icons.arrow_forward_rounded),
                  onTap: () {
                    showAppSnackBar(context, 'Terms & Conditions coming soon.');
                  },
                ),
                // Logout button
                _ProfileRow(
                  icon: Icons.logout_outlined,
                  label: 'Sign Out',
                  trailing: const Icon(Icons.logout),
                  onTap: () async {
                    await ref.read(authControllerProvider.notifier).signOut();
                    if (!context.mounted) return;
                    if (!mounted) return;
                    context.go('/auth/login');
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
  final String title;
  final List<Widget> children;

  const _ProfileSection({
    required this.title,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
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
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;
  final Color? textColor;

  const _ProfileRow({
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
    this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 20, color: AppColors.textSecondary),
          const SizedBox(width: 8),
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
                const SizedBox(height: 2),
                Text(
                  value,
                  style: text.bodyLarge?.copyWith(
                    color: textColor ?? AppColors.textPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ],
        ),
        if (onTap != null) ...[
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.arrow_forward_rounded, size: 18),
            tooltip: 'View details',
            onPressed: onTap,
          ),
        ],
      ],
    );
  }
}