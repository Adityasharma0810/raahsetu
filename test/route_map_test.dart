import 'dart:convert';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'package:raahsetu/app/theme.dart';
import 'package:raahsetu/core/services/route_service.dart';
import 'package:raahsetu/core/utils/locations.dart';
import 'package:raahsetu/l10n/l10n.dart';
import 'package:raahsetu/models/app_location.dart';
import 'package:raahsetu/widgets/route_map.dart';

void main() {
  RouteService fakeOkService() {
    return RouteService(
      client: MockClient((http.Request request) async {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'code': 'Ok',
            'routes': <Map<String, dynamic>>[
              <String, dynamic>{
                'distance': 62000.0,
                'duration': 4800.0,
                'geometry': <String, dynamic>{
                  'type': 'LineString',
                  'coordinates': <List<double>>[
                    <double>[77.3200, 13.3400],
                    <double>[77.5000, 13.2000],
                    <double>[77.8200, 13.1000],
                  ],
                },
              },
            ],
          }),
          200,
        );
      }),
    );
  }

  RouteService fakeFailingService() {
    return RouteService(
      client: MockClient((http.Request request) async {
        throw Exception('Offline');
      }),
    );
  }

  testWidgets('RouteMap renders markers and solid polyline with fake route', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: RouteMap(
            route: const <AppLocation>[Locations.tumakuru, Locations.hoskote],
            routeService: fakeOkService(),
            enableTileLayer: false,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.textContaining('From: Tumakuru'), findsOneWidget);
    expect(find.textContaining('To: Hoskote'), findsOneWidget);
    expect(find.textContaining('62 km'), findsOneWidget);
    expect(find.text('Showing approximate route'), findsNothing);
    expect(find.byType(PolylineLayer), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('RouteMap hides its independent distance badge when requested', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: RouteMap(
            route: const <AppLocation>[Locations.tumakuru, Locations.hoskote],
            routeService: fakeOkService(),
            showBadge: false,
            enableTileLayer: false,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.textContaining('62 km'), findsNothing);
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('RouteMap falls back to dashed approximate line when RouteService fails', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: RouteMap(
            route: const <AppLocation>[Locations.tumakuru, Locations.hoskote],
            routeService: fakeFailingService(),
            enableTileLayer: false,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text('Showing approximate route'), findsOneWidget);
    final PolylineLayer layer = tester.widget<PolylineLayer>(
      find.byType(PolylineLayer),
    );
    expect(layer.polylines.first.pattern, isNot(const StrokePattern.solid()));
    expect(tester.takeException(), isNull);
  });

  for (final String lang in <String>['en', 'kn', 'hi']) {
    testWidgets('RouteMap renders cleanly in $lang at 360dp and 1.5x text scale', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale(lang),
          builder: (BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: RouteMap(
                route: const <AppLocation>[Locations.tumakuru, Locations.hoskote],
                routeService: fakeOkService(),
                enableTileLayer: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 800));

      expect(find.byType(FlutterMap), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
