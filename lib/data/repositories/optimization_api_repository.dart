import 'dart:convert';

import '../../core/api/api_client.dart';
import '../../core/json_parsing.dart';
import '../../models/app_location.dart';

/// DTOs and repository for the Phase 9 optimization API
/// (`/api/optimization/*`). Pure transport layer: no optimization logic
/// lives in the app.

class OptimizationRunResult {
  const OptimizationRunResult({
    required this.id,
    required this.algorithmName,
    required this.status,
    required this.tripsCreated,
    required this.shipmentsAssigned,
    required this.shipmentsUnassigned,
    required this.unassignedReasons,
    this.algorithmVersion,
    this.objectiveScore,
    this.executionTimeMs,
    this.errorMessage,
  });

  final String id;
  final String algorithmName;
  final String? algorithmVersion;
  final String status;
  final int tripsCreated;
  final int shipmentsAssigned;
  final int shipmentsUnassigned;
  final Map<String, String> unassignedReasons;
  final double? objectiveScore;
  final int? executionTimeMs;
  final String? errorMessage;

  factory OptimizationRunResult.fromJson(Map<String, dynamic> json) {
    return OptimizationRunResult(
      id: json['id'] as String,
      algorithmName: json['algorithm_name'] as String? ?? '',
      algorithmVersion: json['algorithm_version'] as String?,
      status: json['status'] as String? ?? 'unknown',
      tripsCreated: parseInteger(json['trips_created'] ?? 0, 'trips_created'),
      shipmentsAssigned: parseInteger(
        json['shipments_assigned'] ?? 0,
        'shipments_assigned',
      ),
      shipmentsUnassigned: parseInteger(
        json['shipments_unassigned'] ?? 0,
        'shipments_unassigned',
      ),
      unassignedReasons: ((json['unassigned_reasons'] as Map?) ?? const {}).map(
        (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
      ),
      objectiveScore: json['objective_score'] == null
          ? null
          : parseDouble(json['objective_score'], 'objective_score'),
      executionTimeMs: json['execution_time_ms'] == null
          ? null
          : parseInteger(json['execution_time_ms'], 'execution_time_ms'),
      errorMessage: json['error_message'] as String?,
    );
  }
}

class ProposalStop {
  const ProposalStop({
    required this.shipmentId,
    required this.stopType,
    required this.stopSequence,
    required this.locationName,
    required this.latitude,
    required this.longitude,
    this.plannedArrival,
  });

  final String shipmentId;
  final String stopType;
  final int stopSequence;
  final String locationName;
  final double latitude;
  final double longitude;
  final String? plannedArrival;

  factory ProposalStop.fromJson(Map<String, dynamic> json) {
    return ProposalStop(
      shipmentId: json['shipment_id'] as String,
      stopType: json['stop_type'] as String? ?? 'pickup',
      stopSequence: parseInteger(json['stop_sequence'] ?? 0, 'stop_sequence'),
      locationName: normalizeLocationLabel(
        json['location_name'] as String? ?? '',
      ),
      latitude: parseDouble(json['latitude'], 'latitude') ?? 0,
      longitude: parseDouble(json['longitude'], 'longitude') ?? 0,
      plannedArrival: json['planned_arrival'] as String?,
    );
  }
}

class ProposalAllocation {
  const ProposalAllocation({
    required this.shipmentId,
    this.estimatedAmount,
    this.finalAmount,
    this.allocationMethod,
  });

  final String shipmentId;
  final double? estimatedAmount;
  final double? finalAmount;
  final String? allocationMethod;

  factory ProposalAllocation.fromJson(Map<String, dynamic> json) {
    return ProposalAllocation(
      shipmentId: json['shipment_id'] as String,
      estimatedAmount: json['estimated_amount'] == null
          ? null
          : parseDouble(json['estimated_amount'], 'estimated_amount'),
      finalAmount: json['final_amount'] == null
          ? null
          : parseDouble(json['final_amount'], 'final_amount'),
      allocationMethod: json['allocation_method'] as String?,
    );
  }
}

class ProposalShipment {
  const ProposalShipment({
    required this.shipmentId,
    required this.goodsType,
    required this.quantityKg,
    required this.pickupLocation,
    required this.destination,
    this.isReturnLeg = false,
  });

