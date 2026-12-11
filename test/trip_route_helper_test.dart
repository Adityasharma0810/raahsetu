import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'package:raahsetu/app/theme.dart';
import 'package:raahsetu/core/api/api_client.dart';
import 'package:raahsetu/core/api/api_providers.dart';
import 'package:raahsetu/core/utils/locations.dart';
import 'package:raahsetu/core/utils/trip_route_helper.dart';
import 'package:raahsetu/l10n/l10n.dart';
import 'package:raahsetu/models/user_model.dart';
import 'package:raahsetu/providers/auth_provider.dart';
import 'package:raahsetu/screens/porter/porter_dashboard_screen.dart';
import 'package:raahsetu/screens/porter/porter_trips_screen.dart';

const String _testUuid = 'a1b2c3d4-e5f6-7890-abcd-ef1234567890';

class _DriverAuthController extends AuthController {
  @override
  Future<AppProfile?> build() async => AppProfile(
    id: 'driver-1',
    fullName: 'Test Driver',
    role: UserRole.porter,
  );
}

class _TripCardsFakeApiClient extends ApiClient {
  static http.Response _json(Object body, int status) => http.Response(
        jsonEncode(body),
        status,
        headers: <String, String>{'content-type': 'application/json'},
      );

  @override
  Future<http.Response> get(String path, {Map<String, String>? query}) async {
    switch (path) {
      case '/api/shipments':
      case '/api/vehicles':
        return _json(<dynamic>[], 200);
      case '/api/trips':
        return _json(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': _testUuid,
            'vehicle_id': 'veh-1',
            'status': 'accepted',
            'total_distance_km': 72.5,
            'estimated_duration_hours': 1.8,
            'estimated_total_cost': 2800.0,
            'total_cargo_kg': 600.0,
            'trip_orders': <dynamic>[],
            'trip_stops': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 's1',
                'trip_id': _testUuid,
                'shipment_id': 'sh1',
                'stop_type': 'pickup',
                'stop_sequence': 1,
                'location_name': 'Tumakuru',
                'latitude': 13.34,
                'longitude': 77.32,
              },
              <String, dynamic>{
                'id': 's2',
                'trip_id': _testUuid,
                'shipment_id': 'sh1',
                'stop_type': 'delivery',
                'stop_sequence': 2,
                'location_name': 'Bengaluru',
                'latitude': 12.9716,
                'longitude': 77.5946,
              },
            ],
          },
        ], 200);
      default:
        throw StateError('Unexpected GET $path');
    }
  }
}

