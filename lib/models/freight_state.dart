import '../core/json_parsing.dart';
import 'app_location.dart';
import 'notification_model.dart';
import 'user_model.dart';

class FreightState {
  const FreightState({
    this.shippers = const <UserModel>[],
    this.shipments = const <ShipmentModel>[],
    this.transporters = const <UserModel>[],
    this.vehicles = const <ApiVehicleModel>[],
    this.trips = const <TripModel>[],
    this.notifications = const <AppNotification>[],
    this.currentRequesterId,
    this.currentPorterId,
    this.language = 'English',
    this.optimisedTripId,
  });

  /// Shipper users (for reference/role distinction)
  final List<UserModel> shippers;

  /// Shipments belonging to the current user (shipper)
  final List<ShipmentModel> shipments;

  /// Transporter users (for reference/role distinction)
  final List<UserModel> transporters;

  /// Vehicles belonging to the current transporter
  final List<ApiVehicleModel> vehicles;

  /// All trips (filtered by role later)
  final List<TripModel> trips;

  /// App notifications
  final List<AppNotification> notifications;

  /// ID of the currently authenticated requester (shipper)
  final String? currentRequesterId;

  /// ID of the currently authenticated porter/transporter
  final String? currentPorterId;

  /// Language preference
  final String language;

  /// Optimised trip ID
  final String? optimisedTripId;

  /// Get shipments for the current user/shipper
  List<ShipmentModel> get myShipments {
    if (currentRequesterId != null) {
      return shipments
          .where((ShipmentModel s) => s.shipperId == currentRequesterId)
          .toList();
    }
    return shipments;
  }

  /// Get trips assigned to the current porter/transporter.
  ///
  /// The backend `/api/trips` endpoint already filters by authenticated user:
  /// transporters see only trips for their vehicles and shippers see only
  /// trips containing their shipments. No additional client-side filtering
  /// is needed here.
  List<TripModel> get myTrips {
    return trips;
  }

  /// Get available loads for the current porter
  List<ShipmentModel> get availableLoads {
    return shipments
        .where((ShipmentModel s) => s.statusEnum == ShipmentStatus.pending)
        .toList();
  }

  /// Get pending notifications for a role
  List<AppNotification> notificationsFor(UserRole role) {
    return notifications.where((AppNotification n) => n.role == role).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  int get unreadCount =>
      notifications.where((AppNotification n) => !n.isRead).length;

  /// Find a user by ID (shipper or transporter)
  UserModel? userById(String id) {
    final UserModel? fromShippers = shippers.cast<UserModel?>().firstWhere(
      (UserModel? u) => u?.id == id,
      orElse: () => null,
    );
    if (fromShippers != null) return fromShippers;
    return transporters.cast<UserModel?>().firstWhere(
      (UserModel? u) => u?.id == id,
      orElse: () => null,
    );
  }

  /// Find a shipment by ID
  ShipmentModel? shipmentById(String id) {
    return shipments.cast<ShipmentModel?>().firstWhere(
      (ShipmentModel? s) => s?.id == id,
      orElse: () => null,
    );
  }

  /// Find a trip by ID
  TripModel? tripById(String id) {
    return trips.cast<TripModel?>().firstWhere(
      (TripModel? t) => t?.id == id,
      orElse: () => null,
    );
  }

  FreightState copyWith({
    List<UserModel>? shippers,
    List<ShipmentModel>? shipments,
    List<UserModel>? transporters,
    List<ApiVehicleModel>? vehicles,
    List<TripModel>? trips,
    List<AppNotification>? notifications,
    String? currentRequesterId,
    String? currentPorterId,
    String? language,
    String? optimisedTripId,
  }) {
    return FreightState(
      shippers: shippers ?? this.shippers,
      shipments: shipments ?? this.shipments,
      transporters: transporters ?? this.transporters,
      vehicles: vehicles ?? this.vehicles,
      trips: trips ?? this.trips,
      notifications: notifications ?? this.notifications,
      currentRequesterId: currentRequesterId ?? this.currentRequesterId,
      currentPorterId: currentPorterId ?? this.currentPorterId,
      language: language ?? this.language,
      optimisedTripId: optimisedTripId ?? this.optimisedTripId,
    );
  }
}

// ---------------------------------------------------------------------------
// API model: Shipment
// ---------------------------------------------------------------------------

/// Shipment model matching the backend API response
class ShipmentModel {
  final String id;
  final String shipperId;
  final String pickupLocation;
  final double pickupLatitude;
  final double pickupLongitude;
  final String destination;
  final double destinationLatitude;
  final double destinationLongitude;
  final String goodsType;
  final double quantityKg;
  final bool? isPerishable;
  final String? urgency;
  final String pickupTime;
  final String deliveryDeadline;
  final String? vehiclePreference;
  final String? additionalNotes;
  final String? status;
  final String? createdAt;
  final String? updatedAt;
  final ShipmentStatus statusEnum;

