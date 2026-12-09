"""Unit tests for app.optimization.configuration."""

from __future__ import annotations

from decimal import Decimal

import pytest

from app.optimization.configuration import (
    AnnealingConfig,
    CostConfig,
    EngineConfig,
    ObjectiveWeights,
    OperationsConfig,
)


class TestDefaults:
    def test_default_config_is_valid(self):
        EngineConfig().validate()  # must not raise

    def test_default_weights_non_negative(self):
        weights = ObjectiveWeights()
        for name, value in vars(weights).items():
            assert value >= 0, name


class TestValidation:
    def test_cooling_rate_bounds(self):
        with pytest.raises(ValueError, match="cooling_rate"):
            EngineConfig(annealing=AnnealingConfig(cooling_rate=1.0)).validate()
        with pytest.raises(ValueError, match="cooling_rate"):
            EngineConfig(annealing=AnnealingConfig(cooling_rate=0.0)).validate()

    def test_temperature_ordering(self):
        with pytest.raises(ValueError, match="greater than"):
            EngineConfig(annealing=AnnealingConfig(initial_temperature=1.0, final_temperature=5.0)).validate()

    def test_gamma_ordering(self):
        with pytest.raises(ValueError, match="gamma_final"):
            EngineConfig(annealing=AnnealingConfig(gamma_initial=1.0, gamma_final=2.0)).validate()

    def test_gamma_zero_disables_tunneling_legally(self):
        EngineConfig(annealing=AnnealingConfig(gamma_initial=0.0, gamma_final=0.0)).validate()

    def test_replicas_minimum(self):
        with pytest.raises(ValueError, match="replicas"):
            EngineConfig(annealing=AnnealingConfig(replicas=0)).validate()

    def test_negative_weight_rejected(self):
        with pytest.raises(ValueError, match="weight"):
            EngineConfig(weights=ObjectiveWeights(distance_km=-1.0)).validate()

    def test_circuity_factor_minimum(self):
        with pytest.raises(ValueError, match="circuity"):
            EngineConfig(operations=OperationsConfig(road_circuity_factor=0.9)).validate()

    def test_en_route_stop_limits_must_be_non_negative(self):
        with pytest.raises(ValueError, match="max_en_route_stops"):
            EngineConfig(operations=OperationsConfig(max_en_route_stops=-1)).validate()
        with pytest.raises(ValueError, match="extension"):
            EngineConfig(
                operations=OperationsConfig(max_en_route_extension_minutes=-1)
            ).validate()


class TestRateLookup:
    def test_known_vehicle_type(self):
        config = EngineConfig()
        assert config.per_km_rate("Truck") == Decimal("28")

    def test_unknown_vehicle_type_falls_back(self):
        config = EngineConfig()
        assert config.per_km_rate("bullock_cart") == config.costs.default_per_km_rate


class TestSnapshotRoundtrip:
    def test_to_dict_from_dict_roundtrip(self):
        config = EngineConfig(
            weights=ObjectiveWeights(distance_km=2.5),
            annealing=AnnealingConfig(seed=7, replicas=2, gamma_initial=10.0),
        )
        restored = EngineConfig.from_dict(config.to_dict())
        assert restored == config
        # JSON-safe: decimals serialized as strings
        assert isinstance(config.to_dict()["costs"]["default_per_km_rate"], str)

    def test_from_dict_of_defaults(self):
        assert EngineConfig.from_dict(EngineConfig().to_dict()) == EngineConfig()
