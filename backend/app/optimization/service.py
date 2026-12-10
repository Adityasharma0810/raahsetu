"""Bridge between the pure optimization engine and the SQLAlchemy/FastAPI layer.

This is the ONLY optimization module that imports ORM models or builds
queries. Responsibilities:

- Map ORM rows -> engine data models (strict input validation on the way in).
- Load pending shipments and available vehicles with row locks, in the same
  lock order as the existing trips routes (vehicles first, then shipments)
  to minimize deadlock risk.
- Take a Postgres advisory lock (pg_try_advisory_xact_lock) so two
  optimization runs cannot interleave; fall back gracefully when the
  backend cannot execute the statement (test fakes).
- Invoke QISA (Phase 4) -> route optimization (Phase 5) -> cost allocation
  (Phase 6).
- Persist: optimization_runs (snapshot, seed, score, timing), trips,
  trip_orders, trip_stops, cost_allocations — all with status 'proposed'.
  Shipments flip to 'proposed'; nothing is ever auto-confirmed.
- Recheck shipment status inside the transaction right before writing; rely
  on the existing partial unique index (one active trip per shipment) and
  translate IntegrityError into a 409 for the caller.

Confirmed costs live only in bookings/allocations' final_amount columns and
are never written by this module.
"""

from __future__ import annotations

import logging
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from typing import Any, Mapping
from uuid import UUID

from sqlalchemy import func, select, text
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from sqlalchemy.orm import Session

from app.models.booking import CostAllocation
from app.models.enums import (
    AssignmentStatus,
    ShipmentStatus,
    StopType,
    TripStatus,
    VehicleStatus,
)
from app.models.optimization import OptimizationRun
from app.models.profile import Profile
from app.models.shipment import Shipment as ORMAShipment
from app.models.supporting import CancellationRecord
from app.models.trip import Trip, TripOrder, TripStatusHistory, TripStop
from app.models.vehicle import Vehicle as ORMVehicle
from app.optimization.configuration import DEFAULT_CONFIG, EngineConfig
from app.optimization.constraints import ConstraintChecker
from app.optimization.cost_allocator import CostAllocator
from app.optimization.data_models import GeoPoint, Problem, Solution
from app.optimization.distance_matrix import DeterministicTestProvider, HaversineProvider
from app.optimization.initial_solution import build_initial_solution
from app.optimization.input_validation import parse_problem
from app.optimization.reoptimization import (
    Disruption,
    ReoptimizationEngine,
    ReoptimizationRequest,
)
from app.optimization.return_load_optimizer import ReturnJourneyPlan, ReturnLoadOptimizer
from app.optimization.route_optimizer import RouteOptimizer
from app.optimization.simulated_annealing import QISAResult, quantum_inspired_anneal

logger = logging.getLogger("raahsetu")

_ADVISORY_LOCK_KEY = 732_911  # fixed app-level key for optimization runs
_LOCK_TIMEOUT_SECONDS = 300.0


class OptimizationConflictError(RuntimeError):
    """Raised when another optimization holds the advisory lock or a row
    was assigned concurrently (mapped to HTTP 409 by the routes)."""


class StaleProposalError(RuntimeError):
    """Raised when a proposal no longer matches current state (HTTP 409)."""


# --------------------------------------------------------------------- mapping

def shipment_payload(row: ORMAShipment, status_override: str | None = None) -> dict[str, Any]:
    return {
        "id": str(row.id),
        "shipper_id": str(row.shipper_id),
        "pickup_location": row.pickup_location,
        "pickup_latitude": row.pickup_latitude,
        "pickup_longitude": row.pickup_longitude,
        "destination": row.destination,
        "destination_latitude": row.destination_latitude,
        "destination_longitude": row.destination_longitude,
        "goods_type": row.goods_type,
        "quantity_kg": str(row.quantity_kg),
        "is_perishable": bool(row.is_perishable),
        "urgency": row.urgency or "normal",
        "pickup_time": row.pickup_time.isoformat(),
        "pickup_window_end": row.pickup_window_end.isoformat() if row.pickup_window_end else None,
        "delivery_deadline": row.delivery_deadline.isoformat(),
        "vehicle_preference": row.vehicle_preference,
        "status": status_override or (row.status.value if row.status else "pending"),
    }


def vehicle_payload(row: ORMVehicle) -> dict[str, Any]:
    position = None
    if row.current_latitude is not None and row.current_longitude is not None:
        position = (float(row.current_latitude), float(row.current_longitude))
    return {
        "id": str(row.id),
        "transporter_id": str(row.transporter_id),
        "vehicle_type": row.vehicle_type,
        "capacity_kg": str(row.capacity_kg),
        "status": row.status.value if row.status else "available",
        "current_latitude": position[0] if position else None,
        "current_longitude": position[1] if position else None,
        "route_destination_name": row.route_destination_name,
        "route_destination_latitude": row.route_destination_latitude,
        "route_destination_longitude": row.route_destination_longitude,
        "available_from": row.available_from.isoformat() if row.available_from else None,
        "available_until": row.available_until.isoformat() if row.available_until else None,
        "max_trip_duration_hours": str(row.max_trip_duration_hours) if row.max_trip_duration_hours else None,
        "cargo_restrictions": list(row.cargo_restrictions or []),
    }


def build_engine_config(overrides: Mapping[str, Any] | None = None) -> EngineConfig:
    """API-supplied knobs merged over the defaults; invalid values raise."""
    if not overrides:
        return DEFAULT_CONFIG
    annealing_kwargs = {
        key: overrides[key]
        for key in ("seed", "max_iterations", "replicas", "gamma_initial", "candidate_cloud_size")
        if overrides.get(key) is not None
    }
    if not annealing_kwargs:
        return DEFAULT_CONFIG
    from dataclasses import replace

    config = replace(DEFAULT_CONFIG, annealing=replace(DEFAULT_CONFIG.annealing, **annealing_kwargs))
    config.validate()
    return config


# ------------------------------------------------------------------- loading

def _try_advisory_lock(db: Session) -> bool:
    """Non-blocking advisory lock; True when acquired (or unverifiable)."""
    try:
        result = db.execute(
            text("SELECT pg_try_advisory_xact_lock(:key)"),
            {"key": _ADVISORY_LOCK_KEY},
        )
        value = result.scalar()
        return True if value is None else bool(value)
    except (SQLAlchemyError, AttributeError, NotImplementedError):
        # Test fakes / non-Postgres backends: rely on row locks + unique index.
        return True


def _load_eligible_rows(db: Session, transporter_id, shipment_ids, vehicle_ids, *, lock: bool):
    vehicle_query = select(ORMVehicle).where(ORMVehicle.status == VehicleStatus.available)
    shipment_query = select(ORMAShipment).where(ORMAShipment.status == ShipmentStatus.pending)
    if transporter_id is not None:
        vehicle_query = vehicle_query.where(ORMVehicle.transporter_id == transporter_id)
    if vehicle_ids is not None:
        vehicle_query = vehicle_query.where(ORMVehicle.id.in_(vehicle_ids))
    if shipment_ids is not None:
        shipment_query = shipment_query.where(ORMAShipment.id.in_(shipment_ids))
    vehicle_query = vehicle_query.order_by(ORMVehicle.id)
    shipment_query = shipment_query.order_by(ORMAShipment.id)
    if lock:
        vehicle_query = vehicle_query.with_for_update()
        shipment_query = shipment_query.with_for_update()
    vehicles = list(db.scalars(vehicle_query).all())
    active_trip_query = select(Trip).where(
        Trip.vehicle_id.in_([vehicle.id for vehicle in vehicles]),
        Trip.status.in_(
            (TripStatus.proposed, TripStatus.accepted, TripStatus.in_transit)
        ),
    )
    if lock:
        active_trip_query = active_trip_query.with_for_update()
    active_trip_rows = list(db.scalars(active_trip_query).all())
    active_vehicle_ids = {
        trip.vehicle_id
        for trip in active_trip_rows
        if trip.status
        in {TripStatus.proposed, TripStatus.accepted, TripStatus.in_transit}
    }
    vehicles = [vehicle for vehicle in vehicles if vehicle.id not in active_vehicle_ids]
    shipments = list(db.scalars(shipment_query).all())
    # In-transaction recheck: rows may have changed between SELECT snapshots.
    vehicles = [v for v in vehicles if v.status == VehicleStatus.available]
    shipments = [s for s in shipments if s.status == ShipmentStatus.pending]
    if vehicle_ids is not None and {vehicle.id for vehicle in vehicles} != vehicle_ids:
        raise OptimizationConflictError("Choose available vehicles from your fleet.")
    if shipment_ids is not None and {shipment.id for shipment in shipments} != shipment_ids:
        raise OptimizationConflictError("Choose pending shipments for the optimizer.")
    return shipments, vehicles


