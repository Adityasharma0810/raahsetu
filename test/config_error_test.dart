import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:raahsetu/core/config/app_config.dart';
import 'package:raahsetu/main.dart';

void main() {
  testWidgets('missing SUPABASE_URL shows a configuration screen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: RaahSetuApp(
          config: AppConfig(
            apiBaseUrl: 'http://localhost:8000',
            supabaseUrl: '',
            supabaseAnonKey: 'placeholder-key',
          ),
        ),
      ),
    );

    expect(find.text('RaahSetu is not configured'), findsOneWidget);
    expect(find.textContaining('SUPABASE_URL'), findsWidgets);
    expect(find.textContaining('--dart-define-from-file=env.json'), findsWidgets);
    expect(find.text('Continue as Requester'), findsNothing);
  });

  testWidgets('missing SUPABASE_ANON_KEY names that value', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: RaahSetuApp(
          config: AppConfig(
            apiBaseUrl: 'http://localhost:8000',
            supabaseUrl: 'https://example.supabase.co',
            supabaseAnonKey: '',
          ),
        ),
      ),
    );

    expect(find.textContaining('SUPABASE_ANON_KEY'), findsWidgets);
    expect(find.text('RaahSetu is not configured'), findsOneWidget);
  });

  testWidgets('Supabase initialization failure is surfaced', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: RaahSetuApp(
          config: AppConfig(
            apiBaseUrl: 'http://localhost:8000',
            supabaseUrl: 'https://example.supabase.co',
            supabaseAnonKey: 'placeholder-key',
            initializationError: 'Supabase initialization failed (Error).',
          ),
        ),
      ),
    );

    expect(
      find.text('Supabase initialization failed (Error).'),
      findsOneWidget,
    );
  });
}
