import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

import 'package:raahsetu/core/services/route_service.dart';

void main() {
  test('parses OSRM GeoJSON response and caches subsequent identical requests', () async {
    int calls = 0;
    final MockClient client = MockClient((http.Request request) async {
      calls += 1;
      expect(request.url.host, 'router.project-osrm.org');
      expect(request.url.path, contains('/route/v1/driving/'));
      return http.Response(
        jsonEncode(<String, dynamic>{
          'code': 'Ok',
          'routes': <Map<String, dynamic>>[
            <String, dynamic>{
              'distance': 62400.0,
              'duration': 4800.0,
              'geometry': <String, dynamic>{
                'type': 'LineString',
                'coordinates': <List<double>>[
                  <double>[77.3200, 13.3400],
                  <double>[77.4500, 13.2200],
                  <double>[77.5946, 12.9716],
                ],
              },
            },
          ],
        }),
        200,
      );
    });

    final RouteService service = RouteService(client: client);
    const LatLng from = LatLng(13.3400, 77.3200);
    const LatLng to = LatLng(12.9716, 77.5946);

    final RouteResult first = await service.fetchRoutePair(from, to);
    expect(first.isApproximate, isFalse);
    expect(first.points.length, 3);
    expect(first.distanceKm, closeTo(62.4, 0.01));
    expect(first.durationMinutes, 80);
    expect(calls, 1);

    final RouteResult second = await service.fetchRoutePair(from, to);
    expect(second.isApproximate, isFalse);
    expect(second.points.length, 3);
    expect(calls, 1);
  });

  test('falls back to haversine straight line on timeout or HTTP failure', () async {
    final MockClient failingClient = MockClient((http.Request request) async {
      throw TimeoutException('Simulated timeout');
    });

    final RouteService service = RouteService(client: failingClient);
    const LatLng tumakuru = LatLng(13.3400, 77.3200);
    const LatLng bengaluru = LatLng(12.9716, 77.5946);

    final RouteResult fallback = await service.fetchRoutePair(tumakuru, bengaluru);
    expect(fallback.isApproximate, isTrue);
    expect(fallback.points, <LatLng>[tumakuru, bengaluru]);
    expect(
      fallback.distanceKm,
      closeTo(RouteService.haversineKm(tumakuru, bengaluru), 0.01),
    );
    expect(fallback.distanceKm, greaterThan(40));
    expect(fallback.durationMinutes, greaterThan(0));
  });

  test('haversineKm returns 0 for identical coordinates and realistic distance otherwise', () {
    const LatLng a = LatLng(13.3400, 77.3200);
    const LatLng b = LatLng(13.1000, 77.8200);

    expect(RouteService.haversineKm(a, a), 0);
    final double km = RouteService.haversineKm(a, b);
    expect(km, inInclusiveRange(55, 65));
  });
}
