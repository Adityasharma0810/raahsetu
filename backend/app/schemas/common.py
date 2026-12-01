from decimal import Decimal
from typing import Annotated

from pydantic import BaseModel, PlainSerializer

# Keep Decimal for database rows and input validation, but emit JSON numbers so
# API clients can parse these fields as numbers. Pydantic's JSON serializer only
# converts on the wire; python-mode model dumps stay Decimal.
DecimalNumber = Annotated[
    Decimal,
    PlainSerializer(float, return_type=float, when_used="json"),
]


class MessageResponse(BaseModel):
    message: str


class ErrorResponse(BaseModel):
    detail: str | dict
