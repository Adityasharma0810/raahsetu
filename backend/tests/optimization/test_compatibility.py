"""Unit tests for app.optimization.compatibility."""

from __future__ import annotations

import pytest

from app.optimization.compatibility import (
    check_shipment_pair,
    check_vehicle_restriction,
    goods_tags,
)
from fixtures import make_shipment, make_vehicle


class TestGoodsTags:
    def test_known_goods(self):
        assert "produce" in goods_tags(make_shipment(goods_type="vegetables"))

    def test_perishable_adds_cold_chain(self):
        assert "cold_chain" in goods_tags(make_shipment(goods_type="grains", is_perishable=True))

    def test_unknown_goods_fall_back_to_general(self):
        assert goods_tags(make_shipment(goods_type="mystery_item")) == frozenset({"general"})

    def test_case_insensitive(self):
        assert goods_tags(make_shipment(goods_type="Vegetables")) == goods_tags(
            make_shipment(goods_type="vegetables")
        )


class TestShipmentPair:
    def test_compatible_dry_goods(self):
        assert check_shipment_pair(
            make_shipment("s1", goods_type="grains"), make_shipment("s2", goods_type="cotton")
        ).ok

    def test_hazmat_with_produce_incompatible(self):
        result = check_shipment_pair(
            make_shipment("s1", goods_type="pesticides"), make_shipment("s2", goods_type="vegetables")
        )
        assert not result.ok
        assert "mix" in result.reason

    def test_hazmat_with_hazmat_compatible(self):
        assert check_shipment_pair(
            make_shipment("s1", goods_type="pesticides"), make_shipment("s2", goods_type="fuel")
        ).ok

    def test_livestock_with_produce_incompatible(self):
        assert not check_shipment_pair(
            make_shipment("s1", goods_type="livestock"), make_shipment("s2", goods_type="fruits")
        ).ok

    def test_same_shipment_type_compatible(self):
        assert check_shipment_pair(
            make_shipment("s1", goods_type="vegetables"), make_shipment("s2", goods_type="vegetables")
        ).ok

    def test_reason_is_symmetric(self):
        a, b = make_shipment("s1", goods_type="fuel"), make_shipment("s2", goods_type="milk")
        forward = check_shipment_pair(a, b)
        backward = check_shipment_pair(b, a)
        assert not forward.ok and not backward.ok


class TestVehicleRestriction:
    def test_no_restriction_allows_everything(self):
        assert check_vehicle_restriction(make_shipment(), make_vehicle()).ok

    def test_no_cold_chain_blocks_perishable(self):
        vehicle = make_vehicle(cargo_restrictions=("no_cold_chain",))
        result = check_vehicle_restriction(make_shipment(is_perishable=True), vehicle)
        assert not result.ok
        assert "no_cold_chain" in result.reason

    def test_dry_only_blocks_milk(self):
        vehicle = make_vehicle(cargo_restrictions=("dry_only",))
        result = check_vehicle_restriction(make_shipment(goods_type="milk"), vehicle)
        assert not result.ok

    def test_no_hazmat_allows_vegetables(self):
        vehicle = make_vehicle(cargo_restrictions=("no_hazmat",))
        assert check_vehicle_restriction(make_shipment(goods_type="vegetables"), vehicle).ok

    def test_vehicle_preference_mismatch_rejected(self):
        vehicle = make_vehicle(vehicle_type="truck")
        result = check_vehicle_restriction(
            make_shipment(vehicle_preference="refrigerated"), vehicle
        )
        assert not result.ok
        assert "requires vehicle type" in result.reason

    def test_vehicle_preference_match_accepted(self):
        vehicle = make_vehicle(vehicle_type="refrigerated")
        assert check_vehicle_restriction(
            make_shipment(vehicle_preference="Refrigerated"), vehicle
        ).ok

    @pytest.mark.parametrize(
        "preference",
        ["Any", "Any available vehicle", "any_available_vehicle"],
    )
    def test_any_vehicle_preference_allows_registered_vehicle_types(self, preference):
        assert check_vehicle_restriction(
            make_shipment(vehicle_preference=preference),
            make_vehicle(vehicle_type="miniTruck"),
        ).ok

    def test_vehicle_preference_matches_ui_label_and_api_value(self):
        assert check_vehicle_restriction(
            make_shipment(vehicle_preference="Mini truck"),
            make_vehicle(vehicle_type="miniTruck"),
        ).ok

    def test_five_tonne_ui_preference_matches_truck(self):
        assert check_vehicle_restriction(
            make_shipment(vehicle_preference="5-tonne truck"),
            make_vehicle(vehicle_type="truck"),
        ).ok

    def test_restriction_unknown_token_is_ignored(self):
        vehicle = make_vehicle(cargo_restrictions=("custom_rule",))
        assert check_vehicle_restriction(make_shipment(), vehicle).ok
