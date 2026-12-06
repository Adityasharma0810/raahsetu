"""Reply validation: what the agent is and is not allowed to make the app do."""

import json

import pytest

from app.assistant import locations, pricing
from app.assistant.protocol import FALLBACK_REPLY, normalize_reply, route_allowed

UUID = "0b7c9f0e-5a1d-4f0e-9b2a-7f6c1d2e3a4b"


def reply(**kw):
    return json.dumps({"reply": "ok", **kw})


def patch(fields, **kw):
    return {"type": "form.patch", "form": "post_request", "fields": fields, **kw}


def test_valid_form_patch_is_coerced_to_app_types():
    out = normalize_reply(
        reply(actions=[patch({
            "cargo.name": " Tomatoes ", "cargo.weight_kg": "500", "route.pickup": "तुमकुरु",
            "route.delivery": "Bangalore", "route.pickup_date": "2026-12-06T09:00:00+05:30",
            "route.deadline": "2026-12-06T18:00:00Z", "cargo.perishable": "true",
            "cargo.urgency": "Priority", "cargo.unit": "quintals",
        }, step=1, highlight=["route.pickup_date"])]),
        "shipper",
    )
    fields = out.actions[0]["fields"]
    assert fields == {
        "cargo.name": "Tomatoes", "cargo.weight_kg": 500.0, "route.pickup": "tumakuru",
        "route.delivery": "bengaluru", "route.pickup_date": "2026-12-06",
        "route.deadline": "2026-12-06T18:00", "cargo.perishable": True,
        "cargo.urgency": "priority", "cargo.unit": "quintals",
    }
    assert out.actions[0]["step"] == 1 and out.actions[0]["highlight"] == ["route.pickup_date"]


def test_terms_acceptance_can_never_be_set_by_the_agent():
    out = normalize_reply(reply(actions=[patch({"terms.accepted": True, "cargo.name": "Rice"})]), "shipper")
    assert "terms.accepted" not in out.actions[0]["fields"]
    assert "forbidden_field:terms.accepted" in out.dropped
    only_terms = normalize_reply(reply(actions=[patch({"terms.accepted": True})]), "shipper")
    assert only_terms.actions == []


def test_ui_only_fields_are_not_settable_in_v1():
    out = normalize_reply(reply(actions=[patch({"prefs.budget": 9999, "cargo.volume_m3": 4, "cargo.name": "Rice"})]), "shipper")
    assert set(out.actions[0]["fields"]) == {"cargo.name"}


@pytest.mark.parametrize("field,value", [
    ("cargo.weight_kg", 0), ("cargo.weight_kg", -5), ("cargo.weight_kg", 15001), ("cargo.weight_kg", "lots"),
    ("cargo.weight_kg", True), ("cargo.unit", "bushels"), ("route.pickup", "Mumbai"),
    ("route.pickup_date", "tomorrow"), ("cargo.perishable", "yes"), ("cargo.name", ""),
])
def test_invalid_values_are_dropped_not_forwarded(field, value):
    out = normalize_reply(reply(actions=[patch({field: value, "cargo.name": "Rice"})]), "shipper")
    fields = out.actions[0]["fields"] if out.actions else {}
    assert field not in fields or field == "cargo.name"


def test_model_cannot_fabricate_confirmation_or_urls():
    out = normalize_reply(reply(actions=[
        {"type": "confirm_action", "action_id": "act_fake", "summary": "x"},
        {"type": "open_url", "url": "https://evil.example"},
        {"type": "submit_form", "form": "post_request"},
    ]), "shipper")
    assert out.actions == []
    assert len(out.dropped) == 3


def test_navigation_is_role_scoped_and_allowlisted():
    assert route_allowed("shipper", "/requester/post")
    assert route_allowed("shipper", f"/requester/request/{UUID}")
    assert not route_allowed("shipper", "/porter/home")
    assert route_allowed("transporter", f"/porter/trips/{UUID}")
    assert not route_allowed("transporter", "/requester/post")
    for bad in ("/requester/request/../../etc", "/requester/request/abc", "https://evil.example", "/login", ""):
        assert not route_allowed("shipper", bad)
    out = normalize_reply(reply(actions=[{"type": "navigate", "route": "/porter/home"}]), "shipper")
    assert out.actions == []


def test_form_patch_is_requester_only():
    assert normalize_reply(reply(actions=[patch({"cargo.name": "Rice"})]), "transporter").actions == []


def test_action_count_is_capped():
    actions = [{"type": "show_message", "message": f"m{i}"} for i in range(9)]
    out = normalize_reply(reply(actions=actions), "shipper")
    assert len(out.actions) == 5 and "too_many_actions" in out.dropped


def test_markdown_fenced_and_chatty_json_is_repaired():
    fenced = "```json\n" + reply(language="hi") + "\n```"
    assert normalize_reply(fenced, "shipper").reply == "ok"
    chatty = "Sure! Here you go: " + reply(language="hi-IN") + " Hope that helps."
    out = normalize_reply(chatty, "shipper")
    assert out.reply == "ok" and out.language == "hi-IN"


def test_plain_text_and_garbage_fall_back_safely():
    assert normalize_reply("नमस्ते, मैं मदद कर सकता हूँ", "shipper").reply == "नमस्ते, मैं मदद कर सकता हूँ"
    assert normalize_reply("", "shipper").reply == FALLBACK_REPLY
    assert normalize_reply(None, "shipper").reply == FALLBACK_REPLY
    assert normalize_reply('{"reply": ""}', "shipper").reply == FALLBACK_REPLY
    assert normalize_reply("x" * 5000, "shipper").reply == "x" * 1200


def test_bad_meta_fields_are_sanitised():
    out = normalize_reply(reply(language="<script>", confidence=7, missing_fields=["route.pickup_date", "evil", 3]), "shipper")
    assert out.language is None and out.confidence == 1.0 and out.missing_fields == ["route.pickup_date"]


def test_location_resolution_handles_hindi_kannada_and_typos():
    assert locations.resolve("बेंगलुरु")["match"].id == "bengaluru"
    assert locations.resolve("ತುಮಕೂರು")["match"].id == "tumakuru"
    assert locations.resolve("Whitefeild")["match"].id == "whitefield"
    assert locations.resolve("Mumbai")["match"] is None
    assert locations.resolve("")["match"] is None
    assert locations.BY_ID["whitefield"].short_label == "Whitefield, Whitefield"  # name, town: the string the app stores


def test_price_estimate_matches_the_flutter_formula():
    # 500 kg Tumakuru -> Bengaluru, pooling on (the form's defaults).
    est = pricing.estimate("tumakuru", "bengaluru", 500)
    assert est["distance_km"] == 96
    assert est["breakdown"] == {
        "base_cost": 1200, "distance_share": 1536, "weight_share": 1100, "additional_stop_cost": 560,
        "detour_contribution": 180, "shared_load_discount": 686, "total": 3890,
        "separate_total": 4926, "saved": 1036, "stop_count": 3,
    }
    assert est["is_estimate"] is True
    solo = pricing.estimate("tumakuru", "bengaluru", 500, pooled=False)
    assert solo["total_inr"] == 1200 + 1536 + 1100