  final String shipmentId;
  final String goodsType;
  final double quantityKg;
  final String pickupLocation;
  final String destination;
  final bool isReturnLeg;

  factory ProposalShipment.fromJson(Map<String, dynamic> json) {
    return ProposalShipment(
      shipmentId: json['shipment_id'] as String,
      goodsType: json['goods_type'] as String,
      quantityKg: parseDoubleRequired(json['quantity_kg'], 'quantity_kg'),
      pickupLocation: normalizeLocationLabel(json['pickup_location'] as String),
      destination: normalizeLocationLabel(json['destination'] as String),
      isReturnLeg: json['is_return_leg'] as bool? ?? false,
    );
  }
}

class TripProposalDetail {
  const TripProposalDetail({
    required this.tripId,
    required this.vehicleId,
    required this.status,
    required this.shipmentIds,
    required this.shipments,
    required this.stops,
    required this.allocations,
    required this.requiresAcceptance,
    this.optimizationRunId,
    this.totalDistanceKm,
    this.estimatedDurationHours,
    this.estimatedTotalCost,
    this.totalCargoKg,
    this.routeOrigin,
    this.routeDestination,
  });

  final String tripId;
  final String vehicleId;
  final String status;
  final List<String> shipmentIds;
  final List<ProposalShipment> shipments;
  final List<ProposalStop> stops;
  final List<ProposalAllocation> allocations;
  final bool requiresAcceptance;
  final String? optimizationRunId;
  final double? totalDistanceKm;
  final double? estimatedDurationHours;
  final double? estimatedTotalCost;
  final double? totalCargoKg;
  final AppLocation? routeOrigin;
  final AppLocation? routeDestination;

  factory TripProposalDetail.fromJson(Map<String, dynamic> json) {
    return TripProposalDetail(
      tripId: json['trip_id'] as String,
      vehicleId: json['vehicle_id'] as String,
      status: json['status'] as String? ?? 'proposed',
      shipmentIds: (json['shipment_ids'] as List<dynamic>? ?? const <dynamic>[])
          .map((e) => e.toString())
          .toList(),
      shipments: ((json['shipments'] as List<dynamic>?) ?? const <dynamic>[])
          .map(
            (e) =>
                ProposalShipment.fromJson((e as Map).cast<String, dynamic>()),
          )
          .toList(),
      stops: ((json['stops'] as List<dynamic>?) ?? const <dynamic>[])
          .map((e) => ProposalStop.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
      allocations:
          ((json['allocations'] as List<dynamic>?) ?? const <dynamic>[])
              .map(
                (e) => ProposalAllocation.fromJson(
                  (e as Map).cast<String, dynamic>(),
                ),
              )
              .toList(),
      requiresAcceptance: json['requires_acceptance'] as bool? ?? true,
      optimizationRunId: json['optimization_run_id'] as String?,
      totalDistanceKm: json['total_distance_km'] == null
          ? null
          : parseDouble(json['total_distance_km'], 'total_distance_km'),
      estimatedDurationHours: json['estimated_duration_hours'] == null
          ? null
          : parseDouble(
              json['estimated_duration_hours'],
              'estimated_duration_hours',
            ),
      estimatedTotalCost: json['estimated_total_cost'] == null
          ? null
          : parseDouble(json['estimated_total_cost'], 'estimated_total_cost'),
      totalCargoKg: json['total_cargo_kg'] == null
          ? null
          : parseDouble(json['total_cargo_kg'], 'total_cargo_kg'),
      routeOrigin: _proposalRouteEndpoint(json['route_origin']),
      routeDestination: _proposalRouteEndpoint(json['route_destination']),
    );
  }
}

AppLocation? _proposalRouteEndpoint(Object? value) {
  if (value is! Map) return null;
  final Map<String, dynamic> json = value.cast<String, dynamic>();
  return AppLocation.fromCoordinates(
    name: json['name'] as String? ?? 'Route',
    lat: parseDoubleRequired(json['latitude'], 'latitude'),
    lng: parseDoubleRequired(json['longitude'], 'longitude'),
  );
}

class ReturnLoadProposal {
  const ReturnLoadProposal({
    required this.proposalId,
    required this.vehicleId,
    required this.shipmentId,
    required this.corridorDeviationKm,
    required this.additionalDistanceKm,
    required this.additionalDurationHours,
    required this.capacityUtilizationAfter,
    required this.estimatedRevenue,
    required this.score,
    this.tripId,
    this.status = 'proposed',
    this.requiresTransporterAcceptance = true,
  });

