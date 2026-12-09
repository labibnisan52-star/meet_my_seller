import uuid
from datetime import datetime, timezone
from typing import Literal

from fastapi import APIRouter, Depends, File, HTTPException, Query, Response, UploadFile

from app.core.auth import CurrentUser, get_current_seller, get_optional_user
from app.core.image_search import MAX_TERMS, ImageSearchError, clean_term, describe_photo
from app.core.personalize import Taste, area_score, interest_score, load_taste, sellers_have_district
from app.core.storage import delete_own_images
from app.core.supabase_client import supabase
from app.schemas.product import (
    ProductCreate,
    ProductStatus,
    ProductStatusUpdate,
    VariantUpdate,
)

router = APIRouter(prefix="/products", tags=["products"])

LIST_COLUMNS = (
    "id, seller_id, name, category, currency, moq, unit, image_urls, status, stock, "
    "created_at, updated_at, "
    "price_tiers:product_price_tiers(min_qty, max_qty, price, position), "
    "variants:product_variants(stock, price)"
)

# Public store summary embedded in marketplace responses (buyer app).
SELLER_SUMMARY = "seller:sellers(id, company_name, logo_url, is_verified)"

DETAIL_COLUMNS = (
    "*, price_tiers:product_price_tiers(*), variants:product_variants(*), " + SELLER_SUMMARY
)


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


# ── List ─────────────────────────────────────────────────────────────────────

def _search_pattern(q: str) -> str | None:
    """ILIKE pattern for a free-text search. Wildcard characters typed by the
    user are dropped so they match literally-ish instead of everything."""
    cleaned = " ".join(q.translate(str.maketrans("", "", "%_*\\")).split())
    return f"%{cleaned}%" if cleaned else None


def _list_products(
    limit: int,
    offset: int,
    *,
    seller_id: str | None = None,
    status: str | None = None,
    q: str | None = None,
    category: str | None = None,
    with_seller: bool = False,
    ids: list[str] | None = None,
    exclude_seller_id: str | None = None,
    any_terms: list[str] | None = None,
) -> list[dict]:
    limit = max(1, min(limit, 100))
    offset = max(0, offset)
    columns = f"{LIST_COLUMNS}, {SELLER_SUMMARY}" if with_seller else LIST_COLUMNS
    query = supabase.table("products").select(columns)
    if ids is not None:
        if not ids:
            return []
        query = query.in_("id", ids)
    if seller_id is not None:
        query = query.eq("seller_id", seller_id)
    if exclude_seller_id is not None:
        query = query.neq("seller_id", exclude_seller_id)
    if status is not None:
        query = query.eq("status", status)
    if q and (pattern := _search_pattern(q)):
        query = query.ilike("name", pattern)
    if any_terms:
        # Name contains any of the terms (photo search). Terms are already
        # cleaned of PostgREST's reserved characters.
        query = query.or_(",".join(f"name.ilike.*{t}*" for t in any_terms))
    if category:
        query = query.eq("category", category.strip())
    try:
        if ids is not None:
            res = query.execute()
            order = {pid: i for i, pid in enumerate(ids)}
            res.data.sort(key=lambda r: order.get(r["id"], 0))
        else:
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
        # Orders are priced by tier; variant prices only count when a product
        # has no tiers, so then the card shows the variant price range.
        if not prices:
            variant_prices = [v["price"] for v in variants if v.get("price") is not None]
            row["price_min"] = min(variant_prices) if variant_prices else None
            row["price_max"] = max(variant_prices) if variant_prices else None
        # Null when stock isn't tracked (no variant has a stock number).
        variant_stock = [v["stock"] for v in variants if v.get("stock") is not None]
        row["total_stock"] = (
            (sum(variant_stock) if variant_stock else None) if variants else row.get("stock")
        )
        items.append(row)
    return items


# How many of the newest products the For you order ranks; older ones
# follow newest first.
_RANK_WINDOW = 500


def _for_you_products(taste: Taste, limit: int, offset: int) -> list[dict]:
    """Newest active products, with those in the buyer's interest categories
    and from nearby sellers moved up."""
    limit = max(1, min(limit, 100))
    offset = max(0, offset)
    try:
        window = (
            supabase.table("products")
            .select("id, category, seller:sellers(district)" if sellers_have_district() else "id, category")
            .eq("status", "active")
            .order("created_at", desc=True)
            .range(0, _RANK_WINDOW - 1)
            .execute()
            .data
        )
    except Exception as e:
        raise _db_error(e)

    def score(row: dict) -> int:
        seller = row.get("seller") or {}
        return 2 * interest_score([row.get("category")], taste) + area_score(seller.get("district"), taste)

    # sorted() is stable, so equal scores stay newest first.
    ranked = [r["id"] for r in sorted(window, key=lambda r: -score(r))]
    page = _list_products(0, 0, ids=ranked[offset:offset + limit], with_seller=True) if offset < len(ranked) else []
    if len(window) == _RANK_WINDOW and offset + limit > len(ranked):
        # Past the ranked window: older products, newest first. Position N in
        # this list is position N in plain newest-first order.
        page += _list_products(limit - len(page), max(offset, len(ranked)), status="active", with_seller=True)
    return page