def load_lock_and_build_problem(
    db: Session, transporter_id: UUID | None = None,
    shipment_ids: set[UUID] | None = None, vehicle_ids: set[UUID] | None = None,
) -> tuple[Problem, list[ORMAShipment], list[ORMVehicle]]:
    """Lock eligible rows in a consistent order and build the engine Problem."""
    shipments, vehicles = _load_eligible_rows(db, transporter_id, shipment_ids, vehicle_ids, lock=True)
    payload = {
        "shipments": [shipment_payload(s) for s in shipments],
        "vehicles": [vehicle_payload(v) for v in vehicles],
        "reference_time": datetime.now(timezone.utc).isoformat(),
    }
    if not shipments:
        # No pending shipments is a valid state (empty run); parse_problem
        # requires a non-empty list, so build the Problem directly.
        from app.optimization.input_validation import parse_vehicle

        errors: list[str] = []
        engine_vehicles = tuple(parse_vehicle(vehicle_payload(v), errors) for v in vehicles)
        problem = Problem(
            shipments=(),
            vehicles=tuple(v for v in engine_vehicles if v is not None),
            reference_time=datetime.now(timezone.utc),
        )
        return problem, shipments, vehicles
    problem = parse_problem(payload)
    return problem, shipments, vehicles


def load_reoptimization_state(
    db: Session,
) -> tuple[Problem, list[ORMAShipment], list[ORMVehicle], Solution, dict[UUID, Trip], dict[UUID, str]]:
    """Load the state for re-optimization / return-load matching.

    Shipments that are pending OR assigned to a PROPOSED trip enter the engine
    problem as 'pending' (the engine applies its own dissolution semantics);
    shipments committed elsewhere (booked, in transit, accepted trips) keep
    their real status and are therefore ineligible — they can never be
    silently reassigned. Accepted/in-transit/completed trips are not loaded
    into the solution at all: they are protected.
    """
    from app.optimization.data_models import RouteStop, StopKind, VehicleAssignment
    from app.optimization.input_validation import parse_vehicle

    vehicles = list(
        db.scalars(
            select(ORMVehicle)
            .where(ORMVehicle.status == VehicleStatus.available)
            .order_by(ORMVehicle.id)
            .with_for_update()
        ).all()
    )
    # ALL shipments are loaded (any status): cancelled/in-transit ones keep
    # their real status (ineligible for new assignments) but remain visible so
    # proposed trips referencing them can be dissolved by the engine.
    shipment_rows = list(
        db.scalars(select(ORMAShipment).order_by(ORMAShipment.id).with_for_update()).all()
    )
    trips = list(
        db.scalars(select(Trip).where(Trip.status == TripStatus.proposed).order_by(Trip.id)).all()
    )
    proposed_trip_ids = {trip.id for trip in trips}
    proposed_orders = list(
        db.scalars(
            select(TripOrder).where(TripOrder.trip_id.in_(proposed_trip_ids))
        ).all()
    ) if proposed_trip_ids else []
    return_trip_ids = {
        order.trip_id
        for order in proposed_orders
        if bool(getattr(order, "is_return_leg", False))
    }
    # A return-extended trip is a fixed round trip, not an outbound proposal
    # that the outbound optimizer may dissolve or reorder.
    trips = [trip for trip in trips if trip.id not in return_trip_ids]

    in_proposed_trips: set[str] = set()
    trip_stops_by_trip: dict[UUID, list[TripStop]] = {}
    for trip in trips:
        stops = list(
            db.scalars(
                select(TripStop).where(TripStop.trip_id == trip.id).order_by(TripStop.stop_sequence)
            ).all()
        )
        trip_stops_by_trip[trip.id] = stops
        in_proposed_trips.update(str(stop.shipment_id) for stop in stops)

    errors: list[str] = []
    engine_shipments = []
    for row in shipment_rows:
        override = (
            "pending"
            if (row.status == ShipmentStatus.pending or str(row.id) in in_proposed_trips)
            else None
        )
        engine_shipments.append(shipment_payload(row, status_override=override))
    engine_vehicles = [vehicle_payload(v) for v in vehicles]
    reference_time = datetime.now(timezone.utc).isoformat()
    if engine_shipments:
        problem = parse_problem(
            {
                "shipments": engine_shipments,
                "vehicles": engine_vehicles,
                "reference_time": reference_time,
            }
        )
    else:
        engine_vehicles_parsed = [
            v
            for v in (parse_vehicle(vehicle_payload(v), errors) for v in vehicles)
            if v is not None
        ]
        problem = Problem(
            shipments=(),
            vehicles=tuple(engine_vehicles_parsed),
            reference_time=datetime.now(timezone.utc),
        )

    solution = Solution()
    trips_by_vehicle: dict[UUID, Trip] = {}
    statuses: dict[UUID, str] = {}
    for trip in trips:
        vehicle_id = trip.vehicle_id
        if vehicle_id not in {v.id for v in vehicles}:
            continue
        shipment_ids: list[str] = []
        sequence: list[RouteStop] = []
        picked: set[str] = set()
        valid = True
        for stop in trip_stops_by_trip.get(trip.id, []):
            sid = stop.shipment_id
            shipment = problem.shipment_map.get(str(sid))
            if shipment is None:
                valid = False
                break
            kind = StopKind.pickup if stop.stop_type == StopType.pickup else StopKind.delivery
            location = shipment.pickup if kind is StopKind.pickup else shipment.destination
            sequence.append(RouteStop(str(sid), kind, location, stop.location_name))
            if kind is StopKind.pickup:
                if str(sid) in picked:  # duplicate pickup stop: corrupt row
                    valid = False
                    break
                picked.add(str(sid))
                shipment_ids.append(str(sid))
        if not valid or not shipment_ids:
            continue
        try:
            assignment = VehicleAssignment(str(vehicle_id), tuple(shipment_ids), tuple(sequence))
        except ValueError:
            continue
        solution = solution.with_trip(assignment)
        trips_by_vehicle[vehicle_id] = trip
        # Engine id space is strings: keep trip_statuses keyed accordingly.
        statuses[str(vehicle_id)] = trip.status.value if trip.status else "proposed"
    return problem, shipment_rows, vehicles, solution, trips_by_vehicle, statuses


# ---------------------------------------------------------------- runner

def run_optimization(
    db: Session,
    requested_by: UUID,
    overrides: Mapping[str, Any] | None = None,
    distance_provider=None,
    *,
    transporter_id: UUID | None = None,
    shipment_ids: set[UUID] | None = None,
    vehicle_ids: set[UUID] | None = None,
) -> tuple[OptimizationRun, dict[str, Any]]:
    """Full optimization run inside the caller's transaction.

    Returns (OptimizationRun row, API-safe response dict). Raises
    OptimizationConflictError on lock contention or concurrent assignment.
    """
    started = datetime.now(timezone.utc)
    if not _try_advisory_lock(db):
        raise OptimizationConflictError("Another optimization run is in progress.")

    config = build_engine_config(overrides)
    if shipment_ids is None:
        _supersede_vehicle_proposals(db, transporter_id, vehicle_ids, requested_by)
    problem, shipment_rows, vehicle_rows = load_lock_and_build_problem(db, transporter_id, shipment_ids, vehicle_ids)

    run = OptimizationRun(
        algorithm_name="quantum_inspired_simulated_annealing",
        algorithm_version="qisa-1.0.0",
        status="running",
        requested_by=requested_by,
    )
    db.add(run)
    db.flush()

    if not problem.shipments:
        run.status = "completed"
        run.completed_at = datetime.now(timezone.utc)
        run.execution_time_ms = 0
        run.input_snapshot = _input_snapshot(problem, config)
        run.output_snapshot = {"status": "no_work", "trips": []}
        response = _run_response(run, trips_created=0, assigned=0, unassigned=0, reasons={})
        return run, response

    result, plans, allocations, reasons = _solve(problem, config, distance_provider)

    trip_rows = _persist_trips(
        db, run, problem, result, plans, allocations, shipment_rows, vehicle_rows
    )

    run.status = "completed"
    run.completed_at = datetime.now(timezone.utc)
    run.execution_time_ms = int((datetime.now(timezone.utc) - started).total_seconds() * 1000)
    run.objective_score = Decimal(str(round(result.best_energy, 6)))
    run.input_snapshot = _input_snapshot(problem, config)
    run.output_snapshot = {
        "status": result.status,
        "seed": config.annealing.seed,
        "stats": result.stats.as_dict(),
        "energy_breakdown": result.best_breakdown.as_dict(),
        "trips": [
            {
                "vehicle_id": vehicle_id,
                "shipment_ids": list(plan.shipment_ids),
                "distance_km": plan.total_route_distance_km,
            }
            for vehicle_id, plan in sorted(plans.items())
        ],
    }

    response = _run_response(
        run,
        trips_created=len(trip_rows),
        assigned=len(result.best_solution.assigned_shipment_ids()),
        unassigned=len(reasons),
        reasons=reasons,
    )
    return run, response


