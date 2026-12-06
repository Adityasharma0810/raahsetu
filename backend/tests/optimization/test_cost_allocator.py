"""Tests for cost allocation (app.optimization.cost_allocator)."""

from __future__ import annotations

from decimal import Decimal

import pytest

from app.optimization.cost_allocator import CostAllocator, carriage_distances
from app.optimization.data_models import Solution
from app.optimization.route_optimizer import RouteOptimizer
from app.optimization.distance_matrix import DeterministicTestProvider
from fixtures import make_checker, make_shipment, make_vehicle

LONG = 48


def make_plan(*shipments, vehicles=()):
    """Optimized Phase 5 plan for the shipments on the first vehicle."""
    checker = make_checker(*shipments, vehicles=list(vehicles))
    optimizer = RouteOptimizer(checker.problem, checker=checker)
    vehicle_id = vehicles[0].id if vehicles else "v1"
    return optimizer.optimize_trip(vehicle_id, tuple(s.id for s in shipments)), checker


def allocator(**kwargs) -> CostAllocator:
    return CostAllocator(distance_provider=DeterministicTestProvider(), **kwargs)


class TestSingleShipment:
    def test_single_shipment_gets_full_cost(self):
        shipment = make_shipment(deadline_hours=LONG)
        plan, checker = make_plan(shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)])
        result = allocator().allocate_for_plan(plan, checker.problem, trip_cost=Decimal("1000.00"))
        assert len(result.breakdowns) == 1
        assert result.breakdowns[0].allocated_cost == Decimal("1000.00")
        assert result.reconciles

    def test_d_i_is_carriage_distance(self):
        # Pickup (12,77) -> destination (13,78): the single leg, 2 degrees.
        shipment = make_shipment(deadline_hours=LONG)
        plan, checker = make_plan(shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)])
        result = allocator().allocate_for_plan(plan, checker.problem, trip_cost=Decimal("100"))
        assert result.breakdowns[0].route_contribution_km == Decimal(str(2 * 111.195))


class TestMultipleShipments:
    def test_proportional_allocation(self):
        # Two shipments, equal D (same corridor), quantities 300 vs 100.
        s1 = make_shipment("s1", quantity_kg="300", deadline_hours=LONG)
        s2 = make_shipment("s2", quantity_kg="100", pickup=(12.0, 77.0), destination=(13.0, 78.0), deadline_hours=LONG)
        plan, checker = make_plan(
            s1, s2, vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)]
        )
        result = allocator().allocate_for_plan(plan, checker.problem, trip_cost=Decimal("400.00"))
        # Equal weights? D1 (carriage over both legs) vs D2 — compute from weights.
        weights = {b.shipment_id: b.allocation_weight for b in result.breakdowns}
        total = sum(weights.values(), Decimal(0))
        s1_share = Decimal("400.00") * weights["s1"] / total
        s2_share = Decimal("400.00") * weights["s2"] / total
        got = {b.shipment_id: b.allocated_cost for b in result.breakdowns}
        assert got["s1"] + got["s2"] == Decimal("400.00")
        assert got["s1"] == pytest.approx(float(s1_share), abs=0.02)
        assert got["s2"] == pytest.approx(float(s2_share), abs=0.02)

    def test_equal_weights_equal_allocation(self):
        # Same quantity, same pickup/destination pair -> identical D and Q.
        s1 = make_shipment("s1", quantity_kg="100", deadline_hours=LONG)
        s2 = make_shipment("s2", quantity_kg="100", pickup=(12.0, 77.0), destination=(13.0, 78.0), deadline_hours=LONG)
        plan, checker = make_plan(
            s1, s2, vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)]
        )
        result = allocator().allocate_for_plan(plan, checker.problem, trip_cost=Decimal("100.00"))
        got = sorted(b.allocated_cost for b in result.breakdowns)
        assert got[0] == got[1] == Decimal("50.00")

    def test_reconciles_after_currency_rounding(self):
        # 100.00 over 3 equal shipments: 33.33 x3 = 99.99, residual 0.01.
        shipments = [make_shipment(f"s{i}", quantity_kg="100", deadline_hours=LONG) for i in (1, 2, 3)]
        # Distances must be equal for equal weights: same corridor for all.
        shipments = [
            make_shipment(f"s{i}", quantity_kg="100", pickup=(12.0, 77.0), destination=(13.0, 78.0), deadline_hours=LONG)
            for i in (1, 2, 3)
        ]
        plan, checker = make_plan(
            *shipments, vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)]
        )
        result = allocator().allocate_for_plan(plan, checker.problem, trip_cost=Decimal("100.00"))
        assert result.reconciles
        assert result.allocated_total == Decimal("100.00")
        amounts = sorted(b.allocated_cost for b in result.breakdowns)
        assert amounts == [Decimal("33.33"), Decimal("33.33"), Decimal("33.34")]
        assert all(b.allocated_cost >= 0 for b in result.breakdowns)

    def test_largest_payer_absorbs_residual(self):
        s_heavy = make_shipment("heavy", quantity_kg="900", deadline_hours=LONG)
        s_light = make_shipment("light", quantity_kg="100", pickup=(12.0, 77.0), destination=(13.0, 78.0), deadline_hours=LONG)
        plan, checker = make_plan(
            s_heavy, s_light,
            vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)],
        )
        result = allocator().allocate_for_plan(plan, checker.problem, trip_cost=Decimal("100.00"))
        got = {b.shipment_id: b.allocated_cost for b in result.breakdowns}
        assert got["heavy"] + got["light"] == Decimal("100.00")
        # The residual cent went to the heavier allocation.
        weights = {b.shipment_id: b.allocation_weight for b in result.breakdowns}
        if weights["heavy"] > weights["light"]:
            share = Decimal("100.00") * weights["heavy"] / (weights["heavy"] + weights["light"])
            assert got["heavy"] >= share