@router.get("")
def list_products(
    limit: int = 20,
    offset: int = 0,
    seller_id: uuid.UUID | None = None,
    q: str | None = Query(default=None, max_length=100),
    category: str | None = Query(default=None, max_length=100),
    feed: Literal["latest", "for_you"] = "latest",
    exclude_seller_id: uuid.UUID | None = None,
    q_any: str | None = Query(default=None, max_length=300),
    user: CurrentUser | None = Depends(get_optional_user),
):
    """Marketplace listing: active products only, newest first. Optional
    filters: one store (seller_id), name search (q), exact category. Each
    item includes a public store summary under "seller".

    feed=for_you (logged-in buyers, no filters): products in the buyer's
    interest categories and from sellers in their district/division first.

    q_any: "|"-separated terms; names containing any of them (the keywords
    from POST /products/image-search)."""
    any_terms = _search_terms(q_any)
    if feed == "for_you" and user and seller_id is None and not q and not category and not any_terms:
        taste = load_taste(user.id)
        if not taste.empty:
            return _for_you_products(taste, limit, offset)
    return _list_products(
        limit,
        offset,
        seller_id=str(seller_id) if seller_id else None,
        status="active",
        q=q,
        category=category,
        with_seller=True,
        exclude_seller_id=str(exclude_seller_id) if exclude_seller_id else None,
        any_terms=any_terms,
    )


def _search_terms(q_any: str | None) -> list[str]:
    terms: list[str] = []
    for raw in (q_any or "").split("|"):
        term = clean_term(raw)
        if len(term) >= 2 and term not in terms:
            terms.append(term)
    return terms[:MAX_TERMS]


_PHOTO_TYPES = {"image/jpeg", "image/png", "image/webp", "image/heic", "image/heif"}
_PHOTO_MAX_BYTES = 5 * 1024 * 1024


@router.post("/image-search")
def image_search(file: UploadFile = File(...)):
    """Search by photo. Public. Gemini names the product in the photo;
    returns {"label": "Leather wallet", "keywords": ["leather wallet",
    "wallet"], "category": "Accessories" | null}. List the matches with
    GET /products?q_any=<keywords joined by "|">. Nothing is stored."""
    mime = (file.content_type or "").lower()
    if mime not in _PHOTO_TYPES:
        ext = (file.filename or "").rsplit(".", 1)[-1].lower()
        mime = {"jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "webp": "image/webp",
                "heic": "image/heic", "heif": "image/heif"}.get(ext, "")
    if not mime:
        raise HTTPException(status_code=415, detail="Only JPG, PNG, WEBP or HEIC photos")
    data = file.file.read(_PHOTO_MAX_BYTES + 1)
    if len(data) > _PHOTO_MAX_BYTES:
        raise HTTPException(status_code=413, detail="Photo must be under 5 MB")
    if not data:
        raise HTTPException(status_code=400, detail="The photo is empty")

    categories = [
        r["name"].strip() for r in _admin_categories()
        if (r.get("name") or "").strip() and r.get("is_active", True)
    ] or [c["name"] for c in list_categories()]
    try:
        return describe_photo(data, mime, categories)
    except ImageSearchError as e:
        raise HTTPException(status_code=503, detail=str(e))


# Must be declared before "/{product_id}" so "categories" isn't parsed as an id.
def _admin_categories() -> list[dict]:
    """Rows of the admin-managed categories table, or [] if it doesn't exist
    yet (before the 20261127 migration)."""
    try:
        return (
            supabase.table("categories")
            .select("name, image_url, position, is_active")
            .order("position")
            .order("name")
            .execute()
            .data
        )
    except Exception:
        return []


