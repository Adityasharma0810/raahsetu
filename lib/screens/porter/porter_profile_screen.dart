import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../models/user_model.dart';
import '../../providers/app_providers.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

class PorterProfileScreen extends ConsumerWidget {
  const PorterProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UserModel user = ref.watch(currentPorterProvider);
    final List<ShipmentModel> shipments = ref.watch(freightProvider).shipments;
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
              context.go('/auth/login');
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: AppSpacing.screen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[\n              Center(\n                child: Column(\n                  children: <Widget>[\n                    const AvatarCircle(\n                      name: 'Porter',\n                      initials: 'PT',\n                      size: 80,\n                    ),\n                    const SizedBox(height: 12),\n                    Text(\n                      user.name,\n                      style: Theme.of(context).textTheme.titleLarge,\n                      textAlign: TextAlign.center,\n                    ),\n                    const SizedBox(height: 4),\n                    Text(\n                      user.businessName.isNotEmpty\n                          ? user.businessName\n                          : 'Porter',\n                      style: Theme.of(context).textTheme.bodyMedium,\n                      textAlign: TextAlign.center,\n                    ),\n                  ],\n                ),\n              ),\n              const SizedBox(height: 24),\n\n              _ProfileSection(\n                title: 'Personal Information',\n                children: <Widget>[\n                  _ProfileRow(\n                    icon: Icons.person_outlined,\n                    label: 'Full Name',\n                    value: user.name,\n                  ),\n                  _ProfileRow(\n                    icon: Icons.phone_outlined,\n                    label: 'Phone',\n                    value: user.phone ?? 'Not provided',\n                  ),\n                  _ProfileRow(\n                    icon: Icons.location_on_outlined,\n                    label: 'Location',\n                    value: user.location.town,\n                  ),\n                ],\n              ),\n              const SizedBox(height: 24),\n\n              _ProfileSection(\n                title: 'Trips',\n                children: <Widget>[\n                  _ProfileRow(\n                    icon: Icons.schedule_outlined,\n                    label: 'Total trips',\n                    value: '8',\n                  ),\n                  _ProfileRow(\n                    icon: Icons.history_outlined,\n                    label: 'Completed',\n                    value: '${shipments.where((s) => s.status == ShipmentStatus.delivered).length}',\n                  ),\n                  _ProfileRow(\n                    icon: Icons.schedule_outlined,\n                    label: 'Active',\n                    value: '${shipments.where((s) => s.status.isActive).length}',\n                  ),\n                ],\n              ),\n              const SizedBox(height: 24),\n\n              _ProfileSection(\n                title: 'Account',\n                children: <Widget>[\n                  _ProfileRow(\n                    icon: Icons.security_outlined,\n                    label: 'Security',\n                    trailing: const Icon(Icons.arrow_forward_rounded),\n                    onTap: () {\n                      showAppSnackBar(context, 'Security settings coming soon.');\n                    },\n                  ),\n                  _ProfileRow(\n                    icon: Icons.info_outlined,\n                    label: 'Terms & Conditions',\n                    trailing: const Icon(Icons.arrow_forward_rounded),\n                    onTap: () {\n                      showAppSnackBar(context, 'Terms & Conditions coming soon.');\n                    },\n                  ),\n                  // Logout button\n                  _ProfileRow(\n                    icon: Icons.logout_outlined,\n                    label: 'Sign Out',\n                    trailing: const Icon(Icons.logout),\n                    onTap: () async {\n                      await ref.read(authControllerProvider.notifier).signOut();\n                      if (!context.mounted) return;\n                      context.go('/auth/login');\n                    },\n                    textColor: AppColors.error,\n                  ),\n                ],\n              ),\n          ],\n        ),\n      ),\n    );\n  }\n}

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
      children: <Widget>[\n        Padding(\n          padding: const EdgeInsets.only(bottom: 12),\n          child: Text(\n            title,\n            style: text.titleSmall?.copyWith(\n              color: AppColors.textSecondary,\n              fontWeight: FontWeight.w600,\n            ),\n          ),\n        ),\n        ...children,\n      ],\n    );
  }\n}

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
    return Padding(\n        padding: const EdgeInsets.only(bottom: 8),\n        child: Row(\n          children: <Widget>[\n            Icon(icon, size: 20, color: AppColors.textSecondary),\n            const SizedBox(width: 8),\n            Expanded(\n              child: Column(\n                crossAxisAlignment: CrossAxisAlignment.start,\n                children: <Widget>[\n                  Text(\n                    label,\n                    style: text.bodySmall?.copyWith(\n                      color: AppColors.textSecondary,\n                      fontSize: 10,\n                    ),\n                  ),\n                  const SizedBox(height: 2),\n                  Text(\n                    value,\n                    style: text.bodyLarge?.copyWith(\n                      color: textColor ?? AppColors.textPrimary,\n                      fontWeight: FontWeight.w500,\n                    ),\n                  ),\n                ],\n              ],\n            ),\n          ],\n        ),\n        if (onTap != null) ...[\n          const SizedBox(width: 8),\n          IconButton(\n            icon: const Icon(Icons.arrow_forward_rounded, size: 18),\n            tooltip: 'View details',\n            onPressed: onTap,\n          ),\n        ],\n      ],\n    );\n  }\n}\n