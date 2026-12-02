import re
import uuid
from datetime import date, datetime, timedelta, timezone
from decimal import ROUND_HALF_UP, Decimal
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException
from postgrest.exceptions import APIError

from app.core.auth import get_current_seller
from app.core.notify import notify
from app.core.supabase_client import supabase
from app.schemas.order import (
    AcceptOrder,
    ManualOrderCreate,
    OrderItemIn,
    OrderUpdate,
    ReasonIn,
    ShipOrder,
)

router = APIRouter(prefix="/orders", tags=["orders"])

CENT = Decimal("0.01")

LIST_COLUMNS = (
    "id, order_number, source, status, buyer_name, buyer_company, currency, total, "
    "ship_by, created_at, items:order_items(product_name, variant_label, quantity, image_url, position)"
)
DETAIL_COLUMNS = "*, items:order_items(*)"

# "closed" groups the two end states a seller rarely needs apart.
StatusFilter = Literal["new", "accepted", "shipped", "delivered", "closed"]


def _db_error(e: Exception) -> HTTPException:
    """Business-rule errors raised by the SQL functions (P0001 / P0002) are
    shown to the seller as-is; anything else is a generic database error."""
    if isinstance(e, APIError):
        if e.code == "P0002":
            return HTTPException(status_code=404, detail=e.message or "Order not found")
        if e.code == "P0001":
            return HTTPException(status_code=409, detail=e.message)
    return HTTPException(status_code=502, detail=f"Database error: {e}")


def _money(v) -> Decimal:
    return Decimal(str(v)).quantize(CENT, rounding=ROUND_HALF_UP)