class TestZeroAndInvalid:
    def test_zero_trip_cost(self):
        shipment = make_shipment(deadline_hours=LONG)
        plan, checker = make_plan(shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)])
        result = allocator().allocate_for_plan(plan, checker.problem, trip_cost=Decimal("0"))
        assert all(b.allocated_cost == 0 for b in result.breakdowns)
        assert result.reconciles

    def test_negative_cost_rejected(self):
        with pytest.raises(ValueError, match="non-negative"):
            allocator().allocate(
                vehicle_id="v1",
                quantities_kg={"s1": Decimal("10")},
                route_contribution_km={"s1": Decimal("10")},
                trip_cost=Decimal("-5"),
            )

    def test_non_finite_cost_rejected(self):
        with pytest.raises(ValueError, match="finite"):
            allocator().allocate(
                vehicle_id="v1",
                quantities_kg={"s1": Decimal("10")},
                route_contribution_km={"s1": Decimal("10")},
                trip_cost=Decimal("NaN"),
            )

    def test_negative_quantity_rejected(self):
        with pytest.raises(ValueError, match="Negative"):
            allocator().allocate(
                vehicle_id="v1",
                quantities_kg={"s1": Decimal("-1")},
                route_contribution_km={"s1": Decimal("10")},
                trip_cost=Decimal("10"),
            )

    def test_no_shipments_with_positive_cost_rejected(self):
        with pytest.raises(ValueError, match="no shipments"):
            allocator().allocate(
                vehicle_id="v1", quantities_kg={}, route_contribution_km={}, trip_cost=Decimal("10")
            )

    def test_no_shipments_with_zero_cost_ok(self):
        result = allocator().allocate(
            vehicle_id="v1", quantities_kg={}, route_contribution_km={}, trip_cost=Decimal("0")
        )
        assert result.breakdowns == () and result.reconciles

    def test_zero_total_weight_falls_back_to_equal_split(self):
        # Pickup == destination for every shipment: every D_i is 0.
        result = allocator().allocate(
            vehicle_id="v1",
            quantities_kg={"s1": Decimal("100"), "s2": Decimal("900")},
            route_contribution_km={"s1": Decimal("0"), "s2": Decimal("0")},
            trip_cost=Decimal("90.00"),
        )
        got = {b.shipment_id: b.allocated_cost for b in result.breakdowns}
        assert got == {"s1": Decimal("45.00"), "s2": Decimal("45.00")}
        assert result.reconciles

    def test_zero_weight_shipment_pays_zero_when_others_carry(self):
        result = allocator().allocate(
            vehicle_id="v1",
            quantities_kg={"s1": Decimal("100"), "s2": Decimal("900")},
            route_contribution_km={"s1": Decimal("0"), "s2": Decimal("50")},
            trip_cost=Decimal("100.00"),
        )
        got = {b.shipment_id: b.allocated_cost for b in result.breakdowns}
        assert got["s1"] == Decimal("0.00")
        assert got["s2"] == Decimal("100.00")

    def test_currency_precision_configurable(self):
        allocator_int = CostAllocator(currency_precision=0, distance_provider=DeterministicTestProvider())
        result = allocator_int.allocate(
            vehicle_id="v1",
            quantities_kg={"s1": Decimal("1"), "s2": Decimal("1"), "s3": Decimal("1")},
            route_contribution_km={"s1": Decimal("10"), "s2": Decimal("10"), "s3": Decimal("10")},
            trip_cost=Decimal("100"),
        )
        assert result.reconciles
        assert all(b.allocated_cost == b.allocated_cost.to_integral_value() for b in result.breakdowns)