  ShipmentModel({
    required this.id,
    required this.shipperId,
    required this.pickupLocation,
    required this.pickupLatitude,
    required this.pickupLongitude,
    required this.destination,
    required this.destinationLatitude,
    required this.destinationLongitude,
    required this.goodsType,
    required this.quantityKg,
    this.isPerishable,
    this.urgency,
    required this.pickupTime,
    required this.deliveryDeadline,
    this.vehiclePreference,
    this.additionalNotes,
    this.status,
    this.createdAt,
    this.updatedAt,
    this.statusEnum = ShipmentStatus.pending,
  });

  factory ShipmentModel.fromJson(Map<String, dynamic> json) {
    final ShipmentStatus statusEnum;
    switch (json['status'] as String?) {
      case 'pending':
        statusEnum = ShipmentStatus.pending;
      case 'proposed':
        statusEnum = ShipmentStatus.proposed;
      case 'booked':
        statusEnum = ShipmentStatus.booked;
      case 'in_transit':
        statusEnum = ShipmentStatus.in_transit;
      case 'delivered':
        statusEnum = ShipmentStatus.delivered;
      case 'cancelled':
        statusEnum = ShipmentStatus.cancelled;
      default:
        statusEnum = ShipmentStatus.pending;
    }

    return ShipmentModel(
      id: json['id'] as String,
      shipperId: json['shipper_id'] as String,
      pickupLocation: normalizeLocationLabel(json['pickup_location'] as String),
      pickupLatitude: parseDoubleRequired(
        json['pickup_latitude'],
        'pickup_latitude',
      ),
      pickupLongitude: parseDoubleRequired(
        json['pickup_longitude'],
        'pickup_longitude',
      ),
      destination: normalizeLocationLabel(json['destination'] as String),
      destinationLatitude: parseDoubleRequired(
        json['destination_latitude'],
        'destination_latitude',
      ),
      destinationLongitude: parseDoubleRequired(
        json['destination_longitude'],
        'destination_longitude',
      ),
      goodsType: json['goods_type'] as String,
      quantityKg: parseDoubleRequired(json['quantity_kg'], 'quantity_kg'),
      isPerishable: json['is_perishable'] as bool?,
      urgency: json['urgency'] as String?,
      pickupTime: json['pickup_time'] as String,
      deliveryDeadline: json['delivery_deadline'] as String,
      vehiclePreference: json['vehicle_preference'] as String?,
      additionalNotes: json['additional_notes'] as String?,
      status: json['status'] as String?,
      createdAt: json['created_at'] as String?,
      updatedAt: json['updated_at'] as String?,
      statusEnum: statusEnum,
    );
  }
}

/// Enum for shipment statuses matching the backend
enum ShipmentStatus {
  pending,
  proposed,
  booked,
  // ignore: constant_identifier_names
  in_transit,
  delivered,
  cancelled,
  // Legacy aliases used by older provider code
  waiting,
  matched;

  /// True when the shipment is visible to porters and can be accepted.
  bool get isOpenForPorter =>
      this == ShipmentStatus.pending || this == ShipmentStatus.proposed;

  /// True when the shipment has an active carrier assignment.
  bool get isActive =>
      this == ShipmentStatus.in_transit || this == ShipmentStatus.booked;
}

// ---------------------------------------------------------------------------
// API model: Vehicle
// ---------------------------------------------------------------------------

/// Vehicle model matching backend response
class ApiVehicleModel {
  final String id;
  final String transporterId;
  final String? vehicleName;
  final String vehicleType;
  final double capacityKg;
  final double? capacityM3;
  final String? fuelType;
  final String? dimensions;
  final String? status;
  final String? currentLocationName;
  final double? currentLatitude;
  final double? currentLongitude;
  final String? routeDestinationName;
  final double? routeDestinationLatitude;
  final double? routeDestinationLongitude;
  final String? availableFrom;
  final String? availableUntil;
  final double? maxTripDurationHours;
  final String? returnAvailableFrom;
  final dynamic cargoRestrictions;
  final String? createdAt;
  final String? updatedAt;