def _fetch_order(order_id: uuid.UUID, seller_id: str) -> dict:
    try:
        res = (
            supabase.table("orders")
            .select(DETAIL_COLUMNS)
            .eq("id", str(order_id))
            .eq("seller_id", seller_id)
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


# ── Pricing ──────────────────────────────────────────────────────────────────

def _tier_price(tiers: list[dict], qty: int) -> Decimal | None:
    """Price of the tier covering qty: the tier with the highest min_qty that
    qty reaches; if qty is below every tier, the lowest tier."""
    if not tiers:
        return None
    tiers = sorted(tiers, key=lambda t: t["min_qty"])
    reached = [t for t in tiers if qty >= t["min_qty"]]
    return _money((reached[-1] if reached else tiers[0])["price"])


def _price_items(
    items: list[OrderItemIn], seller_id: str, *, only_active: bool = False
) -> tuple[str, Decimal, list[dict]]:
    """Validates items against the seller's products and returns
    (currency, subtotal, item rows) with prices fixed at this moment.
    Buyers can only order active products (only_active); a seller entering a
    manual deal may also use inactive ones."""
    ids = list({str(i.product_id) for i in items})
    try:
        products = (
            supabase.table("products")
            .select(
                "id, name, status, moq, unit, currency, image_urls, variation_types, "
                "price_tiers:product_price_tiers(min_qty, max_qty, price), "
                "variants:product_variants(id, attributes, price, image_url)"
            )
            .in_("id", ids)
            .eq("seller_id", seller_id)
            .execute()
            .data
        )
    except Exception as e:
        raise _db_error(e)
    by_id = {p["id"]: p for p in products}

    # A product's variations are ordered together: the minimum order and the
    # price tier use their combined quantity, e.g. MOQ 100 = 60 Red + 40 Blue.
    product_qty: dict[str, int] = {}
    for item in items:
        key = str(item.product_id)
        product_qty[key] = product_qty.get(key, 0) + item.quantity

    rows: list[dict] = []
    currencies: set[str] = set()
    subtotal = Decimal("0")
    for item in items:
        p = by_id.get(str(item.product_id))
        if p is None:
            raise HTTPException(status_code=422, detail="One of the products no longer exists")
        name = p["name"]
        if only_active and p.get("status") != "active":
            raise HTTPException(status_code=422, detail=f'"{name}" is not available right now')
        total_qty = product_qty[str(item.product_id)]
        if total_qty < (p.get("moq") or 1):
            raise HTTPException(
                status_code=422,
                detail=(
                    f'Minimum order for "{name}" is {p["moq"]}'
                    + (" (all variations together)" if p.get("variants") else "")
                ),
            )

        variants = p.get("variants") or []
        variant = None
        if variants:
            if item.variant_id is None:
                raise HTTPException(status_code=422, detail=f'Choose a variation for "{name}"')
            variant = next((v for v in variants if v["id"] == str(item.variant_id)), None)
            if variant is None:
                raise HTTPException(
                    status_code=422,
                    detail=f'The chosen variation of "{name}" no longer exists',
                )
            types = p.get("variation_types") or list(variant["attributes"].keys())
            label = " / ".join(variant["attributes"].get(t, "") for t in types if variant["attributes"].get(t))
        else:
            label = None

        # The product's combined quantity decides the price tier, the same
        # for every variation. A variant's own price is only used when the
        # product has no tiers.
        unit_price = _tier_price(p.get("price_tiers") or [], total_qty)
        if unit_price is None and variant is not None and variant.get("price") is not None:
            unit_price = _money(variant["price"])
        if unit_price is None:
            raise HTTPException(status_code=422, detail=f'"{name}" has no price set')

        line_total = (unit_price * item.quantity).quantize(CENT, rounding=ROUND_HALF_UP)
        subtotal += line_total
        currencies.add(p["currency"])
        images = p.get("image_urls") or []
        rows.append(
            {
                "product_id": p["id"],
                "variant_attributes": variant["attributes"] if variant else None,
                "product_name": name,
                "variant_label": label,
                "image_url": (variant or {}).get("image_url") or (images[0] if images else None),
                "unit": p.get("unit"),
                "quantity": item.quantity,
                "unit_price": str(unit_price),
                "line_total": str(line_total),
            }
        )

    if len(currencies) > 1:
        raise HTTPException(status_code=422, detail="All products in one order must use the same currency")
    return currencies.pop(), subtotal, rows


def _total(subtotal: Decimal, delivery: Decimal, discount: Decimal) -> Decimal:
    total = subtotal + delivery - discount
    if total < 0:
        raise HTTPException(status_code=422, detail="Discount can't be more than the order amount")
    return total.quantize(CENT, rounding=ROUND_HALF_UP)


# ── Read ─────────────────────────────────────────────────────────────────────

@router.get("")
def list_orders(
    status: StatusFilter | None = None,
    q: str | None = None,
    limit: int = 30,
    offset: int = 0,
    seller: dict = Depends(get_current_seller),
):
    limit = max(1, min(limit, 100))
    offset = max(0, offset)
    query = supabase.table("orders").select(LIST_COLUMNS).eq("seller_id", seller["id"])
    if status == "closed":
        query = query.in_("status", ["rejected", "cancelled"])
    elif status is not None:
        query = query.eq("status", status)
    # Only letters, digits, spaces and dashes reach the filter syntax.
    term = re.sub(r"[^\w\s-]", "", q or "").strip()[:60]
    if term:
        query = query.or_(
            f"order_number.ilike.*{term}*,buyer_name.ilike.*{term}*,buyer_company.ilike.*{term}*"
        )
    try:
        rows = query.order("created_at", desc=True).range(offset, offset + limit - 1).execute().data
    except Exception as e:
        raise _db_error(e)
    for r in rows:
        r["items"] = sorted(r.get("items") or [], key=lambda i: i.get("position", 0))
    return rows


@router.get("/counts")
def order_counts(seller: dict = Depends(get_current_seller)):
    """Number of orders per status tab."""
    try:
        rows = supabase.table("orders").select("status").eq("seller_id", seller["id"]).execute().data
    except Exception as e:
        raise _db_error(e)
    counts = {"new": 0, "accepted": 0, "shipped": 0, "delivered": 0, "closed": 0}
    for r in rows:
        key = "closed" if r["status"] in ("rejected", "cancelled") else r["status"]
        counts[key] += 1
    counts["all"] = len(rows)
    return counts


SummaryRange = Literal["today", "7d", "30d", "month", "all"]
_DHAKA = timezone(timedelta(hours=6))  # Bangladesh has no daylight saving


def _range_start(range_: SummaryRange, now: datetime) -> datetime | None:
    local = now.astimezone(_DHAKA)
    midnight = local.replace(hour=0, minute=0, second=0, microsecond=0)
    if range_ == "today":
        return midnight
    if range_ == "7d":
        return midnight - timedelta(days=6)
    if range_ == "30d":
        return midnight - timedelta(days=29)
    if range_ == "month":
        return midnight.replace(day=1)
    return None


def build_summary(
    rows: list[dict], start: datetime | None, now: datetime, end: datetime | None = None
) -> dict:
    """Dashboard numbers from (status, total, currency, created_at,
    delivered_at, ship_by) rows. Period figures use `start` (None = all time);
    the "needs action" counts are always current. `end` (exclusive) limits
    the period for past date ranges."""

    def in_period(t: datetime | None) -> bool:
        if start is None and end is None:
            return True
        if t is None:
            return False
        return (start is None or t >= start) and (end is None or t < end)

    def ts(v: str | None) -> datetime | None:
        return datetime.fromisoformat(v.replace("Z", "+00:00")) if v else None

    today = now.astimezone(_DHAKA).date()
    open_ = {"new", "accepted", "shipped"}
    closed = {"rejected", "cancelled"}
    received = delivered = cancelled = 0
    order_value: dict[str, Decimal] = {}
    delivered_value: dict[str, Decimal] = {}
    action = {"new": 0, "to_ship": 0, "overdue": 0, "in_transit": 0}

    for r in rows:
        status, cur, total = r["status"], r["currency"], _money(r["total"])
        created = ts(r.get("created_at"))
        if in_period(created):
            if status in closed:
                cancelled += 1
            else:
                received += 1
                order_value[cur] = order_value.get(cur, Decimal("0")) + total
        done = ts(r.get("delivered_at"))
        if status == "delivered" and in_period(done):
            delivered += 1
            delivered_value[cur] = delivered_value.get(cur, Decimal("0")) + total
        if status in open_:
            if status == "new":
                action["new"] += 1
            elif status == "accepted":
                action["to_ship"] += 1
                if r.get("ship_by") and date.fromisoformat(r["ship_by"]) < today:
                    action["overdue"] += 1
            else:
                action["in_transit"] += 1

    def money_list(m: dict[str, Decimal]) -> list[dict]:
        return [{"currency": c, "amount": str(v)} for c, v in sorted(m.items(), key=lambda x: -x[1])]

    return {
        "orders_received": received,
        "order_value": money_list(order_value),
        "delivered": delivered,
        "delivered_value": money_list(delivered_value),
        "cancelled": cancelled,
        **action,
    }


@router.get("/summary")
def order_summary(
    range: SummaryRange = "30d",
    date_from: date | None = None,
    date_to: date | None = None,
    seller: dict = Depends(get_current_seller),
):
    """Dashboard: totals for the period, what needs action now, and the five
    latest orders. Either a preset `range` or `date_from`..`date_to`
    (inclusive, one day when only date_from is given). Bangladesh time."""
    now = datetime.now(timezone.utc)
    end = None
    if date_from is not None:
        last = date_to or date_from
        if last < date_from:
            raise HTTPException(status_code=422, detail="The end date is before the start date")
        if (last - date_from).days > 366:
            raise HTTPException(status_code=422, detail="Choose a range of at most one year")
        start = datetime.combine(date_from, datetime.min.time(), tzinfo=_DHAKA)
        end = datetime.combine(last + timedelta(days=1), datetime.min.time(), tzinfo=_DHAKA)
    else:
        start = _range_start(range, now)
    query = (
        supabase.table("orders")
        .select("status, total, currency, created_at, delivered_at, ship_by")
        .eq("seller_id", seller["id"])
    )
    if start is not None:
        since = start.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        # Open orders always count towards "needs action".
        query = query.or_(f"status.in.(new,accepted,shipped),created_at.gte.{since},delivered_at.gte.{since}")
    try:
        rows = query.execute().data
        recent = (
            supabase.table("orders")
            .select(LIST_COLUMNS)
            .eq("seller_id", seller["id"])
            .order("created_at", desc=True)
            .limit(5)
            .execute()
            .data
        )
    except Exception as e:
        raise _db_error(e)
    for r in recent:
        r["items"] = sorted(r.get("items") or [], key=lambda i: i.get("position", 0))
    return {"range": range, **build_summary(rows, start, now, end), "recent": recent}


@router.get("/{order_id}")
def get_order(order_id: uuid.UUID, seller: dict = Depends(get_current_seller)):
    return _fetch_order(order_id, seller["id"])


# ── Create (manual deal) ─────────────────────────────────────────────────────

@router.post("", status_code=201)
def create_manual_order(payload: ManualOrderCreate, seller: dict = Depends(get_current_seller)):
    """The seller already agreed this deal, so it starts accepted and its
    stock is taken right away (fails if there isn't enough)."""
    currency, subtotal, items = _price_items(payload.items, seller["id"])
    total = _total(subtotal, payload.delivery_charge, payload.discount)
    order = {
        "seller_id": seller["id"],
        "source": "manual",
        "status": "accepted",
        "buyer_name": payload.buyer.name,
        "buyer_phone": payload.buyer.phone,
        "buyer_company": payload.buyer.company,
        "buyer_address": payload.buyer.address,
        "buyer_note": payload.buyer_note,
        "currency": currency,
        "subtotal": str(subtotal),
        "delivery_charge": str(payload.delivery_charge),
        "discount": str(payload.discount),
        "total": str(total),
        "ship_by": payload.ship_by.isoformat() if payload.ship_by else None,
        "seller_notes": payload.seller_notes,
    }
    try:
        new_id = supabase.rpc("create_order", {"p_order": order, "p_items": items}).execute().data
    except Exception as e:
        raise _db_error(e)
    return _fetch_order(uuid.UUID(str(new_id)), seller["id"])


# ── Edit ─────────────────────────────────────────────────────────────────────

@router.patch("/{order_id}")
def update_order(order_id: uuid.UUID, payload: OrderUpdate, seller: dict = Depends(get_current_seller)):
    order = _fetch_order(order_id, seller["id"])
    changes = payload.model_dump(exclude_unset=True)
    if not changes:
        return order

    money_fields = {"delivery_charge", "discount"} & changes.keys()
    if money_fields:
        if order["status"] not in ("new", "accepted"):
            raise HTTPException(
                status_code=409,
                detail="Delivery charge and discount can only change before the order ships",
            )
        delivery = changes.get("delivery_charge", order["delivery_charge"])
        discount = changes.get("discount", order["discount"])
        if delivery is None or discount is None:
            raise HTTPException(status_code=422, detail="Enter 0 instead of leaving it empty")
        changes["total"] = str(_total(_money(order["subtotal"]), _money(delivery), _money(discount)))
        changes["delivery_charge"] = str(_money(delivery))
        changes["discount"] = str(_money(discount))
    if "ship_by" in changes and changes["ship_by"] is not None:
        changes["ship_by"] = changes["ship_by"].isoformat()
    if "seller_notes" in changes:
        changes["seller_notes"] = (changes["seller_notes"] or "").strip() or None

    changes["updated_at"] = datetime.now(timezone.utc).isoformat()
    try:
        supabase.table("orders").update(changes).eq("id", str(order_id)).eq(
            "seller_id", seller["id"]
        ).execute()
    except Exception as e:
        raise _db_error(e)
    return _fetch_order(order_id, seller["id"])


# ── Status changes ───────────────────────────────────────────────────────────

def _act(order_id: uuid.UUID, seller: dict, action: str, data: dict | None = None) -> dict:
    try:
        supabase.rpc(
            "order_action",
            {
                "p_order_id": str(order_id),
                "p_seller_id": seller["id"],
                "p_action": action,
                "p_data": data or {},
            },
        ).execute()
    except Exception as e:
        raise _db_error(e)
    order = _fetch_order(order_id, seller["id"])
    _notify_buyer(order, seller, action)
    return order


def _notify_buyer(order: dict, seller: dict, action: str) -> None:
    """Tells the buyer (app orders only) that the seller changed the status."""
    store = seller.get("company_name") or "The seller"
    number = order.get("order_number") or "Your order"
    money = f"{order.get('currency') or 'BDT'} {order.get('total')}"
    text = {
        "accept": (f"{number} accepted", f"{store} accepted your order. Total with delivery: {money}."),
        "ship": (f"{number} shipped", f"{store} shipped your order"
                 + (f" via {order['courier']}" if order.get("courier") else "")
                 + (f", tracking {order['tracking_number']}" if order.get("tracking_number") else "") + "."),
        "deliver": (f"{number} delivered", f"{store} marked your order as delivered."),
        "reject": (f"{number} rejected", f"{store} couldn't accept your order"
                   + (f": {order['reject_reason']}" if order.get("reject_reason") else ".")),
        "cancel": (f"{number} cancelled", f"{store} cancelled your order"
                   + (f": {order['cancel_reason']}" if order.get("cancel_reason") else ".")),
    }.get(action)
    if text and order.get("buyer_user_id"):
        notify(order["buyer_user_id"], "buyer", "order_status", text[0], text[1], {"order_id": order["id"]})


def _apply_default_delivery(order_id: uuid.UUID, seller: dict) -> None:
    """Settings → Default delivery charge: filled in when accepting an order
    that has no delivery charge yet."""
    default = seller.get("default_delivery_charge")
    if not default or float(default) <= 0:
        return
    order = _fetch_order(order_id, seller["id"])
    if order["status"] != "new" or _money(order["delivery_charge"]) > 0:
        return
    delivery = _money(default)
    total = _total(_money(order["subtotal"]), delivery, _money(order["discount"]))
    try:
        supabase.table("orders").update({
            "delivery_charge": str(delivery),
            "total": str(total),
            "updated_at": datetime.now(timezone.utc).isoformat(),
        }).eq("id", str(order_id)).eq("seller_id", seller["id"]).execute()
    except Exception as e:
        raise _db_error(e)


@router.post("/{order_id}/accept")
def accept_order(order_id: uuid.UUID, payload: AcceptOrder, seller: dict = Depends(get_current_seller)):
    _apply_default_delivery(order_id, seller)
    return _act(order_id, seller, "accept", {"ship_by": payload.ship_by.isoformat() if payload.ship_by else None})


@router.post("/{order_id}/reject")
def reject_order(order_id: uuid.UUID, payload: ReasonIn, seller: dict = Depends(get_current_seller)):
    return _act(order_id, seller, "reject", {"reason": payload.reason})


@router.post("/{order_id}/ship")
def ship_order(order_id: uuid.UUID, payload: ShipOrder, seller: dict = Depends(get_current_seller)):
    return _act(order_id, seller, "ship", payload.model_dump())


@router.post("/{order_id}/deliver")
def deliver_order(order_id: uuid.UUID, seller: dict = Depends(get_current_seller)):
    return _act(order_id, seller, "deliver")


@router.post("/{order_id}/cancel")
def cancel_order(order_id: uuid.UUID, payload: ReasonIn, seller: dict = Depends(get_current_seller)):
    return _act(order_id, seller, "cancel", {"reason": payload.reason})
