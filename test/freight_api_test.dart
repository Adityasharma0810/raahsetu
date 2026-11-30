// API-backed provider tests. A fake [ApiClient] records the HTTP calls made by
// the real repositories/notifier; no mock data layer is involved.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:raahsetu/core/api/api_client.dart';
import 'package:raahsetu/core/api/api_providers.dart';
import 'package:raahsetu/models/app_location.dart';
import 'package:raahsetu/models/freight_request_model.dart';
import 'package:raahsetu/models/freight_state.dart';
import 'package:raahsetu/models/notification_model.dart';
import 'package:raahsetu/models/trip_model.dart';
import 'package:raahsetu/models/user_model.dart';
import 'package:raahsetu/providers/auth_provider.dart';
import 'package:raahsetu/providers/freight_provider.dart';
import 'package:raahsetu/providers/porter_provider.dart';

class FakeApiClient extends ApiClient {
  final List<String> calls = <String>[];
  final List<Map<String, dynamic>> shipments = <Map<String, dynamic>>[];

  static http.Response _json(Object body, [int statusCode = 200]) =>
      http.Response(
        jsonEncode(body),
        statusCode,
        headers: <String, String>{'content-type': 'application/json'},
      );

  static Map<String, dynamic> _shipment(String id, String status) =>
      <String, dynamic>{
        'id': id,
        'shipper_id': 'user-1',
        'pickup_location': 'Tumakuru',
        'pickup_latitude': 13.2,
        'pickup_longitude': 77.1,
        'destination': 'Nelamangala',
        'destination_latitude': 13.0,
        'destination_longitude': 77.0,
        'goods_type': 'Rice',
        'quantity_kg': 1200,
        'is_perishable': false,
        'urgency': 'standard',
        'pickup_time': '2026-12-01T09:00:00Z',
        'delivery_deadline': '2026-12-02T09:00:00Z',
        'vehicle_preference': 'mini_truck',
        'additional_notes': '',
        'status': status,
        'created_at': '2026-11-30T09:00:00Z',
        'updated_at': '2026-11-30T09:00:00Z',
      };

  @override
  Future<http.Response> get(String path, {Map<String, String>? query}) async {
    calls.add('GET $path');
    switch (path) {
      case '/api/shipments':
        return _json(shipments);
      case '/api/trips':
        return _json(<dynamic>[]);
      default:
        throw StateError('Unexpected GET $path');
    }
  }

  @override
  Future<http.Response> post(String path, {Object? body}) async {
    calls.add('POST $path');
    if (path != '/api/shipments') throw StateError('Unexpected POST $path');
    final Map<String, dynamic> payload = body is String
        ? jsonDecode(body) as Map<String, dynamic>
        : Map<String, dynamic>.from(body! as Map);
    final Map<String, dynamic> created =
        _shipment('SH-1', 'pending')..addAll(payload);
    created['id'] = 'SH-1';
    created['status'] = 'pending';
    shipments.add(created);
    return _json(created, 201);
  }

  @override
  Future<http.Response> patch(String path, {Object? body}) async {
    calls.add('PATCH $path');
    if (path != '/api/shipments/SH-1/cancel') {
      throw StateError('Unexpected PATCH $path');
    }
    shipments.first['status'] = 'cancelled';
    return _json(shipments.first);
  }
}

class FakeAuthController extends AuthController {
  @override
  Future<AppProfile?> build() async => AppProfile(
        id: 'user-1',
        fullName: 'Test Shipper',
        role: UserRole.requester,
      );
}

FreightRequestDraft _draft() {
  final AppLocation pickup = AppLocation.fromCoordinates(
    name: 'Tumakuru',
    lat: 13.2,
    lng: 77.1,
  );
  final AppLocation delivery = AppLocation.fromCoordinates(
    name: 'Nelamangala',
    lat: 13.0,
    lng: 77.0,
  );
  return FreightRequestDraft(
    cargoName: 'Rice',
    category: CargoCategory.agricultural,
    quantity: 1200,
    unit: WeightUnit.kilograms,
    weightKg: 1200,
    volumeM3: 2,
    specialHandling: '',
    isPerishable: false,
    urgency: Urgency.standard,
    pickup: pickup,
    delivery: delivery,
    distanceKm: 48,
    pickupDate: DateTime.utc(2026, 12, 1, 9),
    pickupWindow: 'Morning',
    deliveryDeadline: DateTime.utc(2026, 12, 2, 9),
    flexiblePickup: false,
    maxWaitingHours: 2,
    vehiclePreference: 'mini_truck',
    instructions: '',
    allowPooling: false,
    expectedDiscountPercent: 0,
    multipleStopsAllowed: false,
  );
}

