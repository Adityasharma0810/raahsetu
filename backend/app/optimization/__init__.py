"""RaahSetu optimization engine.

Pure, independently testable optimization logic. This package imports neither
FastAPI nor SQLAlchemy; the bridge to ORM rows and HTTP lives in
``service.py`` and ``app.api.routes.optimization``.

Algorithm: Quantum-Inspired Simulated Annealing (QISA) — a classical
simulation of quantum annealing (path-integral Monte Carlo style) with a
transverse-field tunneling channel and path-integral replicas. No quantum
hardware is involved and no quantum advantage is claimed.
"""

from app.optimization.configuration import DEFAULT_CONFIG, EngineConfig
from app.optimization.data_models import (
    GeoPoint,
    ObjectiveComponents,
    Problem,
    RouteStop,
    Shipment,
    Solution,
    StopKind,
    Vehicle,
    VehicleAssignment,
)

__all__ = [
    "DEFAULT_CONFIG",
    "EngineConfig",
    "GeoPoint",
    "ObjectiveComponents",
    "Problem",
    "RouteStop",
    "Shipment",
    "Solution",
    "StopKind",
    "Vehicle",
    "VehicleAssignment",
]
