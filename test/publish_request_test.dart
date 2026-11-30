// Publish-flow tests. A fake ApiClient drives the real repository/notifier and
// the same message mapper used by the screen, so assertions cover the text the
// user actually sees for every failure response.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:raahsetu/core/api/api_client.dart';
import 'package:raahsetu/core/api/api_providers.dart';
import 'package:raahsetu/core/api/publish_errors.dart';
import 'package:raahsetu/models/app_location.dart';
import 'package:raahsetu/models/freight_request_model.dart';
import 'package:raahsetu/models/user_model.dart';
import 'package:raahsetu/providers/auth_provider.dart';
import 'package:raahsetu/providers/freight_provider.dart';

class PublishFakeApiClient extends ApiClient {
  int postStatus = 201;
  String postBody = '{}';
  Object? postError;
  Map<String, dynamic>? lastPayload;

  static http.Response _json(Object body, int status) => http.Response(
        jsonEncode(body),
        status,
        headers: <String, String>{'content-type': 'application/json'},
      );

  @override
  Future<http.Response> get(String path, {Map<String, String>? query}) async {
    switch (path) {
      case '/api/shipments':
        return _json(<dynamic>[], 200);
      case '/api/trips':
        return _json(<dynamic>[], 200);
      default:
        throw StateError('Unexpected GET $path');
    }
  }

  @override
  Future<http.Response> post(String path, {Object? body}) async {
    if (path != '/api/shipments') throw StateError('Unexpected POST $path');
    lastPayload = body is String
        ? jsonDecode(body) as Map<String, dynamic>
        : Map<String, dynamic>.from(body! as Map);
    if (postError != null) throw postError!;

    Object? decoded;
    try {
      decoded = jsonDecode(postBody);
    } on FormatException {
      // A plain-text error body, like FastAPI's "Internal Server Error".
    }
    if (decoded is! Map<String, dynamic>) {
      return http.Response(
        postBody,
        postStatus,
        headers: <String, String>{'content-type': 'text/plain'},
      );
    }
    final Map<String, dynamic> response = <String, dynamic>{
      'id': 'SH-1',
      'shipper_id': 'user-1',
      'pickup_location': 'Tumakuru',
      'pickup_latitude': 13.2,
      'pickup_longitude': 77.1,
      'destination': 'Nelamangala',
      'destination_latitude': 13.0,
      'destination_longitude': 77.0,
      'goods_type': 'Rice',
      'quantity_kg': 500,
      'is_perishable': false,
      'urgency': 'normal',
      'pickup_time': '2026-12-01T09:00:00Z',
      'delivery_deadline': '2026-12-02T09:00:00Z',
      'vehicle_preference': 'Any available vehicle',
      'additional_notes': '',
      'status': 'pending',
      'created_at': '2026-11-30T09:00:00Z',
      'updated_at': '2026-11-30T09:00:00Z',
    }..addAll(decoded);
    response['id'] ??= 'SH-1';
    return _json(response, postStatus);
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

FreightRequestDraft _draft({
  Urgency urgency = Urgency.standard,
  double weightKg = 500,
  DateTime? deliveryDeadline,
}) {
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
    quantity: 500,
    unit: WeightUnit.kilograms,
    weightKg: weightKg,
    volumeM3: 2,
    specialHandling: '',
    isPerishable: false,
    urgency: urgency,
    pickup: pickup,
    delivery: delivery,
    distanceKm: 48,
    pickupDate: DateTime.utc(2026, 12, 1, 9),
    pickupWindow: 'Morning',
    deliveryDeadline: deliveryDeadline ?? DateTime.utc(2026, 12, 2, 9),
    flexiblePickup: false,
    maxWaitingHours: 2,
    vehiclePreference: 'Any available vehicle',
    instructions: '',
    allowPooling: false,
    expectedDiscountPercent: 0,
    multipleStopsAllowed: false,
  );
}

({PublishFakeApiClient api, FreightNotifier notifier}) _setup() {
  final PublishFakeApiClient api = PublishFakeApiClient();
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      apiClientProvider.overrideWithValue(api),
      authControllerProvider.overrideWith(FakeAuthController.new),
    ],
  );
  addTearDown(container.dispose);
  return (api: api, notifier: container.read(freightProvider.notifier));
}

