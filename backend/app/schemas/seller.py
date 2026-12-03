from datetime import date

from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.core.bd_districts import canonical_district
from app.core.storage import check_own_image


class SellerUpdate(BaseModel):
    """Fields a seller may change on their own profile. Omitted fields are
    left untouched; an empty string clears an optional field.
    `is_verified` is deliberately absent: only an admin can grant it."""

    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")

    company_name: str | None = Field(default=None, min_length=1, max_length=120)
    contact_name: str | None = Field(default=None, max_length=120)
    phone: str | None = Field(default=None, max_length=30)
    business_type: str | None = Field(default=None, max_length=50)
    address: str | None = Field(default=None, max_length=300)
    # One of Bangladesh's 64 districts; "" clears it.
    district: str | None = Field(default=None, max_length=40)

    logo_url: str | None = None
    cover_url: str | None = None
    about: str | None = Field(default=None, max_length=2000)
    year_established: int | None = None
    main_categories: list[str] | None = Field(default=None, max_length=5)

    # Settings.
    show_phone: bool | None = None
    default_delivery_charge: float | None = Field(default=None, ge=0, le=10_000_000)
    # {"orders": bool, "messages": bool, "posts": bool, "network": bool}
    notification_prefs: dict[str, bool] | None = None

    @field_validator("notification_prefs")
    @classmethod
    def known_prefs(cls, v: dict[str, bool] | None) -> dict[str, bool] | None:
        if v is None:
            return v
        unknown = set(v) - {"orders", "messages", "posts", "network", "rfqs"}
        if unknown:
            raise ValueError(f"Unknown notification settings: {', '.join(sorted(unknown))}")
        return v

    @field_validator("default_delivery_charge")
    @classmethod
    def two_decimals(cls, v: float | None) -> float | None:
        return None if v is None else round(v, 2)

    @field_validator("company_name")
    @classmethod
    def company_required(cls, v: str | None) -> str:
        if v is None:
            raise ValueError("Company name cannot be empty")
        return v

    @field_validator("contact_name", "phone", "business_type", "address", "about")
    @classmethod
    def empty_to_null(cls, v: str | None) -> str | None:
        return v or None

    @field_validator("district")
    @classmethod
    def valid_district(cls, v: str | None) -> str | None:
        return canonical_district(v)

    @field_validator("logo_url", "cover_url")
    @classmethod
    def own_image(cls, v: str | None) -> str | None:
        if not v:
            return None
        return check_own_image(v)

    @field_validator("year_established")
    @classmethod
    def plausible_year(cls, v: int | None) -> int | None:
        if v is None:
            return None
        if not 1900 <= v <= date.today().year:
            raise ValueError(f"Year established must be between 1900 and {date.today().year}")
        return v

    @field_validator("main_categories")
    @classmethod
    def clean_categories(cls, v: list[str] | None) -> list[str]:
        cleaned: list[str] = []
        for c in v or []:
            c = c.strip()
            if not c:
                continue
            if len(c) > 50:
                raise ValueError("Category names must be 50 characters or fewer")
            if c.lower() not in (x.lower() for x in cleaned):
                cleaned.append(c)
        return cleaned
