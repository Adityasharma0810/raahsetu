import 'app_location.dart';
import 'user_model.dart';

enum CargoCategory {
  agricultural('Agricultural produce'),
  rawMaterial('Raw materials'),
  industrial('Industrial goods'),
  fertiliser('Fertilisers & seeds'),
  construction('Construction materials'),
  packaged('Packaged goods'),
  consumer('Consumer products'),
  other('Other');

  const CargoCategory(this.label);

  final String label;
}

enum WeightUnit {
  kilograms('Kilograms', 'kg'),
  quintals('Quintals', 'q'),
  tonnes('Tonnes', 't'),
  packages('Number of packages', 'pkg'),
  cubicMetres('Cubic metres', 'm³');

  const WeightUnit(this.label, this.shortLabel);

  final String label;
  final String shortLabel;
}

enum Urgency {
  standard('Standard'),
  priority('Priority'),
  critical('Critical');

  const Urgency(this.label);

  final String label;
}

enum RequestStatus {
  waiting('Waiting for transporter'),
  pooling('Pooling'),
  matched('Matched'),
  inTransit('In transit'),
  delivered('Delivered'),
  cancelled('Cancelled');

  const RequestStatus(this.label);

  final String label;

  bool get isActive =>
      this == RequestStatus.waiting ||
      this == RequestStatus.pooling ||
      this == RequestStatus.matched ||
      this == RequestStatus.inTransit;

  bool get isOpenForPorter =>
      this == RequestStatus.waiting || this == RequestStatus.pooling;
}

class PriceBreakdown {
  const PriceBreakdown({
    required this.baseCost,
    required this.distanceShare,
    required this.weightShare,
    required this.additionalStopCost,
    required this.detourContribution,
    required this.sharedLoadDiscount,
    required this.total,
    required this.separateTotal,
    required this.saved,
    required this.stopCount,
  });

  final int baseCost;
  final int distanceShare;
  final int weightShare;
  final int additionalStopCost;
  final int detourContribution;
  final int sharedLoadDiscount;
  final int total;
  final int separateTotal;
  final int saved;
  final int stopCount;

  int get subtotal =>
      baseCost +
      distanceShare +
      weightShare +
      additionalStopCost +
      detourContribution;

  String get explanation =>
      'Your share is calculated according to your cargo weight, route '
      'contribution and additional stops. Shared-route savings are passed '
      'back to you as a discount.';

  factory PriceBreakdown.illustrative({
    required double distanceKm,
    required double weightKg,
    required bool pooled,
    int discountPercent = 15,
    int extraStops = 0,
  }) {
    const int base = 1200;
    final int distance = (distanceKm * 16).round();
    final int weight = (weightKg * 2.2).round();
    final int stops = (extraStops + (pooled ? 1 : 0)) * 280;
    final int detour = pooled ? 180 : 0;
    final int subtotal = base + distance + weight + stops + detour;
    final int discount = pooled
        ? (subtotal * discountPercent / 100).round()
        : 0;
    final int total = subtotal - discount;
    final int separate = pooled ? subtotal + 350 : subtotal;
    return PriceBreakdown(
      baseCost: base,
      distanceShare: distance,
      weightShare: weight,
      additionalStopCost: stops,
      detourContribution: detour,
      sharedLoadDiscount: discount,
      total: total,
      separateTotal: separate,
      saved: separate - total,
      stopCount: 1 + extraStops + (pooled ? 1 : 0),
    );
  }
}

class FreightRequest {
  const FreightRequest({
    required this.id,
    required this.requesterId,
    required this.requesterName,
    required this.requesterBusiness,
    required this.requesterCategory,
    required this.cargoName,
    required this.category,
    required this.quantity,
    required this.unit,
    required this.weightKg,
    required this.volumeM3,
    required this.specialHandling,
    required this.isPerishable,
    required this.urgency,
    required this.pickup,
    required this.delivery,
    required this.distanceKm,
    required this.pickupDate,
    required this.pickupWindow,
    required this.deliveryDeadline,
    required this.flexiblePickup,
    required this.maxWaitingHours,
    required this.vehiclePreference,
    required this.instructions,
    required this.allowPooling,
    required this.expectedDiscountPercent,
    required this.multipleStopsAllowed,
    required this.estimatedPrice,
    required this.priceBreakdown,
    required this.status,
    required this.createdAt,
    required this.progress,
    this.harvestTime,
    this.shelfLifeHours,
    this.maxTransitHours,
    this.budget,
    this.porterId,
    this.porterName,
    this.vehicleNumber,
    this.vehicleType,
    this.isShared = false,
    this.poolSize,
    this.poolId,
  });

