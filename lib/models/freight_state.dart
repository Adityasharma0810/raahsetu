import 'app_location.dart';
import 'freight_request_model.dart';
import 'journey_plan.dart';
import 'notification_model.dart';
import 'porter_model.dart';
import 'trip_model.dart';
import 'user_model.dart';
import 'vehicle_model.dart';

class FreightState {
  const FreightState({
    this.shippers = const <UserModel>[],
    required this.shipments,
    this.transporters = const <UserModel>[],
    required this.vehicles,
    this.trips = const <TripModel>[],
    this.notifications = const <AppNotification>[],
    this.journeyPlan = const JourneyPlan(),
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
  final List<VehicleModel> vehicles;
  /// All trips (filtered by role later)
  final List<TripModel> trips;
  /// App notifications
  final List<AppNotification> notifications;
  /// Journey plan for the active trip
  final JourneyPlan journeyPlan;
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

  /// Get trips assigned to the current porter/transporter
  List<TripModel> get myTrips {
    if (currentPorterId != null) {
      return trips
          .where((TripModel t) => t.porterId == currentPorterId)
          .toList();
    }
    return trips;
  }

  /// Get available loads for the current porter
  List<ShipmentModel> get availableLoads {
    if (currentPorterId == null) return shipments;
    return shipments
        .where((ShipmentModel s) =>
            s.status == ShipmentStatus.proposed ||
            s.status == ShipmentStatus.waiting)
        .toList();
  }

  /// Get pending notifications for a role
  List<AppNotification> notificationsFor(UserRole role) {
    return notifications
        .where((AppNotification n) => n.role == role)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  int get unreadCount =>
      notifications.where((n) => !n.isRead).length;

  /// Find a user by ID (shipper or transporter)
  UserModel? userById(String id) {
    return shippers.firstWhere((u) => u.id == id, orElse: () => null) ||
        transporters.firstWhere((u) => u.id == id, orElse: () => null);
  }

  /// Find a shipment by ID
  ShipmentModel? shipmentById(String id) {
    return shipments.firstWhere((s) => s.id == id, orElse: () => null);
  }

  /// Find a trip by ID
  TripModel? tripById(String id) {
    return trips.firstWhere((t) => t.id == id, orElse: () => null);
  }

  FreightState copyWith({
    List<UserModel>? shippers,
    List<ShipmentModel>? shipments,
    List<UserModel>? transporters,
    List<VehicleModel>? vehicles,
    List<TripModel>? trips,
    List<AppNotification>? notifications,
    JourneyPlan? journeyPlan,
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
      journeyPlan: journeyPlan ?? this.journeyPlan,
      currentRequesterId: currentRequesterId ?? this.currentRequesterId,
      currentPorterId: currentPorterId ?? this.currentPorterId,
      language: language ?? this.language,
      optimisedTripId: optimisedTripId ?? this.optimisedTripId,
    );
  }
}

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
    ShipmentStatus statusEnum;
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
      pickupLocation: json['pickup_location'] as String,
      pickupLatitude: (json['pickup_latitude'] as num).toDouble(),
      pickupLongitude: (json['pickup_longitude'] as num).toDouble(),
      destination: json['destination'] as String,
      destinationLatitude: (json['destination_latitude'] as num).toDouble(),
      destinationLongitude: (json['destination_longitude'] as num).toDouble(),
      goodsType: json['goods_type'] as String,
      quantityKg: (json['quantity_kg'] as num).toDouble(),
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
  in_transit,
  delivered,
  cancelled;

  String get name => describeEnum(this);
}

/// Porter model matching backend response
class PorterModel {
  final String id;
  final String name;
  final String businessName;
  final String phone;
  final String? registrationNumber;
  final VehicleType vehicleType;
  final double capacityKg;
  final double capacityM3;
  final String fuelType;
  final String dimensions;
  final String? locationName;
  final double? latitude;
  final double? longitude;
  final bool isAvailable;
  final bool isOnline;
  final DateTime? lastSeen;
  final DateTime? joinedAt;

  PorterModel({
    required this.id,
    required this.name,
    required this.businessName,
    required this.phone,
    this.registrationNumber,
    required this.vehicleType,
    required this.capacityKg,
    required this.capacityM3,
    required this.fuelType,
    required this.dimensions,
    this.locationName,
    this.latitude,
    this.longitude,
    this.isAvailable = true,
    this.isOnline = false,
    this.lastSeen,
    required this.joinedAt,
  });

  factory PorterModel.fromJson(Map<String, dynamic> json) {
    return PorterModel(
      id: json['id'] as String,
      name: json['name'] as String,
      businessName: json['businessName'] as String,
      phone: json['phone'] as String,
      registrationNumber: json['registration_number'] as String?,
      vehicleType: _parseVehicleType(json['vehicle_type'] as String?),
      capacityKg: (json['capacity_kg'] as num).toDouble(),
      capacityM3: (json['capacity_m3'] as num).toDouble(),
      fuelType: json['fuel_type'] as String,
      dimensions: json['dimensions'] as String,
      locationName: json['location_name'] as String?,
      latitude: json['latitude'] != null ? (json['latitude'] as num).toDouble() : null,
      longitude: json['longitude'] != null ? (json['longitude'] as num).toDouble() : null,
      isAvailable: json['is_available'] as bool? ?? true,
      isOnline: json['is_online'] as bool? ?? false,
      lastSeen: json['last_seen'] != null
          ? DateTime.parse(json['last_seen'] as String)
          : null,
      joinedAt: json['joined_at'] != null
          ? DateTime.parse(json['joined_at'] as String)
          : null,
    );
  }

  static VehicleType _parseVehicleType(String? type) {
    switch (type) {
      case 'truck':
        return VehicleType.truck;
      case 'van':
        return VehicleType.van;
      case 'bike':
        return VehicleType.bike;
      case 'auto':
        return VehicleType.auto;
      default:
        return VehicleType.truck;
    }
  }
}

/// Vehicle model matching backend response
class VehicleModel {
  final String id;
  final String transporterId;
  final String? vehicleName;
  final String vehicleType;
  final double capacityKg;
  final String? status;
  final String? currentLocationName;
  final double? currentLatitude;
  final double? currentLongitude;
  final String? availableFrom;
  final String? availableUntil;
  final double? maxTripDurationHours;
  final String? returnAvailableFrom;
  final dynamic cargoRestrictions;
  final String? createdAt;
  final String? updatedAt;

  VehicleModel({
    required this.id,
    required this.transporterId,
    this.vehicleName,
    required this.vehicleType,
    required this.capacityKg,
    this.status,
    this.currentLocationName,
    this.currentLatitude,
    this.currentLongitude,
    this.availableFrom,
    this.availableUntil,
    this.maxTripDurationHours,
    this.returnAvailableFrom,
    this.cargoRestrictions,
    this.createdAt,
    this.updatedAt,
  });

  factory VehicleModel.fromJson(Map<String, dynamic> json) {
    return VehicleModel(
      id: json['id'] as String,
      transporterId: json['transporter_id'] as String,
      vehicleName: json['vehicle_name'] as String?,
      vehicleType: json['vehicle_type'] as String,
      capacityKg: (json['capacity_kg'] as num).toDouble(),
      status: json['status'] as String?,
      currentLocationName: json['current_location_name'] as String?,
      currentLatitude: json['current_latitude'] != null ? (json['current_latitude'] as num).toDouble() : null,
      currentLongitude: json['current_longitude'] != null ? (json['current_longitude'] as num).toDouble() : null,
      availableFrom: json['available_from'] as String?,
      availableUntil: json['available_until'] as String?,
      maxTripDurationHours: json['max_trip_duration_hours'] != null ? (json['max_trip_duration_hours'] as num).toDouble() : null,
      returnAvailableFrom: json['return_available_from'] as String?,
      cargoRestrictions: json['cargo_restrictions'],
      createdAt: json['created_at'] as String?,
      updatedAt: json['updated_at'] as String?,
    );
  }
}

/// Trip model matching backend response
class TripModel {
  final String id;
  final String porterId;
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

  TripModel({
    required this.id,
    required this.porterId,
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
  });

  factory TripModel.fromJson(Map<String, dynamic> json) {
    return TripModel(
      id: json['id'] as String,
      porterId: json['porter_id'] as String,
      optimizationRunId: json['optimization_run_id'] as String?,
      status: json['status'] as String,
      description: json['description'] as String?,
      distanceKm: json['distance_km'] != null ? (json['distance_km'] as num).toDouble() : null,
      estimatedDurationHours: json['estimated_duration_hours'] != null ? (json['estimated_duration_hours'] as num).toDouble() : null,
      estimatedTotalCost: json['estimated_total_cost'] != null ? (json['estimated_total_cost'] as num).toDouble() : null,
      actualTotalCost: json['actual_total_cost'] != null ? (json['actual_total_cost'] as num).toDouble() : null,
      totalCargoKg: json['total_cargo_kg'] != null ? (json['total_cargo_kg'] as num).toDouble() : null,
      proposedAt: json['proposed_at'] as String?,
      acceptedAt: json['accepted_at'] as String?,
      startedAt: json['started_at'] as String?,
      completedAt: json['completed_at'] as String?,
      createdAt: json['created_at'] as String?,
      updatedAt: json['updated_at'] as String?,
    );
  }
}

/// Journey plan model
class JourneyPlan {
  final String id;
  final String from;
  final String to;
  final double distanceKm;
  final double estimatedDurationHours;
  final double? bookedWeightKg;
  final double? capacityKg;
  final String? status;

  JourneyPlan({
    required this.id,
    required this.from,
    required this.to,
    this.distanceKm = 0,
    this.estimatedDurationHours = 0,
    this.bookedWeightKg,
    required this.capacityKg,
    this.status,
  });

  factory JourneyPlan.fromJson(Map<String, dynamic> json) {
    return JourneyPlan(
      id: json['id'] as String,
      from: json['from'] as String,
      to: json['to'] as String,
      distanceKm: json['distance_km'] != null ? (json['distance_km'] as num).toDouble() : 0,
      estimatedDurationHours: json['estimated_duration_hours'] != null ? (json['estimated_duration_hours'] as num).toDouble() : 0,
      bookedWeightKg: json['booked_weight_kg'] as double?,
      capacityKg: json['capacity_kg'] as double?,
      status: json['status'] as String?,
    );
  }
}

/// Enum for user roles
enum UserRole {
  requester,
  porter;

  String get name => describeEnum(this);
}

/// Enum for request statuses matching the frontend UI states.
/// Maintained as a single source of truth; imported byFreightRequest model.
enum RequestStatus {
  waiting,
  pooling,
  matched,
  inTransit,
  delivered,
  cancelled;

  bool get isActive =>
      this == RequestStatus.waiting ||
      this == RequestStatus.pooling ||
      this == RequestStatus.matched ||
      this == RequestStatus.inTransit;
}