void main() {
  test('a published request reaches the API and can be cancelled', () async {
    final FakeApiClient api = FakeApiClient();
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        apiClientProvider.overrideWithValue(api),
        authControllerProvider.overrideWith(FakeAuthController.new),
      ],
    );
    addTearDown(container.dispose);

    await container.read(freightProvider.future);
    final FreightNotifier notifier = container.read(freightProvider.notifier);

    final String id = await notifier.postRequest(_draft());
    expect(id, 'SH-1');
    expect(api.calls, contains('POST /api/shipments'));
    expect(
      container.read(freightProvider).value!.shipments.single.status,
      'pending',
    );

    await notifier.cancelRequest(id);
    expect(api.calls, contains('PATCH /api/shipments/SH-1/cancel'));
    expect(
      container.read(freightProvider).value!.shipments.single.status,
      'cancelled',
    );
  });

  test('a trip without vehicle_id fails instead of using a fake ID', () {
    expect(
      () => TripModel.fromJson(<String, dynamic>{
        'id': 'T-1',
        'status': 'proposed',
      }),
      throwsA(isA<TypeError>()),
    );
  });

  test('porter trips use real stop locations returned by the API', () {
    final TripModel model = TripModel.fromJson(<String, dynamic>{
      'id': 'T-1',
      'vehicle_id': 'V-1',
      'status': 'in_transit',
      'trip_stops': <dynamic>[
        <String, dynamic>{
          'id': 'S-1',
          'stop_type': 'pickup',
          'stop_sequence': 1,
          'location_name': 'Real pickup',
          'latitude': 12.3,
          'longitude': 77.4,
          'shipment_id': 'SH-1',
        },
        <String, dynamic>{
          'id': 'S-2',
          'stop_type': 'delivery',
          'stop_sequence': 2,
          'location_name': 'Real drop',
          'latitude': 13.1,
          'longitude': 77.9,
          'shipment_id': 'SH-1',
        },
      ],
      'trip_orders': <dynamic>[
        <String, dynamic>{'shipment_id': 'SH-1'},
      ],
    });

    final Trip trip = tripFromApi(model);
    expect(
      trip.stops.map((TripStop stop) => stop.location.name).toList(),
      <String>['Real pickup', 'Real drop'],
    );
    expect(trip.start.name, 'Real pickup');
    expect(trip.end.name, 'Real drop');
  });

  test('concurrent refreshes share one in-flight load', () async {
    final FakeApiClient api = FakeApiClient();
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        apiClientProvider.overrideWithValue(api),
        authControllerProvider.overrideWith(FakeAuthController.new),
      ],
    );
    addTearDown(container.dispose);

    await container.read(freightProvider.future);
    api.calls.clear();
    final FreightNotifier notifier = container.read(freightProvider.notifier);
    await Future.wait<void>(<Future<void>>[
      notifier.refresh(),
      notifier.refresh(),
    ]);

    expect(
      api.calls.where((String call) => call == 'GET /api/trips').length,
      1,
    );
  });

  test('porter assignment fails loudly instead of claiming success', () async {
    final FakeApiClient api = FakeApiClient();
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        apiClientProvider.overrideWithValue(api),
        authControllerProvider.overrideWith(FakeAuthController.new),
      ],
    );
    addTearDown(container.dispose);

    await container.read(freightProvider.future);
    final FreightNotifier notifier = container.read(freightProvider.notifier);
    await expectLater(
      notifier.assignPorter('SH-1', 'P-1'),
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('notification read state is updated locally', () async {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        freightProvider.overrideWith(LocalNotificationsNotifier.new),
      ],
    );
    addTearDown(container.dispose);

    await container.read(freightProvider.future);
    final FreightNotifier notifier = container.read(freightProvider.notifier);
    notifier.markNotificationRead('N-1');
    expect(container.read(freightProvider).value!.unreadCount, 1);
    notifier.markAllNotificationsRead(UserRole.requester);
    expect(container.read(freightProvider).value!.unreadCount, 0);
  });
}

class LocalNotificationsNotifier extends FreightNotifier {
  @override
  Future<FreightState> build() async {
    return FreightState(
      notifications: <AppNotification>[
        AppNotification(
          id: 'N-1',
          role: UserRole.requester,
          kind: NotificationKind.system,
          title: 'First',
          message: 'First message',
          createdAt: DateTime.utc(2026, 11, 30, 9),
        ),
        AppNotification(
          id: 'N-2',
          role: UserRole.requester,
          kind: NotificationKind.system,
          title: 'Second',
          message: 'Second message',
          createdAt: DateTime.utc(2026, 11, 30, 10),
        ),
      ],
    );
  }
}
