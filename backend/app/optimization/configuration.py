"""Central configuration for the RaahSetu optimization engine.

Every tunable parameter lives here so that a run is fully reproducible: the
serialized configuration is stored in ``optimization_runs.input_snapshot``
alongside the random seed. Units are documented on every field.
"""

from __future__ import annotations

from dataclasses import asdict, dataclass, field
from decimal import Decimal


@dataclass(frozen=True)
class ObjectiveWeights:
    """Weights applied to normalized objective (energy) components.

    All weights are dimensionless because components are normalized before
    weighting. Higher weight == the engine cares more about that component.
    """

    distance_km: float = 1.0  # per km of total loaded route distance
    vehicle_cost: float = 50.0  # per vehicle trip used (fixed deployment cost)
    deadline_penalty: float = 1000.0  # per hour of predicted lateness (soft term; hard checker still rejects impossible deadlines)
    empty_return_km: float = 0.8  # per km of empty repositioning / return travel
    unassigned: float = 5000.0  # per shipment left unassigned
    underutilization: float = 10.0  # per used vehicle per unit of unused capacity fraction (0..1)
    waiting_hours: float = 20.0  # per hour of vehicle waiting at stops
    detour_km: float = 0.5  # per km of route length beyond the sum of direct shipment distances
    estimated_profit: float = 3.0  # per normalized rate-card estimated net profit


@dataclass(frozen=True)
class OperationsConfig:
    """Operational constants used by routing, timing and distance estimation."""

    average_speed_kmh: float = 40.0  # planning speed, km per hour
    loading_unloading_minutes: int = 30  # handling time per physical stop visit, minutes
    max_en_route_stops: int = 3  # additional physical visits beyond the route endpoints
    en_route_stop_extension_minutes: int = 30  # added trip-time allowance per en-route stop
    max_en_route_extension_minutes: int = 120  # total added trip-time allowance
    max_route_deviation_km: float = 30.0  # maximum distance from a saved route corridor
    route_corridor_samples: int = 16
    max_waiting_minutes: int = 90  # waiting counted in the objective is capped at this, minutes
    road_circuity_factor: float = 1.25  # haversine-to-road-distance multiplier (straight line is NOT road distance)


@dataclass(frozen=True)
class CostConfig:
    """Rate card. Vehicles in the DB carry no per-km rate column, so rates are
    configurable here until a schema change is explicitly approved."""

    currency: str = "INR"
    default_per_km_rate: Decimal = Decimal("25")  # currency units per km
    per_km_rates_by_vehicle_type: dict[str, Decimal] = field(
        default_factory=lambda: {
            "tempo": Decimal("18"),
            "truck": Decimal("28"),
            "trailer": Decimal("40"),
            "refrigerated": Decimal("38"),
        }
    )
    fixed_cost_per_trip: Decimal = Decimal("500")  # per vehicle trip, currency units
    standalone_estimate_multiplier: Decimal = Decimal("1.35")  # standalone (single-shipment) transport estimate multiplier used for savings


@dataclass(frozen=True)
class AnnealingConfig:
    """QISA parameters. See docs/optimization/PHASE0_AUDIT.md section 8."""

    seed: int = 42
    initial_temperature: float = 100.0  # energy units
    final_temperature: float = 0.01  # energy units
    cooling_rate: float = 0.95  # geometric factor per temperature step, 0 < rate < 1
    iterations_per_temperature: int = 50
    max_iterations: int = 20000  # total Metropolis steps across all replicas
    max_runtime_seconds: float = 30.0  # wall-clock cap
    replicas: int = 4  # path-integral replica count (Trotter-number-like), >= 1
    gamma_initial: float = 20.0  # transverse field strength at start (energy units); 0 disables tunneling
    gamma_final: float = 0.05  # transverse field at end; must be <= gamma_initial
    gamma_cooling_rate: float = 0.97  # geometric factor per temperature step for gamma
    tunneling_move_probability: float = 0.15  # fraction of steps that use the tunneling (transverse-field) operator
    candidate_cloud_size: int = 3  # superposition-inspired candidate sampling: candidates sampled per move before collapse


