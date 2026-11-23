"""Incomplete orders, seller side: buyers who started a checkout in the
buyer app but didn't place the order."""

import uuid
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException

from app.core.auth import get_current_seller
from app.core.checkouts import INCOMPLETE_AFTER, INCOMPLETE_MAX_AGE
from app.core.supabase_client import supabase
from app.routers.orders import _db_error

router = APIRouter(prefix="/checkouts", tags=["incomplete orders"])

COLUMNS = (
    "id, buyer_email, buyer_name, buyer_phone, buyer_company, items, currency, "
    "subtotal, created_at, updated_at"
)


def _iso(dt: datetime) -> str:
    return dt.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def incomplete_query(seller_id: str, columns: str = COLUMNS, count: str | None = None):
    now = datetime.now(timezone.utc)
    return (
        supabase.table("checkouts")
        .select(columns, count=count)
        .eq("seller_id", seller_id)
        .eq("status", "open")
        .lte("updated_at", _iso(now - INCOMPLETE_AFTER))
        .gte("updated_at", _iso(now - INCOMPLETE_MAX_AGE))
    )


@router.get("")
def list_incomplete(limit: int = 30, offset: int = 0, seller: dict = Depends(get_current_seller)):
    """Newest first. Returns {"total": n, "items": [...]}."""
    limit = max(1, min(limit, 100))
    offset = max(0, offset)
    try:
        res = (
            incomplete_query(seller["id"], count="exact")
            .order("updated_at", desc=True)
            .range(offset, offset + limit - 1)
            .execute()
        )
    except Exception as e:
        raise _db_error(e)
    return {"total": res.count or 0, "items": res.data}


@router.post("/{checkout_id}/dismiss", status_code=204)
def dismiss(checkout_id: uuid.UUID, seller: dict = Depends(get_current_seller)):
    """Hides it from the list (e.g. already followed up)."""
    try:
        res = (
            supabase.table("checkouts")
            .update({"status": "dismissed", "updated_at": _iso(datetime.now(timezone.utc))})
            .eq("id", str(checkout_id))
            .eq("seller_id", seller["id"])
            .eq("status", "open")
            .execute()
        )
    except Exception as e:
        raise _db_error(e)
    if not res.data:
        raise HTTPException(status_code=404, detail="Not found or already closed")
