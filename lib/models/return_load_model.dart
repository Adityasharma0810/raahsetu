import 'app_location.dart';

class ReturnLoad {
  const ReturnLoad({
    required this.id,
    required this.supplier,
    required this.supplierType,
    required this.cargoName,
    required this.pickup,
    required this.drop,
    required this.weightKg,
    required this.volumeM3,
    required this.earnings,
    required this.extraKm,
    required this.extraMin,
    required this.fitsCapacity,
    required this.compatibility,
    this.badge,
    this.note = '',
    this.tripId,
  });

  final String id;
  final String supplier;
  final String supplierType;
  final String cargoName;
  final AppLocation pickup;
  final AppLocation drop;
  final double weightKg;
  final double volumeM3;
  final double earnings;
  final double extraKm;
  final int extraMin;
  final bool fitsCapacity;
  final String compatibility;
  final String? badge;
  final String note;

  /// Backend trip that this return-load proposal extends (null for demo data).
  final String? tripId;

  String get routeLabel => '${pickup.town} → ${drop.town}';
}
