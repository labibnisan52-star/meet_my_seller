import uuid
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException

from app.core.auth import CurrentUser, get_current_user, get_optional_user
from app.core.personalize import area_score, interest_score, load_taste, with_district
from app.core.supabase_client import supabase

router = APIRouter(prefix="/sellers", tags=["sellers"])

# What anyone signed in may see about a store. Email and internal fields
# (profile completeness etc.) stay private to the owner via /me.
PUBLIC_SELLER_COLUMNS = (
    "id, company_name, contact_name, phone, business_type, address, logo_url, "
    "cover_url, about, year_established, main_categories, is_verified, created_at"
)


# Store cards on the buyer app's Home tabs. Public, so no phone or contact
# name here; those stay behind login on GET /sellers/{id}.
_CARD_COLUMNS = (
    "id, company_name, logo_url, cover_url, business_type, address, "
    "main_categories, year_established, is_verified, created_at"
)

# Business types (as offered in the seller app) shown under each Home tab.
_TYPE_GROUPS = {
    "manufacturer": ["Manufacturer"],
    "wholesaler": ["Wholesaler", "Distributor", "Trading Company", "Importer", "Exporter"],
}


@router.get("")
def list_sellers(
    type: Literal["manufacturer", "wholesaler"],
    limit: int = 20,
    offset: int = 0,
    feed: Literal["latest", "for_you"] = "latest",
    user: CurrentUser | None = Depends(get_optional_user),
):
    """Stores of one kind for the buyer Home tabs (public): verified first,
    then newest. Only stores with a name. Each has "product_count" (active
    products).

    feed=for_you (logged-in buyers): stores in the buyer's district or
    division, and stores selling their interest categories, come first."""
    limit = max(1, min(limit, 50))
    offset = max(0, offset)
    taste = load_taste(user.id) if feed == "for_you" and user else None
    try:
        query = (
            supabase.table("sellers")
            .select(with_district(_CARD_COLUMNS))
            .in_("business_type", _TYPE_GROUPS[type])
            .not_.is_("company_name", "null")
            .neq("company_name", "")
            .order("is_verified", desc=True)
            .order("created_at", desc=True)
            .order("id")
        )
        if taste is not None and not taste.empty:
            # Rank the first 500 stores; sorted() keeps verified/newest order
            # within the same score.
            everyone = query.range(0, 499).execute().data
            everyone.sort(key=lambda r: -(
                2 * area_score(r.get("district"), taste) + interest_score(r.get("main_categories") or [], taste)
            ))
            rows = everyone[offset:offset + limit]
        else:
            rows = query.range(offset, offset + limit - 1).execute().data
        ids = [r["id"] for r in rows]
        products = (
            supabase.table("products")
            .select("seller_id")
            .in_("seller_id", ids)
            .eq("status", "active")
            .execute()
            .data
            if ids
            else []
        )
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Database error: {e}")
    counts: dict[str, int] = {}
    for p in products:
        counts[p["seller_id"]] = counts.get(p["seller_id"], 0) + 1
    for r in rows:
        r["product_count"] = counts.get(r["id"], 0)
    return rows


@router.get("/{seller_id}")
def get_seller(seller_id: uuid.UUID, _: CurrentUser = Depends(get_current_user)):
    try:
        res = (
            supabase.table("sellers")
            .select(with_district(PUBLIC_SELLER_COLUMNS))
            .eq("id", str(seller_id))
            .limit(1)
            .execute()
        )
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Database error: {e}")
    if not res.data:
        raise HTTPException(status_code=404, detail="Store not found")
    store = res.data[0]
    try:
        pref = supabase.table("sellers").select("show_phone").eq("id", str(seller_id)).limit(1).execute().data
        if pref and pref[0].get("show_phone") is False:
            store["phone"] = None
    except Exception:
        pass  # before the settings migration: phone stays visible
    return store