def auto_optimize_after_shipment(requested_by: UUID) -> None:
    """Rebuild open trip proposals after a new pending shipment is published."""
    from app.db.database import SessionLocal

    db = SessionLocal()
    try:
        _, response = run_optimization(db, requested_by=requested_by)
        db.commit()
        logger.info(
            "Auto-optimization after shipment creation completed: run=%s, trips=%s, assigned=%s",
            response["id"],
            response["trips_created"],
            response["shipments_assigned"],
        )
    except OptimizationConflictError as exc:
        db.rollback()
        logger.warning("Auto-optimization skipped because state changed concurrently: %s", exc)
    except Exception:
        db.rollback()
        logger.exception("Auto-optimization after shipment creation failed")
    finally:
        db.close()


def _solve(problem: Problem, config: EngineConfig, distance_provider=None):
    checker = ConstraintChecker(
        problem, config=config,
        distance_provider=distance_provider or HaversineProvider(
            circuity_factor=config.operations.road_circuity_factor,
            average_speed_kmh=config.operations.average_speed_kmh,
        ),
    )
    initial = build_initial_solution(problem, checker=checker, seed=config.annealing.seed)
    result = quantum_inspired_anneal(
        problem, config=config, checker=checker, initial_solution=initial.solution,
    )
    route_optimizer = RouteOptimizer(problem, config=config, checker=checker, distance_provider=checker.provider)
    plans = route_optimizer.optimize_solution(result.best_solution)
    allocator = CostAllocator(config=config, distance_provider=checker.provider)
    allocations = {vehicle_id: allocator.allocate_for_plan(plan, problem) for vehicle_id, plan in plans.items()}
    reasons = {
        sid: initial.unassigned_reasons.get(sid, "no feasible assignment found")
        for sid in result.best_solution.unassigned
    }
    return result, plans, allocations, reasons


def preview_optimization(
    db: Session, profile: Profile, shipment_ids: set[UUID], vehicle_ids: set[UUID], seed: int | None,
) -> dict[str, Any]:
    transporter_id = profile.id if profile.role.value == "transporter" else None
    shipments, vehicles = _load_eligible_rows(db, transporter_id, shipment_ids, vehicle_ids, lock=False)
    problem = parse_problem({
        "shipments": [shipment_payload(row) for row in shipments],
        "vehicles": [vehicle_payload(row) for row in vehicles],
        "reference_time": datetime.now(timezone.utc).isoformat(),
    })
    result, plans, allocations, reasons = _solve(problem, build_engine_config({"seed": seed}))
    trips = []
    for vehicle_id, plan in sorted(plans.items()):
        trips.append({
            **plan.metrics_dict(),
            "stops": plan.trip_stop_rows(),
            "cost": allocations[vehicle_id].as_dict(),
        })
    return {
        "trips": trips,
        "shipments_assigned": len(result.best_solution.assigned_shipment_ids()),
        "unassigned_reasons": reasons,
    }


def _input_snapshot(problem: Problem, config: EngineConfig) -> dict:
    return {
        "reference_time": problem.reference_time.isoformat(),
        "shipment_ids": [s.id for s in problem.shipments],
        "vehicle_ids": [v.id for v in problem.vehicles],
        "config": config.to_dict(),
    }


def _run_response(run: OptimizationRun, *, trips_created, assigned, unassigned, reasons) -> dict:
    return {
        "id": str(run.id),
        "algorithm_name": run.algorithm_name,
        "algorithm_version": run.algorithm_version,
        "status": run.status,
        "objective_score": float(run.objective_score) if run.objective_score is not None else None,
        "execution_time_ms": run.execution_time_ms,
        "trips_created": trips_created,
        "shipments_assigned": assigned,
        "shipments_unassigned": unassigned,
        "unassigned_reasons": reasons,
        "error_message": run.error_message,
        "created_at": run.created_at.isoformat() if run.created_at else None,
        "completed_at": run.completed_at.isoformat() if run.completed_at else None,
    }


def _persist_trips(
    db: Session,
    run: OptimizationRun,
    problem: Problem,
    result: QISAResult,
    plans,
    allocations,
    shipment_rows,
    vehicle_rows,
) -> list[Trip]:
    """Create Trip/TripOrder/TripStop/CostAllocation rows for every assigned
    trip. Rechecks shipment status immediately before writing."""
    vehicle_row_map = {str(v.id): v for v in vehicle_rows}
    shipment_row_map = {str(s.id): s for s in shipment_rows}
    created: list[Trip] = []
    for vehicle_id in sorted(plans):
        plan = plans[vehicle_id]
        if not plan.feasible:  # engine invariant; belt and braces
            raise RuntimeError(f"Refusing to persist infeasible plan for {vehicle_id}.")
        vehicle_row = vehicle_row_map[vehicle_id]
        allocation = allocations[vehicle_id]
        trip = Trip(
            vehicle_id=vehicle_row.id,
            optimization_run_id=run.id,
            status=TripStatus.proposed,
            total_distance_km=Decimal(str(round(plan.total_route_distance_km, 3))),
            estimated_duration_hours=Decimal(str(round(plan.total_duration_hours, 3))),
            estimated_total_cost=allocation.trip_cost,
            total_cargo_kg=sum(
                (problem.shipment_map[sid].quantity_kg for sid in plan.shipment_ids), Decimal(0)
            ),
        )
        db.add(trip)
        db.flush()
        amounts = {b.shipment_id: b.allocated_cost for b in allocation.breakdowns}
        trip_orders: list[TripOrder] = []
        for shipment_id in plan.shipment_ids:
            shipment_row = shipment_row_map[shipment_id]
            # Recheck inside the transaction: never assign a shipment that is
            # no longer pending (or already has an active assignment).
            if shipment_row.status != ShipmentStatus.pending:
                raise OptimizationConflictError(
                    f"Shipment {shipment_id} changed state during optimization."
                )
            order = TripOrder(
                trip_id=trip.id,
                shipment_id=shipment_row.id,
                assignment_status=AssignmentStatus.proposed,
            )
            trip_orders.append(order)
            db.add(order)
            shipment_row.status = ShipmentStatus.proposed
        db.flush()  # populate order ids before referencing them in allocations
        for index, row in enumerate(plan.trip_stop_rows(trip_id=None), start=1):
            shipment = problem.shipment_map[row["shipment_id"]]
            db.add(
                TripStop(
                    trip_id=trip.id,
                    shipment_id=shipment_row_map[row["shipment_id"]].id,
                    stop_type=StopType(row["stop_type"]),
                    stop_sequence=row["stop_sequence"],
                    location_name=row["location_name"],
                    latitude=row["latitude"],
                    longitude=row["longitude"],
                    planned_arrival=row["planned_arrival"],
                )
            )
        for order in trip_orders:
            amount = amounts.get(str(order.shipment_id))
            if amount is None:
                continue
            db.add(
                CostAllocation(
                    trip_order_id=order.id,
                    estimated_amount=amount,
                    allocation_method="quantity_distance",
                )
            )
        created.append(trip)
    return created