  final String proposalId;
  final String vehicleId;
  final String? tripId;
  final String shipmentId;
  final String status;
  final bool requiresTransporterAcceptance;
  final double corridorDeviationKm;
  final double additionalDistanceKm;
  final double additionalDurationHours;
  final double capacityUtilizationAfter;
  final double estimatedRevenue;
  final double score;

  factory ReturnLoadProposal.fromJson(Map<String, dynamic> json) {
    return ReturnLoadProposal(
      proposalId: json['proposal_id'] as String,
      vehicleId: json['vehicle_id'] as String,
      tripId: json['trip_id'] as String?,
      shipmentId: json['shipment_id'] as String,
      status: json['status'] as String? ?? 'proposed',
      requiresTransporterAcceptance:
          json['requires_transporter_acceptance'] as bool? ?? true,
      corridorDeviationKm:
          parseDouble(json['corridor_deviation_km'], 'corridor_deviation_km') ??
          0,
      additionalDistanceKm:
          parseDouble(
            json['additional_distance_km'],
            'additional_distance_km',
          ) ??
          0,
      additionalDurationHours:
          parseDouble(
            json['additional_duration_hours'],
            'additional_duration_hours',
          ) ??
          0,
      capacityUtilizationAfter:
          parseDouble(
            json['capacity_utilization_after'],
            'capacity_utilization_after',
          ) ??
          0,
      estimatedRevenue:
          parseDouble(json['estimated_revenue'], 'estimated_revenue') ?? 0,
      score: parseDouble(json['score'], 'score') ?? 0,
    );
  }
}

class ReturnJourneyStop {
  const ReturnJourneyStop({
    required this.shipmentId,
    required this.stopType,
    required this.sequence,
    required this.location,
    this.plannedArrival,
  });

  final String shipmentId;
  final String stopType;
  final int sequence;
  final AppLocation location;
  final DateTime? plannedArrival;

  factory ReturnJourneyStop.fromJson(Map<String, dynamic> json) {
    return ReturnJourneyStop(
      shipmentId: json['shipment_id'] as String,
      stopType: json['stop_type'] as String,
      sequence: parseInteger(json['stop_sequence'] ?? 0, 'stop_sequence'),
      location: AppLocation.fromCoordinates(
        name: normalizeLocationLabel(json['location_name'] as String? ?? ''),
        lat: parseDoubleRequired(json['latitude'], 'latitude'),
        lng: parseDoubleRequired(json['longitude'], 'longitude'),
      ),
      plannedArrival: parseDateTime(json['planned_arrival'], 'planned_arrival'),
    );
  }
}

class ReturnJourneyProposal {
  const ReturnJourneyProposal({
    required this.tripId,
    required this.vehicleId,
    required this.status,
    required this.requiresAcceptance,
    required this.shipmentIds,
    required this.shipments,
    required this.stops,
    this.origin,
    this.destination,
    this.estimatedDistanceKm,
    this.estimatedDurationHours,
    this.estimatedRevenue,
    this.estimatedOperatingCost,
    this.estimatedProfit,
  });

  final String tripId;
  final String vehicleId;
  final String status;
  final bool requiresAcceptance;
  final List<String> shipmentIds;
  final List<ProposalShipment> shipments;
  final List<ReturnJourneyStop> stops;
  final AppLocation? origin;
  final AppLocation? destination;
  final double? estimatedDistanceKm;
  final double? estimatedDurationHours;
  final double? estimatedRevenue;
  final double? estimatedOperatingCost;
  final double? estimatedProfit;

