import logging
import uuid
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, Response

from app.core.auth import get_current_seller
from app.core.config import settings
from app.core.supabase_client import supabase
from app.schemas.product import (
    ProductCreate,
    ProductStatus,
    ProductStatusUpdate,
    VariantUpdate,
)

router = APIRouter(prefix="/products", tags=["products"])
_log = logging.getLogger(__name__)

LIST_COLUMNS = (
    "id, seller_id, name, category, currency, moq, unit, image_urls, status, stock, "
    "created_at, updated_at, "
    "price_tiers:product_price_tiers(min_qty, max_qty, price, position), "
    "variants:product_variants(stock)"
)

DETAIL_COLUMNS = "*, price_tiers:product_price_tiers(*), variants:product_variants(*)"


def _db_error(e: Exception) -> HTTPException:
    return HTTPException(status_code=502, detail=f"Database error: {e}")


def _by_position(rows: list[dict] | None) -> list[dict]:
    return sorted(rows or [], key=lambda r: r.get("position", 0))


def _product_fields(payload: ProductCreate) -> dict:
    data = payload.model_dump(exclude={"price_tiers", "variants"})
    data["variation_types"] = (
        list(payload.variants[0].attributes.keys()) if payload.variants else []
    )
    return data


def _get_owned(product_id: uuid.UUID, seller: dict, columns: str = "id") -> dict:
    """The seller's product, or 404 (also when it belongs to someone else, so
    other sellers' product IDs can't be probed)."""
    try:
        res = (
            supabase.table("products")
            .select(columns)
            .eq("id", str(product_id))
            .eq("seller_id", seller["id"])
            .limit(1)
            .execute()
        )
    except Exception as e:
        raise _db_error(e)
    if not res.data:
        raise HTTPException(status_code=404, detail="Product not found")
    return res.data[0]


def _fetch_detail(product_id: str) -> dict | None:
    try:
        res = (
            supabase.table("products")
            .select(DETAIL_COLUMNS)
            .eq("id", product_id)
            .limit(1)
            .execute()
        )
    except Exception as e:
        raise _db_error(e)
    if not res.data:
        return None
    row = res.data[0]
    row["price_tiers"] = _by_position(row.get("price_tiers"))
    row["variants"] = _by_position(row.get("variants"))
    return row


# ── Image cleanup ────────────────────────────────────────────────────────────

def _image_urls(product: dict) -> set[str]:
    urls = set(product.get("image_urls") or [])
    urls.update(v["image_url"] for v in product.get("variants") or [] if v.get("image_url"))
    return urls


def _delete_own_images(urls: set[str], seller_id: str) -> None:
    """Best-effort removal of images this seller uploaded. Only touches files
    under products/<seller_id>/, never anyone else's."""
    prefix = f"{settings.supabase_url}/storage/v1/object/public/{settings.supabase_bucket}/"
    own_dir = f"products/{seller_id}/"
    paths = [
        u[len(prefix):]
        for u in urls
        if u.startswith(prefix) and u[len(prefix):].startswith(own_dir)
    ]
    if not paths:
        return
    try:
        supabase.storage.from_(settings.supabase_bucket).remove(paths)
    except Exception as e:
        _log.warning("Could not delete product images %s: %s", paths, e)


# ── List ─────────────────────────────────────────────────────────────────────

def _list_products(
    limit: int,
    offset: int,
    *,
    seller_id: str | None = None,
    status: str | None = None,
) -> list[dict]:
    limit = max(1, min(limit, 100))
    offset = max(0, offset)
    query = supabase.table("products").select(LIST_COLUMNS)
    if seller_id is not None:
        query = query.eq("seller_id", seller_id)
    if status is not None:
        query = query.eq("status", status)
    try:
        res = (
            query.order("created_at", desc=True)
            .range(offset, offset + limit - 1)
            .execute()
        )
    except Exception as e:
        raise _db_error(e)

    items = []
    for row in res.data:
        tiers = _by_position(row.get("price_tiers"))
        prices = [t["price"] for t in tiers]
        variants = row.pop("variants", None) or []
        row["price_tiers"] = tiers
        row["price_min"] = min(prices) if prices else None
        row["price_max"] = max(prices) if prices else None
        row["variant_count"] = len(variants)
        row["total_stock"] = (
            sum(v.get("stock") or 0 for v in variants) if variants else row.get("stock")
        )
        items.append(row)
    return items


@router.get("")
def list_products(limit: int = 20, offset: int = 0):
    """Marketplace listing: active products only."""
    return _list_products(limit, offset, status="active")


# Must be declared before "/{product_id}" so "mine" isn't parsed as an id.
@router.get("/mine")
def list_my_products(
    limit: int = 20,
    offset: int = 0,
    status: ProductStatus | None = None,
    seller: dict = Depends(get_current_seller),
):
    return _list_products(limit, offset, seller_id=seller["id"], status=status)


@router.get("/{product_id}")
def get_product(product_id: uuid.UUID):
    row = _fetch_detail(str(product_id))
    if row is None:
        raise HTTPException(status_code=404, detail="Product not found")
    return row