@router.get("/categories")
def list_categories(include_empty: bool = False):
    """Categories for buyers: [{"name": "Clothing", "count": 12, "image_url": "..."}, ...].

    image_url is the photo the admin uploaded for the category, else the
    photo of its newest product (or null). Admin-ordered categories come
    first (by position), then the rest by product count. Categories the
    admin hid are left out. include_empty=true also lists admin categories
    that have no products yet (for interest pickers)."""
    counts: dict[str, int] = {}
    product_photos: dict[str, str] = {}
    page, offset = 1000, 0
    try:
        while True:
            rows = (
                supabase.table("products")
                .select("category, image_urls")
                .eq("status", "active")
                .not_.is_("category", "null")
                .order("created_at", desc=True)
                .order("id")
                .range(offset, offset + page - 1)
                .execute()
                .data
            )
            for row in rows:
                name = (row.get("category") or "").strip()
                if name:
                    counts[name] = counts.get(name, 0) + 1
                    photos = row.get("image_urls") or []
                    if name not in product_photos and photos:
                        product_photos[name] = photos[0]
            if len(rows) < page:
                break
            offset += page
    except Exception as e:
        raise _db_error(e)

    admin = {(r.get("name") or "").strip().lower(): r for r in _admin_categories() if (r.get("name") or "").strip()}
    by_lower = {name.lower(): name for name in counts}

    out: list[dict] = []
    seen: set[str] = set()
    # 1) Admin categories, in the admin's order.
    for key, row in admin.items():
        if not row.get("is_active", True):
            continue
        name = by_lower.get(key)
        if name is None and not include_empty:
            continue
        display = name or row["name"].strip()
        out.append({
            "name": display,
            "count": counts.get(display, 0),
            "image_url": row.get("image_url") or product_photos.get(display),
        })
        seen.add(key)
    # 2) Other categories with products, most products first. Only before the
    #    official list exists; afterwards buyers see just that list.
    if any(r.get("is_active", True) for r in admin.values()):
        return out
    for name, count in sorted(counts.items(), key=lambda kv: (-kv[1], kv[0].lower())):
        key = name.lower()
        if key in seen or (key in admin and not admin[key].get("is_active", True)):
            continue
        out.append({"name": name, "count": count, "image_url": product_photos.get(name)})
    return out


# Must be declared before "/{product_id}" so "mine" isn't parsed as an id.
@router.get("/mine")
def list_my_products(
    limit: int = 20,
    offset: int = 0,
    status: ProductStatus | None = None,
    seller: dict = Depends(get_current_seller),
):
    return _list_products(limit, offset, seller_id=seller["id"], status=status)


# Used when the tables are missing or empty, so the form always has choices.
_DEFAULT_UNITS = [
    "Pieces [pcs]", "Kilograms [kg]", "Grams [g]", "Litres [L]",
    "Metres [m]", "Boxes [box]", "Dozens [doz]", "Sets [set]",
]
_DEFAULT_CATEGORIES = [
    "Women's Fashion", "Men's Fashion", "Footwear", "Bags & Luggage", "Jewelry", "Toys",
    "Footwear Accessories", "Fabrics & Garment Accessories", "Leather & Accessories",
    "Mobile Gadgets & Accessories", "Mobile Parts & Display", "Computer Parts & Accessories",
    "Electrical & Electronics", "Machinery & Parts", "Tools & Hardware", "Packaging & Printing",
    "Furniture", "Chemicals", "Motorcycle Parts & Accessories", "Car Parts & Accessories",
    "Agriculture & Food", "Health Accessories", "Sports Accessories", "Services",
]


def _check_category(category: str | None, keep: str | None = None) -> str | None:
    """The official spelling of [category], which must be one of the active
    categories (Supabase table `categories`). [keep] is the product's current
    category, accepted unchanged so older products can still be edited."""
    if category is None or not category.strip():
        return None
    value = category.strip()
    if keep and value.lower() == keep.strip().lower():
        return keep
    names = [r["name"].strip() for r in _active_rows("categories", "name")] or _DEFAULT_CATEGORIES
    for name in names:
        if name.lower() == value.lower():
            return name
    raise HTTPException(status_code=422, detail=f'"{value}" is not a category. Choose one from the list.')


def _active_rows(table: str, columns: str) -> list[dict]:
    try:
        rows = (
            supabase.table(table)
            .select(columns)
            .eq("is_active", True)
            .order("position")
            .order("name")
            .execute()
            .data
        )
    except Exception:
        return []  # table not created yet
    return [r for r in rows if (r.get("name") or "").strip()]


@router.get("/form-options")
def form_options():
    """Choices for the seller's product form, managed in Supabase (tables
    `categories` and `product_units`):
    {"categories": [{"name": "Clothing", "image_url": "https://..." | null}],
     "units": ["Pieces [pcs]", ...]}"""
    categories = [
        {"name": r["name"].strip(), "image_url": r.get("image_url") or None}
        for r in _active_rows("categories", "name, image_url")
    ] or [{"name": n, "image_url": None} for n in _DEFAULT_CATEGORIES]
    units = [r["name"].strip() for r in _active_rows("product_units", "name")] or _DEFAULT_UNITS
    return {"categories": categories, "units": units}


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
    product_data["category"] = _check_category(payload.category)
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

    fields = _product_fields(payload)
    fields["category"] = _check_category(payload.category, keep=before.get("category"))
    try:
        supabase.rpc(
            "update_product",
            {
                "p_id": str(product_id),
                "p_seller_id": seller["id"],
                "p_product": fields,
                "p_tiers": [t.model_dump() for t in payload.price_tiers],
                "p_variants": [v.model_dump() for v in payload.variants],
            },
        ).execute()
    except Exception as e:
        raise _db_error(e)

    after = _fetch_detail(str(product_id))
    delete_own_images(_image_urls(before) - _image_urls(after or {}), seller["id"])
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
    delete_own_images(_image_urls(product), seller["id"])
    return Response(status_code=204)