  final String id;
  final String requesterId;
  final String requesterName;
  final String requesterBusiness;
  final UserCategory requesterCategory;
  final String cargoName;
  final CargoCategory category;
  final double quantity;
  final WeightUnit unit;
  final double weightKg;
  final double volumeM3;
  final String specialHandling;
  final bool isPerishable;
  final String? harvestTime;
  final int? shelfLifeHours;
  final int? maxTransitHours;
  final Urgency urgency;
  final AppLocation pickup;
  final AppLocation delivery;
  final double distanceKm;
  final DateTime pickupDate;
  final String pickupWindow;
  final DateTime deliveryDeadline;
  final bool flexiblePickup;
  final int maxWaitingHours;
  final double? budget;
  final String vehiclePreference;
  final String instructions;
  final bool allowPooling;
  final int expectedDiscountPercent;
  final bool multipleStopsAllowed;
  final double estimatedPrice;
  final PriceBreakdown priceBreakdown;
  final RequestStatus status;
  final String? porterId;
  final String? porterName;
  final String? vehicleNumber;
  final String? vehicleType;
  final bool isShared;
  final int? poolSize;
  final String? poolId;
  final DateTime createdAt;
  final double progress;

  bool get isAssigned => porterId != null && porterId!.isNotEmpty;

  bool get canEdit =>
      status == RequestStatus.waiting || status == RequestStatus.pooling;

  bool get canCancel =>
      status != RequestStatus.delivered && status != RequestStatus.cancelled;

  String get quantityLabel {
    final String value = quantity == quantity.roundToDouble()
        ? quantity.round().toString()
        : quantity.toStringAsFixed(1);
    return '$value ${unit.shortLabel}';
  }

  String get priceRangeLabel {
    final int low = estimatedPrice.round();
    final int high = (estimatedPrice * 1.08).round();
    return '₹${_withCommas(low)} – ₹${_withCommas(high)}';
  }

  double get savedAmount => priceBreakdown.saved.toDouble();