# ── Create ───────────────────────────────────────────────────────────────────

def _rollback_product(product_id: str) -> None:
    """Deleting the product cascades to its tiers and variants."""
    try:
        supabase.table("products").delete().eq("id", product_id).execute()
    except Exception:
        pass  # the caller still gets the original error


@router.post("", status_code=201)
def create_product(payload: ProductCreate, seller: dict = Depends(get_current_seller)):
    product_data = _product_fields(payload)
    product_data["seller_id"] = seller["id"]
    product_data["status"] = "active"  # no approval step: live immediately

    try:
        res = supabase.table("products").insert(product_data).execute()
    except Exception as e:
        raise _db_error(e)

    product = res.data[0]
    product["price_tiers"] = []
    product["variants"] = []

    # Tiers and variants: if either fails, remove the whole product.
    try:
        if payload.price_tiers:
            tier_rows = [
                {**t.model_dump(), "product_id": product["id"], "position": i}
                for i, t in enumerate(payload.price_tiers)
            ]
            product["price_tiers"] = (
                supabase.table("product_price_tiers").insert(tier_rows).execute().data
            )

        if payload.variants:
            variant_rows = [
                {**v.model_dump(), "product_id": product["id"], "position": i}
                for i, v in enumerate(payload.variants)
            ]
            product["variants"] = (
                supabase.table("product_variants").insert(variant_rows).execute().data
            )
    except Exception as e:
        _rollback_product(product["id"])
        raise _db_error(e)

    return product


# ── Edit ─────────────────────────────────────────────────────────────────────

@router.put("/{product_id}")
def update_product(
    product_id: uuid.UUID,
    payload: ProductCreate,
    seller: dict = Depends(get_current_seller),
):
    """Replaces the product's details, price tiers and variants atomically.
    Status is not changed here; use PATCH /{id}/status."""
    before = _fetch_detail(str(product_id))
    if before is None or before.get("seller_id") != seller["id"]:
        raise HTTPException(status_code=404, detail="Product not found")

    try:
        supabase.rpc(
            "update_product",
            {
                "p_id": str(product_id),
                "p_seller_id": seller["id"],
                "p_product": _product_fields(payload),
                "p_tiers": [t.model_dump() for t in payload.price_tiers],
                "p_variants": [v.model_dump() for v in payload.variants],
            },
        ).execute()
    except Exception as e:
        raise _db_error(e)

    after = _fetch_detail(str(product_id))
    _delete_own_images(_image_urls(before) - _image_urls(after or {}), seller["id"])
    return after


@router.patch("/{product_id}/status")
def set_product_status(
    product_id: uuid.UUID,
    payload: ProductStatusUpdate,
    seller: dict = Depends(get_current_seller),
):
    _get_owned(product_id, seller)
    try:
        res = (
            supabase.table("products")
            .update({"status": payload.status, "updated_at": datetime.now(timezone.utc).isoformat()})
            .eq("id", str(product_id))
            .eq("seller_id", seller["id"])
            .execute()
        )
    except Exception as e:
        raise _db_error(e)
    return {"id": str(product_id), "status": res.data[0]["status"]}


@router.patch("/{product_id}/variants/{variant_id}")
def update_variant(
    product_id: uuid.UUID,
    variant_id: uuid.UUID,
    payload: VariantUpdate,
    seller: dict = Depends(get_current_seller),
):
    _get_owned(product_id, seller)
    changes = payload.model_dump(exclude_none=True)
    try:
        exists = (
            supabase.table("product_variants")
            .select("id")
            .eq("id", str(variant_id))
            .eq("product_id", str(product_id))
            .limit(1)
            .execute()
        )
        if not exists.data:
            raise HTTPException(status_code=404, detail="Variant not found")
        if changes.get("is_default"):
            # Exactly one default variant per product.
            supabase.table("product_variants").update({"is_default": False}).eq(
                "product_id", str(product_id)
            ).neq("id", str(variant_id)).execute()
        res = (
            supabase.table("product_variants")
            .update(changes)
            .eq("id", str(variant_id))
            .eq("product_id", str(product_id))
            .execute()
        )
    except HTTPException:
        raise
    except Exception as e:
        raise _db_error(e)
    return res.data[0]


# ── Delete ───────────────────────────────────────────────────────────────────

@router.delete("/{product_id}", status_code=204)
def delete_product(product_id: uuid.UUID, seller: dict = Depends(get_current_seller)):
    product = _fetch_detail(str(product_id))
    if product is None or product.get("seller_id") != seller["id"]:
        raise HTTPException(status_code=404, detail="Product not found")
    try:
        # Tiers and variants are removed by ON DELETE CASCADE.
        supabase.table("products").delete().eq("id", str(product_id)).eq(
            "seller_id", seller["id"]
        ).execute()
    except Exception as e:
        raise _db_error(e)
    _delete_own_images(_image_urls(product), seller["id"])
    return Response(status_code=204)
