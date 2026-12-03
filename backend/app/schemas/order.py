import uuid
from datetime import date
from decimal import Decimal
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator

OrderStatus = Literal["new", "accepted", "shipped", "delivered", "rejected", "cancelled"]

_Money = Field(default=Decimal("0"), ge=0, max_digits=14, decimal_places=2)


class _Strict(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")


class BuyerDetails(_Strict):
    name: str = Field(min_length=1, max_length=120)
    phone: str = Field(min_length=1, max_length=30)
    company: str | None = Field(default=None, max_length=120)
    address: str = Field(min_length=1, max_length=300)

    @field_validator("company")
    @classmethod
    def empty_to_null(cls, v: str | None) -> str | None:
        return v or None


class OrderItemIn(_Strict):
    product_id: uuid.UUID
    # Required when the product has variations.
    variant_id: uuid.UUID | None = None
    quantity: int = Field(gt=0, le=10_000_000)


class ManualOrderCreate(_Strict):
    """A deal agreed by phone / WhatsApp, entered by the seller."""

    buyer: BuyerDetails
    items: list[OrderItemIn] = Field(min_length=1, max_length=50)
    delivery_charge: Decimal = _Money
    discount: Decimal = _Money
    ship_by: date | None = None
    buyer_note: str | None = Field(default=None, max_length=1000)
    seller_notes: str | None = Field(default=None, max_length=2000)

    @field_validator("buyer_note", "seller_notes")
    @classmethod
    def empty_to_null(cls, v: str | None) -> str | None:
        return v or None


class OrderUpdate(_Strict):
    """Edits that don't change status. Money only while new or accepted."""

    seller_notes: str | None = Field(default=None, max_length=2000)
    delivery_charge: Decimal | None = Field(default=None, ge=0, max_digits=14, decimal_places=2)
    discount: Decimal | None = Field(default=None, ge=0, max_digits=14, decimal_places=2)
    ship_by: date | None = None


class AcceptOrder(_Strict):
    ship_by: date | None = None


class ReasonIn(_Strict):
    reason: str = Field(min_length=1, max_length=500)


class ShipOrder(_Strict):
    courier: str | None = Field(default=None, max_length=80)
    tracking_number: str | None = Field(default=None, max_length=80)


class BuyerOrderCreate(_Strict):
    """Placed from the buyer app. One order goes to one seller; the seller
    sets delivery charge / discount when they review it."""

    seller_id: uuid.UUID
    buyer: BuyerDetails
    items: list[OrderItemIn] = Field(min_length=1, max_length=50)
    note: str | None = Field(default=None, max_length=1000)

    @field_validator("note")
    @classmethod
    def empty_to_null(cls, v: str | None) -> str | None:
        return v or None


class BuyerCancel(_Strict):
    reason: str | None = Field(default=None, max_length=500)


class CheckoutBuyer(_Strict):
    """Whatever the buyer has filled in so far; all optional."""

    name: str | None = Field(default=None, max_length=120)
    phone: str | None = Field(default=None, max_length=30)
    company: str | None = Field(default=None, max_length=120)

    @field_validator("name", "phone", "company")
    @classmethod
    def empty_to_null(cls, v: str | None) -> str | None:
        return v or None


class CheckoutStart(_Strict):
    """Sent by the buyer app when the buyer taps "Order" (opens checkout)."""

    seller_id: uuid.UUID
    items: list[OrderItemIn] = Field(min_length=1, max_length=50)
    buyer: CheckoutBuyer | None = None


class CheckoutLeave(_Strict):
    """Sent by the buyer app when the buyer leaves checkout."""

    seller_ids: list[uuid.UUID] = Field(min_length=1, max_length=50)