Future<String> _publishMessage(
  FreightNotifier notifier,
  FreightRequestDraft draft,
) async {
  try {
    await notifier.postRequest(draft);
    fail('publish should have failed');
  } on Object catch (error) {
    return publishFailureMessage(error);
  }
}

void main() {
  test('publish succeeds and sends the canonical urgency value', () async {
    final (:PublishFakeApiClient api, :FreightNotifier notifier) = _setup();

    final String id = await notifier.postRequest(_draft());

    expect(id, 'SH-1');
    expect(api.lastPayload!['urgency'], 'normal');
    expect(api.lastPayload!['quantity_kg'], 500);
  });

  test('priority and critical map to urgent', () async {
    final (:PublishFakeApiClient api, :FreightNotifier notifier) = _setup();

    await notifier.postRequest(_draft(urgency: Urgency.priority));
    expect(api.lastPayload!['urgency'], 'urgent');

    await notifier.postRequest(_draft(urgency: Urgency.critical));
    expect(api.lastPayload!['urgency'], 'urgent');
  });

  test('401 shows an explicit session-expired message', () async {
    final (:PublishFakeApiClient api, :FreightNotifier notifier) = _setup();
    api
      ..postStatus = 401
      ..postBody = jsonEncode(<String, String>{
        'detail': 'Missing or invalid Authorization header.'
      });

    expect(
      await _publishMessage(notifier, _draft()),
      'Your session has expired. Please sign in again.',
    );
  });

  test('403 surfaces the backend shipper-profile detail', () async {
    final (:PublishFakeApiClient api, :FreightNotifier notifier) = _setup();
    api
      ..postStatus = 403
      ..postBody = jsonEncode(<String, String>{
        'detail': 'Shipper profile not found. Complete shipper setup first.'
      });

    expect(
      await _publishMessage(notifier, _draft()),
      'Shipper profile not found. Complete shipper setup first.',
    );
  });

  test('409 surfaces the backend conflict detail', () async {
    final (:PublishFakeApiClient api, :FreightNotifier notifier) = _setup();
    api
      ..postStatus = 409
      ..postBody = jsonEncode(<String, String>{
        'detail': 'A shipment with these details already exists.'
      });

    expect(
      await _publishMessage(notifier, _draft()),
      'A shipment with these details already exists.',
    );
  });

  test('422 surfaces the backend validation detail', () async {
    final (:PublishFakeApiClient api, :FreightNotifier notifier) = _setup();
    api
      ..postStatus = 422
      ..postBody = jsonEncode(<String, String>{
        'detail': 'delivery_deadline must be after pickup_time.'
      });

    expect(
      await _publishMessage(notifier, _draft()),
      'delivery_deadline must be after pickup_time.',
    );
  });

  test('network errors get a connection message', () async {
    final (:PublishFakeApiClient api, :FreightNotifier notifier) = _setup();
    api.postError = const SocketException('Connection refused');

    expect(
      await _publishMessage(notifier, _draft()),
      'Cannot reach the backend. Check your connection and try again.',
    );
  });

  test('a 500 with a plain body is still shown, not hidden', () async {
    final (:PublishFakeApiClient api, :FreightNotifier notifier) = _setup();
    api
      ..postStatus = 500
      ..postBody = 'Internal Server Error';

    expect(
      await _publishMessage(notifier, _draft()),
      'Could not publish shipment: Internal Server Error',
    );
  });

  test('invalid weight and deadlines are rejected before any POST', () async {
    final (:PublishFakeApiClient api, :FreightNotifier notifier) = _setup();

    expect(
      await _publishMessage(notifier, _draft(weightKg: 0)),
      'Weight must be above 0 kg.',
    );
    expect(
      await _publishMessage(
        notifier,
        _draft(deliveryDeadline: DateTime.utc(2026, 12, 1, 9)),
      ),
      'Delivery deadline must be after the pickup date.',
    );
    expect(api.lastPayload, isNull);
  });

  test('a failed publish does not prevent a later successful retry', () async {
    final (:PublishFakeApiClient api, :FreightNotifier notifier) = _setup();
    api
      ..postStatus = 403
      ..postBody = jsonEncode(<String, String>{
        'detail': 'Shipper profile not found. Complete shipper setup first.'
      });
    await _publishMessage(notifier, _draft());

    api
      ..postStatus = 201
      ..postBody = jsonEncode(<String, String>{});
    expect(await notifier.postRequest(_draft()), 'SH-1');
  });
}
