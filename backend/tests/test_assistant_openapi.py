"""The spec pasted into Lyzr must match the gateway that actually runs."""

import re
from pathlib import Path

import pytest
import yaml

from app.api.routes.agent_tools import router

SPEC = Path(__file__).resolve().parents[2] / "docs" / "lyzr" / "openapi" / "agent_tools.yaml"


@pytest.fixture(scope="module")
def spec():
    return yaml.safe_load(SPEC.read_text(encoding="utf-8"))


def _routes():
    return {r.path: r for r in router.routes}


def test_every_gateway_route_is_in_the_spec_and_vice_versa(spec):
    in_code = set(_routes())
    in_spec = set(spec["paths"])
    assert in_code == in_spec, (in_code ^ in_spec)


def test_methods_operation_ids_and_query_params_match(spec):
    for path, route in _routes().items():
        (method,) = [m.lower() for m in route.methods]
        op = spec["paths"][path][method]
        assert op["operationId"] == route.name == path.rsplit("/", 1)[1]
        declared = {p.alias for p in route.dependant.query_params}
        documented = set()
        for param in op["parameters"]:
            if "$ref" in param:
                documented.add(spec["components"]["parameters"][param["$ref"].rsplit("/", 1)[1]]["name"])
            else:
                documented.add(param["name"])
        assert documented == declared, f"{path}: {documented ^ declared}"


def test_every_operation_says_when_to_use_it_and_is_role_labelled_if_scoped(spec):
    for path, item in spec["paths"].items():
        op = next(iter(item.values()))
        assert len(op["description"]) > 40, path
    assert "PORTER ONLY" in spec["paths"]["/internal/agent/tools/propose_claim_load"]["post"]["summary"]
    assert "REQUESTER ONLY" in spec["paths"]["/internal/agent/tools/propose_create_shipment"]["post"]["summary"]


def test_spec_never_exposes_a_user_id_parameter(spec):
    assert not re.search(r"user_id", SPEC.read_text(encoding="utf-8").replace("lyzr_session_id", ""))