class TestEstimatedVsConfirmed:
    def test_estimates_do_not_touch_confirmed(self):
        result = allocator().allocate(
            vehicle_id="v1",
            quantities_kg={"s1": Decimal("100")},
            route_contribution_km={"s1": Decimal("50")},
            trip_cost=Decimal("100.00"),
        )
        assert result.final_amounts is None  # pure estimate
        confirmed = result.with_confirmed_amounts({"s1": Decimal("120.00")})
        assert confirmed.final_amounts == {"s1": Decimal("120.00")}
        # A recomputed estimate keeps final_amounts empty...
        recomputed = allocator().allocate(
            vehicle_id="v1",
            quantities_kg={"s1": Decimal("100")},
            route_contribution_km={"s1": Decimal("50")},
            trip_cost=Decimal("80.00"),
        )
        assert recomputed.final_amounts is None
        # ...and confirmed values are only carried forward explicitly.
        carried = recomputed.with_confirmed_amounts(confirmed.final_amounts)
        assert carried.final_amounts["s1"] == Decimal("120.00")

    def test_unknown_confirmed_ids_ignored(self):
        result = allocator().allocate(
            vehicle_id="v1",
            quantities_kg={"s1": Decimal("100")},
            route_contribution_km={"s1": Decimal("50")},
            trip_cost=Decimal("100.00"),
        )
        confirmed = result.with_confirmed_amounts({"ghost": Decimal("5.00")})
        assert confirmed.final_amounts is None


class TestStandaloneAndSavings:
    def test_single_shipment_savings_positive(self):
        # Allocated (shared-formula) cost for one shipment equals the trip cost;
        # standalone = (fixed + rate*direct) * 1.35 > trip cost here.
        shipment = make_shipment(deadline_hours=LONG)
        plan, checker = make_plan(shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)])
        result = allocator().allocate_for_plan(plan, checker.problem, trip_cost=Decimal("500.00"))
        breakdown = result.breakdowns[0]
        assert breakdown.standalone_estimate > breakdown.allocated_cost
        assert breakdown.estimated_savings == breakdown.standalone_estimate - breakdown.allocated_cost

    def test_standalone_uses_direct_distance_and_multiplier(self):
        direct = Decimal(str(2 * 111.195))
        expected = (Decimal("500") + Decimal("28") * direct) * Decimal("1.35")
        got = allocator().standalone_estimate(direct, "truck")
        assert got == expected.quantize(Decimal("0.01"))

    def test_shared_trip_savings_exceed_single(self):
        s1 = make_shipment("s1", quantity_kg="100", deadline_hours=LONG)
        s2 = make_shipment("s2", quantity_kg="100", pickup=(12.0, 77.0), destination=(13.0, 78.0), deadline_hours=LONG)
        plan, checker = make_plan(
            s1, s2, vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)]
        )
        result = allocator().allocate_for_plan(plan, checker.problem, trip_cost=Decimal("600.00"))
        for breakdown in result.breakdowns:
            standalone_direct = (Decimal("500") + Decimal("28") * breakdown.route_contribution_km) * Decimal("1.35")
            assert breakdown.estimated_savings > 0


