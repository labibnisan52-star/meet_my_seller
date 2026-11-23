from pydantic import BaseModel, ConfigDict, Field, field_validator


class SellerUpdate(BaseModel):
    """Fields a seller may change on their own profile. Omitted fields are
    left untouched; an empty string clears an optional field."""

    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")

    company_name: str | None = Field(default=None, min_length=1, max_length=120)
    contact_name: str | None = Field(default=None, max_length=120)
    phone: str | None = Field(default=None, max_length=30)
    business_type: str | None = Field(default=None, max_length=50)
    address: str | None = Field(default=None, max_length=300)

    @field_validator("company_name")
    @classmethod
    def company_required(cls, v: str | None) -> str:
        if v is None:
            raise ValueError("Company name cannot be empty")
        return v

    @field_validator("contact_name", "phone", "business_type", "address")
    @classmethod
    def empty_to_null(cls, v: str | None) -> str | None:
        return v or None
