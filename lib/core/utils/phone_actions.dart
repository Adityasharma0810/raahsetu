import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/l10n.dart';
import '../constants/app_colors.dart';
import '../../widgets/pickers.dart';

/// Returns true when [phone] contains at least 6 digits.
bool hasValidPhone(String? phone) {
  if (phone == null) return false;
  final String digits = phone.replaceAll(RegExp(r'[^0-9+]'), '');
  return digits.length >= 6;
}

/// Launches the phone dialer for [phone].
Future<void> launchPhoneCall(BuildContext context, String phone) async {
  final String cleaned = phone.replaceAll(RegExp(r'[^0-9+]'), '');
  if (cleaned.isEmpty) return;
  final Uri uri = Uri(scheme: 'tel', path: cleaned);
  try {
    final bool launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched && context.mounted) {
      showAppSnackBar(
        context,
        context.l10n.phone_couldNotCall,
        icon: Icons.phone_disabled_rounded,
        iconColor: AppColors.error,
      );
    }
  } on Object {
    if (context.mounted) {
      showAppSnackBar(
        context,
        context.l10n.phone_couldNotCall,
        icon: Icons.phone_disabled_rounded,
        iconColor: AppColors.error,
      );
    }
  }
}

/// Opens WhatsApp with a prefilled [message].
Future<void> shareOnWhatsApp(
  BuildContext context, {
  required String message,
  String? phone,
}) async {
  final String cleanedPhone =
      (phone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  final String encoded = Uri.encodeComponent(message);
  final Uri uri = cleanedPhone.isNotEmpty
      ? Uri.parse('https://wa.me/$cleanedPhone?text=$encoded')
      : Uri.parse('https://wa.me/?text=$encoded');
  try {
    final bool launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched && context.mounted) {
      showAppSnackBar(
        context,
        context.l10n.phone_couldNotWhatsApp,
        icon: Icons.chat_bubble_outline_rounded,
        iconColor: AppColors.error,
      );
    }
  } on Object {
    if (context.mounted) {
      showAppSnackBar(
        context,
        context.l10n.phone_couldNotWhatsApp,
        icon: Icons.chat_bubble_outline_rounded,
        iconColor: AppColors.error,
      );
    }
  }
}
