from typing import Literal

from pydantic import BaseModel, Field, field_validator, model_validator

from app.core.config import settings


def _own_image_prefix() -> str:
    return f"{settings.supabase_url}/storage/v1/object/public/{settings.supabase_bucket}/"


def _check_own_image(url: str) -> str:
    if not url.startswith(_own_image_prefix()):
        raise ValueError("Image URL must come from our own storage")
    return url


class PriceTier(BaseModel):
    min_qty: int = Field(ge=1)
    max_qty: int | None = Field(default=None, ge=1)
    price: float = Field(gt=0)

    @model_validator(mode="after")
    def check_range(self):
        if self.max_qty is not None and self.max_qty < self.min_qty:
            raise ValueError("max_qty must be greater than or equal to min_qty")
        return self


class VariantCreate(BaseModel):
    attributes: dict[str, str] = Field(min_length=1, max_length=2)
    image_url: str | None = None
    stock: int = Field(ge=0, le=10_000_000)
    price: float = Field(gt=0)
    is_default: bool = False

    @field_validator("attributes")
    @classmethod
    def clean_attributes(cls, v: dict[str, str]) -> dict[str, str]:
        cleaned: dict[str, str] = {}
        for key, val in v.items():
            key, val = key.strip(), val.strip()
            if not key or not val:
                raise ValueError("Variation names and values cannot be empty")
            if len(key) > 50 or len(val) > 100:
                raise ValueError("Variation name or value is too long")
            cleaned[key] = val
        return cleaned

    @field_validator("image_url")
    @classmethod
    def clean_image(cls, v: str | None) -> str | None:
        if not v:
            return None
        return _check_own_image(v)


class ProductCreate(BaseModel):
    name: str = Field(min_length=1, max_length=200)
    description: str | None = Field(default=None, max_length=5000)
    category: str | None = Field(default=None, max_length=100)
    keywords: list[str] = Field(default_factory=list, max_length=20)
    image_urls: list[str] = Field(default_factory=list, max_length=10)

    moq: int = Field(default=1, ge=1)
    unit: str = Field(default="Pieces [pcs]", max_length=50)
    currency: Literal["BDT", "USD", "EUR", "GBP"] = "BDT"
    sample_enabled: bool = False
    sample_price: float | None = Field(default=None, gt=0)
    sample_available: bool = False
    # Only for products without variations; variants carry their own stock.
    stock: int | None = Field(default=None, ge=0, le=10_000_000)
    price_tiers: list[PriceTier] = Field(default_factory=list, max_length=10)
    variants: list[VariantCreate] = Field(default_factory=list, max_length=60)

    @field_validator("name")
    @classmethod
    def clean_name(cls, v: str) -> str:
        v = v.strip()
        if not v:
            raise ValueError("Product name cannot be empty")
        return v

    @field_validator("keywords")
    @classmethod
    def clean_keywords(cls, v: list[str]) -> list[str]:
        cleaned = []
        for kw in v:
            kw = kw.strip()
            if kw and kw not in cleaned:
                cleaned.append(kw)
        return cleaned

    @field_validator("image_urls")
    @classmethod
    def only_own_images(cls, v: list[str]) -> list[str]:
        for url in v:
            _check_own_image(url)
        return v

    @model_validator(mode="after")
    def check_pricing(self):
        if self.sample_enabled and self.sample_price is None:
            raise ValueError("sample_price is required when sample_enabled is true")

        tiers = sorted(self.price_tiers, key=lambda t: t.min_qty)
        for prev, cur in zip(tiers, tiers[1:]):
            if prev.max_qty is None or prev.max_qty >= cur.min_qty:
                raise ValueError("Price tiers must not overlap")
        self.price_tiers = tiers
        return self

    @model_validator(mode="after")
    def check_variants(self):
        if not self.variants:
            return self
        self.stock = None  # stock lives on the variants

        type_names = set(self.variants[0].attributes.keys())
        seen = set()
        for v in self.variants:
            if set(v.attributes.keys()) != type_names:
                raise ValueError("All variants must use the same variation types")
            combo = tuple(sorted((k, val.lower()) for k, val in v.attributes.items()))
            if combo in seen:
                raise ValueError("Duplicate variant combination")
            seen.add(combo)

        defaults = [v for v in self.variants if v.is_default]
        if len(defaults) > 1:
            raise ValueError("Only one variant can be the default")
        if not defaults:
            self.variants[0].is_default = True
        return self

ProductStatus = Literal["active", "inactive"]


class ProductStatusUpdate(BaseModel):
    status: ProductStatus


class VariantUpdate(BaseModel):
    """Quick edit of one variant from the product details screen."""

    stock: int | None = Field(default=None, ge=0, le=10_000_000)
    price: float | None = Field(default=None, gt=0)
    is_default: bool | None = None

    @model_validator(mode="after")
    def not_empty(self):
        if self.stock is None and self.price is None and self.is_default is None:
            raise ValueError("Nothing to update")
        if self.is_default is False:
            raise ValueError("Choose another variant as default instead")
        return self
