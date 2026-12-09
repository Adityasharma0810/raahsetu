import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:raahsetu/data/repositories/optimization_api_repository.dart';
import 'package:raahsetu/screens/porter/porter_trip_detail_screen.dart';

void main() {
  testWidgets('trip cargo list shows each load and its route', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TripCargoList(
            shipments: <ProposalShipment>[
              const ProposalShipment(
                shipmentId: 'shipment-1',
                goodsType: 'Milk',
                quantityKg: 250,
                pickupLocation: 'Hoskote',
                destination: 'Devanahalli',
              ),
              const ProposalShipment(
                shipmentId: 'shipment-2',
                goodsType: 'Marigold',
                quantityKg: 125,
                pickupLocation: 'Devanahalli',
                destination: 'Doddaballapur',
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Milk'), findsOneWidget);
    expect(find.text('250 kg'), findsOneWidget);
    expect(find.text('Hoskote → Devanahalli'), findsOneWidget);
    expect(find.text('Marigold'), findsOneWidget);
    expect(find.text('125 kg'), findsOneWidget);
    expect(find.text('Devanahalli → Doddaballapur'), findsOneWidget);
  });
}
