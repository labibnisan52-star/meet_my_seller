"""Orders from the buyer's side, for the separate buyer app.

Any signed-in user may place an order with a seller. Buyers see their own
orders only, never the seller's private notes, and may cancel an order
until the seller accepts it.
"""

import uuid
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException
from postgrest.exceptions import APIError

from app.core.auth import CurrentUser, get_current_user
from app.core.notify import notify
from app.core.supabase_client import supabase
from app.routers.orders import _db_error, _price_items, _total
from app.schemas.order import BuyerCancel, BuyerOrderCreate, CheckoutLeave, CheckoutStart

router = APIRouter(prefix="/buyer/orders", tags=["buyer orders"])

# Everything except seller_notes, stock_reserved and buyer_user_id.
_ORDER_FIELDS = (
    "id, order_number, status, buyer_name, buyer_phone, buyer_company, buyer_address, "
    "buyer_note, currency, subtotal, delivery_charge, discount, total, ship_by, courier, "
    "tracking_number, reject_reason, cancel_reason, cancelled_by, created_at, updated_at, "
    "accepted_at, shipped_at, delivered_at, rejected_at, cancelled_at, "
    "seller:sellers(id, company_name, logo_url, phone, is_verified)"
)
_ITEM_FIELDS = (
    "items:order_items(product_id, product_name, variant_label, image_url, unit, "
    "quantity, unit_price, line_total, position)"
)


def _fetch(order_id: uuid.UUID, user_id: str) -> dict:
    try:
        res = (
            supabase.table("orders")
            .select(f"{_ORDER_FIELDS}, {_ITEM_FIELDS}")
            .eq("id", str(order_id))
            .eq("buyer_user_id", user_id)
            .limit(1)
            .execute()
        )
    except Exception as e:
        raise _db_error(e)
    if not res.data:
        raise HTTPException(status_code=404, detail="Order not found")
    order = res.data[0]
    order["items"] = sorted(order.get("items") or [], key=lambda i: i.get("position", 0))
    return order


def _check_seller(seller_id: str, user: CurrentUser) -> None:
    if seller_id == user.id:
        raise HTTPException(status_code=422, detail="You can't order from your own store")
    try:
        found = supabase.table("sellers").select("id").eq("id", seller_id).limit(1).execute().data
    except Exception as e:
        raise _db_error(e)
    if not found:
        raise HTTPException(status_code=404, detail="Seller not found")


# ── Started checkouts (become "incomplete orders" if never placed) ──────────
checkout_router = APIRouter(prefix="/buyer/checkouts", tags=["buyer orders"])


@checkout_router.post("", status_code=201)
def start_checkout(payload: CheckoutStart, user: CurrentUser = Depends(get_current_user)):
    """Call when the buyer taps "Order" / opens checkout for one seller.
    Calling again (cart changed, details typed) updates the same record.
    Placing the order closes it automatically."""
    seller_id = str(payload.seller_id)
    _check_seller(seller_id, user)
    currency, subtotal, items = _price_items(payload.items, seller_id, only_active=True)
    buyer = payload.buyer
    row = {
        "seller_id": seller_id,
        "buyer_user_id": user.id,
        "buyer_email": user.email or None,
        "buyer_name": buyer.name if buyer else None,
        "buyer_phone": buyer.phone if buyer else None,
        "buyer_company": buyer.company if buyer else None,
        "items": [{k: v for k, v in i.items() if k != "variant_attributes"} for i in items],
        "currency": currency,
        "subtotal": str(subtotal),
        "updated_at": datetime.now(timezone.utc).isoformat(),
        # Back in checkout: not "left" any more, and new again if they leave.
        "left_at": None,
        "seen_at": None,
    }

    def open_id() -> str | None:
        rows = (
            supabase.table("checkouts").select("id").eq("buyer_user_id", user.id)
            .eq("seller_id", seller_id).eq("status", "open").limit(1).execute().data
        )
        return rows[0]["id"] if rows else None

    try:
        checkout_id = open_id()
        if checkout_id is None:
            try:
                return {"id": supabase.table("checkouts").insert(row).execute().data[0]["id"]}
            except APIError as e:
                # Two taps at once: the other request created it first.
                if e.code != "23505":
                    raise
                checkout_id = open_id()
                if checkout_id is None:
                    raise
        supabase.table("checkouts").update(row).eq("id", checkout_id).execute()
    except Exception as e:
        raise _db_error(e)
    return {"id": checkout_id}