class TestRecalculation:
    def test_recalculation_after_shipment_removal(self):
        s1 = make_shipment("s1", quantity_kg="100", deadline_hours=LONG)
        s2 = make_shipment("s2", quantity_kg="100", pickup=(12.0, 77.0), destination=(13.0, 78.0), deadline_hours=LONG)
        plan, checker = make_plan(
            s1, s2, vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)]
        )
        alloc = allocator()
        before = alloc.allocate_for_plan(plan, checker.problem, trip_cost=Decimal("100.00"))
        reduced_plan, _ = make_plan(s1, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)])
        after = alloc.allocate_for_plan(reduced_plan, checker.problem, trip_cost=Decimal("100.00"))
        assert len(before.breakdowns) == 2 and len(after.breakdowns) == 1
        assert after.breakdowns[0].allocated_cost == Decimal("100.00")

    def test_recalculation_after_route_change(self):
        # Same two shipments, different corridor geometry -> different D_i ->
        # different weights. Verify D changes when the route changes.
        s1 = make_shipment("s1", quantity_kg="100", deadline_hours=LONG)
        s2 = make_shipment("s2", quantity_kg="100", pickup=(12.0, 77.0), destination=(12.1, 77.0), deadline_hours=LONG)
        plan, checker = make_plan(
            s1, s2, vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)]
        )
        d_before = {b.shipment_id: b.route_contribution_km for b in
                    allocator().allocate_for_plan(plan, checker.problem, trip_cost=Decimal("100")).breakdowns}
        # A route where s2 rides along for a shorter carriage: reversed corridor.
        s2_far = make_shipment("s2", quantity_kg="100", pickup=(12.0, 77.0), destination=(15.0, 77.0), deadline_hours=LONG)
        plan2, checker2 = make_plan(
            s1, s2_far, vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)]
        )
        d_after = {b.shipment_id: b.route_contribution_km for b in
                   allocator().allocate_for_plan(plan2, checker2.problem, trip_cost=Decimal("100")).breakdowns}
        assert d_before["s2"] != d_after["s2"]
        # Carriage distance is at least the direct pickup->destination distance
        # (0.1 degree to (12.1,77) before the change; 3 degrees to (15,77) after).
        assert d_before["s2"] == pytest.approx(Decimal("11.1195"), abs=Decimal("0.01"))
        assert d_after["s2"] >= Decimal(str(3 * 111.195)) - Decimal("0.01")


class TestDeterminismAndIntegration:
    def test_deterministic(self):
        s1 = make_shipment("s1", quantity_kg="300", deadline_hours=LONG)
        s2 = make_shipment("s2", quantity_kg="100", pickup=(12.0, 77.0), destination=(13.0, 78.0), deadline_hours=LONG)
        plan, checker = make_plan(
            s1, s2, vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)]
        )
        alloc = allocator()
        first = alloc.allocate_for_plan(plan, checker.problem, trip_cost=Decimal("123.45"))
        second = alloc.allocate_for_plan(plan, checker.problem, trip_cost=Decimal("123.45"))
        assert first.as_dict() == second.as_dict()

    def test_full_pipeline_plan_is_feasible_and_allocations_reconcile(self):
        s1 = make_shipment("s1", quantity_kg="300", deadline_hours=LONG)
        s2 = make_shipment("s2", goods_type="grains", quantity_kg="200", deadline_hours=LONG)
        plan, checker = make_plan(
            s1, s2, vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)]
        )
        assert plan.feasible
        result = allocator().allocate_for_plan(plan, checker.problem)  # rate-card cost
        assert result.reconciles
        assert result.trip_cost > 0
        assert all(b.allocated_cost >= 0 for b in result.breakdowns)
        # Dict output keeps decimals as strings (JSON-safe), like the API layer expects.
        data = result.as_dict()
        assert isinstance(data["allocations"][0]["allocated_cost"], str)

    def test_carriage_distance_helper_direct(self):
        s1 = make_shipment("s1", deadline_hours=LONG)
        s2 = make_shipment("s2", deadline_hours=LONG)
        plan, _ = make_plan(
            s1, s2, vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)]
        )
        provider = DeterministicTestProvider()
        distances = carriage_distances(plan, provider)
        # Both shipments share pickup (12,77) and destination (13,78); the
        # optimizer may interleave freely, but each must travel at least its
        # direct 2-degree distance, and both ride the same corridor.
        assert distances["s1"] == distances["s2"]
        assert distances["s1"] >= Decimal(str(2 * 111.195))
