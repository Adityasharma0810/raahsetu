"""Cargo compatibility rules.

Determines whether two shipments may share a vehicle and whether a shipment
may ride a given vehicle, based on:
- goods-type classification into cargo tags
- pairwise incompatible tag combinations
- vehicle prohibition tokens (the vehicles.cargo_restrictions JSONB column)
- optional per-shipment vehicle preference (vehicle_preference vs vehicle_type)

Every check returns a CompatibilityResult with a machine-readable reason so
unassigned shipments can be explained to users.
"""

from __future__ import annotations

from dataclasses import dataclass

from app.optimization.data_models import Shipment, Vehicle

# Canonical goods-type -> cargo tags. Unknown goods types fall back to {"general"}.
GOODS_TYPE_TAGS: dict[str, frozenset[str]] = {
    "vegetables": frozenset({"produce"}),
    "fruits": frozenset({"produce"}),
    "grains": frozenset({"dry_bulk"}),
    "rice": frozenset({"dry_bulk"}),
    "wheat": frozenset({"dry_bulk"}),
    "pulses": frozenset({"dry_bulk"}),
    "milk": frozenset({"dairy", "liquid", "cold_chain"}),
    "dairy": frozenset({"dairy", "cold_chain"}),
    "meat": frozenset({"cold_chain", "food"}),
    "fish": frozenset({"cold_chain", "food"}),
    "fertilizer": frozenset({"chemical"}),
    "pesticides": frozenset({"chemical", "hazmat"}),
    "seeds": frozenset({"general"}),
    "cotton": frozenset({"general"}),
    "sugarcane": frozenset({"produce"}),
    "edible_oil": frozenset({"liquid", "food"}),
    "fuel": frozenset({"liquid", "hazmat"}),
    "livestock": frozenset({"livestock"}),
}

# Tag pairs that must never share one vehicle.
INCOMPATIBLE_TAG_PAIRS: frozenset[frozenset[str]] = frozenset(
    {
        frozenset({"hazmat", "produce"}),
        frozenset({"hazmat", "cold_chain"}),
        frozenset({"hazmat", "food"}),
        frozenset({"hazmat", "dairy"}),
        frozenset({"livestock", "produce"}),
        frozenset({"livestock", "cold_chain"}),
        frozenset({"livestock", "food"}),
        frozenset({"chemical", "produce"}),
    }
)

# Vehicle prohibition tokens -> tags they forbid.
RESTRICTION_FORBIDDEN_TAGS: dict[str, frozenset[str]] = {
    "no_cold_chain": frozenset({"cold_chain"}),
    "no_hazmat": frozenset({"hazmat"}),
    "no_livestock": frozenset({"livestock"}),
    "no_liquid": frozenset({"liquid"}),
    "no_chemical": frozenset({"chemical"}),
    "dry_only": frozenset({"liquid", "cold_chain"}),
}


@dataclass(frozen=True)
class CompatibilityResult:
    """Outcome of a compatibility check. reason is None when ok."""

    ok: bool
    reason: str | None = None

    @classmethod
    def incompatible(cls, reason: str) -> "CompatibilityResult":
        return cls(ok=False, reason=reason)


def goods_tags(shipment: Shipment) -> frozenset[str]:
    """Classify a shipment's goods into cargo tags (deterministic, lowercase)."""
    key = shipment.goods_type.strip().lower().replace(" ", "_")
    tags = set(GOODS_TYPE_TAGS.get(key, frozenset({"general"})))
    if shipment.is_perishable:
        tags.add("cold_chain")
    return frozenset(tags)


def check_shipment_pair(a: Shipment, b: Shipment) -> CompatibilityResult:
    """Can these two shipments legally share one vehicle?

    A rule pair {X, Y} is violated when one shipment carries X while the
    other carries Y (a mixed load), regardless of what else each carries.
    """
    tags_a, tags_b = goods_tags(a), goods_tags(b)
    for x, y in (tuple(p) for p in INCOMPATIBLE_TAG_PAIRS):
        if (x in tags_a and y in tags_b) or (y in tags_a and x in tags_b):
            return CompatibilityResult.incompatible(
                f"cannot mix {a.goods_type} with {b.goods_type} (rule: no {x} with {y})"
            )
    return CompatibilityResult(ok=True)


def check_vehicle_restriction(shipment: Shipment, vehicle: Vehicle) -> CompatibilityResult:
    """May this shipment ride this vehicle at all (cargo rules + preference)?"""
    tags = goods_tags(shipment)
    for restriction in vehicle.cargo_restrictions:
        forbidden = RESTRICTION_FORBIDDEN_TAGS.get(restriction.strip().lower())
        if forbidden and (tags & forbidden):
            return CompatibilityResult.incompatible(
                f"vehicle {vehicle.id} restriction '{restriction}' forbids cargo tags "
                f"{sorted(tags & forbidden)} of shipment {shipment.id}"
            )
    if shipment.vehicle_preference is not None:
        preferred = _normalized_vehicle_type(shipment.vehicle_preference)
        actual = _normalized_vehicle_type(vehicle.vehicle_type)
        if preferred is not None and preferred != actual:
            return CompatibilityResult.incompatible(
                f"shipment {shipment.id} requires vehicle type "
                f"'{shipment.vehicle_preference.strip().lower()}', "
                f"vehicle {vehicle.id} is '{vehicle.vehicle_type}'"
            )
    return CompatibilityResult(ok=True)


def _normalized_vehicle_type(value: str) -> str | None:
    """Canonicalize UI labels and API values before comparing vehicle types."""
    token = "".join(character for character in value.casefold() if character.isalnum())
    if token in {"", "any", "anyavailable", "anyavailablevehicle"}:
        return None
    return {
        "5tonnetruck": "truck",
    }.get(token, token)
