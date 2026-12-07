import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:raahsetu/app/theme.dart';
import 'package:raahsetu/core/config/app_config.dart';
import 'package:raahsetu/l10n/l10n.dart';
import 'package:raahsetu/main.dart';
import 'package:raahsetu/providers/locale_provider.dart';
import 'package:raahsetu/screens/language/language_picker_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('locale controller persists the chosen language', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(localeProvider), isNull);
    await container.read(localeProvider.notifier).setLanguage('kn');

    expect(prefs.getString(languagePreferenceKey), 'kn');
    expect(container.read(localeProvider), const Locale('kn'));
    expect(container.read(localeProvider.notifier).hasChosenLanguage, isTrue);
  });

  testWidgets('picker saves the language and leaves the picker', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      introSeenPreferenceKey: true,
    });
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final GoRouter router = GoRouter(
      initialLocation: '/language',
      routes: <RouteBase>[
        GoRoute(
          path: '/language',
          builder: (BuildContext context, GoRouterState state) =>
              const LanguagePickerScreen(),
        ),
        GoRoute(
          path: '/welcome',
          builder: (BuildContext context, GoRouterState state) =>
              const Scaffold(body: Text('Welcome stub')),
        ),
        GoRoute(
          path: '/intro',
          builder: (BuildContext context, GoRouterState state) =>
              const Scaffold(body: Text('Intro stub')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light,
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('ಕನ್ನಡ'));
    await tester.pumpAndSettle();

    expect(prefs.getString(languagePreferenceKey), 'kn');
    expect(find.text('Welcome stub'), findsOneWidget);
  });

  testWidgets('app starts in English when preferences are unavailable', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: RaahSetuApp(
          config: AppConfig(
            apiBaseUrl: 'http://localhost:8000',
            supabaseUrl: 'https://example.supabase.co',
            supabaseAnonKey: 'placeholder-key',
          ),
        ),
      ),
    );
    await tester.pump();

    final MaterialApp app = tester.widget<MaterialApp>(
      find.byType(MaterialApp),
    );
    expect(app.locale, const Locale('en'));
  });
}
