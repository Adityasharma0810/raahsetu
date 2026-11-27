import '../../models/journey_plan.dart';
import '../../models/vehicle_model.dart';
import 'mock_locations.dart';

abstract final class MockJourney {
  static final DateTime _tomorrow = () {
    final DateTime now = DateTime.now();
    return DateTime(
      now.year,
      now.month,
      now.day,
    ).add(const Duration(days: 1, hours: 6, minutes: 30));
  }();

  static final JourneyPlan plan = JourneyPlan(
    from: MockLocations.tumakuru,
    to: MockLocations.hoskote,
    departure: _tomorrow,
    vehicleType: VehicleType.miniTruck,
    registrationNumber: 'KA 05 MN 4821',
    capacityKg: 2000,
    capacityM3: 8,
    fuelType: 'Diesel',
    preferredRoute: 'Fastest route • NH-48 / NH-75',
    cargoCompatibility: 'General • perishable • packaged • industrial',
    directDistanceKm: 148,
    directDurationMin: 240,
    maxDetourKm: 25,
  );
}
