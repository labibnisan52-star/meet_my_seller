import uuid

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

from app.core.storage import check_own_image


class PostWrite(BaseModel):
    """Create or replace a post. Needs text or at least one photo."""

    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")

    body: str = Field(default="", max_length=3000)
    image_urls: list[str] = Field(default_factory=list, max_length=6)
    product_ids: list[uuid.UUID] = Field(default_factory=list, max_length=5)

    @field_validator("image_urls")
    @classmethod
    def only_own_images(cls, v: list[str]) -> list[str]:
        return [check_own_image(u) for u in v]

    @field_validator("product_ids")
    @classmethod
    def unique_products(cls, v: list[uuid.UUID]) -> list[uuid.UUID]:
        return list(dict.fromkeys(v))

    @model_validator(mode="after")
    def not_empty(self):
        if not self.body and not self.image_urls:
            raise ValueError("Write something or add a photo")
        return self


class CommentCreate(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")

    body: str = Field(min_length=1, max_length=1000)
    # Reply to this comment (a reply to a reply joins the same thread).
    parent_id: uuid.UUID | None = None