def _supersede_vehicle_proposals(
    db: Session,
    transporter_id: UUID | None,
    vehicle_ids: set[UUID] | None,
    requested_by: UUID,
) -> None:
    """Release open proposals in the selected fleet scope before rebuilding routes."""
    if vehicle_ids == set():
        return

    vehicle_query = select(ORMVehicle).where(ORMVehicle.status == VehicleStatus.available)
    if transporter_id is not None:
        vehicle_query = vehicle_query.where(ORMVehicle.transporter_id == transporter_id)
    if vehicle_ids is not None:
        vehicle_query = vehicle_query.where(ORMVehicle.id.in_(vehicle_ids))
    vehicles = list(
        db.scalars(vehicle_query.order_by(ORMVehicle.id).with_for_update()).all()
    )
    owned_vehicle_ids = {
        vehicle.id
        for vehicle in vehicles
        if (vehicle_ids is None or vehicle.id in vehicle_ids)
        and (transporter_id is None or vehicle.transporter_id == transporter_id)
        and vehicle.status == VehicleStatus.available
    }
    if vehicle_ids is not None and owned_vehicle_ids != vehicle_ids:
        return
    if not owned_vehicle_ids:
        return

    vehicle_names_by_transporter: dict[UUID, set[str]] = {}
    for vehicle in vehicles:
        if vehicle.id in owned_vehicle_ids and vehicle.vehicle_name:
            vehicle_names_by_transporter.setdefault(vehicle.transporter_id, set()).add(
                vehicle.vehicle_name.strip().upper()
            )
    proposal_vehicle_ids = set(owned_vehicle_ids)
    for owner_id, vehicle_names in vehicle_names_by_transporter.items():
        duplicate_vehicle_rows = list(
            db.scalars(
                select(ORMVehicle)
                .where(
                    ORMVehicle.transporter_id == owner_id,
                    func.upper(func.trim(ORMVehicle.vehicle_name)).in_(vehicle_names),
                )
                .order_by(ORMVehicle.id)
                .with_for_update()
            ).all()
        )
        proposal_vehicle_ids.update(
            vehicle.id
            for vehicle in duplicate_vehicle_rows
            if vehicle.transporter_id == owner_id
            and vehicle.vehicle_name
            and vehicle.vehicle_name.strip().upper() in vehicle_names
        )

    trips = list(
        db.scalars(
            select(Trip)
            .where(
                Trip.vehicle_id.in_(proposal_vehicle_ids),
                Trip.status == TripStatus.proposed,
            )
            .order_by(Trip.id)
            .with_for_update()
        ).all()
    )
    trips = [
        trip
        for trip in trips
        if trip.vehicle_id in proposal_vehicle_ids
        and trip.status == TripStatus.proposed
    ]
    if not trips:
        return

    trips_by_id = {trip.id: trip for trip in trips}
    orders = list(
        db.scalars(
            select(TripOrder)
            .where(TripOrder.trip_id.in_(trips_by_id))
            .order_by(TripOrder.id)
            .with_for_update()
        ).all()
    )
    orders = [order for order in orders if order.trip_id in trips_by_id]
    return_trip_ids = {
        order.trip_id
        for order in orders
        if bool(getattr(order, "is_return_leg", False))
    }
    trips = [trip for trip in trips if trip.id not in return_trip_ids]
    trips_by_id = {trip.id: trip for trip in trips}
    orders = [order for order in orders if order.trip_id in trips_by_id]
    shipment_ids = {order.shipment_id for order in orders}
    shipments = (
        list(
            db.scalars(
                select(ORMAShipment)
                .where(ORMAShipment.id.in_(shipment_ids))
                .order_by(ORMAShipment.id)
                .with_for_update()
            ).all()
        )
        if shipment_ids
        else []
    )
    shipments_by_id = {
        shipment.id: shipment
        for shipment in shipments
        if shipment.id in shipment_ids
    }
    if set(shipments_by_id) != shipment_ids:
        raise OptimizationConflictError(
            "An existing vehicle proposal is missing one or more shipments."
        )
    if any(order.assignment_status != AssignmentStatus.proposed for order in orders):
        raise OptimizationConflictError(
            "An existing vehicle proposal changed state; refresh before optimizing."
        )
    if any(
        shipment.status != ShipmentStatus.proposed
        for shipment in shipments_by_id.values()
    ):
        raise OptimizationConflictError(
            "An existing vehicle proposal changed state; refresh before optimizing."
        )

    for trip in trips:
        old_status = trip.status
        trip.status = TripStatus.rejected
        db.add(
            TripStatusHistory(
                trip_id=trip.id,
                old_status=old_status,
                new_status=TripStatus.rejected,
                changed_by=requested_by,
                notes="superseded by a refreshed optimization run",
            )
        )
    for order in orders:
        order.assignment_status = AssignmentStatus.released
    for shipment in shipments_by_id.values():
        shipment.status = ShipmentStatus.pending
    db.flush()


# ------------------------------------------------------- proposal decisions

def get_trip_or_404(db: Session, trip_id: UUID) -> Trip:
    trip = db.get(Trip, trip_id)
    if trip is None:
        raise LookupError("Trip not found.")
    return trip


def trip_shipment_rows(db: Session, trip: Trip) -> list[ORMAShipment]:
    """Shipments of one trip, locked. Filtered by the trip's own order rows so
    the result is exactly the trip's shipments (robust even where the test
    fakes ignore WHERE clauses)."""
    order_rows = list(
        db.scalars(select(TripOrder).where(TripOrder.trip_id == trip.id)).all()
    )
    order_shipment_ids = {order.shipment_id for order in order_rows}
    rows = list(
        db.scalars(
            select(ORMAShipment)
            .join(TripOrder, TripOrder.shipment_id == ORMAShipment.id)
            .where(TripOrder.trip_id == trip.id)
            .order_by(ORMAShipment.id)
            .with_for_update()
        ).all()
    )
    return [row for row in rows if row.id in order_shipment_ids]


def _vehicle_for_update(db: Session, vehicle_id: UUID) -> ORMVehicle | None:
    return db.scalar(
        select(ORMVehicle).where(ORMVehicle.id == vehicle_id).with_for_update()
    )


def _mini_problem(
    shipment_rows: list[ORMAShipment],
    vehicle_row: ORMVehicle,
    status_override: str | None = None,
) -> tuple[Problem, ConstraintChecker, RouteOptimizer]:
    payload = {
        "shipments": [shipment_payload(s, status_override=status_override) for s in shipment_rows],
        "vehicles": [vehicle_payload(vehicle_row)],
        "reference_time": datetime.now(timezone.utc).isoformat(),
    }
    problem = parse_problem(payload)
    checker = ConstraintChecker(problem)
    optimizer = RouteOptimizer(problem, checker=checker)
    return problem, checker, optimizer


def accept_trip_proposal(db: Session, trip: Trip, profile: Profile) -> Trip:
    """Transporter acceptance of a proposed trip, fully revalidated."""
    if trip.status != TripStatus.proposed:
        raise StaleProposalError("Only proposed trips can be accepted.")
    vehicle = _vehicle_for_update(db, trip.vehicle_id)
    if vehicle is None or vehicle.transporter_id != profile.id:
        raise LookupError("Trip not found for this transporter.")
    if vehicle.status != VehicleStatus.available:
        raise StaleProposalError("The trip's vehicle is no longer available.")
    shipment_rows = trip_shipment_rows(db, trip)
    order_rows = list(
        db.scalars(select(TripOrder).where(TripOrder.trip_id == trip.id)).all()
    )
    if len(shipment_rows) != len({order.shipment_id for order in order_rows}):
        raise StaleProposalError("Trip shipments no longer match the proposal.")
    for row in shipment_rows:
        if row.status != ShipmentStatus.proposed:
            raise StaleProposalError(
                f"Shipment {row.id} is no longer part of this proposal."
            )
    # Shipments committed to THIS trip are validated for feasibility, not
    # eligibility (they are 'proposed', committed here pending acceptance).
    stops = list(
        db.scalars(
            select(TripStop).where(TripStop.trip_id == trip.id).order_by(TripStop.stop_sequence)
        ).all()
    )
    return_order_ids = {
        order.shipment_id
        for order in order_rows
        if bool(getattr(order, "is_return_leg", False))
    }
    if not return_order_ids:
        problem, checker, _optimizer = _mini_problem(
            shipment_rows, vehicle, status_override="pending"
        )
        violations = checker.check_assignment(
            str(vehicle.id), _assignment_of(trip.vehicle_id, stops, problem)
        )
        if violations:
            raise StaleProposalError(
                "Proposal is no longer feasible: " + violations[0].message
            )
    else:
        outbound_rows = [row for row in shipment_rows if row.id not in return_order_ids]
        return_rows = [row for row in shipment_rows if row.id in return_order_ids]
        outbound_stops = [stop for stop in stops if not bool(getattr(stop, "is_return_leg", False))]
        return_stops = [stop for stop in stops if bool(getattr(stop, "is_return_leg", False))]
        outbound_problem, outbound_checker, outbound_optimizer = _mini_problem(
            outbound_rows, vehicle, status_override="pending"
        )
        outbound_plan = outbound_optimizer.optimize_trip(
            str(vehicle.id), tuple(str(row.id) for row in outbound_rows)
        )
        if not outbound_plan.feasible:
            raise StaleProposalError("The outbound part of this trip is no longer feasible.")
        outbound_violations = outbound_checker.check_assignment(
            str(vehicle.id),
            _assignment_of(trip.vehicle_id, outbound_stops, outbound_problem),
        )
        if outbound_violations:
            raise StaleProposalError(
                "The outbound part of this trip is no longer feasible: "
                + outbound_violations[0].message
            )

        if (
            vehicle.current_latitude is None
            or vehicle.current_longitude is None
            or vehicle.route_destination_latitude is None
            or vehicle.route_destination_longitude is None
        ):
            raise StaleProposalError("Saved route endpoints are required for the return leg.")
        return_vehicle_payload = vehicle_payload(vehicle)
        return_vehicle_payload.update(
            {
                "status": "available",
                "current_latitude": vehicle.route_destination_latitude,
                "current_longitude": vehicle.route_destination_longitude,
                "route_destination_latitude": vehicle.current_latitude,
                "route_destination_longitude": vehicle.current_longitude,
                "available_from": outbound_plan.end_time.isoformat(),
            }
        )
        if vehicle.max_trip_duration_hours is not None:
            remaining_duration = Decimal(vehicle.max_trip_duration_hours) - Decimal(
                str(outbound_plan.total_duration_hours)
            )
            if remaining_duration <= 0:
                raise StaleProposalError("The trip has no remaining time for a return leg.")
            return_vehicle_payload["max_trip_duration_hours"] = str(remaining_duration)
        return_problem = parse_problem(
            {
                "shipments": [
                    shipment_payload(row, status_override="pending")
                    for row in return_rows
                ],
                "vehicles": [return_vehicle_payload],
                "reference_time": datetime.now(timezone.utc).isoformat(),
            }
        )
        return_checker = ConstraintChecker(return_problem)
        return_violations = return_checker.check_assignment(
            str(vehicle.id),
            _assignment_of(trip.vehicle_id, return_stops, return_problem),
        )
        if return_violations:
            raise StaleProposalError(
                "The return part of this trip is no longer feasible: "
                + return_violations[0].message
            )
    old_status = trip.status
    trip.status = TripStatus.accepted
    trip.accepted_at = datetime.now(timezone.utc)
    orders_by_shipment = {order.shipment_id: order for order in order_rows}
    for shipment in shipment_rows:
        shipment.status = ShipmentStatus.booked
        orders_by_shipment[shipment.id].assignment_status = AssignmentStatus.accepted
    db.add(
        TripStatusHistory(
            trip_id=trip.id, old_status=old_status,
            new_status=TripStatus.accepted, changed_by=profile.id,
            notes="accepted via optimization proposal",
        )
    )
    return trip