@dataclass(frozen=True)
class NormalizationScales:
    """Characteristic scales used to normalize objective components before
    weighting, so weights are dimensionless and comparable across units.

    distance_km:      characteristic loaded route distance, km
    vehicle_count:    per-vehicle scale (1.0 = count vehicles directly)
    deadline_hours:   characteristic lateness, hours
    empty_return_km:  characteristic empty-return distance, km
    unassigned_count: per-shipment scale (1.0 = count shipments directly)
    underutilization: unused-capacity fraction scale (1.0 keeps 0..1 range)
    waiting_hours:    characteristic waiting time, hours
    detour_km:        characteristic detour distance, km
    estimated_profit:   rate-card estimated net profit, currency units
    """

    distance_km: float = 100.0
    vehicle_count: float = 1.0
    deadline_hours: float = 8.0
    empty_return_km: float = 50.0
    unassigned_count: float = 1.0
    underutilization: float = 1.0
    waiting_hours: float = 2.0
    detour_km: float = 50.0
    estimated_profit: float = 1000.0


@dataclass(frozen=True)
class ReturnLoadConfig:
    """Return-load matching thresholds and scoring weights.

    Deviation thresholds are in km, measured with the configured
    DistanceProvider against sampled points along the return corridor
    (never straight-line-only proximity).
    """

    enabled: bool = True
    max_pickup_deviation_km: float = 30.0  # candidate pickup to return corridor, km
    max_delivery_deviation_km: float = 30.0  # candidate delivery to return corridor, km
    corridor_samples: int = 8  # interpolation samples along the return corridor
    max_proposals_per_vehicle: int = 3
    # Scoring weights (lower total score = better candidate).
    weight_extra_distance: float = 1.0
    weight_deviation: float = 0.8
    weight_extra_duration: float = 0.3
    weight_utilization_gain: float = 0.5  # subtracted: higher utilization gain improves rank
    weight_deadline_slack: float = 0.2  # subtracted: more slack improves rank
    weight_estimated_revenue: float = 0.5  # subtracted: more revenue improves rank
    # Normalization scales for the score components.
    scale_extra_distance_km: float = 50.0
    scale_deviation_km: float = 20.0
    scale_extra_duration_hours: float = 2.0
    scale_deadline_slack_hours: float = 12.0
    scale_estimated_revenue: float = 1000.0

    def validate(self) -> None:
        if self.corridor_samples < 2:
            raise ValueError("corridor_samples must be >= 2.")
        if self.max_proposals_per_vehicle < 1:
            raise ValueError("max_proposals_per_vehicle must be >= 1.")
        if self.max_pickup_deviation_km < 0 or self.max_delivery_deviation_km < 0:
            raise ValueError("deviation thresholds must be >= 0.")
        for name in (
            "weight_extra_distance", "weight_deviation", "weight_extra_duration",
            "weight_utilization_gain", "weight_deadline_slack", "weight_estimated_revenue",
        ):
            if getattr(self, name) < 0:
                raise ValueError(f"{name} must be >= 0.")
        for name in (
            "scale_extra_distance_km", "scale_deviation_km", "scale_extra_duration_hours",
            "scale_deadline_slack_hours", "scale_estimated_revenue",
        ):
            if getattr(self, name) <= 0:
                raise ValueError(f"{name} must be > 0.")