@checkout_router.post("/leave", status_code=204)
def leave_checkout(payload: CheckoutLeave, user: CurrentUser = Depends(get_current_user)):
    """Call when the buyer leaves checkout. Any checkout with these sellers
    that is still open (no order placed) becomes an incomplete order now,
    and the seller is notified right away. Best effort for the app."""
    from app.routers.notifications import CHECKOUT_NOTIFY_COLUMNS, notify_incomplete

    seller_ids = [str(s) for s in payload.seller_ids]
    try:
        rows = (
            supabase.table("checkouts").update({"left_at": datetime.now(timezone.utc).isoformat()})
            .eq("buyer_user_id", user.id).in_("seller_id", seller_ids).eq("status", "open")
            .execute().data
        )
    except Exception as e:
        raise _db_error(e)
    for r in rows:
        if not r.get("notified_at"):
            try:
                notify_incomplete({k: r.get(k) for k in CHECKOUT_NOTIFY_COLUMNS.split(", ")})
            except Exception:
                pass


def _close_checkout(user_id: str, seller_id: str, order_id: str) -> None:
    """Best effort: the order already exists, so never fail the request here."""
    try:
        supabase.table("checkouts").update(
            {"status": "ordered", "order_id": order_id, "updated_at": datetime.now(timezone.utc).isoformat()}
        ).eq("buyer_user_id", user_id).eq("seller_id", seller_id).eq("status", "open").execute()
    except Exception:
        pass


# ── Orders ──────────────────────────────────────────────────────────────────

@router.post("", status_code=201)
def place_order(payload: BuyerOrderCreate, user: CurrentUser = Depends(get_current_user)):
    seller_id = str(payload.seller_id)
    _check_seller(seller_id, user)

    currency, subtotal, items = _price_items(payload.items, seller_id, only_active=True)
    order = {
        "seller_id": seller_id,
        "buyer_user_id": user.id,
        "source": "buyer_app",
        "status": "new",
        "buyer_name": payload.buyer.name,
        "buyer_phone": payload.buyer.phone,
        "buyer_company": payload.buyer.company,
        "buyer_address": payload.buyer.address,
        "buyer_note": payload.note,
        "currency": currency,
        "subtotal": str(subtotal),
        "delivery_charge": "0",
        "discount": "0",
        "total": str(_total(subtotal, 0, 0)),
    }
    try:
        new_id = supabase.rpc("create_order", {"p_order": order, "p_items": items}).execute().data
    except Exception as e:
        raise _db_error(e)
    _close_checkout(user.id, seller_id, str(new_id))
    placed = _fetch(uuid.UUID(str(new_id)), user.id)
    count = len(placed.get("items") or [])
    notify(
        seller_id, "seller", "new_order",
        f"New order {placed.get('order_number') or ''}".strip(),
        f"{payload.buyer.name} ordered {count} item{'s' if count != 1 else ''} "
        f"({placed.get('currency') or 'BDT'} {placed.get('subtotal')}). Review and accept it.",
        {"order_id": placed["id"]},
        actor_id=user.id,
    )
    return placed


@router.get("")
def my_orders(limit: int = 30, offset: int = 0, user: CurrentUser = Depends(get_current_user)):
    limit = max(1, min(limit, 100))
    offset = max(0, offset)
    try:
        rows = (
            supabase.table("orders")
            .select(f"{_ORDER_FIELDS}, {_ITEM_FIELDS}")
            .eq("buyer_user_id", user.id)
            .order("created_at", desc=True)
            .range(offset, offset + limit - 1)
            .execute()
            .data
        )
    except Exception as e:
        raise _db_error(e)
    for r in rows:
        r["items"] = sorted(r.get("items") or [], key=lambda i: i.get("position", 0))
    return rows


@router.get("/{order_id}")
def get_my_order(order_id: uuid.UUID, user: CurrentUser = Depends(get_current_user)):
    return _fetch(order_id, user.id)


@router.post("/{order_id}/cancel")
def cancel_my_order(
    order_id: uuid.UUID, payload: BuyerCancel, user: CurrentUser = Depends(get_current_user)
):
    try:
        res = (
            supabase.table("orders")
            .select("seller_id")
            .eq("id", str(order_id))
            .eq("buyer_user_id", user.id)
            .limit(1)
            .execute()
        )
    except Exception as e:
        raise _db_error(e)
    if not res.data:
        raise HTTPException(status_code=404, detail="Order not found")
    try:
        supabase.rpc(
            "order_action",
            {
                "p_order_id": str(order_id),
                "p_seller_id": res.data[0]["seller_id"],
                "p_action": "buyer_cancel",
                "p_data": {"reason": payload.reason},
            },
        ).execute()
    except Exception as e:
        raise _db_error(e)
    cancelled = _fetch(order_id, user.id)
    notify(
        res.data[0]["seller_id"], "seller", "order_cancelled",
        f"{cancelled.get('order_number') or 'An order'} cancelled",
        f"{cancelled.get('buyer_name') or 'The buyer'} cancelled the order"
        + (f": {payload.reason}" if payload.reason else "."),
        {"order_id": cancelled["id"]},
        actor_id=user.id,
    )
    return cancelled