def _assignment_of(vehicle_id: UUID, stops, problem: Problem):
    from app.optimization.data_models import RouteStop, StopKind, VehicleAssignment

    sequence = []
    for stop in sorted(stops, key=lambda s: s.stop_sequence):
        shipment = problem.shipment_map[str(stop.shipment_id)]
        kind = StopKind.pickup if stop.stop_type == StopType.pickup else StopKind.delivery
        location = shipment.pickup if kind is StopKind.pickup else shipment.destination
        sequence.append(RouteStop(str(stop.shipment_id), kind, location, stop.location_name))
    shipment_ids = tuple(dict.fromkeys(str(s.shipment_id) for s in stops))
    return VehicleAssignment(str(vehicle_id), shipment_ids, tuple(sequence))


def reject_trip_proposal(
    db: Session, trip: Trip, profile: Profile, reason: str | None = None
) -> list[ORMAShipment]:
    """Transporter rejection: release shipments to pending, record history,
    and attempt replacement proposals on OTHER transporters' vehicles.
    Returns the released shipment rows."""
    if trip.status != TripStatus.proposed:
        raise StaleProposalError("Only proposed trips can be rejected.")
    vehicle = _vehicle_for_update(db, trip.vehicle_id)
    if vehicle is None or vehicle.transporter_id != profile.id:
        raise LookupError("Trip not found for this transporter.")
    shipment_rows = trip_shipment_rows(db, trip)
    orders = list(
        db.scalars(select(TripOrder).where(TripOrder.trip_id == trip.id)).all()
    )
    old_status = trip.status
    trip.status = TripStatus.rejected
    for order in orders:
        if order.assignment_status in {
            AssignmentStatus.proposed, AssignmentStatus.accepted, AssignmentStatus.in_transit
        }:
            order.assignment_status = AssignmentStatus.released
    for row in shipment_rows:
        if row.status == ShipmentStatus.proposed:
            row.status = ShipmentStatus.pending
    db.add(
        TripStatusHistory(
            trip_id=trip.id, old_status=old_status,
            new_status=TripStatus.rejected, changed_by=profile.id,
            notes=reason or "rejected via optimization proposal",
        )
    )
    # Light replacement search: try to propose the released shipments on other
    # available vehicles (never the rejecting one). Full re-optimization is
    # available through the reoptimize endpoint.
    _search_replacements(db, shipment_rows, blocked_vehicle_id=vehicle.id)
    return shipment_rows


def _search_replacements(db: Session, shipment_rows, blocked_vehicle_id: UUID) -> list[Trip]:
    created: list[Trip] = []
    for shipment_row in shipment_rows:
        if shipment_row.status != ShipmentStatus.pending:
            continue
        vehicles = list(
            db.scalars(
                select(ORMVehicle)
                .where(
                    ORMVehicle.status == VehicleStatus.available,
                    ORMVehicle.id != blocked_vehicle_id,
                )
                .order_by(ORMVehicle.id)
                .with_for_update()
            ).all()
        )
        for vehicle_row in vehicles:
            payload = {
                "shipments": [shipment_payload(shipment_row)],
                "vehicles": [vehicle_payload(vehicle_row)],
                "reference_time": datetime.now(timezone.utc).isoformat(),
            }
            try:
                problem = parse_problem(payload)
            except Exception:
                continue
            checker = ConstraintChecker(problem)
            eligibility = checker.check_shipment_eligibility(problem.shipments[0])
            if eligibility:
                continue
            trips_for_vehicle = list(
                db.scalars(
                    select(Trip).where(
                        Trip.vehicle_id == vehicle_row.id,
                        Trip.status == TripStatus.proposed,
                    )
                ).all()
            )
            if trips_for_vehicle:
                continue  # extending existing proposed trips is Phase 10 scope
            problem, checker, optimizer = _mini_problem([shipment_row], vehicle_row)
            plan = optimizer.optimize_trip(str(vehicle_row.id), (str(shipment_row.id),))
            if not plan.feasible:
                continue
            trip = Trip(
                vehicle_id=vehicle_row.id,
                status=TripStatus.proposed,
                total_distance_km=Decimal(str(round(plan.total_route_distance_km, 3))),
                estimated_duration_hours=Decimal(str(round(plan.total_duration_hours, 3))),
                total_cargo_kg=shipment_row.quantity_kg,
            )
            db.add(trip)
            db.flush()
            db.add(
                TripOrder(
                    trip_id=trip.id, shipment_id=shipment_row.id,
                    assignment_status=AssignmentStatus.proposed,
                )
            )
            shipment_row.status = ShipmentStatus.proposed
            for row in plan.trip_stop_rows(trip_id=None):
                db.add(
                    TripStop(
                        trip_id=trip.id, shipment_id=shipment_row.id,
                        stop_type=StopType(row["stop_type"]),
                        stop_sequence=row["stop_sequence"],
                        location_name=row["location_name"],
                        latitude=row["latitude"], longitude=row["longitude"],
                        planned_arrival=row["planned_arrival"],
                    )
                )
            created.append(trip)
            break
    return created


def build_proposal_detail(db: Session, trip: Trip) -> dict:
    """API-safe proposal detail: stops, per-shipment allocations (estimated
    and confirmed kept separate)."""
    stops = list(
        db.scalars(
            select(TripStop).where(TripStop.trip_id == trip.id).order_by(TripStop.stop_sequence)
        ).all()
    )
    orders = list(
        db.scalars(select(TripOrder).where(TripOrder.trip_id == trip.id)).all()
    )
    shipment_ids = {order.shipment_id for order in orders}
    return_leg_by_shipment = {
        order.shipment_id: bool(getattr(order, "is_return_leg", False))
        for order in orders
    }
    shipments = (
        list(
            db.scalars(
                select(ORMAShipment).where(ORMAShipment.id.in_(shipment_ids))
            ).all()
        )
        if shipment_ids
        else []
    )
    allocations = list(
        db.scalars(
            select(CostAllocation).where(
                CostAllocation.trip_order_id.in_([order.id for order in orders])
            )
        ).all()
        if orders
        else []
    )
    vehicle = db.get(ORMVehicle, trip.vehicle_id)
    allocation_by_order = {a.trip_order_id: a for a in allocations}
    return {
        "trip_id": str(trip.id),
        "vehicle_id": str(trip.vehicle_id),
        "optimization_run_id": str(trip.optimization_run_id) if trip.optimization_run_id else None,
        "status": trip.status.value if trip.status else "proposed",
        "shipment_ids": sorted({str(order.shipment_id) for order in orders}),
        "shipments": [
            {
                "shipment_id": str(shipment.id),
                "goods_type": shipment.goods_type,
                "quantity_kg": float(shipment.quantity_kg),
                "pickup_location": shipment.pickup_location,
                "destination": shipment.destination,
                "is_return_leg": return_leg_by_shipment.get(shipment.id, False),
            }
            for shipment in sorted(shipments, key=lambda row: str(row.id))
        ],
        "total_distance_km": float(trip.total_distance_km) if trip.total_distance_km is not None else None,
        "estimated_duration_hours": (
            float(trip.estimated_duration_hours)
            if trip.estimated_duration_hours is not None
            else None
        ),
        "estimated_total_cost": float(trip.estimated_total_cost) if trip.estimated_total_cost is not None else None,
        "total_cargo_kg": float(trip.total_cargo_kg) if trip.total_cargo_kg is not None else None,
        "requires_acceptance": (trip.status == TripStatus.proposed),
        "route_origin": (
            {
                "name": vehicle.current_location_name or "Route start",
                "latitude": vehicle.current_latitude,
                "longitude": vehicle.current_longitude,
            }
            if vehicle is not None
            and vehicle.current_latitude is not None
            and vehicle.current_longitude is not None
            else None
        ),
        "route_destination": (
            {
                "name": vehicle.route_destination_name or "Route destination",
                "latitude": vehicle.route_destination_latitude,
                "longitude": vehicle.route_destination_longitude,
            }
            if vehicle is not None
            and vehicle.route_destination_latitude is not None
            and vehicle.route_destination_longitude is not None
            else None
        ),
        "stops": [
            {
                "shipment_id": str(stop.shipment_id),
                "stop_type": stop.stop_type.value,
                "stop_sequence": stop.stop_sequence,
                "location_name": stop.location_name,
                "latitude": stop.latitude,
                "longitude": stop.longitude,
                "planned_arrival": stop.planned_arrival.isoformat() if stop.planned_arrival else None,
                "is_return_leg": bool(getattr(stop, "is_return_leg", False)),
            }
            for stop in stops
        ],
        "allocations": [
            {
                "shipment_id": str(order.shipment_id),
                "estimated_amount": (
                    float(allocation_by_order[order.id].estimated_amount)
                    if order.id in allocation_by_order
                    else None
                ),
                "final_amount": (
                    float(allocation_by_order[order.id].final_amount)
                    if order.id in allocation_by_order
                    and allocation_by_order[order.id].final_amount is not None
                    else None
                ),
                "allocation_method": (
                    allocation_by_order[order.id].allocation_method
                    if order.id in allocation_by_order
                    else None
                ),
            }
            for order in orders
        ],
    }


