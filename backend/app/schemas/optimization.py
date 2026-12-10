"""Pydantic schemas for the optimization API.

Additive only: existing trip/booking/shipment contracts are untouched.
"""

from datetime import datetime
from typing import Optional
from uuid import UUID

from pydantic import BaseModel, Field

from app.schemas.common import DecimalNumber


class OptimizationRunRequest(BaseModel):
    """Optional tuning knobs; everything else uses engine defaults."""

    seed: Optional[int] = Field(default=None, ge=0, le=2**31 - 1)
    max_iterations: Optional[int] = Field(default=None, ge=1, le=500_000)
    replicas: Optional[int] = Field(default=None, ge=1, le=16)
    gamma_initial: Optional[float] = Field(default=None, ge=0)
    candidate_cloud_size: Optional[int] = Field(default=None, ge=1, le=10)
    shipment_ids: set[UUID] | None = Field(default=None, min_length=1, max_length=50)
    vehicle_ids: set[UUID] | None = Field(default=None, min_length=1, max_length=20)


class OptimizationPreviewRequest(BaseModel):
    shipment_ids: set[UUID] = Field(min_length=1, max_length=50)
    vehicle_ids: set[UUID] = Field(min_length=1, max_length=20)
    seed: Optional[int] = Field(default=None, ge=0, le=2**31 - 1)


class OptimizationRunResponse(BaseModel):
    id: UUID
    algorithm_name: str
    algorithm_version: Optional[str] = None
    status: Optional[str] = None
    objective_score: Optional[DecimalNumber] = None
    execution_time_ms: Optional[int] = None
    trips_created: int = 0
    shipments_assigned: int = 0
    shipments_unassigned: int = 0
    unassigned_reasons: dict[str, str] = {}
    error_message: Optional[str] = None
    created_at: Optional[datetime] = None
    completed_at: Optional[datetime] = None


class TripStopOut(BaseModel):
    shipment_id: UUID
    stop_type: str
    stop_sequence: int
    location_name: str
    latitude: float
    longitude: float
    planned_arrival: Optional[datetime] = None


class CostAllocationOut(BaseModel):
    shipment_id: UUID
    estimated_amount: DecimalNumber
    final_amount: Optional[DecimalNumber] = None
    allocation_method: Optional[str] = None


class TripProposalDetail(BaseModel):
    trip_id: UUID
    vehicle_id: UUID
    optimization_run_id: Optional[UUID] = None
    status: str
    shipment_ids: list[UUID]
    total_distance_km: Optional[DecimalNumber] = None
    estimated_duration_hours: Optional[DecimalNumber] = None
    estimated_total_cost: Optional[DecimalNumber] = None
    total_cargo_kg: Optional[DecimalNumber] = None
    capacity_utilization: Optional[float] = None
    stops: list[TripStopOut] = []
    allocations: list[CostAllocationOut] = []
    requires_acceptance: bool = True


class DisruptionIn(BaseModel):
    kind: str = Field(..., description="shipment_cancelled | shipment_unavailable | trip_rejected | vehicle_unavailable | transporter_unavailable | constraints_changed")
    shipment_ids: list[UUID] = []
    vehicle_ids: list[UUID] = []
    transporter_ids: list[UUID] = []
    reason: Optional[str] = None


class ReoptimizeRequest(BaseModel):
    disruptions: list[DisruptionIn] = Field(min_length=1)


class ReoptimizeResponse(BaseModel):
    status: str
    affected_trips: list[UUID] = []
    protected_trips: list[UUID] = []
    manual_conflicts: list[dict] = []
    removed_shipments: list[UUID] = []
    revised_trip_ids: list[UUID] = []
    unassigned_reasons: dict[str, str] = {}
    qisa_used: bool = False


class ReturnLoadProposalOut(BaseModel):
    proposal_id: str
    vehicle_id: UUID
    trip_id: Optional[UUID] = None
    shipment_id: UUID
    status: str = "proposed"
    requires_transporter_acceptance: bool = True
    corridor_deviation_km: float
    additional_distance_km: float
    additional_duration_hours: float
    capacity_utilization_after: float
    estimated_revenue: DecimalNumber
    score: float


class ReturnLoadDecision(BaseModel):
    reason: Optional[str] = None


class ReturnJourneyAcceptance(BaseModel):
    shipment_ids: list[UUID] = Field(min_length=1, max_length=8)
