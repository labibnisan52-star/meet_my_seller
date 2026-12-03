"""RFQs (requests for quotation).

A buyer posts what they want to buy: category, product name, a photo, the
quantity and a target price per piece. Only sellers who have active products
in that category see it; they reply by chat.
Any signed-in user may post one; nothing here creates a seller account.
"""

import uuid
from datetime import datetime, timezone

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Response
from pydantic import BaseModel, ConfigDict, Field

from app.core.auth import CurrentUser, get_current_seller, get_current_user
from app.core.notify import notify_many, sellers_wanting
from app.core.supabase_client import supabase
from app.routers.chats import _get_or_create, _with_parties
from app.routers.products import _check_category

buyer_router = APIRouter(prefix="/buyer/rfqs", tags=["rfq"])
seller_router = APIRouter(prefix="/seller/rfqs", tags=["rfq"])

_COLUMNS = (
    "id, buyer_user_id, buyer_name, category, product_name, image_url, quantity, "
    "target_price, status, created_at, closed_at"
)
_MAX_OPEN_PER_BUYER = 20


def _db_error(e: Exception) -> HTTPException:
    return HTTPException(status_code=502, detail=f"Database error: {e}")


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


class RfqCreate(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")

    category: str = Field(min_length=1, max_length=100)
    product_name: str = Field(min_length=1, max_length=200)
    image_url: str | None = Field(default=None, max_length=1000)
    quantity: int = Field(gt=0, le=100_000_000)
    target_price: float = Field(gt=0, le=1_000_000_000)
    # Shown to sellers; the buyer app sends their saved name.
    buyer_name: str | None = Field(default=None, max_length=120)


# ── Buyer ───────────────────────────────────────────────────────────────────

@buyer_router.post("", status_code=201)
def create_rfq(
    payload: RfqCreate, background: BackgroundTasks, user: CurrentUser = Depends(get_current_user)
):
    category = _check_category(payload.category)
    try:
        open_count = (
            supabase.table("rfqs").select("id", count="exact")
            .eq("buyer_user_id", user.id).eq("status", "open").limit(1).execute().count
        ) or 0
    except Exception as e:
        raise _db_error(e)
    if open_count >= _MAX_OPEN_PER_BUYER:
        raise HTTPException(
            status_code=422,
            detail=f"You can have up to {_MAX_OPEN_PER_BUYER} open RFQs. Close one first.",
        )
    row = {
        "buyer_user_id": user.id,
        "buyer_name": (payload.buyer_name or "").strip() or None,
        "category": category,
        "product_name": payload.product_name,
        "image_url": (payload.image_url or "").strip() or None,
        "quantity": payload.quantity,
        "target_price": round(payload.target_price, 2),
    }
    try:
        created = supabase.table("rfqs").insert(row).execute().data[0]
    except Exception as e:
        raise _db_error(e)
    # Tell the sellers of this category, after the response is sent.
    background.add_task(_notify_sellers, created, user.id)
    return created


def _notify_sellers(rfq: dict, buyer_id: str) -> None:
    """A "new RFQ" notification for every seller with active products in the
    RFQ's category (except the buyer, if they are a seller too)."""
    try:
        rows = (
            supabase.table("products").select("seller_id").eq("category", rfq["category"])
            .eq("status", "active").limit(10000).execute().data
        )
    except Exception:
        return
    seller_ids = [s for s in dict.fromkeys(r["seller_id"] for r in rows) if s and s != buyer_id]
    seller_ids = sellers_wanting(seller_ids, "new_rfq")
    price = f"{float(rfq['target_price']):,.2f}".rstrip("0").rstrip(".")
    notify_many(
        seller_ids,
        "seller",
        "new_rfq",
        f"New RFQ in {rfq['category']}",
        f"{rfq['product_name']} · {rfq['quantity']:,} pcs · target ৳{price}/pc",
        {"rfq_id": rfq["id"]},
    )


@buyer_router.get("")
def my_rfqs(limit: int = 50, offset: int = 0, user: CurrentUser = Depends(get_current_user)):
    limit = max(1, min(limit, 100))
    try:
        return (
            supabase.table("rfqs").select(_COLUMNS).eq("buyer_user_id", user.id)
            .order("created_at", desc=True).range(offset, offset + limit - 1).execute().data
        )
    except Exception as e:
        raise _db_error(e)


@buyer_router.post("/{rfq_id}/close")
def close_rfq(rfq_id: uuid.UUID, user: CurrentUser = Depends(get_current_user)):
    try:
        rows = (
            supabase.table("rfqs").update({"status": "closed", "closed_at": _now()})
            .eq("id", str(rfq_id)).eq("buyer_user_id", user.id).eq("status", "open").execute().data
        )
    except Exception as e:
        raise _db_error(e)
    if not rows:
        raise HTTPException(status_code=404, detail="RFQ not found or already closed")
    return rows[0]


@buyer_router.delete("/{rfq_id}", status_code=204)
def delete_rfq(rfq_id: uuid.UUID, user: CurrentUser = Depends(get_current_user)):
    try:
        supabase.table("rfqs").delete().eq("id", str(rfq_id)).eq("buyer_user_id", user.id).execute()
    except Exception as e:
        raise _db_error(e)
    return Response(status_code=204)


# ── Seller ──────────────────────────────────────────────────────────────────

def _seller_categories(seller_id: str) -> list[str]:
    """Categories the seller has active products in."""
    try:
        rows = (
            supabase.table("products").select("category").eq("seller_id", seller_id)
            .eq("status", "active").not_.is_("category", "null").limit(2000).execute().data
        )
    except Exception as e:
        raise _db_error(e)
    return sorted({r["category"] for r in rows if (r.get("category") or "").strip()})


@seller_router.get("")
def open_rfqs(limit: int = 30, offset: int = 0, seller: dict = Depends(get_current_seller)):
    """Open RFQs in the categories this seller sells (from their active
    products), newest first, never their own. Also returns those categories
    so the app can explain an empty list."""
    limit = max(1, min(limit, 100))
    categories = _seller_categories(seller["id"])
    if not categories:
        return {"categories": [], "items": []}
    try:
        rows = (
            supabase.table("rfqs").select(_COLUMNS).eq("status", "open")
            .in_("category", categories)
            .neq("buyer_user_id", seller["id"])
            .order("created_at", desc=True).range(offset, offset + limit - 1).execute().data
        )
    except Exception as e:
        raise _db_error(e)
    for r in rows:
        r.pop("buyer_user_id", None)
    return {"categories": categories, "items": rows}


@seller_router.post("/{rfq_id}/chat")
def chat_about_rfq(rfq_id: uuid.UUID, seller: dict = Depends(get_current_seller)):
    """Opens (or creates) the conversation with the buyer who posted it."""
    try:
        rows = (
            supabase.table("rfqs").select("buyer_user_id, status, category").eq("id", str(rfq_id))
            .limit(1).execute().data
        )
    except Exception as e:
        raise _db_error(e)
    if not rows:
        raise HTTPException(status_code=404, detail="RFQ not found")
    if rows[0]["status"] != "open":
        raise HTTPException(status_code=422, detail="The buyer has closed this RFQ")
    if rows[0]["category"] not in _seller_categories(seller["id"]):
        raise HTTPException(status_code=404, detail="RFQ not found")
    conv = _get_or_create(rows[0]["buyer_user_id"], seller["id"])
    return _with_parties([conv], "seller")[0]