# ------------------------------------------------------------ reoptimization

def reoptimize(db: Session, profile: Profile, disruptions_payload: list[dict]) -> dict:
    """Phase 8 engine over the current DB state; persists revised proposals."""
    if not _try_advisory_lock(db):
        raise OptimizationConflictError("Another optimization run is in progress.")
    problem, shipment_rows, vehicle_rows, solution, trips_by_vehicle, statuses = (
        load_reoptimization_state(db)
    )
    vehicle_row_map = {str(v.id): v for v in vehicle_rows}

    disruptions = tuple(
        Disruption(
            kind=item["kind"],
            shipment_ids=tuple(str(sid) for sid in item.get("shipment_ids", [])),
            vehicle_ids=tuple(str(vid) for vid in item.get("vehicle_ids", [])),
            transporter_ids=tuple(str(tid) for tid in item.get("transporter_ids", [])),
            reason=item.get("reason") or "",
        )
        for item in disruptions_payload
    )
    engine = ReoptimizationEngine(config=DEFAULT_CONFIG, distance_provider=self_provider(problem))
    result = engine.handle(
        ReoptimizationRequest(
            problem=problem, solution=solution, trip_statuses=statuses,
            disruptions=disruptions,
            existing_history=(),
        )
    )

    dissolved: list[UUID] = []

    def _dissolve_trip(trip: Trip) -> None:
        old_status = trip.status
        trip.status = TripStatus.cancelled
        orders = list(
            db.scalars(select(TripOrder).where(TripOrder.trip_id == trip.id)).all()
        )
        for order in orders:
            if order.assignment_status in {
                AssignmentStatus.proposed, AssignmentStatus.accepted, AssignmentStatus.in_transit
            }:
                order.assignment_status = AssignmentStatus.released
        db.add(
            TripStatusHistory(
                trip_id=trip.id, old_status=old_status,
                new_status=TripStatus.cancelled, changed_by=profile.id,
                notes="dissolved by re-optimization",
            )
        )
        dissolved.append(trip.id)

    # 1. Trips the engine explicitly marked affected.
    for vehicle_id in result.affected_trips:
        trip = trips_by_vehicle.get(UUID(vehicle_id))
        if trip is not None and trip.status == TripStatus.proposed:
            _dissolve_trip(trip)

    # 2. Every other proposed trip whose members the engine re-planned. The
    # engine re-solves the whole pending + proposed-trip-member space, so an
    # unchanged assignment is still re-persisted as a fresh proposed trip;
    # the old trip must be dissolved first or the one-active-trip-per-shipment
    # invariant and the persistence status check both break.
    assigned_ids = set(result.final_solution.assigned_shipment_ids())
    removed_ids = set(result.removed_shipments)
    for trip in trips_by_vehicle.values():
        if trip.status != TripStatus.proposed or trip.id in dissolved:
            continue
        member_ids = {
            str(o.shipment_id)
            for o in db.scalars(select(TripOrder).where(TripOrder.trip_id == trip.id)).all()
            if o.shipment_id is not None
        }
        if member_ids & (assigned_ids | removed_ids):
            _dissolve_trip(trip)

    # Release every shipment whose proposed trip was dissolved in this call —
    # not only disruption-scope removals. Replacement proposals created after
    # a rejection are proposed trips too, and the engine may re-plan their
    # members; persistence requires them to be pending again.
    dissolved_ids = set(dissolved)
    if dissolved_ids:
        released_orders = db.scalars(
            select(TripOrder).where(TripOrder.trip_id.in_(dissolved_ids))
        ).all()
        released_shipment_ids = {
            str(o.shipment_id)
            for o in released_orders
            if o.assignment_status == AssignmentStatus.released and o.shipment_id is not None
        }
    else:
        released_shipment_ids = set()
    for shipment_row in shipment_rows:
        sid = str(shipment_row.id)
        if shipment_row.status == ShipmentStatus.proposed and (
            sid in result.removed_shipments or sid in released_shipment_ids
        ):
            shipment_row.status = ShipmentStatus.pending

    revised_ids = _persist_revised_proposals(db, result, problem, vehicle_row_map)
    return {
        "status": result.status,
        "affected_trips": [str(trips_by_vehicle[UUID(vid)].id) if UUID(vid) in trips_by_vehicle else vid
                           for vid in result.affected_trips],
        "protected_trips": [str(trips_by_vehicle[UUID(vid)].id) if UUID(vid) in trips_by_vehicle else vid
                            for vid in result.protected_trips],
        "manual_conflicts": [
            {"vehicle_id": vid, "reason": reason} for vid, reason in result.manual_conflicts
        ],
        "removed_shipments": list(result.removed_shipments),
        "revised_trip_ids": revised_ids,
        "unassigned_reasons": result.unassigned_reasons,
        "qisa_used": result.qisa_used,
    }


def self_provider(problem: Problem):
    return HaversineProvider(
        circuity_factor=DEFAULT_CONFIG.operations.road_circuity_factor,
        average_speed_kmh=DEFAULT_CONFIG.operations.average_speed_kmh,
    )


def _persist_revised_proposals(db: Session, result, problem, vehicle_row_map) -> list[UUID]:
    # The session runs with autoflush=False, so the pending-shipments query
    # below would not see status transitions made earlier in this transaction
    # (e.g. shipments released from dissolved proposed trips) without an
    # explicit flush.
    db.flush()
    created_ids: list[UUID] = []
    checker = ConstraintChecker(problem)
    route_optimizer = RouteOptimizer(problem, checker=checker)
    allocator = CostAllocator(config=DEFAULT_CONFIG)
    shipment_row_map = {str(s.id): s for s in (
        db.scalars(select(ORMAShipment).where(ORMAShipment.status == ShipmentStatus.pending)).all()
    )}
    for proposal in result.revised_proposals:
        vehicle_row = vehicle_row_map.get(proposal.vehicle_id)
        if vehicle_row is None or not proposal.plan.feasible:
            continue
        trip = Trip(
            vehicle_id=vehicle_row.id,
            status=TripStatus.proposed,
            total_distance_km=Decimal(str(round(proposal.plan.total_route_distance_km, 3))),
            estimated_duration_hours=Decimal(str(round(proposal.plan.total_duration_hours, 3))),
            estimated_total_cost=proposal.estimated_total_cost,
            total_cargo_kg=sum(
                (problem.shipment_map[sid].quantity_kg for sid in proposal.shipment_ids), Decimal(0)
            ),
        )
        db.add(trip)
        db.flush()
        for shipment_id in proposal.shipment_ids:
            shipment_row = shipment_row_map.get(shipment_id)
            if shipment_row is None or shipment_row.status != ShipmentStatus.pending:
                raise OptimizationConflictError(
                    f"Shipment {shipment_id} changed state during re-optimization."
                )
            db.add(
                TripOrder(
                    trip_id=trip.id, shipment_id=shipment_row.id,
                    assignment_status=AssignmentStatus.proposed,
                )
            )
            shipment_row.status = ShipmentStatus.proposed
        for row in proposal.plan.trip_stop_rows(trip_id=None):
            db.add(
                TripStop(
                    trip_id=trip.id,
                    shipment_id=shipment_row_map[row["shipment_id"]].id,
                    stop_type=StopType(row["stop_type"]),
                    stop_sequence=row["stop_sequence"],
                    location_name=row["location_name"],
                    latitude=row["latitude"], longitude=row["longitude"],
                    planned_arrival=row["planned_arrival"],
                )
            )
        created_ids.append(trip.id)
    return created_ids


