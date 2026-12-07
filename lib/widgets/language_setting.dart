import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/constants/app_colors.dart';
import '../l10n/l10n.dart';
import '../providers/locale_provider.dart';
import 'common.dart';

/// Shows the current language and lets the user switch between the three
/// supported languages. Used from both profile screens.
class LanguageSettingTile extends ConsumerWidget {
  const LanguageSettingTile({super.key});

  static String languageName(String code, AppLocalizations l10n) {
    return switch (code) {
      'kn' => l10n.languageKannada,
      'hi' => l10n.languageHindi,
      _ => l10n.languageEnglish,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final String code = ref.watch(localeProvider)?.languageCode ?? 'kn';
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: () => showLanguageSheet(context, ref),
      child: Row(
        children: <Widget>[
          const Icon(
            Icons.translate_rounded,
            size: 22,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(l10n.profileLanguage, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 2),
                Text(
                  languageName(code, l10n),
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
          ),
          const Icon(Icons.expand_more_rounded, size: 20),
        ],
      ),
    );
  }
}

Future<void> showLanguageSheet(BuildContext context, WidgetRef ref) {
  final AppLocalizations l10n = context.l10n;
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      final String current = ref.read(localeProvider)?.languageCode ?? 'kn';
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                l10n.languageTitle,
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              for (final String code in <String>['kn', 'hi', 'en'])
                ListTile(
                  minVerticalPadding: 14,
                  title: Text(
                    LanguageSettingTile.languageName(code, l10n),
                    style: const TextStyle(fontSize: 20),
                  ),
                  trailing: code == current
                      ? const Icon(Icons.check_circle_rounded)
                      : null,
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    await ref.read(localeProvider.notifier).setLanguage(code);
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}