@dataclass(frozen=True)
class EngineConfig:
    """Aggregate engine configuration."""

    weights: ObjectiveWeights = field(default_factory=ObjectiveWeights)
    operations: OperationsConfig = field(default_factory=OperationsConfig)
    costs: CostConfig = field(default_factory=CostConfig)
    annealing: AnnealingConfig = field(default_factory=AnnealingConfig)
    scales: NormalizationScales = field(default_factory=NormalizationScales)
    return_loads: ReturnLoadConfig = field(default_factory=ReturnLoadConfig)
    max_shipments_per_trip: int = 8
    max_stops_per_trip: int = 16

    def validate(self) -> None:
        """Raise ValueError on any internally inconsistent setting."""
        a = self.annealing
        if a.initial_temperature <= 0:
            raise ValueError("initial_temperature must be > 0.")
        if a.final_temperature <= 0:
            raise ValueError("final_temperature must be > 0.")
        if a.initial_temperature <= a.final_temperature:
            raise ValueError("initial_temperature must be greater than final_temperature.")
        if not 0 < a.cooling_rate < 1:
            raise ValueError("cooling_rate must be strictly between 0 and 1.")
        if a.iterations_per_temperature < 1 or a.max_iterations < 1:
            raise ValueError("iterations_per_temperature and max_iterations must be >= 1.")
        if a.replicas < 1:
            raise ValueError("replicas must be >= 1.")
        if a.gamma_initial < 0 or a.gamma_final < 0:
            raise ValueError("gamma values must be >= 0 (0 disables tunneling).")
        if a.gamma_final > a.gamma_initial:
            raise ValueError("gamma_final must be <= gamma_initial.")
        if not 0 < a.gamma_cooling_rate <= 1:
            raise ValueError("gamma_cooling_rate must be in (0, 1].")
        if not 0 <= a.tunneling_move_probability <= 1:
            raise ValueError("tunneling_move_probability must be in [0, 1].")
        if a.candidate_cloud_size < 1:
            raise ValueError("candidate_cloud_size must be >= 1.")
        if a.max_runtime_seconds <= 0:
            raise ValueError("max_runtime_seconds must be > 0.")
        o = self.operations
        if o.average_speed_kmh <= 0:
            raise ValueError("average_speed_kmh must be > 0.")
        if o.loading_unloading_minutes < 0:
            raise ValueError("loading_unloading_minutes must be >= 0.")
        if o.max_en_route_stops < 0:
            raise ValueError("max_en_route_stops must be >= 0.")
        if o.en_route_stop_extension_minutes < 0:
            raise ValueError("en_route_stop_extension_minutes must be >= 0.")
        if o.max_en_route_extension_minutes < 0:
            raise ValueError("max_en_route_extension_minutes must be >= 0.")
        if o.max_route_deviation_km < 0:
            raise ValueError("max_route_deviation_km must be >= 0.")
        if o.route_corridor_samples < 1:
            raise ValueError("route_corridor_samples must be >= 1.")
        if o.road_circuity_factor < 1:
            raise ValueError("road_circuity_factor must be >= 1 (road distance >= straight line).")
        if self.max_shipments_per_trip < 1 or self.max_stops_per_trip < 2:
            raise ValueError("max_shipments_per_trip >= 1 and max_stops_per_trip >= 2 required.")
        w = self.weights
        for name, value in asdict(w).items():
            if value < 0:
                raise ValueError(f"Objective weight {name} must be >= 0.")
        self.return_loads.validate()

    def per_km_rate(self, vehicle_type: str) -> Decimal:
        """Rate for a vehicle type, falling back to the default rate."""
        return self.costs.per_km_rates_by_vehicle_type.get(
            vehicle_type.strip().lower(), self.costs.default_per_km_rate
        )

    def to_dict(self) -> dict:
        """JSON-safe snapshot for optimization_runs.input_snapshot."""
        data = asdict(self)
        costs = data["costs"]
        for key in ("default_per_km_rate", "fixed_cost_per_trip", "standalone_estimate_multiplier"):
            costs[key] = str(costs[key])
        costs["per_km_rates_by_vehicle_type"] = {
            k: str(v) for k, v in costs["per_km_rates_by_vehicle_type"].items()
        }
        return data

    @classmethod
    def from_dict(cls, data: dict) -> "EngineConfig":
        """Rebuild a config from to_dict output (reproducibility of past runs)."""
        raw = dict(data)
        costs = dict(raw.get("costs", {}))
        for key in ("default_per_km_rate", "fixed_cost_per_trip", "standalone_estimate_multiplier"):
            if key in costs:
                costs[key] = Decimal(str(costs[key]))
        if "per_km_rates_by_vehicle_type" in costs:
            costs["per_km_rates_by_vehicle_type"] = {
                k: Decimal(str(v)) for k, v in costs["per_km_rates_by_vehicle_type"].items()
            }
        raw["costs"] = costs
        for section_name, section_cls in (
            ("weights", ObjectiveWeights),
            ("operations", OperationsConfig),
            ("annealing", AnnealingConfig),
            ("costs", CostConfig),
            ("scales", NormalizationScales),
            ("return_loads", ReturnLoadConfig),
        ):
            if section_name in raw:
                raw[section_name] = section_cls(**raw[section_name])
        return cls(**raw)


DEFAULT_CONFIG = EngineConfig()