  factory ReturnJourneyProposal.fromJson(Map<String, dynamic> json) {
    AppLocation? locationFromJson(Object? raw) {
      if (raw is! Map) return null;
      final Map<String, dynamic> location = raw.cast<String, dynamic>();
      return AppLocation.fromCoordinates(
        name: normalizeLocationLabel(location['name'] as String? ?? ''),
        lat: parseDoubleRequired(location['latitude'], 'latitude'),
        lng: parseDoubleRequired(location['longitude'], 'longitude'),
      );
    }

    return ReturnJourneyProposal(
      tripId: json['trip_id'] as String,
      vehicleId: json['vehicle_id'] as String,
      status: json['status'] as String? ?? 'proposed',
      requiresAcceptance:
          json['requires_transporter_acceptance'] as bool? ?? false,
      shipmentIds: (json['shipment_ids'] as List<dynamic>? ?? const <dynamic>[])
          .map((Object? id) => id.toString())
          .toList(),
      shipments: (json['shipments'] as List<dynamic>? ?? const <dynamic>[])
          .map(
            (Object? item) => ProposalShipment.fromJson(
              (item as Map).cast<String, dynamic>(),
            ),
          )
          .toList(),
      stops: (json['stops'] as List<dynamic>? ?? const <dynamic>[])
          .map(
            (Object? item) => ReturnJourneyStop.fromJson(
              (item as Map).cast<String, dynamic>(),
            ),
          )
          .toList(),
      origin: locationFromJson(json['origin']),
      destination: locationFromJson(json['destination']),
      estimatedDistanceKm: parseDouble(
        json['estimated_distance_km'],
        'estimated_distance_km',
      ),
      estimatedDurationHours: parseDouble(
        json['estimated_duration_hours'],
        'estimated_duration_hours',
      ),
      estimatedRevenue: parseDouble(
        json['estimated_revenue'],
        'estimated_revenue',
      ),
      estimatedOperatingCost: parseDouble(
        json['estimated_operating_cost'],
        'estimated_operating_cost',
      ),
      estimatedProfit: parseDouble(
        json['estimated_profit'],
        'estimated_profit',
      ),
    );
  }
}

class ReoptimizeResult {
  const ReoptimizeResult({
    required this.status,
    required this.affectedTrips,
    required this.protectedTrips,
    required this.removedShipments,
    required this.revisedTripIds,
    required this.unassignedReasons,
    required this.qisaUsed,
    required this.manualConflicts,
  });

  final String status;
  final List<String> affectedTrips;
  final List<String> protectedTrips;
  final List<String> removedShipments;
  final List<String> revisedTripIds;
  final Map<String, String> unassignedReasons;
  final bool qisaUsed;
  final List<Map<String, String>> manualConflicts;

  factory ReoptimizeResult.fromJson(Map<String, dynamic> json) {
    final conflicts =
        ((json['manual_conflicts'] as List<dynamic>?) ?? const <dynamic>[])
            .map(
              (e) => ((e as Map).cast<String, dynamic>()).map(
                (key, value) => MapEntry(key, value?.toString() ?? ''),
              ),
            )
            .toList();
    return ReoptimizeResult(
      status: json['status'] as String? ?? 'unknown',
      affectedTrips:
          (json['affected_trips'] as List<dynamic>? ?? const <dynamic>[])
              .map((e) => e.toString())
              .toList(),
      protectedTrips:
          (json['protected_trips'] as List<dynamic>? ?? const <dynamic>[])
              .map((e) => e.toString())
              .toList(),
      removedShipments:
          (json['removed_shipments'] as List<dynamic>? ?? const <dynamic>[])
              .map((e) => e.toString())
              .toList(),
      revisedTripIds:
          (json['revised_trip_ids'] as List<dynamic>? ?? const <dynamic>[])
              .map((e) => e.toString())
              .toList(),
      unassignedReasons: ((json['unassigned_reasons'] as Map?) ?? const {}).map(
        (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
      ),
      qisaUsed: json['qisa_used'] as bool? ?? false,
      manualConflicts: conflicts,
    );
  }
}

class OptimizationApiRepository {
  OptimizationApiRepository({required this.apiClient});

  final ApiClient apiClient;

  Map<String, dynamic> _decode(String body) =>
      jsonDecode(body) as Map<String, dynamic>;

  /// POST /api/optimization/runs — triggers QISA on the server.
  Future<OptimizationRunResult> runOptimization({
    int? seed,
    List<String>? vehicleIds,
  }) async {
    final res = await apiClient.post(
      '/api/optimization/runs',
      body: <String, dynamic>{'seed': ?seed, 'vehicle_ids': ?vehicleIds},
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return OptimizationRunResult.fromJson(_decode(res.body));
    }
    throw Exception(
      'Failed to run optimization: ${res.statusCode} ${res.body}',
    );
  }

