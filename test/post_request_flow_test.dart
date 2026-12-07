import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:raahsetu/app/theme.dart';
import 'package:raahsetu/core/api/api_providers.dart';
import 'package:raahsetu/features/assistant/form_patch.dart';
import 'package:raahsetu/l10n/l10n.dart';
import 'package:raahsetu/providers/auth_provider.dart';
import 'package:raahsetu/providers/locale_provider.dart';
import 'package:raahsetu/screens/requester/post_request_screen.dart';

import 'publish_request_test.dart';

void main() {
  testWidgets(
    '3-step request flow supports Saathi undo and submits to the fake API',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'post_request_draft_v1': '{"weightKg":125,"cargoTile":"dairy"}',
      });
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final PublishFakeApiClient fakeApi = PublishFakeApiClient();

      final GoRouter router = GoRouter(
        initialLocation: '/post',
        routes: <RouteBase>[
          GoRoute(
            path: '/post',
            builder: (BuildContext context, GoRouterState state) =>
                const PostRequestScreen(),
          ),
          GoRoute(
            path: '/requester/request/:id',
            builder: (BuildContext context, GoRouterState state) => Scaffold(
              body: Text('Created ${state.pathParameters['id']}'),
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            sharedPreferencesProvider.overrideWithValue(prefs),
            apiClientProvider.overrideWithValue(fakeApi),
            authControllerProvider.overrideWith(FakeAuthController.new),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Step 1: What are you moving?
      expect(find.text('What are you moving?'), findsOneWidget);
      final BuildContext form = tester.element(find.byType(PostRequestScreen));
      final ProviderContainer container = ProviderScope.containerOf(form);
      container.read(assistantFormPatchProvider.notifier).state =
          const FormPatch(
        form: 'post_request',
        fields: <String, dynamic>{
          'cargo.name': 'Rice',
          'cargo.weight_kg': 250,
        },
        nonce: 1,
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Saathi filled 2 fields. Please check them before you publish.'),
        findsOneWidget,
      );
      expect(AssistantFormRegistry.snapshot!()['draft']['cargo.weight_kg'], 250);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(AssistantFormRegistry.snapshot!()['draft']['cargo.weight_kg'], 125);
      await tester.tap(find.text('Fruits'));
      await tester.pump();
      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pumpAndSettle();
      expect(find.text('175 kg'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Step 2: From where, to where? (pick via map chips, then swap)
      expect(find.text('From where, to where?'), findsOneWidget);
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Tumakuru'));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Tumakuru'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Hoskote'));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Hoskote'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Swap places'));
      await tester.tap(find.text('Swap places'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Swap places'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Step 3: When? + More options
      expect(find.text('When should we pick it up?'), findsOneWidget);
      await tester.tap(find.text('Tomorrow'));
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView), const Offset(0, -260));
      await tester.pumpAndSettle();
      await tester.tap(find.text('More options'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Spoils quickly'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Review & Send
      expect(find.text('Review & Send'), findsWidgets);
      expect(find.textContaining('You pay '), findsOneWidget);
      expect(find.text('See details'), findsOneWidget);

      await tester.tap(find.text('Send request'));
      await tester.pumpAndSettle();

      expect(fakeApi.lastPayload, isNotNull);
      expect(fakeApi.lastPayload!['goods_type'], 'Fruits');
      expect(fakeApi.lastPayload!['quantity_kg'], 175.0);
      expect(fakeApi.lastPayload!['is_perishable'], isTrue);
      expect(fakeApi.lastPayload!['pickup_location'], contains('Tumakuru'));
      expect(fakeApi.lastPayload!['destination'], contains('Hoskote'));
      expect(find.text('Request sent!'), findsOneWidget);
      expect(find.text('Track my request'), findsOneWidget);
      await tester.tap(find.text('View request'));
      await tester.pumpAndSettle();
      expect(find.text('Created SH-1'), findsOneWidget);
    },
  );
}
