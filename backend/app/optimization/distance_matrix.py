"""Distance and travel-time abstraction.

The engine never computes distances inline; it depends on a DistanceProvider
so the provider is replaceable:

- HaversineProvider: great-circle distance scaled by a road-circuity factor.
  This is an ESTIMATE — straight-line distance is not road distance; the
  circuity factor (default 1.25) documents that approximation explicitly.
- DeterministicTestProvider: fully deterministic synthetic metric (Manhattan
  distance on a scaled degree grid) for reproducible tests. It satisfies
  symmetry, zero diagonal and the triangle inequality.
- CachedDistanceMatrix: memoizing wrapper so SA's repeated evaluations do not
  recompute the same pairs.
"""

from __future__ import annotations

import math
from collections import defaultdict
from typing import Iterable, Protocol

from app.optimization.data_models import GeoPoint

_EARTH_RADIUS_KM = 6371.0088
_DEGREE_TO_KM = 111.195  # approximate km per degree of latitude


class DistanceProvider(Protocol):
    """Provider interface used everywhere distances or times are needed."""

    def distance_km(self, a: GeoPoint, b: GeoPoint) -> float: ...

    def travel_time_hours(self, a: GeoPoint, b: GeoPoint) -> float: ...


def haversine_km(a: GeoPoint, b: GeoPoint) -> float:
    """Great-circle distance between two points in km (NOT a road distance)."""
    lat1, lon1 = math.radians(a.latitude), math.radians(a.longitude)
    lat2, lon2 = math.radians(b.latitude), math.radians(b.longitude)
    dlat, dlon = lat2 - lat1, lon2 - lon1
    h = math.sin(dlat / 2) ** 2 + math.cos(lat1) * math.cos(lat2) * math.sin(dlon / 2) ** 2
    return 2 * _EARTH_RADIUS_KM * math.asin(min(1.0, math.sqrt(h)))


class HaversineProvider:
    """Great-circle distance with a road-circuity factor and planning speed."""

    def __init__(self, circuity_factor: float = 1.25, average_speed_kmh: float = 40.0) -> None:
        if circuity_factor < 1:
            raise ValueError("circuity_factor must be >= 1.")
        if average_speed_kmh <= 0:
            raise ValueError("average_speed_kmh must be > 0.")
        self.circuity_factor = float(circuity_factor)
        self.average_speed_kmh = float(average_speed_kmh)

    def distance_km(self, a: GeoPoint, b: GeoPoint) -> float:
        if a == b:
            return 0.0
        return haversine_km(a, b) * self.circuity_factor

    def travel_time_hours(self, a: GeoPoint, b: GeoPoint) -> float:
        return self.distance_km(a, b) / self.average_speed_kmh


class DeterministicTestProvider:
    """Deterministic synthetic metric for tests: Manhattan distance on a
    degree grid (1 degree ~= 111.195 km), fixed planning speed.

    Properties (asserted in tests): deterministic, symmetric, zero diagonal,
    triangle inequality — so test fixtures are reproducible across machines.
    """

    def __init__(self, average_speed_kmh: float = 40.0) -> None:
        if average_speed_kmh <= 0:
            raise ValueError("average_speed_kmh must be > 0.")
        self.average_speed_kmh = float(average_speed_kmh)

    def distance_km(self, a: GeoPoint, b: GeoPoint) -> float:
        return (abs(a.latitude - b.latitude) + abs(a.longitude - b.longitude)) * _DEGREE_TO_KM

    def travel_time_hours(self, a: GeoPoint, b: GeoPoint) -> float:
        return self.distance_km(a, b) / self.average_speed_kmh


class CachedDistanceMatrix:
    """Memoizing wrapper around any provider, with batch matrix construction."""

    def __init__(self, provider: DistanceProvider) -> None:
        self.provider = provider
        self._cache: dict[tuple[GeoPoint, GeoPoint], float] = {}

    def distance_km(self, a: GeoPoint, b: GeoPoint) -> float:
        ka, kb = (a.latitude, a.longitude), (b.latitude, b.longitude)
        key = (a, b) if ka <= kb else (b, a)
        if key not in self._cache:
            self._cache[key] = self.provider.distance_km(a, b)
        return self._cache[key]

    def travel_time_hours(self, a: GeoPoint, b: GeoPoint) -> float:
        # Time derives from the (cached) distance and the provider's speed model.
        return self.provider.travel_time_hours(a, b)

    def matrix_for(self, points: Iterable[GeoPoint]) -> dict[GeoPoint, dict[GeoPoint, float]]:
        """Full symmetric distance matrix for a set of points."""
        unique_points = list(dict.fromkeys(points))
        matrix: dict[GeoPoint, dict[GeoPoint, float]] = defaultdict(dict)
        for i, a in enumerate(unique_points):
            matrix[a][a] = 0.0
            for b in unique_points[i + 1:]:
                d = self.distance_km(a, b)
                matrix[a][b] = d
                matrix[b][a] = d
        return matrix