  /// GET /api/optimization/proposals/{id} — proposal detail with stops and
  /// per-shipment cost allocations.
  Future<TripProposalDetail> getProposalDetail(String tripId) async {
    final res = await apiClient.get('/api/optimization/proposals/$tripId');
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return TripProposalDetail.fromJson(_decode(res.body));
    }
    throw Exception(
      'Failed to load proposal $tripId: ${res.statusCode} ${res.body}',
    );
  }

  /// PATCH /api/optimization/proposals/{id}/accept — transporter only,
  /// revalidated server-side.
  Future<String?> acceptProposal(String tripId) async {
    final res = await apiClient.patch(
      '/api/optimization/proposals/$tripId/accept',
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return (jsonDecode(res.body) as Map<String, dynamic>)['accepted_at']
          as String?;
    }
    throw Exception('Failed to accept proposal: ${res.statusCode} ${res.body}');
  }

  /// PATCH /api/optimization/proposals/{id}/reject — releases shipments and
  /// triggers the backend replacement search.
  Future<void> rejectProposal(String tripId, {String? reason}) async {
    final res = await apiClient.patch(
      '/api/optimization/proposals/$tripId/reject',
      body: reason == null ? null : <String, dynamic>{'reason': reason},
    );
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    throw Exception('Failed to reject proposal: ${res.statusCode} ${res.body}');
  }

  /// POST /api/optimization/reoptimize — disruption handling.
  Future<ReoptimizeResult> reoptimize(
    List<Map<String, dynamic>> disruptions,
  ) async {
    final res = await apiClient.post(
      '/api/optimization/reoptimize',
      body: <String, dynamic>{'disruptions': disruptions},
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return ReoptimizeResult.fromJson(_decode(res.body));
    }
    throw Exception('Failed to re-optimize: ${res.statusCode} ${res.body}');
  }

  /// GET /api/optimization/return-loads — proposals only.
  Future<List<ReturnLoadProposal>> listReturnLoads() async {
    final res = await apiClient.get('/api/optimization/return-loads');
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final list = jsonDecode(res.body) as List<dynamic>;
      return list
          .map((e) => ReturnLoadProposal.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw Exception(
      'Failed to load return loads: ${res.statusCode} ${res.body}',
    );
  }

  /// GET /api/optimization/return-journeys/{trip_id}; null when no profitable
  /// feasible return bundle is available.
  Future<ReturnJourneyProposal?> getReturnJourney(String tripId) async {
    final res = await apiClient.get(
      '/api/optimization/return-journeys/$tripId',
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final Object? body = jsonDecode(res.body);
      if (body == null) return null;
      return ReturnJourneyProposal.fromJson(
        (body as Map).cast<String, dynamic>(),
      );
    }
    throw Exception(
      'Failed to load return journey: ${res.statusCode} ${res.body}',
    );
  }

  /// POST /api/optimization/return-journeys/{trip_id}/accept.
  Future<void> acceptReturnJourney(
    String tripId,
    List<String> shipmentIds,
  ) async {
    final res = await apiClient.post(
      '/api/optimization/return-journeys/$tripId/accept',
      body: <String, dynamic>{'shipment_ids': shipmentIds},
    );
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    throw Exception(
      'Failed to accept return journey: ${res.statusCode} ${res.body}',
    );
  }

  /// PATCH /api/optimization/return-loads/{trip}/{shipment}/accept — explicit
  /// transporter acceptance; the only path that assigns a return load.
  Future<Map<String, dynamic>> acceptReturnLoad(
    String tripId,
    String shipmentId,
  ) async {
    final res = await apiClient.patch(
      '/api/optimization/return-loads/$tripId/$shipmentId/accept',
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return _decode(res.body);
    }
    throw Exception(
      'Failed to accept return load: ${res.statusCode} ${res.body}',
    );
  }

  /// PATCH /api/optimization/return-loads/{trip}/{shipment}/reject — explicit
  /// dismissal; nothing was assigned so this is bookkeeping only.
  Future<void> rejectReturnLoad(String tripId, String shipmentId) async {
    final res = await apiClient.patch(
      '/api/optimization/return-loads/$tripId/$shipmentId/reject',
    );
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    throw Exception(
      'Failed to dismiss return load: ${res.statusCode} ${res.body}',
    );
  }
}