# ------------------------------------------------------------- return loads

def list_return_load_proposals(db: Session, profile: Profile, trip_id: UUID | None = None) -> list[dict]:
    """Generate return-load proposals on the fly for the transporter's trips.
    Nothing is persisted and nothing is assigned."""
    problem, _shipment_rows, vehicle_rows, solution, trips_by_vehicle, _statuses = (
        load_reoptimization_state(db)
    )
    vehicle_row_map = {str(v.id): v for v in vehicle_rows}
    if not solution.trips:
        return []
    optimizer = ReturnLoadOptimizer(
        problem, checker=ConstraintChecker(problem), distance_provider=self_provider(problem)
    )
    matches = optimizer.find_return_loads(solution)
    out = []
    for proposal in matches.proposals:
        if profile.role.value == "transporter":
            vehicle_row = vehicle_row_map.get(proposal.vehicle_id)
            if vehicle_row is None or vehicle_row.transporter_id != profile.id:
                continue
        trip_row = trips_by_vehicle.get(UUID(proposal.vehicle_id))
        out.append(
            {
                "proposal_id": proposal.proposal_id,
                "vehicle_id": proposal.vehicle_id,
                "trip_id": str(trip_row.id) if trip_row else None,
                "shipment_id": proposal.shipment_id,
                "status": proposal.status,
                "requires_transporter_acceptance": proposal.requires_transporter_acceptance,
                "corridor_deviation_km": proposal.corridor_deviation_km,
                "additional_distance_km": proposal.additional_distance_km,
                "additional_duration_hours": proposal.additional_duration_hours,
                "capacity_utilization_after": proposal.capacity_utilization_after,
                "estimated_revenue": float(proposal.estimated_revenue),
                "score": proposal.score.total,
            }
        )
    return out


def _return_journey_for_trip(
    db: Session,
    trip: Trip,
    profile: Profile,
) -> tuple[dict[str, Any], ReturnJourneyPlan | None] | None:
    if trip.status not in {TripStatus.proposed, TripStatus.accepted}:
        return None
    vehicle = db.get(ORMVehicle, trip.vehicle_id)
    if (
        vehicle is None
        or (
            profile.role.value == "transporter"
            and vehicle.transporter_id != profile.id
        )
    ):
        raise LookupError("Trip not found for this transporter.")

    orders = list(
        db.scalars(select(TripOrder).where(TripOrder.trip_id == trip.id)).all()
    )
    return_orders = [order for order in orders if bool(getattr(order, "is_return_leg", False))]
    if return_orders:
        return_stops = list(
            db.scalars(
                select(TripStop)
                .where(
                    TripStop.trip_id == trip.id,
                    TripStop.is_return_leg.is_(True),
                )
                .order_by(TripStop.stop_sequence)
            ).all()
        )
        return_shipment_ids = {order.shipment_id for order in return_orders}
        return_shipments = list(
            db.scalars(
                select(ORMAShipment).where(ORMAShipment.id.in_(return_shipment_ids))
            ).all()
        )
        return_plan = {
            "trip_id": str(trip.id),
            "vehicle_id": str(vehicle.id),
            "status": "accepted" if trip.status == TripStatus.accepted else "proposed",
            "requires_transporter_acceptance": False,
            "origin": {
                "name": vehicle.route_destination_name or "Trip destination",
                "latitude": vehicle.route_destination_latitude,
                "longitude": vehicle.route_destination_longitude,
            },
            "destination": {
                "name": vehicle.current_location_name or "Home",
                "latitude": vehicle.current_latitude,
                "longitude": vehicle.current_longitude,
            },
            "shipment_ids": sorted(str(sid) for sid in return_shipment_ids),
            "shipments": [
                {
                    "shipment_id": str(shipment.id),
                    "goods_type": shipment.goods_type,
                    "quantity_kg": float(shipment.quantity_kg),
                    "pickup_location": shipment.pickup_location,
                    "destination": shipment.destination,
                }
                for shipment in return_shipments
            ],
            "stops": [
                {
                    "shipment_id": str(stop.shipment_id),
                    "stop_type": stop.stop_type.value,
                    "stop_sequence": sequence,
                    "location_name": stop.location_name,
                    "latitude": stop.latitude,
                    "longitude": stop.longitude,
                    "planned_arrival": (
                        stop.planned_arrival.isoformat() if stop.planned_arrival else None
                    ),
                }
                for sequence, stop in enumerate(return_stops, start=1)
            ],
            "estimated_distance_km": None,
            "estimated_duration_hours": None,
            "estimated_revenue": None,
            "estimated_operating_cost": None,
            "estimated_profit": None,
            "corridor_deviation_km": None,
        }
        return return_plan, None

    outbound_orders = [order for order in orders if order not in return_orders]
    if not outbound_orders:
        return None
    outbound_ids = {order.shipment_id for order in outbound_orders}
    outbound_rows = list(
        db.scalars(
            select(ORMAShipment).where(ORMAShipment.id.in_(outbound_ids))
        ).all()
    )
    if len(outbound_rows) != len(outbound_ids):
        raise StaleProposalError("The outbound trip's shipments are no longer available.")

    if (
        vehicle.current_latitude is None
        or vehicle.current_longitude is None
    ):
        return None
    home = GeoPoint(float(vehicle.current_latitude), float(vehicle.current_longitude))
    destination = None
    if (
        vehicle.route_destination_latitude is not None
        and vehicle.route_destination_longitude is not None
    ):
        destination = GeoPoint(
            float(vehicle.route_destination_latitude),
            float(vehicle.route_destination_longitude),
        )
    else:
        outbound_stops = list(
            db.scalars(
                select(TripStop)
                .where(
                    TripStop.trip_id == trip.id,
                    TripStop.is_return_leg.is_(False),
                    TripStop.stop_type == StopType.delivery,
                )
                .order_by(TripStop.stop_sequence.desc())
            ).all()
        )
        if outbound_stops:
            destination = GeoPoint(
                float(outbound_stops[0].latitude),
                float(outbound_stops[0].longitude),
            )
    if destination is None:
        return None

    pending_rows = list(
        db.scalars(
            select(ORMAShipment).where(ORMAShipment.status == ShipmentStatus.pending)
        ).all()
    )
    active_assignment_rows = list(
        db.scalars(
            select(TripOrder)
            .join(Trip, Trip.id == TripOrder.trip_id)
            .where(
                Trip.status.in_(
                    (TripStatus.proposed, TripStatus.accepted, TripStatus.in_transit)
                )
            )
        ).all()
    )
    already_assigned = {
        order.shipment_id
        for order in active_assignment_rows
        if order.trip_id != trip.id
    }
    candidates = [
        row for row in pending_rows
        if row.id not in already_assigned and row.id not in outbound_ids
    ]
    all_rows = {row.id: row for row in outbound_rows}
    all_rows.update({row.id: row for row in candidates})

    engine_vehicle = vehicle_payload(vehicle)
    engine_vehicle["status"] = "available"
    payload = {
        "shipments": [
            shipment_payload(row, status_override="pending")
            for row in all_rows.values()
        ],
        "vehicles": [engine_vehicle],
        "reference_time": datetime.now(timezone.utc).isoformat(),
    }
    problem = parse_problem(payload)
    checker = ConstraintChecker(problem)
    outbound_optimizer = RouteOptimizer(problem, checker=checker)
    outbound_plan = outbound_optimizer.optimize_trip(
        str(vehicle.id), tuple(sorted(str(sid) for sid in outbound_ids))
    )
    if not outbound_plan.feasible:
        raise StaleProposalError("The outbound trip is no longer feasible.")

    return_start = outbound_plan.end_time
    if vehicle.return_available_from and vehicle.return_available_from > return_start:
        return_start = vehicle.return_available_from
    max_duration = None
    if vehicle.max_trip_duration_hours is not None:
        remaining = Decimal(vehicle.max_trip_duration_hours) - Decimal(
            str(outbound_plan.total_duration_hours)
        )
        if remaining <= 0:
            return None
        max_duration = remaining

    optimizer = ReturnLoadOptimizer(
        problem,
        checker=checker,
        distance_provider=self_provider(problem),
    )
    journey = optimizer.optimize_return_journey(
        str(vehicle.id),
        tuple(problem.shipment_map[str(row.id)] for row in candidates),
        origin=destination,
        destination=home,
        start_time=return_start,
        max_duration_hours=max_duration,
    )
    if journey is None:
        return None

    shipment_map = {str(row.id): row for row in candidates}
    return (
        {
            "proposal_id": (
                f"return-journey:{trip.id}:"
                + ",".join(journey.shipment_ids)
            ),
            "trip_id": str(trip.id),
            "vehicle_id": str(vehicle.id),
            "status": "proposed",
            "requires_transporter_acceptance": True,
            "origin": {
                "name": vehicle.route_destination_name or "Trip destination",
                "latitude": destination.latitude,
                "longitude": destination.longitude,
            },
            "destination": {
                "name": vehicle.current_location_name or "Home",
                "latitude": home.latitude,
                "longitude": home.longitude,
            },
            "shipment_ids": list(journey.shipment_ids),
            "shipments": [
                {
                    "shipment_id": shipment_id,
                    "goods_type": shipment_map[shipment_id].goods_type,
                    "quantity_kg": float(shipment_map[shipment_id].quantity_kg),
                    "pickup_location": shipment_map[shipment_id].pickup_location,
                    "destination": shipment_map[shipment_id].destination,
                }
                for shipment_id in journey.shipment_ids
            ],
            "stops": [
                {
                    "shipment_id": stop.shipment_id,
                    "stop_type": stop.kind.value,
                    "stop_sequence": sequence,
                    "location_name": stop.location_name,
                    "latitude": stop.location.latitude,
                    "longitude": stop.location.longitude,
                    "planned_arrival": (
                        journey.route.planned_arrivals[stop.key].isoformat()
                        if stop.key in journey.route.planned_arrivals
                        else None
                    ),
                }
                for sequence, stop in enumerate(journey.route.stop_sequence, start=1)
            ],
            "estimated_distance_km": round(journey.route.total_route_distance_km, 3),
            "estimated_duration_hours": round(journey.route.total_duration_hours, 3),
            "estimated_revenue": float(journey.estimated_revenue),
            "estimated_operating_cost": float(journey.estimated_operating_cost),
            "estimated_profit": float(journey.estimated_profit),
            "corridor_deviation_km": journey.corridor_deviation_km,
        },
        journey,
    )