  ApiVehicleModel({
    required this.id,
    required this.transporterId,
    this.vehicleName,
    required this.vehicleType,
    required this.capacityKg,
    this.capacityM3,
    this.fuelType,
    this.dimensions,
    this.status,
    this.currentLocationName,
    this.currentLatitude,
    this.currentLongitude,
    this.routeDestinationName,
    this.routeDestinationLatitude,
    this.routeDestinationLongitude,
    this.availableFrom,
    this.availableUntil,
    this.maxTripDurationHours,
    this.returnAvailableFrom,
    this.cargoRestrictions,
    this.createdAt,
    this.updatedAt,
  });

  factory ApiVehicleModel.fromJson(Map<String, dynamic> json) {
    return ApiVehicleModel(
      id: json['id'] as String,
      transporterId: json['transporter_id'] as String,
      vehicleName: json['vehicle_name'] as String?,
      vehicleType: json['vehicle_type'] as String,
      capacityKg: parseDoubleRequired(json['capacity_kg'], 'capacity_kg'),
      capacityM3: parseDouble(json['capacity_m3'], 'capacity_m3'),
      fuelType: json['fuel_type'] as String?,
      dimensions: json['dimensions'] as String?,
      status: json['status'] as String?,
      currentLocationName: json['current_location_name'] as String?,
      currentLatitude: parseDouble(
        json['current_latitude'],
        'current_latitude',
      ),
      currentLongitude: parseDouble(
        json['current_longitude'],
        'current_longitude',
      ),
      routeDestinationName: json['route_destination_name'] as String?,
      routeDestinationLatitude: parseDouble(
        json['route_destination_latitude'],
        'route_destination_latitude',
      ),
      routeDestinationLongitude: parseDouble(
        json['route_destination_longitude'],
        'route_destination_longitude',
      ),
      availableFrom: json['available_from'] as String?,
      availableUntil: json['available_until'] as String?,
      maxTripDurationHours: parseDouble(
        json['max_trip_duration_hours'],
        'max_trip_duration_hours',
      ),
      returnAvailableFrom: json['return_available_from'] as String?,
      cargoRestrictions: json['cargo_restrictions'],
      createdAt: json['created_at'] as String?,
      updatedAt: json['updated_at'] as String?,
    );
  }
}

// ---------------------------------------------------------------------------
// API model: Trip
// ---------------------------------------------------------------------------

/// Trip model matching backend response
class TripModel {
  final String id;
  final String vehicleId;
  final String? optimizationRunId;
  final String status;
  final String? description;
  final double? distanceKm;
  final double? estimatedDurationHours;
  final double? estimatedTotalCost;
  final double? actualTotalCost;
  final double? totalCargoKg;
  final String? proposedAt;
  final String? acceptedAt;
  final String? startedAt;
  final String? completedAt;
  final String? createdAt;
  final String? updatedAt;
  final List<Map<String, dynamic>> stops;
  final List<Map<String, dynamic>> orders;
  final Map<String, dynamic>? vehicle;

  TripModel({
    required this.id,
    required this.vehicleId,
    this.optimizationRunId,
    required this.status,
    this.description,
    this.distanceKm,
    this.estimatedDurationHours,
    this.estimatedTotalCost,
    this.actualTotalCost,
    this.totalCargoKg,
    this.proposedAt,
    this.acceptedAt,
    this.startedAt,
    this.completedAt,
    this.createdAt,
    this.updatedAt,
    this.stops = const <Map<String, dynamic>>[],
    this.orders = const <Map<String, dynamic>>[],
    this.vehicle,
  });

  factory TripModel.fromJson(Map<String, dynamic> json) {
    return TripModel(
      id: json['id'] as String,
      vehicleId: json['vehicle_id'] as String,
      optimizationRunId: json['optimization_run_id'] as String?,
      status: json['status'] as String? ?? 'proposed',
      description: json['description'] as String?,
      distanceKm: parseDouble(
        json['total_distance_km'] ?? json['distance_km'],
        'total_distance_km',
      ),
      estimatedDurationHours: parseDouble(
        json['estimated_duration_hours'],
        'estimated_duration_hours',
      ),
      estimatedTotalCost: parseDouble(
        json['estimated_total_cost'],
        'estimated_total_cost',
      ),
      actualTotalCost: parseDouble(
        json['actual_total_cost'],
        'actual_total_cost',
      ),
      totalCargoKg: parseDouble(json['total_cargo_kg'], 'total_cargo_kg'),
      proposedAt: json['proposed_at'] as String?,
      acceptedAt: json['accepted_at'] as String?,
      startedAt: json['started_at'] as String?,
      completedAt: json['completed_at'] as String?,
      createdAt: json['created_at'] as String?,
      updatedAt: json['updated_at'] as String?,
      stops: (json['trip_stops'] as List<dynamic>? ?? const <dynamic>[])
          .cast<Map<String, dynamic>>(),
      orders: (json['trip_orders'] as List<dynamic>? ?? const <dynamic>[])
          .cast<Map<String, dynamic>>(),
      vehicle: json['vehicle'] as Map<String, dynamic>?,
    );
  }

