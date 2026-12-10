import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:raahsetu/data/repositories/optimization_api_repository.dart';

/// Parses REAL response payloads captured from a live end-to-end run against
/// the production backend (benchmarks/e2e_flutter_scenario.py wrote them).
/// This verifies the Flutter DTOs match the actual API contract exactly.

void main() {
  final Map<String, dynamic> fixtures = jsonDecode(
    File('test/fixtures/optimization_fixtures.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  test('run response parses with real payload', () {
    final OptimizationRunResult result = OptimizationRunResult.fromJson(
      (fixtures['run_response'] as Map).cast<String, dynamic>(),
    );
    expect(result.status, 'completed');
    expect(result.algorithmName, 'quantum_inspired_simulated_annealing');
    expect(result.algorithmVersion, 'qisa-1.0.0');
    expect(result.tripsCreated, greaterThanOrEqualTo(1));
    expect(result.shipmentsAssigned, greaterThanOrEqualTo(1));
    expect(result.unassignedReasons, isNotEmpty);
    expect(result.objectiveScore, isNotNull);
    expect(result.executionTimeMs, isNotNull);
  });

  test('proposal detail parses with real payload', () {
    final TripProposalDetail detail = TripProposalDetail.fromJson(
      (fixtures['proposal_detail'] as Map).cast<String, dynamic>(),
    );
    expect(detail.status, 'proposed');
    expect(detail.requiresAcceptance, isTrue);
    expect(detail.stops, isNotEmpty);
    expect(detail.allocations, isNotEmpty);
    // Stops come as an ordered pickup/delivery sequence.
    expect(detail.stops.first.stopSequence, 1);
    expect(detail.stops.first.stopType, anyOf('pickup', 'delivery'));
    expect(detail.totalDistanceKm, isNotNull);
    expect(detail.totalDistanceKm! > 0, isTrue);
    expect(detail.estimatedTotalCost, isNotNull);
    expect(detail.shipments, isEmpty);
    // Estimated-only allocations: never confirmed amounts.
    for (final ProposalAllocation allocation in detail.allocations) {
      expect(allocation.finalAmount, isNull);
      expect(allocation.estimatedAmount, isNotNull);
    }
    // Allocation sum equals the trip's estimated cost (proportional split).
    final double sum = detail.allocations.fold(
      0.0,
      (double acc, ProposalAllocation a) => acc + a.estimatedAmount!,
    );
    expect((sum - detail.estimatedTotalCost!).abs() < 0.01, isTrue);
  });

  test(
    'proposal detail parses all assigned shipments for a route manifest',
    () {
      final TripProposalDetail detail = TripProposalDetail.fromJson(
        <String, dynamic>{
          'trip_id': 'trip-1',
          'vehicle_id': 'vehicle-1',
          'status': 'proposed',
          'shipment_ids': <String>['shipment-1', 'shipment-2'],
          'shipments': <Map<String, dynamic>>[
            <String, dynamic>{
              'shipment_id': 'shipment-1',
              'goods_type': 'mango',
              'quantity_kg': 250,
              'pickup_location': 'Hoskote, Hoskote',
              'destination': 'Devanahalli',
            },
            <String, dynamic>{
              'shipment_id': 'shipment-2',
              'goods_type': 'tomatoes',
              'quantity_kg': 125.5,
              'pickup_location': 'Hoskote',
              'destination': 'Bengaluru',
            },
          ],
          'stops': <dynamic>[],
          'allocations': <dynamic>[],
          'requires_acceptance': true,
        },
      );

      expect(detail.shipments, hasLength(2));
      expect(detail.shipments.first.goodsType, 'mango');
      expect(detail.shipments.first.quantityKg, 250);
      expect(detail.shipments.first.pickupLocation, 'Hoskote');
      expect(detail.shipments.last.goodsType, 'tomatoes');
      expect(detail.shipments.last.quantityKg, 125.5);
    },
  );

  test('empty return-load list parses', () {
    final List<dynamic> list = fixtures['return_loads'] as List<dynamic>;
    final List<ReturnLoadProposal> proposals = list
        .map(
          (e) =>
              ReturnLoadProposal.fromJson((e as Map).cast<String, dynamic>()),
        )
        .toList();
    expect(proposals, isEmpty);
  });

  test('return-load proposal parses (synthetic shape from API contract)', () {
    final ReturnLoadProposal proposal = ReturnLoadProposal.fromJson(
      <String, dynamic>{
        'proposal_id': 'return-load:veh-1:ship-9',
        'vehicle_id': 'veh-1',
        'trip_id': 'trip-1',
        'shipment_id': 'ship-9',
        'status': 'proposed',
        'requires_transporter_acceptance': true,
        'corridor_deviation_km': 4.2,
        'additional_distance_km': 8.4,
        'additional_duration_hours': 0.3,
        'capacity_utilization_after': 0.62,
        'estimated_revenue': 512.25,
        'score': 17.9,
      },
    );
    expect(proposal.tripId, 'trip-1');
    expect(proposal.requiresTransporterAcceptance, isTrue);
    expect(proposal.additionalDistanceKm, 8.4);
    expect(proposal.estimatedRevenue, 512.25);
  });

  test('return journey parses its ordered, accepted route manifest', () {
    final ReturnJourneyProposal proposal = ReturnJourneyProposal.fromJson(
      <String, dynamic>{
        'trip_id': 'trip-1',
        'vehicle_id': 'vehicle-1',
        'status': 'accepted',
        'requires_transporter_acceptance': false,
        'shipment_ids': <String>['shipment-1', 'shipment-2'],
        'origin': <String, dynamic>{
          'name': 'Devanahalli',
          'latitude': 13.25,
          'longitude': 77.71,
        },
        'destination': <String, dynamic>{
          'name': 'Hoskote',
          'latitude': 13.07,
          'longitude': 77.8,
        },
        'shipments': <Map<String, dynamic>>[
          <String, dynamic>{
            'shipment_id': 'shipment-1',
            'goods_type': 'milk',
            'quantity_kg': 250,
            'pickup_location': 'Devanahalli',
            'destination': 'Hoskote',
          },
          <String, dynamic>{
            'shipment_id': 'shipment-2',
            'goods_type': 'marigold',
            'quantity_kg': 125,
            'pickup_location': 'Doddaballapur',
            'destination': 'Hoskote',
          },
        ],
        'stops': <Map<String, dynamic>>[
          <String, dynamic>{
            'shipment_id': 'shipment-1',
            'stop_type': 'pickup',
            'stop_sequence': 1,
            'location_name': 'Devanahalli',
            'latitude': 13.25,
            'longitude': 77.71,
          },
          <String, dynamic>{
            'shipment_id': 'shipment-2',
            'stop_type': 'pickup',
            'stop_sequence': 2,
            'location_name': 'Doddaballapur',
            'latitude': 13.29,
            'longitude': 77.54,
          },
          <String, dynamic>{
            'shipment_id': 'shipment-2',
            'stop_type': 'delivery',
            'stop_sequence': 3,
            'location_name': 'Hoskote',
            'latitude': 13.07,
            'longitude': 77.8,
          },
          <String, dynamic>{
            'shipment_id': 'shipment-1',
            'stop_type': 'delivery',
            'stop_sequence': 4,
            'location_name': 'Hoskote',
            'latitude': 13.07,
            'longitude': 77.8,
          },
        ],
      },
    );

    expect(proposal.status, 'accepted');
    expect(proposal.requiresAcceptance, isFalse);
    expect(proposal.origin?.name, 'Devanahalli');
    expect(proposal.destination?.name, 'Hoskote');
    expect(proposal.shipments.map((ProposalShipment s) => s.goodsType), [
      'milk',
      'marigold',
    ]);
    expect(proposal.stops.map((ReturnJourneyStop stop) => stop.sequence), [
      1,
      2,
      3,
      4,
    ]);
    expect(proposal.stops[1].stopType, 'pickup');
    expect(proposal.stops.last.stopType, 'delivery');
  });

  test('reoptimize result parses (shape from Phase 8 engine contract)', () {
    final ReoptimizeResult result = ReoptimizeResult.fromJson(<String, dynamic>{
      'status': 'completed',
      'affected_trips': <String>['trip-a'],
      'protected_trips': <String>[],
      'removed_shipments': <String>['ship-x'],
      'revised_trip_ids': <String>['trip-b'],
      'unassigned_reasons': <String, dynamic>{'ship-y': 'no free vehicle'},
      'qisa_used': true,
      'manual_conflicts': <dynamic>[
        <String, dynamic>{'vehicle_id': 'veh-3', 'reason': 'accepted trip'},
      ],
    });
    expect(result.status, 'completed');
    expect(result.affectedTrips, contains('trip-a'));
    expect(result.removedShipments, contains('ship-x'));
    expect(result.qisaUsed, isTrue);
    expect(result.manualConflicts.single['vehicle_id'], 'veh-3');
  });
}
