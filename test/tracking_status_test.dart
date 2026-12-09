import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:raahsetu/app/theme.dart';
import 'package:raahsetu/l10n/l10n.dart';
import 'package:raahsetu/models/freight_state.dart';
import 'package:raahsetu/providers/requester_provider.dart';
import 'package:raahsetu/screens/requester/tracking_screen.dart';

void main() {
  test('booked shipments map to an accepted assignment status', () {
    expect(requestStatusFromApi('booked'), RequestStatus.matched);
  });

  test('booked shipment status is shown as accepted to the shipper', () {
    final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
    expect(shipmentStatusLabel(l10n, 'booked'), 'Accepted');
  });

  testWidgets('a pending shipment never becomes delivered with elapsed time', (
    WidgetTester tester,
  ) async {
    const String shipmentId = 'shipment-pending';
    final ShipmentModel shipment = ShipmentModel(
      id: shipmentId,
      shipperId: 'shipper-1',
      pickupLocation: 'Hosakote',
      pickupLatitude: 13.07,
      pickupLongitude: 77.80,
      destination: 'Devanahalli',
      destinationLatitude: 13.25,
      destinationLongitude: 77.71,
      goodsType: 'Vegetables',
      quantityKg: 500,
      pickupTime: '2026-04-01T10:00:00Z',
      deliveryDeadline: '2026-04-02T10:00:00Z',
      status: 'pending',
      statusEnum: ShipmentStatus.pending,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          requesterRequestByIdProvider(shipmentId)
              .overrideWith((ref) => shipment),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: const TrackingScreen(requestId: shipmentId),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 20));

    expect(find.text('Waiting for driver'), findsOneWidget);
    expect(find.text('delivered'), findsNothing);
    expect(find.textContaining('100%'), findsNothing);
  });
}
