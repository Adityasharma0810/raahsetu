"""Deterministic synthetic benchmark datasets for the RaahSetu optimizer.

Every dataset is generated from a fixed seed with ``random.Random``; the full
generation configuration is embedded in the output so any run can be
reproduced exactly. Variety per the Phase 10 spec: clustered + dispersed
geography, varied quantities, deadlines/windows, vehicle capacities and
availability windows, cargo-compatibility pressure (perishables, hazmat,
livestock), and a small controlled fraction of infeasible shipments
(expired deadlines) so unassigned-reporting is exercised.

Distances in benchmarks come from the DeterministicTestProvider
(Manhattan-on-degree-grid): fully reproducible across machines. It is a
synthetic metric, NOT a road-distance claim.
"""

from __future__ import annotations

import random
from dataclasses import asdict, dataclass, field
from datetime import datetime, timedelta, timezone

GOODS_ROTATION = [
    ("vegetables", True),
    ("grains", False),
    ("milk", True),
    ("fertilizer", False),
    ("livestock", False),
    ("cotton", False),
]

VEHICLE_PROFILES = [
    {"vehicle_type": "tempo", "capacity_kg": "1000", "restrictions": ()},
    {"vehicle_type": "truck", "capacity_kg": "2000", "restrictions": ()},
    {"vehicle_type": "truck", "capacity_kg": "3500", "restrictions": ("no_hazmat",)},
    {"vehicle_type": "refrigerated", "capacity_kg": "2000", "restrictions": ()},
    {"vehicle_type": "trailer", "capacity_kg": "5000", "restrictions": ("no_cold_chain",)},
]


@dataclass(frozen=True)
class DatasetConfig:
    name: str
    n_shipments: int
    n_vehicles: int
    seed: int
    n_clusters: int
    dispersed_fraction: float
    urgent_fraction: float
    infeasible_fraction: float
    unavailable_vehicle_fraction: float
    reference_time: str
    km_per_degree: float = 111.195
    notes: str = ""


@dataclass
class Dataset:
    config: DatasetConfig
    shipments: list[dict]
    vehicles: list[dict]

    def payload(self) -> dict:
        return {
            "shipments": self.shipments,
            "vehicles": self.vehicles,
            "reference_time": self.config.reference_time,
        }


def generate_dataset(
    name: str,
    n_shipments: int,
    n_vehicles: int,
    seed: int,
    *,
    n_clusters: int = 3,
    dispersed_fraction: float = 0.3,
    urgent_fraction: float = 0.2,
    infeasible_fraction: float = 0.05,
    unavailable_vehicle_fraction: float = 0.1,
    reference_time: str | None = None,
    notes: str = "",
) -> Dataset:
    """Deterministically build a benchmark dataset payload."""
    rng = random.Random(seed)
    ref = reference_time or "2026-06-01T06:00:00+00:00"
    ref_dt = datetime.fromisoformat(ref)

    cluster_centers = [
        (round(rng.uniform(12.4, 14.6), 3), round(rng.uniform(76.0, 77.8), 3))
        for _ in range(n_clusters)
    ]

    shipments: list[dict] = []
    for index in range(n_shipments):
        shipment_id = f"s{index + 1:04d}"
        goods_type, is_perishable = GOODS_ROTATION[index % len(GOODS_ROTATION)]
        if rng.random() < dispersed_fraction:
            pickup = (round(rng.uniform(12.0, 15.0), 3), round(rng.uniform(75.5, 78.3), 3))
            destination = (round(rng.uniform(12.0, 15.0), 3), round(rng.uniform(75.5, 78.3), 3))
        else:
            center = rng.choice(cluster_centers)
            pickup = (
                round(center[0] + rng.uniform(-0.4, 0.4), 3),
                round(center[1] + rng.uniform(-0.4, 0.4), 3),
            )
            # Deliveries gravitate to another cluster (inter-cluster freight).
            other = rng.choice(cluster_centers)
            destination = (
                round(other[0] + rng.uniform(-0.3, 0.3), 3),
                round(other[1] + rng.uniform(-0.3, 0.3), 3),
            )
        quantity = rng.choice([50, 100, 150, 200, 300, 400, 500, 700, 900])
        pickup_offset = round(rng.uniform(0.0, 6.0), 2)
        window_hours = round(rng.uniform(10.0, 30.0), 2)
        infeasible = rng.random() < infeasible_fraction
        if infeasible:
            window_hours = round(rng.uniform(0.2, 0.8), 2)  # impossible deadline
        urgency = "urgent" if rng.random() < urgent_fraction else "normal"
        shipments.append(
            {
                "id": shipment_id,
                "shipper_id": f"shipper-{(index % 5) + 1}",
                "pickup_location": f"pickup-{shipment_id}",
                "pickup_latitude": pickup[0],
                "pickup_longitude": pickup[1],
                "destination": f"dest-{shipment_id}",
                "destination_latitude": destination[0],
                "destination_longitude": destination[1],
                "goods_type": goods_type,
                "quantity_kg": str(quantity),
                "is_perishable": is_perishable,
                "urgency": urgency,
                "pickup_time": (ref_dt + timedelta(hours=pickup_offset)).isoformat(),
                "delivery_deadline": (
                    ref_dt + timedelta(hours=pickup_offset + window_hours)
                ).isoformat(),
                "vehicle_preference": None,
                "status": "pending",
                "_infeasible_by_design": infeasible,
            }
        )

    vehicles: list[dict] = []
    for index in range(n_vehicles):
        profile = VEHICLE_PROFILES[index % len(VEHICLE_PROFILES)]
        unavailable = rng.random() < unavailable_vehicle_fraction and n_vehicles > 2
        base = rng.choice(cluster_centers)
        vehicles.append(
            {
                "id": f"v{index + 1:02d}",
                "transporter_id": f"transporter-{(index % 3) + 1}",
                "vehicle_type": profile["vehicle_type"],
                "capacity_kg": profile["capacity_kg"],
                "status": "unavailable" if unavailable else "available",
                "current_latitude": round(base[0] + rng.uniform(-0.2, 0.2), 3),
                "current_longitude": round(base[1] + rng.uniform(-0.2, 0.2), 3),
                "available_from": (ref_dt + timedelta(hours=0)).isoformat(),
                "available_until": (ref_dt + timedelta(hours=48)).isoformat(),
                "max_trip_duration_hours": rng.choice(["18", "24", "30", None]),
                "cargo_restrictions": list(profile["restrictions"]),
            }
        )

    config = DatasetConfig(
        name=name,
        n_shipments=n_shipments,
        n_vehicles=n_vehicles,
        seed=seed,
        n_clusters=n_clusters,
        dispersed_fraction=dispersed_fraction,
        urgent_fraction=urgent_fraction,
        infeasible_fraction=infeasible_fraction,
        unavailable_vehicle_fraction=unavailable_vehicle_fraction,
        reference_time=ref,
        notes=notes,
    )
    return Dataset(config=config, shipments=shipments, vehicles=vehicles)


def standard_datasets() -> list[Dataset]:
    """The four benchmark sizes from the Phase 10 spec (fixed seeds)."""
    return [
        generate_dataset("small", 10, 3, seed=42),
        generate_dataset("medium", 25, 5, seed=42),
        generate_dataset("large", 50, 10, seed=42),
        generate_dataset("stress", 100, 20, seed=42),
    ]
