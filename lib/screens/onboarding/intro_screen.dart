import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/router.dart';
import '../../core/constants/app_colors.dart';
import '../../l10n/l10n.dart';
import '../../providers/locale_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class IntroScreen extends ConsumerStatefulWidget {
  const IntroScreen({super.key});

  @override
  ConsumerState<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends ConsumerState<IntroScreen> {
  final PageController _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    final SharedPreferences? prefs = ref.read(sharedPreferencesProvider);
    await prefs?.setBool(introSeenPreferenceKey, true);
    if (!mounted) return;
    context.go(AppRoutes.welcome);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final List<_IntroPage> pages = <_IntroPage>[
      _IntroPage(
        icon: Icons.inventory_2_rounded,
        accent: AppColors.primary,
        background: AppColors.softGreen,
        label: l10n.introSendLoad,
      ),
      _IntroPage(
        icon: Icons.handshake_rounded,
        accent: AppColors.secondary,
        background: AppColors.softBlue,
        label: l10n.introDriverAccepts,
      ),
      _IntroPage(
        icon: Icons.local_shipping_rounded,
        accent: AppColors.success,
        background: AppColors.successLight,
        label: l10n.introTrack,
      ),
    ];
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: TextButton(
                  onPressed: _finish,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(72, 48),
                  ),
                  child: Text(l10n.introSkip),
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: pages.length,
                onPageChanged: (int value) => setState(() => _page = value),
                itemBuilder: (BuildContext context, int index) {
                  final _IntroPage page = pages[index];
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(28, 8, 28, 16),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Container(
                          width: 210,
                          height: 210,
                          decoration: BoxDecoration(
                            color: page.background,
                            borderRadius: BorderRadius.circular(52),
                          ),
                          child: Icon(page.icon, size: 108, color: page.accent),
                        ),
                        const SizedBox(height: 34),
                        Text(
                          page.label,
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontSize: 28),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Column(
                children: <Widget>[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List<Widget>.generate(pages.length, (int index) {
                      final bool active = index == _page;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: active ? 24 : 8,
                        height: 8,
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: active ? AppColors.primary : AppColors.border,
                          borderRadius: BorderRadius.circular(100),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: FilledButton(
                      onPressed: () {
                        if (_page == pages.length - 1) {
                          _finish();
                        } else {
                          _controller.nextPage(
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeOut,
                          );
                        }
                      },
                      child: Text(
                        _page == pages.length - 1
                            ? l10n.introStart
                            : l10n.introNext,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IntroPage {
  const _IntroPage({
    required this.icon,
    required this.accent,
    required this.background,
    required this.label,
  });

  final IconData icon;
  final Color accent;
  final Color background;
  final String label;
}
