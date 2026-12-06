"""Illustrative price estimate.

A direct port of ``MockGeo.distanceKm`` and ``PriceBreakdown.illustrative`` in
the Flutter app, so the figure the assistant quotes matches the review screen.
This is NOT a binding price: every caller must label it an estimate.
"""

from __future__ import annotations

import math
from dataclasses import asdict, dataclass

from app.assistant.locations import BY_ID, Location

_KNOWN_DISTANCES_KM: dict[str, float] = {
    "hoskote|tumakuru": 148, "devanahalli|tumakuru": 105,
    "doddaballapur|tumakuru": 78, "nelamangala|tumakuru": 66,
    "bengaluru|tumakuru": 96, "chikkaballapur|tumakuru": 132,
    "bengaluru|hoskote": 34, "devanahalli|hoskote": 38,
    "doddaballapur|hoskote": 46, "chikkaballapur|hoskote": 48,
    "hoskote|nelamangala": 58, "bengaluru|devanahalli": 42,
    "chikkaballapur|devanahalli": 32, "devanahalli|doddaballapur": 24,
    "devanahalli|nelamangala": 44, "doddaballapur|nelamangala": 26,
    "bengaluru|doddaballapur": 40, "bengaluru|nelamangala": 25,
    "chikkaballapur|nelamangala": 78, "bengaluru|chikkaballapur": 62,
    "bengaluru|ramanagara": 50, "bengaluru|jigani": 32,
    "bengaluru|whitefield": 24, "bengaluru|peenya": 16,
    "bengaluru|bidadi": 30, "bengaluru|magadi": 44,
    "hoskote|whitefield": 26, "hoskote|ramanagara": 74,
    "chikkaballapur|doddaballapur": 56, "ramanagara|tumakuru": 86,
    "jigani|whitefield": 34, "bidadi|jigani": 28,
    "hoskote|peenya": 42, "doddaballapur|whitefield": 54,
    "magadi|nelamangala": 32,
}


def _round(value: float) -> int:
    """Dart's ``double.round()``: halves round away from zero."""
    return int(math.floor(abs(value) + 0.5)) * (1 if value >= 0 else -1)


def distance_km(a: Location, b: Location) -> float:
    if a.id == b.id:
        return 0.0
    pair = "|".join(sorted((a.id, b.id)))
    known = _KNOWN_DISTANCES_KM.get(pair)
    if known is not None:
        return float(known)
    dx, dy = a.map_x - b.map_x, a.map_y - b.map_y
    return float(_round(math.sqrt(dx * dx + dy * dy) * 185))


@dataclass(frozen=True)
class PriceBreakdown:
    base_cost: int
    distance_share: int
    weight_share: int
    additional_stop_cost: int
    detour_contribution: int
    shared_load_discount: int
    total: int
    separate_total: int
    saved: int
    stop_count: int

    def as_dict(self) -> dict:
        return asdict(self)


def illustrative_breakdown(
    *,
    distance: float,
    weight_kg: float,
    pooled: bool = True,
    discount_percent: int = 15,
    extra_stops: int = 0,
) -> PriceBreakdown:
    base = 1200
    dist = _round(distance * 16)
    weight = _round(weight_kg * 2.2)
    stops = (extra_stops + (1 if pooled else 0)) * 280
    detour = 180 if pooled else 0
    subtotal = base + dist + weight + stops + detour
    discount = _round(subtotal * discount_percent / 100) if pooled else 0
    total = subtotal - discount
    separate = subtotal + 350 if pooled else subtotal
    return PriceBreakdown(
        base_cost=base,
        distance_share=dist,
        weight_share=weight,
        additional_stop_cost=stops,
        detour_contribution=detour,
        shared_load_discount=discount,
        total=total,
        separate_total=separate,
        saved=separate - total,
        stop_count=1 + extra_stops + (1 if pooled else 0),
    )


def estimate(pickup_id: str, delivery_id: str, weight_kg: float, pooled: bool = True) -> dict:
    """Mirror of the post-request screen: pooling adds one extra stop."""
    a, b = BY_ID[pickup_id], BY_ID[delivery_id]
    km = distance_km(a, b)
    breakdown = illustrative_breakdown(
        distance=km, weight_kg=weight_kg, pooled=pooled, extra_stops=1 if pooled else 0
    )
    return {
        "is_estimate": True,
        "distance_km": km,
        "pooled": pooled,
        "total_inr": breakdown.total,
        "separate_total_inr": breakdown.separate_total,
        "breakdown": breakdown.as_dict(),
        "disclaimer": "Illustrative estimate only. The final price is not guaranteed.",
    }
