"""Geometry helpers for checking whether stops fit a saved route corridor."""

from __future__ import annotations

import math

from app.optimization.data_models import GeoPoint
from app.optimization.distance_matrix import DistanceProvider


def corridor_samples(start: GeoPoint, end: GeoPoint, count: int) -> list[GeoPoint]:
    if count < 1:
        raise ValueError("count must be >= 1.")
    return [
        GeoPoint(
            latitude=start.latitude + (end.latitude - start.latitude) * index / count,
            longitude=start.longitude + (end.longitude - start.longitude) * index / count,
        )
        for index in range(count + 1)
    ]


def corridor_deviation_km(
    point: GeoPoint,
    samples: list[GeoPoint],
    provider: DistanceProvider,
) -> float:
    return min(provider.distance_km(point, sample) for sample in samples)


def route_progress(point: GeoPoint, start: GeoPoint, end: GeoPoint) -> float:
    """Return a local-plane projection: 0 at the origin and 1 at the end."""
    mean_latitude = math.radians((start.latitude + end.latitude) / 2)
    longitude_scale = math.cos(mean_latitude)
    start_x, start_y = start.longitude * longitude_scale, start.latitude
    end_x, end_y = end.longitude * longitude_scale, end.latitude
    point_x, point_y = point.longitude * longitude_scale, point.latitude
    dx, dy = end_x - start_x, end_y - start_y
    length_squared = dx * dx + dy * dy
    if length_squared == 0:
        return 0.0
    return ((point_x - start_x) * dx + (point_y - start_y) * dy) / length_squared