  FreightRequest copyWith({
    String? cargoName,
    CargoCategory? category,
    double? quantity,
    WeightUnit? unit,
    double? weightKg,
    double? volumeM3,
    String? specialHandling,
    bool? isPerishable,
    String? harvestTime,
    int? shelfLifeHours,
    int? maxTransitHours,
    Urgency? urgency,
    AppLocation? pickup,
    AppLocation? delivery,
    double? distanceKm,
    DateTime? pickupDate,
    String? pickupWindow,
    DateTime? deliveryDeadline,
    bool? flexiblePickup,
    int? maxWaitingHours,
    double? budget,
    String? vehiclePreference,
    String? instructions,
    bool? allowPooling,
    int? expectedDiscountPercent,
    bool? multipleStopsAllowed,
    double? estimatedPrice,
    PriceBreakdown? priceBreakdown,
    RequestStatus? status,
    String? porterId,
    String? porterName,
    String? vehicleNumber,
    String? vehicleType,
    bool? isShared,
    int? poolSize,
    String? poolId,
    double? progress,
    bool clearAssignment = false,
  }) {
    return FreightRequest(
      id: id,
      requesterId: requesterId,
      requesterName: requesterName,
      requesterBusiness: requesterBusiness,
      requesterCategory: requesterCategory,
      cargoName: cargoName ?? this.cargoName,
      category: category ?? this.category,
      quantity: quantity ?? this.quantity,
      unit: unit ?? this.unit,
      weightKg: weightKg ?? this.weightKg,
      volumeM3: volumeM3 ?? this.volumeM3,
      specialHandling: specialHandling ?? this.specialHandling,
      isPerishable: isPerishable ?? this.isPerishable,
      harvestTime: harvestTime ?? this.harvestTime,
      shelfLifeHours: shelfLifeHours ?? this.shelfLifeHours,
      maxTransitHours: maxTransitHours ?? this.maxTransitHours,
      urgency: urgency ?? this.urgency,
      pickup: pickup ?? this.pickup,
      delivery: delivery ?? this.delivery,
      distanceKm: distanceKm ?? this.distanceKm,
      pickupDate: pickupDate ?? this.pickupDate,
      pickupWindow: pickupWindow ?? this.pickupWindow,
      deliveryDeadline: deliveryDeadline ?? this.deliveryDeadline,
      flexiblePickup: flexiblePickup ?? this.flexiblePickup,
      maxWaitingHours: maxWaitingHours ?? this.maxWaitingHours,
      budget: budget ?? this.budget,
      vehiclePreference: vehiclePreference ?? this.vehiclePreference,
      instructions: instructions ?? this.instructions,
      allowPooling: allowPooling ?? this.allowPooling,
      expectedDiscountPercent:
          expectedDiscountPercent ?? this.expectedDiscountPercent,
      multipleStopsAllowed: multipleStopsAllowed ?? this.multipleStopsAllowed,
      estimatedPrice: estimatedPrice ?? this.estimatedPrice,
      priceBreakdown: priceBreakdown ?? this.priceBreakdown,
      status: status ?? this.status,
      porterId: clearAssignment ? null : (porterId ?? this.porterId),
      porterName: clearAssignment ? null : (porterName ?? this.porterName),
      vehicleNumber: clearAssignment
          ? null
          : (vehicleNumber ?? this.vehicleNumber),
      vehicleType: clearAssignment ? null : (vehicleType ?? this.vehicleType),
      isShared: isShared ?? this.isShared,
      poolSize: poolSize ?? this.poolSize,
      poolId: poolId ?? this.poolId,
      createdAt: createdAt,
      progress: progress ?? this.progress,
    );
  }

  static String _withCommas(int value) {
    final String digits = value.abs().toString();
    if (digits.length <= 3) return digits;
    final String last = digits.substring(digits.length - 3);
    final String rest = digits.substring(0, digits.length - 3);
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < rest.length; i++) {
      if (i > 0 && (rest.length - i) % 2 == 0) buffer.write(',');
      buffer.write(rest[i]);
    }
    return '${buffer.toString()},$last';
  }
}

/// The form payload used by the multi-step "Post a Freight Request" flow.
class FreightRequestDraft {
  const FreightRequestDraft({
    required this.cargoName,
    required this.category,
    required this.quantity,
    required this.unit,
    required this.weightKg,
    required this.volumeM3,
    required this.specialHandling,
    required this.isPerishable,
    required this.urgency,
    required this.pickup,
    required this.delivery,
    required this.distanceKm,
    required this.pickupDate,
    required this.pickupWindow,
    required this.deliveryDeadline,
    required this.flexiblePickup,
    required this.maxWaitingHours,
    required this.vehiclePreference,
    required this.instructions,
    required this.allowPooling,
    required this.expectedDiscountPercent,
    required this.multipleStopsAllowed,
    this.harvestTime,
    this.shelfLifeHours,
    this.maxTransitHours,
    this.budget,
  });

  final String cargoName;
  final CargoCategory category;
  final double quantity;
  final WeightUnit unit;
  final double weightKg;
  final double volumeM3;
  final String specialHandling;
  final bool isPerishable;
  final String? harvestTime;
  final int? shelfLifeHours;
  final int? maxTransitHours;
  final Urgency urgency;
  final AppLocation pickup;
  final AppLocation delivery;
  final double distanceKm;
  final DateTime pickupDate;
  final String pickupWindow;
  final DateTime deliveryDeadline;
  final bool flexiblePickup;
  final int maxWaitingHours;
  final double? budget;
  final String vehiclePreference;
  final String instructions;
  final bool allowPooling;
  final int expectedDiscountPercent;
  final bool multipleStopsAllowed;

  PriceBreakdown buildPriceBreakdown() => PriceBreakdown.illustrative(
    distanceKm: distanceKm,
    weightKg: weightKg,
    pooled: allowPooling,
    discountPercent: expectedDiscountPercent,
    extraStops: allowPooling ? 1 : 0,
  );
}
