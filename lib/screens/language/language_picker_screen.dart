import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/router.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../l10n/l10n.dart';
import '../../providers/locale_provider.dart';
import '../../widgets/app_logo.dart';

class LanguagePickerScreen extends ConsumerWidget {
  const LanguagePickerScreen({super.key});

  Future<void> _choose(
    BuildContext context,
    WidgetRef ref,
    String code,
  ) async {
    await ref.read(localeProvider.notifier).setLanguage(code);
    if (!context.mounted) return;
    final SharedPreferences? prefs = ref.read(sharedPreferencesProvider);
    final bool introSeen = prefs == null
        ? true
        : (prefs.getBool(introSeenPreferenceKey) ?? false);
    context.go(introSeen ? AppRoutes.welcome : AppRoutes.intro);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The picker is deliberately shown in all three scripts so a first-time
    // user can recognise their language without reading the current one.
    final AppLocalizations en = lookupAppLocalizations(const Locale('en'));
    final AppLocalizations kn = lookupAppLocalizations(const Locale('kn'));
    final AppLocalizations hi = lookupAppLocalizations(const Locale('hi'));
    final TextTheme text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Center(child: RaahSetuLockup(size: 44)),
                  const SizedBox(height: 32),
                  Text(
                    en.languageTitle,
                    textAlign: TextAlign.center,
                    style: text.headlineSmall?.copyWith(fontSize: 26),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    kn.languageTitle,
                    textAlign: TextAlign.center,
                    style: text.titleMedium,
                  ),
                  Text(
                    hi.languageTitle,
                    textAlign: TextAlign.center,
                    style: text.titleMedium,
                  ),
                  const SizedBox(height: 28),
                  _LanguageButton(
                    label: kn.languageKannada,
                    helper: en.languageKannadaLabel,
                    onTap: () => _choose(context, ref, 'kn'),
                  ),
                  const SizedBox(height: 14),
                  _LanguageButton(
                    label: hi.languageHindi,
                    helper: en.languageHindiLabel,
                    onTap: () => _choose(context, ref, 'hi'),
                  ),
                  const SizedBox(height: 14),
                  _LanguageButton(
                    label: en.languageEnglish,
                    helper: en.languageEnglishLabel,
                    onTap: () => _choose(context, ref, 'en'),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      const Icon(
                        Icons.lock_outline_rounded,
                        size: 16,
                        color: AppColors.textMuted,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          en.languageSubtitle,
                          textAlign: TextAlign.center,
                          style: text.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LanguageButton extends StatelessWidget {
  const _LanguageButton({
    required this.label,
    required this.helper,
    required this.onTap,
  });

  final String label;
  final String helper;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: Colors.white,
        borderRadius: AppRadius.button,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.button,
          child: Container(
            constraints: const BoxConstraints(minHeight: 72),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
            decoration: BoxDecoration(
              borderRadius: AppRadius.button,
              border: Border.all(color: AppColors.primary, width: 1.6),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        label,
                        style: const TextStyle(
                          fontFamily: 'Manrope',
                          fontFamilyFallback: <String>[
                            'NotoSansKannada',
                            'NotoSansDevanagari',
                          ],
                          fontSize: 28,
                          height: 1.35,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        helper,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.arrow_forward_rounded,
                  color: AppColors.primary,
                  size: 26,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
