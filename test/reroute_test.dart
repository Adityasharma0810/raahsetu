import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'package:raahsetu/app/theme.dart';
import 'package:raahsetu/core/api/api_client.dart';
import 'package:raahsetu/core/api/api_providers.dart';
import 'package:raahsetu/core/api/error_mapper.dart';
import 'package:raahsetu/l10n/l10n.dart';
import 'package:raahsetu/providers/auth_provider.dart';
import 'package:raahsetu/providers/freight_provider.dart';
import 'package:raahsetu/screens/porter/deviation_alert_screen.dart';

import 'publish_request_test.dart';

class RerouteFakeApiClient extends ApiClient {
  int patchStatus = 200;
  String patchBody = '{}';
  Object? patchError;
  Map<String, dynamic>? lastPatchBody;
  double currentDistanceKm = 62.0;
  double currentDurationHours = 1.5;

  static http.Response _json(Object body, int status) => http.Response(
        jsonEncode(body),
        status,
        headers: <String, String>{'content-type': 'application/json'},
      );

  Map<String, dynamic> _tripPayload() => <String, dynamic>{
        'id': 'TR-3103',
        'vehicle_id': 'veh-1',
        'status': 'in_transit',
        'total_distance_km': currentDistanceKm,
        'estimated_duration_hours': currentDurationHours,
        'estimated_total_cost': 2400.0,
        'total_cargo_kg': 800.0,
        'trip_orders': <dynamic>[],
        'trip_stops': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'stop-1',
            'trip_id': 'TR-3103',
            'shipment_id': 'sh-1',
            'stop_type': 'pickup',
            'stop_sequence': 1,
            'location_name': 'Tumakuru',
            'latitude': 13.34,
            'longitude': 77.32,
          },
          <String, dynamic>{
            'id': 'stop-2',
            'trip_id': 'TR-3103',
            'shipment_id': 'sh-1',
            'stop_type': 'delivery',
            'stop_sequence': 2,
            'location_name': 'Bengaluru',
            'latitude': 12.9716,
            'longitude': 77.5946,
          },
        ],
      };

  @override
  Future<http.Response> get(String path, {Map<String, String>? query}) async {
    switch (path) {
      case '/api/shipments':
        return _json(<dynamic>[], 200);
      case '/api/trips':
        return _json(<Map<String, dynamic>>[_tripPayload()], 200);
      default:
        throw StateError('Unexpected GET $path');
    }
  }

  @override
  Future<http.Response> patch(String path, {Object? body}) async {
    if (path != '/api/trips/TR-3103/reroute') {
      throw StateError('Unexpected PATCH $path');
    }
    lastPatchBody = body is Map<String, dynamic>
        ? body
        : Map<String, dynamic>.from(body! as Map);
    if (patchError != null) throw patchError!;
    if (patchStatus >= 200 && patchStatus < 300) {
      final double addKm = (lastPatchBody!['additional_km'] as num).toDouble();
      final int addMin = lastPatchBody!['additional_minutes'] as int;
      currentDistanceKm += addKm;
      currentDurationHours += addMin / 60.0;
      return _json(_tripPayload(), patchStatus);
    }
    return http.Response(
      patchBody,
      patchStatus,
      headers: <String, String>{'content-type': 'application/json'},
    );
  }
}

void main() {
  test('confirmReroute updates trip distance and refreshes notifier on success', () async {
    final RerouteFakeApiClient api = RerouteFakeApiClient();
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        apiClientProvider.overrideWithValue(api),
        authControllerProvider.overrideWith(FakeAuthController.new),
      ],
    );
    addTearDown(container.dispose);

    final FreightNotifier notifier = container.read(freightProvider.notifier);
    await notifier.refresh();

    final updated = await notifier.confirmReroute(
      'TR-3103',
      additionalKm: 8.5,
      additionalMinutes: 30,
      reason: 'Traffic',
    );

    expect(api.lastPatchBody, <String, dynamic>{
      'additional_km': 8.5,
      'additional_minutes': 30,
      'reason': 'Traffic',
    });
    expect(updated.totalDistanceKm, closeTo(70.5, 0.01));
    expect(updated.estimatedDurationHours, closeTo(2.0, 0.01));
    final stateTrip = container
        .read(freightProvider)
        .requireValue
        .trips
        .firstWhere((t) => t.id == 'TR-3103');
    expect(stateTrip.distanceKm, closeTo(70.5, 0.01));
  });

  for (final ({int status, String body, Object? error, String expectedEn}) c
      in <({int status, String body, Object? error, String expectedEn})>[
    (
      status: 403,
      body: '{"detail":"Only the owning transporter can manage this trip."}',
      error: null,
      expectedEn: 'You are not allowed to do this. Please sign in with the right account.',
    ),
    (
      status: 404,
      body: '{"detail":"Trip not found."}',
      error: null,
      expectedEn: 'We could not find that trip. Please refresh and try again.',
    ),
    (
      status: 409,
      body: '{"detail":"Only accepted or in_transit trips can be rerouted."}',
      error: null,
      expectedEn:
          'This trip cannot be updated right now. Check its status and try again.',
    ),
    (
      status: 422,
      body: '{"detail":"Invalid input"}',
      error: null,
      expectedEn: 'Please check the numbers entered and try again.',
    ),
    (
      status: 200,
      body: '{}',
      error: const SocketException('No internet'),
      expectedEn: 'No internet. Check your connection and try again.',
    ),
  ]) {
    test('confirmReroute maps error (${c.error ?? c.status}) to plain language', () async {
      final RerouteFakeApiClient api = RerouteFakeApiClient()
        ..patchStatus = c.status
        ..patchBody = c.body
        ..patchError = c.error;
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          apiClientProvider.overrideWithValue(api),
          authControllerProvider.overrideWith(FakeAuthController.new),
        ],
      );
      addTearDown(container.dispose);

      final FreightNotifier notifier = container.read(freightProvider.notifier);
      await notifier.refresh();

      Object? caught;
      try {
        await notifier.confirmReroute(
          'TR-3103',
          additionalKm: 4.0,
          additionalMinutes: 15,
        );
      } catch (e) {
        caught = e;
      }

      expect(caught, isNotNull);
      final AppLocalizations l10n = await AppLocalizations.delegate.load(
        const Locale('en'),
      );
      expect(friendlyErrorMessage(l10n, caught!), c.expectedEn);
    });
  }

  testWidgets('tapping Accept new route shows success state', (
    WidgetTester tester,
  ) async {
    final RerouteFakeApiClient api = RerouteFakeApiClient();

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          apiClientProvider.overrideWithValue(api),
          authControllerProvider.overrideWith(FakeAuthController.new),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: const DeviationAlertScreen(tripId: 'TR-3103'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final Finder acceptBtn = find.byIcon(Icons.alt_route_rounded);
    await tester.ensureVisible(acceptBtn);
    await tester.tap(acceptBtn);
    await tester.pumpAndSettle();

    expect(api.lastPatchBody, isNotNull);
    expect(find.byIcon(Icons.check_circle_outline_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