  TripModel accepted(String? acceptedAt) => TripModel(
    id: id,
    vehicleId: vehicleId,
    optimizationRunId: optimizationRunId,
    status: 'accepted',
    description: description,
    distanceKm: distanceKm,
    estimatedDurationHours: estimatedDurationHours,
    estimatedTotalCost: estimatedTotalCost,
    actualTotalCost: actualTotalCost,
    totalCargoKg: totalCargoKg,
    proposedAt: proposedAt,
    acceptedAt: acceptedAt,
    startedAt: startedAt,
    completedAt: completedAt,
    createdAt: createdAt,
    updatedAt: updatedAt,
    stops: stops,
    orders: [
      for (final order in orders)
        if (order['assignment_status'] == 'proposed')
          {...order, 'assignment_status': 'accepted'}
        else
          order,
    ],
    vehicle: vehicle,
  );

  /// Convenience: earnings from cost fields
  double get expectedEarnings => estimatedTotalCost ?? 0;
}

// ---------------------------------------------------------------------------
// API model: PorterProfile
// ---------------------------------------------------------------------------

/// Porter profile model matching backend profile response
class PorterApiProfile {
  final String id;
  final String name;
  final String businessName;
  final String phone;
  final String? registrationNumber;
  final String vehicleType;
  final double capacityKg;
  final double? capacityM3;
  final String? fuelType;
  final String? dimensions;
  final String? locationName;
  final double? latitude;
  final double? longitude;
  final bool isAvailable;
  final bool isOnline;
  final DateTime? lastSeen;
  final DateTime? joinedAt;
  final double? todayEarnings;
  final int completedTrips;

  PorterApiProfile({
    required this.id,
    required this.name,
    required this.businessName,
    required this.phone,
    this.registrationNumber,
    required this.vehicleType,
    required this.capacityKg,
    this.capacityM3,
    this.fuelType,
    this.dimensions,
    this.locationName,
    this.latitude,
    this.longitude,
    this.isAvailable = true,
    this.isOnline = false,
    this.lastSeen,
    this.joinedAt,
    this.todayEarnings,
    this.completedTrips = 0,
  });

  factory PorterApiProfile.fromJson(Map<String, dynamic> json) {
    return PorterApiProfile(
      id: json['id'] as String,
      name: json['name'] as String? ?? '',
      businessName: json['business_name'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      registrationNumber: json['registration_number'] as String?,
      vehicleType: json['vehicle_type'] as String? ?? 'truck',
      capacityKg: parseDouble(json['capacity_kg'], 'capacity_kg') ?? 0,
      capacityM3: parseDouble(json['capacity_m3'], 'capacity_m3'),
      fuelType: json['fuel_type'] as String?,
      dimensions: json['dimensions'] as String?,
      locationName: json['location_name'] as String?,
      latitude: parseDouble(json['latitude'], 'latitude'),
      longitude: parseDouble(json['longitude'], 'longitude'),
      isAvailable: json['is_available'] as bool? ?? true,
      isOnline: json['is_online'] as bool? ?? false,
      lastSeen: parseDateTime(json['last_seen'], 'last_seen'),
      joinedAt: parseDateTime(json['joined_at'], 'joined_at'),
      todayEarnings: parseDouble(json['today_earnings'], 'today_earnings'),
      completedTrips: parseInteger(
        json['completed_trips'] ?? 0,
        'completed_trips',
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Legacy / UI-layer enums (kept for compatibility with old provider code)
// ---------------------------------------------------------------------------

/// Enum for request statuses matching the frontend UI states.
/// Maintained as a single source of truth; imported by FreightRequest model.
enum RequestStatus {
  waiting,
  pooling,
  matched,
  inTransit,
  delivered,
  cancelled;

  String get label => switch (this) {
    RequestStatus.waiting => 'Waiting',
    RequestStatus.pooling => 'Pooling',
    RequestStatus.matched => 'Matched',
    RequestStatus.inTransit => 'In transit',
    RequestStatus.delivered => 'Delivered',
    RequestStatus.cancelled => 'Cancelled',
  };

  bool get isActive =>
      this == RequestStatus.waiting ||
      this == RequestStatus.pooling ||
      this == RequestStatus.matched ||
      this == RequestStatus.inTransit;
}