def get_return_journey_proposal(
    db: Session,
    trip: Trip,
    profile: Profile,
) -> dict | None:
    result = _return_journey_for_trip(db, trip, profile)
    return result[0] if result is not None else None


def accept_return_journey(
    db: Session,
    trip: Trip,
    profile: Profile,
    shipment_ids: list[UUID],
) -> dict:
    if trip.status not in {TripStatus.proposed, TripStatus.accepted}:
        raise StaleProposalError("This trip can no longer accept a return journey.")
    vehicle = _vehicle_for_update(db, trip.vehicle_id)
    if vehicle is None or vehicle.transporter_id != profile.id:
        raise LookupError("Trip not found for this transporter.")
    if len(set(shipment_ids)) != len(shipment_ids):
        raise StaleProposalError("Return shipment IDs must be unique.")

    orders = list(
        db.scalars(select(TripOrder).where(TripOrder.trip_id == trip.id)).all()
    )
    if any(bool(getattr(order, "is_return_leg", False)) for order in orders):
        raise StaleProposalError("A return journey has already been accepted for this trip.")
    shipment_rows = list(
        db.scalars(
            select(ORMAShipment)
            .where(ORMAShipment.id.in_(shipment_ids))
            .order_by(ORMAShipment.id)
            .with_for_update()
        ).all()
    )
    if len(shipment_rows) != len(shipment_ids) or any(
        row.status != ShipmentStatus.pending for row in shipment_rows
    ):
        raise StaleProposalError("One or more return shipments are no longer available.")

    proposal = _return_journey_for_trip(db, trip, profile)
    if proposal is None:
        raise StaleProposalError("No feasible return journey is currently available.")
    proposal_data, journey = proposal
    if set(proposal_data["shipment_ids"]) != {str(sid) for sid in shipment_ids}:
        raise StaleProposalError("The optimized return proposal changed; refresh and try again.")

    original_stops = list(
        db.scalars(
            select(TripStop)
            .where(TripStop.trip_id == trip.id)
            .order_by(TripStop.stop_sequence)
        ).all()
    )
    next_sequence = max((stop.stop_sequence for stop in original_stops), default=0) + 1
    existing_trip_shipments = trip_shipment_rows(db, trip)
    shipment_by_id = {str(row.id): row for row in shipment_rows}
    accepted_status = trip.status == TripStatus.accepted
    shipment_status = ShipmentStatus.booked if accepted_status else ShipmentStatus.proposed
    assignment_status = (
        AssignmentStatus.accepted if accepted_status else AssignmentStatus.proposed
    )
    for shipment_id in journey.shipment_ids:
        row = shipment_by_id[shipment_id]
        row.status = shipment_status
        db.add(
            TripOrder(
                trip_id=trip.id,
                shipment_id=row.id,
                assignment_status=assignment_status,
                is_return_leg=True,
            )
        )
    for row in journey.route.trip_stop_rows(trip_id=trip.id):
        db.add(
            TripStop(
                trip_id=trip.id,
                shipment_id=shipment_by_id[row["shipment_id"]].id,
                stop_type=StopType(row["stop_type"]),
                stop_sequence=next_sequence + row["stop_sequence"] - 1,
                location_name=row["location_name"],
                latitude=row["latitude"],
                longitude=row["longitude"],
                planned_arrival=row["planned_arrival"],
                is_return_leg=True,
            )
        )

    original_distance = float(trip.total_distance_km or 0)
    original_duration = float(trip.estimated_duration_hours or 0)
    trip.total_distance_km = Decimal(
        str(round(original_distance + journey.route.total_route_distance_km, 3))
    )
    trip.estimated_duration_hours = Decimal(
        str(round(original_duration + journey.route.total_duration_hours, 3))
    )
    trip.estimated_total_cost = Decimal(str(trip.estimated_total_cost or 0)) + journey.estimated_operating_cost
    outbound_weight = sum(
        (row.quantity_kg for row in existing_trip_shipments),
        Decimal(0),
    )
    trip.total_cargo_kg = max(outbound_weight, journey.route.peak_load_kg)
    return {
        "trip_id": str(trip.id),
        "status": "return_journey_accepted",
        "shipment_ids": list(journey.shipment_ids),
        "requires_shipper_booking": not accepted_status,
    }


def accept_return_load(db: Session, trip: Trip, profile: Profile, shipment_id: UUID) -> dict:
    """Explicit transporter acceptance: extend the PROPOSED trip with the
    return shipment after full revalidation. Nothing happens without this call."""
    if trip.status != TripStatus.proposed:
        raise StaleProposalError("Return loads can only extend proposed trips.")
    vehicle = _vehicle_for_update(db, trip.vehicle_id)
    if vehicle is None or vehicle.transporter_id != profile.id:
        raise LookupError("Trip not found for this transporter.")
    shipment_row = db.get(ORMAShipment, shipment_id)
    if shipment_row is None or shipment_row.status != ShipmentStatus.pending:
        raise StaleProposalError("Return shipment is no longer available.")
    existing_rows = trip_shipment_rows(db, trip)
    if shipment_row in existing_rows:
        raise StaleProposalError("Shipment already belongs to this trip.")
    problem, checker, optimizer = _mini_problem(
        [*existing_rows, shipment_row], vehicle, status_override="pending"
    )
    plan = optimizer.optimize_trip(str(vehicle.id), tuple(str(s.id) for s in [*existing_rows, shipment_row]))
    if not plan.feasible:
        raise StaleProposalError(
            "Return load no longer feasible: "
            + (plan.violations[0].message if plan.violations else "infeasible route")
        )
    # Persist the extension: replace stops, add the order, update totals.
    for stop in list(db.scalars(select(TripStop).where(TripStop.trip_id == trip.id)).all()):
        db.delete(stop)
    existing_order_ids = {
        order.shipment_id
        for order in db.scalars(select(TripOrder).where(TripOrder.trip_id == trip.id)).all()
    }
    if shipment_row.id not in existing_order_ids:
        db.add(
            TripOrder(
                trip_id=trip.id, shipment_id=shipment_row.id,
                assignment_status=AssignmentStatus.proposed,
            )
        )
    shipment_row.status = ShipmentStatus.proposed
    shipment_row_map = {str(s.id): s for s in [*existing_rows, shipment_row]}
    for row in plan.trip_stop_rows(trip_id=None):
        db.add(
            TripStop(
                trip_id=trip.id,
                shipment_id=shipment_row_map[row["shipment_id"]].id,
                stop_type=StopType(row["stop_type"]),
                stop_sequence=row["stop_sequence"],
                location_name=row["location_name"],
                latitude=row["latitude"], longitude=row["longitude"],
                planned_arrival=row["planned_arrival"],
            )
        )
    trip.total_distance_km = Decimal(str(round(plan.total_route_distance_km, 3)))
    trip.estimated_duration_hours = Decimal(str(round(plan.total_duration_hours, 3)))
    trip.total_cargo_kg = sum((s.quantity_kg for s in [*existing_rows, shipment_row]), Decimal(0))
    return {
        "trip_id": str(trip.id),
        "shipment_id": str(shipment_row.id),
        "status": "proposed_extended",
        "requires_shipper_booking": True,
    }



