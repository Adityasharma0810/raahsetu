"""Unit tests for app.optimization.distance_matrix."""

from __future__ import annotations

import math

import pytest

from app.optimization.data_models import GeoPoint
from app.optimization.distance_matrix import (
    CachedDistanceMatrix,
    DeterministicTestProvider,
    HaversineProvider,
    haversine_km,
)

BENGALURU = GeoPoint(12.9716, 77.5946)
MUMBAI = GeoPoint(19.0760, 72.8777)


class TestHaversine:
    def test_known_distance_bengaluru_mumbai(self):
        # Great-circle Bengaluru-Mumbai is ~843 km; allow generous tolerance.
        d = haversine_km(BENGALURU, MUMBAI)
        assert 800 < d < 890

    def test_zero_distance_same_point(self):
        assert haversine_km(BENGALURU, BENGALURU) == 0.0

    def test_symmetric(self):
        assert haversine_km(BENGALURU, MUMBAI) == pytest.approx(
            haversine_km(MUMBAI, BENGALURU), rel=1e-12
        )


class TestHaversineProvider:
    def test_circuity_factor_applied(self):
        provider = HaversineProvider(circuity_factor=1.25, average_speed_kmh=40)
        straight = haversine_km(BENGALURU, MUMBAI)
        assert provider.distance_km(BENGALURU, MUMBAI) == pytest.approx(straight * 1.25)

    def test_time_is_distance_over_speed(self):
        provider = HaversineProvider(circuity_factor=1.0, average_speed_kmh=60)
        d = provider.distance_km(BENGALURU, MUMBAI)
        assert provider.travel_time_hours(BENGALURU, MUMBAI) == pytest.approx(d / 60)

    def test_anti_alias_points_are_not_zero(self):
        provider = HaversineProvider()
        a = GeoPoint(12.000001, 77.000001)
        b = GeoPoint(12.000002, 77.000002)
        assert 0 < provider.distance_km(a, b) < 1.0

    def test_invalid_circuity_rejected(self):
        with pytest.raises(ValueError):
            HaversineProvider(circuity_factor=0.5)


class TestDeterministicTestProvider:
    def test_deterministic_and_symmetric(self):
        provider = DeterministicTestProvider()
        a, b = GeoPoint(12.0, 77.0), GeoPoint(13.5, 78.25)
        assert provider.distance_km(a, b) == provider.distance_km(b, a)
        assert provider.distance_km(a, b) == provider.distance_km(a, b)

    def test_zero_diagonal(self):
        provider = DeterministicTestProvider()
        assert provider.distance_km(BENGALURU, BENGALURU) == 0.0

    def test_triangle_inequality(self):
        provider = DeterministicTestProvider()
        a, b, c = GeoPoint(12.0, 77.0), GeoPoint(13.0, 77.5), GeoPoint(14.5, 79.0)
        assert provider.distance_km(a, c) <= provider.distance_km(a, b) + provider.distance_km(b, c) + 1e-9

    def test_time_consistent(self):
        provider = DeterministicTestProvider()
        a, b = GeoPoint(12.0, 77.0), GeoPoint(13.0, 78.0)
        assert provider.travel_time_hours(a, b) == pytest.approx(provider.distance_km(a, b) / 40.0)


class TestCachedDistanceMatrix:
    def test_caches_pairs(self):
        inner = DeterministicTestProvider()
        provider = CachedDistanceMatrix(inner)
        a, b = GeoPoint(12.0, 77.0), GeoPoint(13.0, 78.0)
        first = provider.distance_km(a, b)
        # Mutating the inner provider's behaviour must not change cached value.
        inner.average_speed_kmh = 1.0
        assert provider.distance_km(a, b) == first
        assert provider.distance_km(b, a) == first  # symmetric key

    def test_matrix_for_builds_symmetric_matrix(self):
        provider = CachedDistanceMatrix(DeterministicTestProvider())
        points = [GeoPoint(12, 77), GeoPoint(13, 78), GeoPoint(14, 79)]
        matrix = provider.matrix_for(points)
        for a in points:
            for b in points:
                assert matrix[a][b] == pytest.approx(matrix[b][a])
                assert matrix[a][a] == 0.0

    def test_time_delegates(self):
        inner = DeterministicTestProvider()
        provider = CachedDistanceMatrix(inner)
        a, b = GeoPoint(12, 77), GeoPoint(13, 78)
        assert provider.travel_time_hours(a, b) == pytest.approx(inner.travel_time_hours(a, b))


class TestStraightLineIsNotRoadDistance:
    """The spec requires we never mistake straight-line distance for road distance."""

    def test_haversine_provider_documents_circuity(self):
        provider = HaversineProvider(circuity_factor=1.25)
        straight = haversine_km(BENGALURU, MUMBAI)
        assert provider.distance_km(BENGALURU, MUMBAI) > straight