void main() {
  test('return stops keep the outbound trip title endpoints', () {
    final endpoints = tripRouteEndpoints([
      {'stop_type': 'pickup', 'stop_sequence': 1, 'location_name': 'Hoskote'},
      {'stop_type': 'delivery', 'stop_sequence': 2, 'location_name': 'Tumakuru'},
      {
        'stop_type': 'delivery',
        'stop_sequence': 4,
        'location_name': 'Hoskote',
        'is_return_leg': true,
      },
    ]);
    expect(endpoints, (start: 'Hoskote', end: 'Tumakuru'));
  });

  test('tripRouteEndpoints handles normal, unsorted, missing, and empty stops', () {
    // Normal
    final normal = tripRouteEndpoints(<Map<String, dynamic>>[
      <String, dynamic>{
        'stop_type': 'pickup',
        'stop_sequence': 1,
        'location_name': 'Tumakuru',
      },
      <String, dynamic>{
        'stop_type': 'delivery',
        'stop_sequence': 2,
        'location_name': 'Bengaluru',
      },
    ]);
    expect(normal, (start: 'Tumakuru', end: 'Bengaluru'));

    // Unsorted multi-stop
    final unsorted = tripRouteEndpoints(<Map<String, dynamic>>[
      <String, dynamic>{
        'stop_type': 'delivery',
        'stop_sequence': 4,
        'location_name': 'Hoskote',
      },
      <String, dynamic>{
        'stop_type': 'pickup',
        'stop_sequence': 2,
        'location_name': 'Nelamangala',
      },
      <String, dynamic>{
        'stop_type': 'pickup',
        'stop_sequence': 1,
        'location_name': 'Tumakuru',
      },
      <String, dynamic>{
        'stop_type': 'delivery',
        'stop_sequence': 3,
        'location_name': 'Bengaluru',
      },
    ]);
    expect(unsorted, (start: 'Tumakuru', end: 'Hoskote'));

    // Missing delivery
    expect(
      tripRouteEndpoints(<Map<String, dynamic>>[
        <String, dynamic>{
          'stop_type': 'pickup',
          'stop_sequence': 1,
          'location_name': 'Tumakuru',
        },
      ]),
      isNull,
    );

    // Missing pickup
    expect(
      tripRouteEndpoints(<Map<String, dynamic>>[
        <String, dynamic>{
          'stop_type': 'delivery',
          'stop_sequence': 2,
          'location_name': 'Bengaluru',
        },
      ]),
      isNull,
    );

    // Empty stops
    expect(tripRouteEndpoints(const <Map<String, dynamic>>[]), isNull);
  });

  test('formatTripRouteTitle localizes known towns and falls back safely', () async {
    final AppLocalizations en = await AppLocalizations.delegate.load(const Locale('en'));
    final AppLocalizations kn = await AppLocalizations.delegate.load(const Locale('kn'));

    final List<Map<String, dynamic>> stops = <Map<String, dynamic>>[
      <String, dynamic>{
        'stop_type': 'pickup',
        'stop_sequence': 1,
        'location_name': 'Tumakuru',
      },
      <String, dynamic>{
        'stop_type': 'delivery',
        'stop_sequence': 2,
        'location_name': 'Kolar Mandi',
      },
    ];

    expect(formatTripRouteTitle(en, stops), 'Tumakuru → Kolar Mandi');
    expect(formatTripRouteTitle(kn, stops), '${kn.locationTumakuru} → Kolar Mandi');
    expect(formatTripRouteTitle(en, const <Map<String, dynamic>>[]), 'Trip');
    expect(formatTripRouteTitle(kn, const <Map<String, dynamic>>[]), kn.tripFallbackLabel);
    expect(Locations.hoskote.localizedShortLabel(kn), kn.locationHoskote);

    expect(
      formatTripRouteTitle(en, <Map<String, dynamic>>[
        <String, dynamic>{
          'stop_type': 'pickup',
          'stop_sequence': 1,
          'location_name': 'Hoskote, Hoskote',
        },
        <String, dynamic>{
          'stop_type': 'delivery',
          'stop_sequence': 2,
          'location_name': 'Doddaballapur, Doddaballapur',
        },
      ]),
      'Hoskote → Doddaballapur',
    );
  });

  for (final String lang in <String>['en', 'kn', 'hi']) {
    testWidgets(
      'Dashboard and Trips cards show Start -> End and never UUID in $lang at 360dp/1.5x',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final AppLocalizations l10n = await AppLocalizations.delegate.load(
          Locale(lang),
        );
        final String expectedRoute =
            '${l10n.locationTumakuru} → ${l10n.locationBengaluru}';

        // 1. Dashboard
        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              apiClientProvider.overrideWithValue(_TripCardsFakeApiClient()),
              authControllerProvider.overrideWith(_DriverAuthController.new),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale(lang),
              builder: (BuildContext context, Widget? child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!,
              ),
              home: const PorterDashboardScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text(expectedRoute),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.text(expectedRoute), findsWidgets);
        expect(find.textContaining(_testUuid), findsNothing);

        // 2. Trips list
        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              apiClientProvider.overrideWithValue(_TripCardsFakeApiClient()),
              authControllerProvider.overrideWith(_DriverAuthController.new),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale(lang),
              builder: (BuildContext context, Widget? child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!,
              ),
              home: const PorterTripsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text(expectedRoute),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.text(expectedRoute), findsWidgets);
        expect(find.textContaining(_testUuid), findsNothing);
        // Check exception if any:
        final Object? tripsErr = tester.takeException();
        expect(tripsErr, isNull, reason: 'Trips overflow: $tripsErr');
      },
    );
  }
}
