import enum


class UserRole(str, enum.Enum):
    shipper = "shipper"
    transporter = "transporter"
    admin = "admin"


class VehicleStatus(str, enum.Enum):
    available = "available"
    unavailable = "unavailable"
    on_trip = "on_trip"
    maintenance = "maintenance"


class ShipmentStatus(str, enum.Enum):
    pending = "pending"
    proposed = "proposed"
    booked = "booked"
    in_transit = "in_transit"
    delivered = "delivered"
    cancelled = "cancelled"


class AssignmentStatus(str, enum.Enum):
    proposed = "proposed"
    accepted = "accepted"
    in_transit = "in_transit"
    completed = "completed"
    released = "released"
    cancelled = "cancelled"


class TripStatus(str, enum.Enum):
    proposed = "proposed"
    accepted = "accepted"
    in_transit = "in_transit"
    completed = "completed"
    cancelled = "cancelled"
    rejected = "rejected"


class BookingStatus(str, enum.Enum):
    pending = "pending"
    accepted = "accepted"
    rejected = "rejected"
    cancelled = "cancelled"
    completed = "completed"


class StopType(str, enum.Enum):
    pickup = "pickup"
    delivery = "delivery"
