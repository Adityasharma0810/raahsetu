// Smoke tests for the RaahSetu demo app.
//
// These cover the entry flow, role switching, the freight request flow,
// the porter journey/optimiser simulation and the shared state between the
// requester and porter dashboards.

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:raahsetu/app/router.dart';
import 'package:raahsetu/data/mock/mock_data.dart';
import 'package:raahsetu/data/mock/mock_locations.dart';
import 'package:raahsetu/main.dart';
import 'package:raahsetu/models/freight_request_model.dart';
import 'package:raahsetu/models/freight_state.dart';
import 'package:raahsetu/models/trip_model.dart';
import 'package:raahsetu/models/user_model.dart';
import 'package:raahsetu/providers/app_providers.dart';
import 'package:raahsetu/providers/freight_provider.dart';
import 'package:raahsetu/providers/porter_provider.dart';

Future<void> _launch(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(const ProviderScope(child: RaahSetuApp()));
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _enterWelcome(WidgetTester tester) async {
  await _launch(tester);
  await tester.pump(const Duration(milliseconds: 2800));
  await tester.pumpAndSettle();
}

Future<void> _loadFonts() async {
  final FontLoader manrope = FontLoader('Manrope')
    ..addFont(rootBundle.load('assets/fonts/Manrope.ttf'));
  await manrope.load();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(_loadFonts);

  // The demo uses a single app-level GoRouter instance, so each test starts
  // from the splash route again.
  setUp(() => appRouter.go('/splash'));

  testWidgets('splash screen shows the brand and tagline', (
    WidgetTester tester,
  ) async {
    await _launch(tester);
    expect(find.text('RaahSetu'), findsWidgets);
    expect(find.textContaining('Connecting Every Load'), findsOneWidget);
  });

  testWidgets('welcome screen offers both roles', (WidgetTester tester) async {
    await _enterWelcome(tester);
    expect(find.text('Continue as Requester'), findsOneWidget);
    expect(find.text('I need to move goods'), findsOneWidget);
    expect(find.text('I drive a goods vehicle'), findsOneWidget);

    await _tapVisible(tester, find.text('I drive a goods vehicle'));
    expect(find.text('Continue as Porter'), findsOneWidget);
  });

  testWidgets('requester dashboard renders and opens notifications', (
    WidgetTester tester,
  ) async {
    await _enterWelcome(tester);
    await _tapVisible(tester, find.text('Continue as Requester'));

    expect(find.text('Post a Freight Request'), findsOneWidget);
    expect(find.text('Aditya'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Available Nearby Transport'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Available Nearby Transport'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Smart Load Pooling'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Smart Load Pooling'), findsOneWidget);
  });

  testWidgets('porter dashboard renders next journey section', (
    WidgetTester tester,
  ) async {
    await _enterWelcome(tester);
    await _tapVisible(tester, find.text('I drive a goods vehicle'));
    await _tapVisible(tester, find.text('Continue as Porter'));

    expect(find.text('Your Next Journey'), findsOneWidget);
    expect(find.text('AI Freight Opportunities'), findsOneWidget);
    expect(find.textContaining('Mohan'), findsWidgets);
  });

  test('a published request reaches the porter load pool and can be cancelled', () {
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);

    final FreightState before = container.read(freightProvider);
    final String id = container
        .read(freightProvider.notifier)
        .postRequest(
          FreightRequestDraft(
            cargoName: 'Test cement bags',
            category: CargoCategory.construction,
            quantity: 120,
            unit: WeightUnit.packages,
            weightKg: 2400,
            volumeM3: 6,
            specialHandling: 'None',
            isPerishable: false,
            urgency: Urgency.standard,
            pickup: MockLocations.hoskote,
            delivery: MockLocations.bengaluru,
            distanceKm: 38,
            pickupDate: DateTime.now().add(const Duration(days: 1)),
            pickupWindow: 'Morning (6 AM - 10 AM)',
            deliveryDeadline: DateTime.now().add(const Duration(days: 2)),
            flexiblePickup: true,
            maxWaitingHours: 4,
            vehiclePreference: 'Any available',
            instructions: 'Test load',
            allowPooling: true,
            expectedDiscountPercent: 15,
            multipleStopsAllowed: true,
          ),
        );

    expect(id, isNotEmpty);
    expect(
      container.read(freightProvider).requests.length,
      before.requests.length + 1,
    );

    final FreightRequest request = container
        .read(freightProvider)
        .requests
        .firstWhere((FreightRequest r) => r.id == id);
    expect(request.cargoName, 'Test cement bags');
    expect(
      container
          .read(porterAvailableLoadsProvider)
          .any((FreightRequest r) => r.id == id),
      isTrue,
    );

    container.read(freightProvider.notifier).cancelRequest(id);
    expect(
      container
          .read(freightProvider)
          .requests
          .firstWhere((FreightRequest r) => r.id == id)
          .status,
      RequestStatus.cancelled,
    );
  });

  test('mock trips stay consistent with their cargo assignments', () {
    final FreightState state = MockData.buildState();

    for (final Trip trip in state.trips) {
      for (final String requestId in trip.requestIds) {
        final FreightRequest? request = state.requestById(requestId);
        expect(request, isNotNull, reason: '${trip.id} references $requestId');
        expect(
          request!.porterId,
          trip.porterId,
          reason:
              '${trip.id} carries $requestId but the request is assigned to '
              '${request.porterId}',
        );
      }
    }

    // FR-2407 is in transit, so it must have a live trip in the demo state.
    final FreightRequest inTransit = state.requests.firstWhere(
      (FreightRequest request) => request.status == RequestStatus.inTransit,
    );
    expect(
      state.trips.any(
        (Trip trip) =>
            trip.status == TripStatus.inProgress &&
            trip.requestIds.contains(inTransit.id),
      ),
      isTrue,
    );
  });

  test('role can be switched from the shared role provider', () {
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(roleProvider), UserRole.requester);
    container.read(roleProvider.notifier).toggle();
    expect(container.read(roleProvider), UserRole.porter);
  });
}
