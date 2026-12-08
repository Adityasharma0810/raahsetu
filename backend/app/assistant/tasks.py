"""Turn a Lyzr task into an account-scoped proposal using the app's APIs."""

from typing import Annotated, Literal
from uuid import UUID

from fastapi import HTTPException
from pydantic import BaseModel, ConfigDict, Field, StringConstraints, ValidationError
from sqlalchemy.orm import Session

from app.assistant import tools
from app.assistant.service import ensure_writes_enabled, store_proposal
from app.models.assistant import AssistantSession
from app.models.profile import Profile
from app.models.shipment import Shipment
from app.models.trip import Trip
from app.models.vehicle import Vehicle


class TaskArguments(BaseModel):
    model_config = ConfigDict(extra="forbid")


class VehicleTask(TaskArguments):
    vehicle_name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=80)]
    vehicle_type: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=80)]
    capacity_kg: float = Field(gt=0, allow_inf_nan=False)


class Coordinates(TaskArguments):
    pickup_latitude: float = Field(ge=-90, le=90)
    pickup_longitude: float = Field(ge=-180, le=180)
    destination_latitude: float = Field(ge=-90, le=90)
    destination_longitude: float = Field(ge=-180, le=180)


class CreateShipmentTask(tools.ProposeCreateShipment):
    model_config = ConfigDict(extra="forbid")
    coordinates: Coordinates | None = None


class ShipmentTask(TaskArguments):
    shipment_id: UUID


class TripTask(TaskArguments):
    trip_id: UUID
    transition: Literal["start", "complete"]


class OptimizeTask(TaskArguments):
    shipment_ids: set[UUID] | None = Field(default=None, min_length=1, max_length=50)
    vehicle_ids: set[UUID] | None = Field(default=None, min_length=1, max_length=20)


_TASKS = {
    "create_shipment": ("shipper", CreateShipmentTask),
    "cancel_shipment": ("shipper", ShipmentTask),
    "claim_load": ("transporter", tools.ProposeClaimLoad),
    "register_vehicle": ("transporter", VehicleTask),
    "optimize_routes": ("transporter", OptimizeTask),
    "trip_progress": ("transporter", TripTask),
}


def _prepare(db: Session, session: AssistantSession, profile: Profile, task: dict, message_id: str) -> str | None:
    name = task.get("name")
    if not isinstance(name, str) or name not in _TASKS:
        return "That action is unavailable in the assistant."
    role, schema = _TASKS[name]
    if role != profile.role.value:
        return "This action is unavailable for your account."
    ensure_writes_enabled()
    arguments = schema.model_validate(task.get("arguments", {}))

    if isinstance(arguments, CreateShipmentTask):
        point = arguments.coordinates
        coordinates = (point.pickup_latitude, point.pickup_longitude, point.destination_latitude, point.destination_longitude) if point else None
        result = tools.propose_create_shipment(db, session, profile, arguments, coordinates=coordinates)
        return result.get("message") if not result["ok"] or result.get("already_done") else None
    if isinstance(arguments, tools.ProposeClaimLoad):
        result = tools.propose_claim_load(db, session, profile, arguments)
        return result.get("message") if not result["ok"] or result.get("already_done") else None

    payload = arguments.model_dump(mode="json")
    if isinstance(arguments, VehicleTask):
        summary = f"Register {arguments.vehicle_name} as {arguments.vehicle_type} with {arguments.capacity_kg:g} kg capacity."
    elif isinstance(arguments, ShipmentTask):
        shipment = db.get(Shipment, arguments.shipment_id)
        if shipment is None or shipment.shipper_id != profile.id:
            return "Shipment not found in your account."
        summary = f"Cancel {shipment.goods_type} from {shipment.pickup_location} to {shipment.destination}."
    elif isinstance(arguments, TripTask):
        trip = db.get(Trip, arguments.trip_id)
        vehicle = db.get(Vehicle, trip.vehicle_id) if trip else None
        if vehicle is None or vehicle.transporter_id != profile.id:
            return "Trip not found in your account."
        summary = f"{arguments.transition.capitalize()} trip {trip.id} for {vehicle.vehicle_name or vehicle.vehicle_type}."
    else:
        loads = f"{len(arguments.shipment_ids)} selected loads" if arguments.shipment_ids else "pending loads"
        fleet = f"{len(arguments.vehicle_ids)} selected vehicles" if arguments.vehicle_ids else "your available vehicles"
        summary = f"Optimize {loads} using {fleet} and create trip proposals."
        payload["_message_id"] = message_id

    _, already = store_proposal(db, session, name, payload, summary)
    return "This exact request was already submitted." if already else None


def prepare_task(db: Session, session: AssistantSession, profile: Profile, task: object, message_id: str) -> str | None:
    if not isinstance(task, dict):
        return "The assistant could not prepare this action. Please try again."
    try:
        return _prepare(db, session, profile, task, message_id)
    except ValidationError:
        return "The action needs more details. Please check the required information and try again."
    except HTTPException as error:
        return str(error.detail)
