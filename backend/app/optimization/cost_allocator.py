"""Cost allocation for shared trips (PRD formula).

    P_i = C_trip * (Q_i * D_i) / sum_j(Q_j * D_j)

D_i — route contribution, measured from the Phase 5 optimized route:
    D_i is the CARRIAGE DISTANCE of shipment i: the sum of the distances of
    all legs the vehicle travels while shipment i is on board, i.e. every leg
    between shipment i's pickup stop (inclusive) and its delivery stop
    (exclusive) in the optimized stop sequence. Legs before the pickup
    (repositioning) and after the delivery are excluded. Because several
    shipments may share a leg, sum(D_i) can exceed the route distance; that
    is correct — D_i are allocation weights, not a partition of distance.
    Distances come from the configured DistanceProvider (Haversine is an
    explicitly-circuity-adjusted estimate; straight-line is never treated as
    road distance).

Rounding and residual policy (deterministic):
    1. Raw shares are computed in Decimal with 50-digit precision.
    2. Each share is quantized to the configured currency precision with
       ROUND_HALF_UP (never floating point).
    3. The residual (quantized trip cost minus the sum of quantized shares)
       is distributed in single currency-unit steps to shipments in
       descending allocated-cost order (ties by shipment id) — the largest
       payer absorbs the cent. Negative residual steps are only applied when
       the receiving allocation stays non-negative.

Estimated vs confirmed: allocations produced here are ESTIMATES. Confirmed
amounts are only ever attached explicitly via ``with_confirmed_amounts``;
recomputing an allocation never touches confirmed values.

Pure Python: no FastAPI, no SQLAlchemy, no database access.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Mapping
from decimal import Decimal, ROUND_HALF_UP, localcontext

from app.optimization.configuration import DEFAULT_CONFIG, EngineConfig
from app.optimization.data_models import Problem, StopKind
from app.optimization.distance_matrix import CachedDistanceMatrix, DistanceProvider, HaversineProvider
from app.optimization.route_optimizer import TripRoutePlan

_CALC_PRECISION = 50


@dataclass(frozen=True)
class ShipmentCostBreakdown:
    """Per-shipment cost allocation detail."""

    shipment_id: str
    quantity_kg: Decimal
    route_contribution_km: Decimal  # D_i: carriage distance on the optimized route
    allocation_weight: Decimal  # Q_i * D_i
    raw_share: Decimal  # pre-rounding share
    allocated_cost: Decimal  # P_i after rounding + residual distribution
    standalone_estimate: Decimal
    estimated_savings: Decimal  # standalone - allocated (may be negative)


@dataclass(frozen=True)
class CostAllocationResult:
    """Structured allocation outcome for one trip."""

    vehicle_id: str
    trip_cost: Decimal
    currency: str
    currency_precision: int
    total_weight: Decimal
    breakdowns: tuple[ShipmentCostBreakdown, ...]
    final_amounts: Mapping[str, Decimal] | None = None  # confirmed values only

    @property
    def allocated_total(self) -> Decimal:
        return sum((b.allocated_cost for b in self.breakdowns), Decimal(0))

    @property
    def reconciles(self) -> bool:
        return self.allocated_total == self.trip_cost

    def with_confirmed_amounts(self, confirmed: Mapping[str, Decimal]) -> "CostAllocationResult":
        """Attach CONFIRMED amounts explicitly. Unknown shipment ids are ignored;
        confirmed values are never derived from estimates."""
        allowed = {b.shipment_id for b in self.breakdowns}
        confirmed_clean = {sid: Decimal(str(value)) for sid, value in confirmed.items() if sid in allowed}
        return CostAllocationResult(
            vehicle_id=self.vehicle_id,
            trip_cost=self.trip_cost,
            currency=self.currency,
            currency_precision=self.currency_precision,
            total_weight=self.total_weight,
            breakdowns=self.breakdowns,
            final_amounts=confirmed_clean or None,
        )

    def as_dict(self) -> dict:
        return {
            "vehicle_id": self.vehicle_id,
            "trip_cost": str(self.trip_cost),
            "currency": self.currency,
            "currency_precision": self.currency_precision,
            "total_weight": str(self.total_weight),
            "reconciles": self.reconciles,
            "allocations": [
                {
                    "shipment_id": b.shipment_id,
                    "quantity_kg": str(b.quantity_kg),
                    "route_contribution_km": str(b.route_contribution_km),
                    "allocation_weight": str(b.allocation_weight),
                    "allocated_cost": str(b.allocated_cost),
                    "standalone_estimate": str(b.standalone_estimate),
                    "estimated_savings": str(b.estimated_savings),
                    "estimated_amount": str(b.allocated_cost),
                    "final_amount": (
                        str(self.final_amounts[b.shipment_id])
                        if self.final_amounts and b.shipment_id in self.final_amounts
                        else None
                    ),
                }
                for b in self.breakdowns
            ],
        }


def carriage_distances(plan: TripRoutePlan, provider: DistanceProvider) -> dict[str, Decimal]:
    """D_i for every shipment of an optimized plan: distance travelled while
    the shipment is on board (legs from its pickup stop to its delivery stop)."""
    stops = plan.stop_sequence
    legs = [
        Decimal(str(provider.distance_km(stops[i].location, stops[i + 1].location)))
        for i in range(len(stops) - 1)
    ]
    stop_index: dict[tuple[str, str], int] = {}
    for index, stop in enumerate(stops):
        kind = "pickup" if stop.kind is StopKind.pickup else "delivery"
        stop_index[(stop.shipment_id, kind)] = index
    result: dict[str, Decimal] = {}
    for shipment_id in plan.shipment_ids:
        pickup_index = stop_index[(shipment_id, "pickup")]
        delivery_index = stop_index[(shipment_id, "delivery")]
        result[shipment_id] = sum(legs[pickup_index:delivery_index], Decimal(0))
    return result


class CostAllocator:
    """Stateless allocator: call again whenever the route or group changes."""

    def __init__(
        self,
        config: EngineConfig | None = None,
        currency_precision: int = 2,
        distance_provider: DistanceProvider | None = None,
    ) -> None:
        if currency_precision < 0 or currency_precision > 8:
            raise ValueError("currency_precision must be in [0, 8].")
        self.config = config or DEFAULT_CONFIG
        self.config.validate()
        self.currency_precision = currency_precision
        self.quantum = Decimal(1).scaleb(-currency_precision)
        self.provider = CachedDistanceMatrix(
            distance_provider
            or HaversineProvider(
                circuity_factor=self.config.operations.road_circuity_factor,
                average_speed_kmh=self.config.operations.average_speed_kmh,
            )
        )

    # ----------------------------------------------------------------- helpers

    def _quantize(self, value: Decimal) -> Decimal:
        return value.quantize(self.quantum, rounding=ROUND_HALF_UP)

    def trip_cost_estimate(self, plan: TripRoutePlan, vehicle_type: str) -> Decimal:
        """Estimated trip cost from the configured rate card:
        per-km rate x route distance + fixed per-trip cost."""
        rate = self.config.per_km_rate(vehicle_type)
        cost = rate * Decimal(str(plan.total_route_distance_km)) + self.config.costs.fixed_cost_per_trip
        return self._quantize(cost)

    def standalone_estimate(self, direct_distance_km: Decimal, vehicle_type: str) -> Decimal:
        """What the shipment would cost alone: (fixed cost + rate x direct
        distance) x configured standalone multiplier."""
        rate = self.config.per_km_rate(vehicle_type)
        single = self.config.costs.fixed_cost_per_trip + rate * direct_distance_km
        return self._quantize(single * self.config.costs.standalone_estimate_multiplier)

    # ---------------------------------------------------------------- allocate

    def allocate(
        self,
        *,
        vehicle_id: str,
        quantities_kg: Mapping[str, Decimal],
        route_contribution_km: Mapping[str, Decimal],
        trip_cost: Decimal,
        direct_distance_km: Mapping[str, Decimal] | None = None,
        vehicle_type: str = "truck",
    ) -> CostAllocationResult:
        """Core PRD allocation. All money math in Decimal."""
        cost = self._validate_cost(trip_cost)
        shipment_ids = sorted(quantities_kg)
        if not shipment_ids:
            if cost != 0:
                raise ValueError("Cannot allocate a positive trip cost with no shipments.")
            return CostAllocationResult(
                vehicle_id=vehicle_id,
                trip_cost=cost,
                currency=self.config.costs.currency,
                currency_precision=self.currency_precision,
                total_weight=Decimal(0),
                breakdowns=(),
            )

        weights: dict[str, Decimal] = {}
        for shipment_id in shipment_ids:
            quantity = Decimal(str(quantities_kg[shipment_id]))
            contribution = Decimal(str(route_contribution_km[shipment_id]))
            if quantity < 0 or contribution < 0:
                raise ValueError(f"Negative quantity or route contribution for {shipment_id}.")
            weights[shipment_id] = quantity * contribution
        total_weight = sum(weights.values(), Decimal(0))

        quantized_cost = self._quantize(cost)
        with localcontext() as ctx:
            ctx.prec = _CALC_PRECISION
            if total_weight == 0:
                # Documented fallback: zero total allocation weight -> equal split.
                raw = {sid: Decimal(cost) / Decimal(len(shipment_ids)) for sid in shipment_ids}
            else:
                raw = {
                    sid: Decimal(cost) * weights[sid] / total_weight for sid in shipment_ids
                }

        allocated = {sid: self._quantize(raw[sid]) for sid in shipment_ids}
        allocated = self._distribute_residual(allocated, quantized_cost)

        breakdowns = []
        for shipment_id in shipment_ids:
            direct = (
                Decimal(str(direct_distance_km[shipment_id]))
                if direct_distance_km and shipment_id in direct_distance_km
                else route_contribution_km[shipment_id]
            )
            standalone = self.standalone_estimate(direct, vehicle_type)
            allocated_cost = allocated[shipment_id]
            breakdowns.append(
                ShipmentCostBreakdown(
                    shipment_id=shipment_id,
                    quantity_kg=Decimal(str(quantities_kg[shipment_id])),
                    route_contribution_km=Decimal(str(route_contribution_km[shipment_id])),
                    allocation_weight=weights[shipment_id],
                    raw_share=raw[shipment_id].quantize(self.quantum, rounding=ROUND_HALF_UP),
                    allocated_cost=allocated_cost,
                    standalone_estimate=standalone,
                    estimated_savings=standalone - allocated_cost,
                )
            )
        return CostAllocationResult(
            vehicle_id=vehicle_id,
            trip_cost=quantized_cost,
            currency=self.config.costs.currency,
            currency_precision=self.currency_precision,
            total_weight=total_weight,
            breakdowns=tuple(breakdowns),
        )

    def allocate_for_plan(
        self,
        plan: TripRoutePlan,
        problem: Problem,
        trip_cost: Decimal | None = None,
        vehicle_type: str | None = None,
    ) -> CostAllocationResult:
        """Allocate using a Phase 5 optimized plan. Recompute by calling again
        after any route or group change — this object holds no state."""
        carriage = carriage_distances(plan, self.provider)
        quantities = {sid: problem.shipment_map[sid].quantity_kg for sid in plan.shipment_ids}
        direct = {
            sid: Decimal(str(self.provider.distance_km(problem.shipment_map[sid].pickup, problem.shipment_map[sid].destination)))
            for sid in plan.shipment_ids
        }
        vehicle = problem.vehicle_map[plan.vehicle_id]
        resolved_type = vehicle_type or vehicle.vehicle_type
        resolved_cost = (
            self._quantize(Decimal(str(trip_cost)))
            if trip_cost is not None
            else self.trip_cost_estimate(plan, resolved_type)
        )
        return self.allocate(
            vehicle_id=plan.vehicle_id,
            quantities_kg=quantities,
            route_contribution_km=carriage,
            trip_cost=resolved_cost,
            direct_distance_km=direct,
            vehicle_type=resolved_type,
        )

    # --------------------------------------------------------------- internals

    def _validate_cost(self, trip_cost: Decimal) -> Decimal:
        cost = Decimal(str(trip_cost))
        if not cost.is_finite():
            raise ValueError(f"Trip cost must be finite, got {trip_cost!r}.")
        if cost < 0:
            raise ValueError(f"Trip cost must be non-negative, got {cost}.")
        return cost

    def _distribute_residual(
        self, allocated: dict[str, Decimal], quantized_cost: Decimal
    ) -> dict[str, Decimal]:
        """Deterministic residual distribution (see module docstring)."""
        residual = quantized_cost - sum(allocated.values(), Decimal(0))
        if residual == 0:
            return allocated
        step = self.quantum if residual > 0 else -self.quantum
        order = sorted(allocated, key=lambda sid: (-allocated[sid], sid))
        index = 0
        guard = 0
        max_steps = len(order) * (abs(int(residual / self.quantum)) + 2)
        while residual != 0:
            if guard > max_steps:
                raise RuntimeError("Residual distribution did not converge.")
            guard += 1
            shipment_id = order[index % len(order)]
            candidate = allocated[shipment_id] + step
            if candidate >= 0:
                allocated[shipment_id] = candidate
                residual -= step
            index += 1
        return allocated
